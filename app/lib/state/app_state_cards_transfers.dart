part of 'app_state.dart';

extension _AppStateCardsTransfers on AppState {
  void _invalidateWaves1To3ServerSnapshots() {
    _serverCardProjection = null;
    _serverTransfersOverview = null;
    _serverSubscriptionsRadar = null;
    _serverEmergencyReserve = null;
    _serverRuleSuggestions = null;
    _serverIrpfDossier = null;
  }

  void _clearWaves1To3TransientState() {
    _invalidateWaves1To3ServerSnapshots();
    _linkedTransferPairsById.clear();
    _dismissedTransferKeys.clear();
    _subscriptionPreferences.clear();
    _emergencyReserveTargetMonths = 6;
    _emergencyReserveLinkedGoalId = null;
    _emergencyReserveIncludeSavings = true;
    _emergencyReserveMonthlyContributionCents = null;
    _dismissedRuleSuggestionKeys.clear();
    _selectedIrpfYear = null;
    _irpfMarksByTxId.clear();
    _nfceCnpjByTxId.clear();
    _nfceReceiptTxIds.clear();
    _lastPurchaseSimulation = null;
  }

  void _setCardProjectionMonthsImpl(int months) {
    final normalized = months >= 12 ? 12 : 6;
    if (_cardProjectionMonths == normalized) return;
    _cardProjectionMonths = normalized;
    _serverCardProjection = null;
    _notify();
  }

  /// Computes (or returns cached server) 6–12 month credit card projection
  /// without double counting open bills and `card_payment` settlements.
  CardProjectionReport _cardProjectionForImpl({
    int? months,
    String? accountId,
    DateTime? baseMonth,
  }) {
    final targetMonths = (months ?? _cardProjectionMonths).clamp(1, 12);
    if (accountId == null &&
        baseMonth == null &&
        targetMonths == _cardProjectionMonths &&
        _serverCardProjection != null) {
      return _serverCardProjection!;
    }
    return projectCreditCards(
      dataset: _dataset,
      effectiveTransactions: _effectiveTransactions,
      baseMonth: baseMonth ?? _selectedMonth,
      months: targetMonths,
      accountId: accountId,
      syncedCardBills: syncedCardBillsAsCardBills,
    );
  }

  Future<CardProjectionReport> _refreshCardProjectionFromServerImpl({
    int? months,
    String? accountId,
  }) async {
    final targetMonths = (months ?? _cardProjectionMonths).clamp(1, 12);
    if (!_shouldPersistToServer) {
      return cardProjectionFor(months: targetMonths, accountId: accountId);
    }
    final report = await _apiClient.fetchCardProjection(
      months: targetMonths,
      month: _selectedMonth,
      accountId: accountId,
    );
    if (accountId == null && targetMonths == _cardProjectionMonths) {
      _serverCardProjection = report;
      _notify();
    }
    return report;
  }

  /// Overview of linked `own_transfer` pairs and `+/- 3` day cross-account
  /// candidates with zero inflated income/spending.
  InternalTransfersOverview get _internalTransfersOverviewImpl {
    if (_serverTransfersOverview != null) return _serverTransfersOverview!;
    return analyzeInternalTransfers(
      dataset: _dataset,
      effectiveTransactions: _effectiveTransactions,
      manualTransferLinks: _linkedTransferPairsById,
      dismissedTransferKeys: _dismissedTransferKeys,
    );
  }

  Future<InternalTransfersOverview> _refreshTransfersFromServerImpl() async {
    if (!_shouldPersistToServer) return internalTransfersOverview;
    final overview = await _apiClient.fetchInternalTransfers();
    _serverTransfersOverview = overview;
    _notify();
    return overview;
  }

  /// Links a detected `+/- 3` day cross-account candidate pair in 1 tap and
  /// neutralizes both legs as `TxKind.ownTransfer`.
  String? _linkTransferCandidateImpl(TransferCandidatePair candidate) {
    if (!canEditTransactions) return null;
    final outId = int.tryParse(candidate.outflow.transactionId);
    final inflowLeg = candidate.inflow;
    final inId = inflowLeg == null
        ? null
        : int.tryParse(inflowLeg.transactionId);
    if (outId == null) return null;
    if (inId == null) {
      markTransactionAsOwnTransfer(outId, isOwnTransfer: true);
      return 'single-$outId';
    }

    final linkId = 'link-local-${_transferLinkSeq++}';
    _linkedTransferPairsById[linkId] = (outId, inId);
    _dismissedTransferKeys.remove('$outId:$inId');

    adjustTransaction(
      txId: outId,
      kind: TxKind.ownTransfer,
      changeKind: true,
      reason: 'Transferência entre contas próprias vinculada',
    );
    adjustTransaction(
      txId: inId,
      kind: TxKind.ownTransfer,
      changeKind: true,
      reason: 'Transferência entre contas próprias vinculada',
    );
    _serverTransfersOverview = null;
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        final outUuid = _txIdToUuid[outId];
        final inUuid = _txIdToUuid[inId];
        if (outUuid != null && inUuid != null) {
          await _apiClient.linkInternalTransfer(
            outflowTransactionId: outUuid,
            inflowTransactionId: inUuid,
          );
          _serverTransfersOverview = await _apiClient.fetchInternalTransfers();
          _notify();
        }
      });
    }
    return linkId;
  }

  /// Unlinks an internal transfer pair, restoring original expense/income kind
  /// when it had been marked as `own_transfer`.
  void _unlinkTransferPairImpl(String linkId) {
    if (!canEditTransactions) return;
    int? outId;
    int? inId;
    final explicit = _linkedTransferPairsById.remove(linkId);
    if (explicit != null) {
      outId = explicit.$1;
      inId = explicit.$2;
    } else {
      final pair = internalTransfersOverview.linkedPairs
          .where((p) => p.linkId == linkId)
          .firstOrNull;
      outId = pair == null ? null : int.tryParse(pair.outflow.transactionId);
      inId = pair == null ? null : int.tryParse(pair.inflow.transactionId);
    }

    if (outId != null && inId != null) {
      _dismissedTransferKeys.add('$outId:$inId');
    }

    if (outId != null) {
      final orig = _dataset.transactions.where((t) => t.id == outId).firstOrNull;
      final restoreKind = (orig != null && orig.kind != TxKind.ownTransfer)
          ? orig.kind
          : TxKind.expense;
      adjustTransaction(
        txId: outId,
        kind: restoreKind,
        changeKind: true,
        reason: 'Vínculo de transferência interna removido',
      );
    }
    if (inId != null) {
      final orig = _dataset.transactions.where((t) => t.id == inId).firstOrNull;
      final restoreKind = (orig != null && orig.kind != TxKind.ownTransfer)
          ? orig.kind
          : TxKind.income;
      adjustTransaction(
        txId: inId,
        kind: restoreKind,
        changeKind: true,
        reason: 'Vínculo de transferência interna removido',
      );
    }

    _serverTransfersOverview = null;
    _notify();

    if (_shouldPersistToServer &&
        !linkId.startsWith('link-local-') &&
        !linkId.startsWith('auto-')) {
      _enqueueServerMutation(() async {
        await _apiClient.unlinkInternalTransfer(linkId);
        _serverTransfersOverview = await _apiClient.fetchInternalTransfers();
        _notify();
      });
    }
  }

  /// Marks or unmarks an individual transaction leg as `TxKind.ownTransfer`.
  void _markTransactionAsOwnTransferImpl(
    int txId, {
    bool isOwnTransfer = true,
    String? reason,
  }) {
    if (!canEditTransactions) return;
    final current = effectiveById(txId);
    final nextKind = isOwnTransfer
        ? TxKind.ownTransfer
        : (current.amountCents < 0 ? TxKind.expense : TxKind.income);
    if (!isOwnTransfer) {
      _dismissedTransferKeys.add('$txId:single');
    } else {
      _dismissedTransferKeys.remove('$txId:single');
    }
    adjustTransaction(
      txId: txId,
      kind: nextKind,
      changeKind: true,
      reason: reason ?? 'Marcação manual de transferência entre contas próprias',
    );
    _serverTransfersOverview = null;
    _notify();

    if (_shouldPersistToServer) {
      final uuid = _txIdToUuid[txId];
      if (uuid != null) {
        _enqueueServerMutation(() async {
          await _apiClient.markOwnTransfer(
            transactionId: uuid,
            isOwnTransfer: isOwnTransfer,
            reason: reason,
          );
        });
      }
    }
  }
}
