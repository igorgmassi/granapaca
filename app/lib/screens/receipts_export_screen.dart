import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../api/granapaca_api_client.dart';
import '../api/reports_receipts_client.dart';
import '../demo/demo_data.dart';
import '../finance/irpf_nfce_engine.dart';
import '../finance/model.dart';
import '../finance/planning_queries.dart';
import '../finance/queries.dart';
import '../security/app_lock.dart';
import '../security/sensitive_clipboard.dart';
import '../state/app_state.dart';
import '../storage/encrypted_cache.dart';
import '../storage/file_transfer_helper.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/nfce_qr_scanner.dart';

/// Receipts / NFC-e item parser & transaction splitter (RN-24), RFC 4180 CSV &
/// full JSON backup export, and OFX/CSV statement import screen.
class ReceiptsExportScreen extends StatefulWidget {
  const ReceiptsExportScreen({
    super.key,
    this.targetTransactionId,
    this.reportsReceiptsClient,
  });

  /// Optional preselected transaction ID when opened from
  /// [TransactionDetailSheet].
  final int? targetTransactionId;

  /// Optional modular client for `/api/v1/export/report.html` and server
  /// receipts management (`/api/v1/receipts*`).
  final ReportsReceiptsClient? reportsReceiptsClient;

  @override
  State<ReceiptsExportScreen> createState() => _ReceiptsExportScreenState();
}

class _ReceiptsExportScreenState extends State<ReceiptsExportScreen> {
  ExternalActivityToken? _activeNfceScanToken;
  static bool _isFileSaveCancelled(Object error) =>
      error is FileTransferException && error.code == 'save_cancelled';
  static const String _sampleNfceXml = '''
<NFe>
  <infNFe Id="NFe32260300000000000000650010000001231000000123">
    <ide><dhEmi>2026-03-27T10:15:00-03:00</dhEmi></ide>
    <emit><xNome>Supermercado Bom Preco Ficticio LTDA</xNome></emit>
    <det nItem="1"><prod><xProd>Arroz Integral 5kg</xProd><qCom>1.00</qCom><vProd>28.90</vProd></prod></det>
    <det nItem="2"><prod><xProd>Detergente Neutro 500ml</xProd><qCom>2.00</qCom><vProd>7.50</vProd></prod></det>
    <det nItem="3"><prod><xProd>Chocolate Amargo 100g</xProd><qCom>1.00</qCom><vProd>12.60</vProd></prod></det>
    <total><ICMSTot><vNF>49.00</vNF></ICMSTot></total>
  </infNFe>
</NFe>''';

  final TextEditingController _nfceController = TextEditingController();
  ReceiptParseResult? _parsedReceipt;
  String? _nfceError;
  String _selectedSampleUf = 'ES';
  int? _selectedTxId;
  bool _submittingServer = false;
  bool _scanningNfceQr = false;
  String? _nfceScannerNotice;

  String? _exportFormatLabel;
  String? _exportFileName;
  String? _exportMimeType;
  String? _exportPreview;
  bool _revealExportPreview = false;
  DateTime? _reportMonth;
  bool _loadingMonthlyReport = false;
  int _exportRequestSeq = 0;
  ReportsReceiptsClient? _cachedReportsClient;
  GranaPaCaApiClient? _cachedApiClient;

  List<ServerReceipt> _serverReceipts = const [];
  bool _receiptsLoadedOnce = false;
  bool _loadingReceipts = false;
  bool _uploadingReceipt = false;
  int _receiptsRequestSeq = 0;
  String? _serverReceiptsError;
  final Set<String> _busyReceiptIds = <String>{};
  GranaPaCaApiClient? _receiptsBoundApiClient;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    _reportMonth ??= DateTime(
      state.selectedMonth.year,
      state.selectedMonth.month,
    );
    final canReachServer =
        state.isServerMode && !state.isOffline && state.isAuthenticated;
    final apiChanged =
        widget.reportsReceiptsClient == null &&
        _receiptsBoundApiClient != null &&
        _receiptsBoundApiClient != state.apiClient;
    if (!state.isServerMode || !state.isAuthenticated || apiChanged) {
      _receiptsRequestSeq++;
      _receiptsLoadedOnce = false;
      _loadingReceipts = false;
      _serverReceipts = const [];
      _serverReceiptsError = null;
      _busyReceiptIds.clear();
    }
    _receiptsBoundApiClient = state.apiClient;
    if (!_receiptsLoadedOnce && canReachServer) {
      _receiptsLoadedOnce = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadServerReceipts(state);
      });
    }
  }

  Future<void> _loadServerReceipts(AppState state) async {
    if (!state.isServerMode || state.isOffline || !state.isAuthenticated) {
      return;
    }
    final requestId = ++_receiptsRequestSeq;
    setState(() {
      _loadingReceipts = true;
      _serverReceiptsError = null;
    });
    try {
      final list = await _reportsClientFor(state).listReceipts();
      if (!mounted || requestId != _receiptsRequestSeq) return;
      setState(() => _serverReceipts = list);
    } on ApiException catch (error) {
      if (!mounted || requestId != _receiptsRequestSeq) return;
      setState(() => _serverReceiptsError = error.message);
    } finally {
      if (mounted && requestId == _receiptsRequestSeq) {
        setState(() => _loadingReceipts = false);
      }
    }
  }

  Future<void> _uploadServerReceipt(AppState state) async {
    if (_uploadingReceipt) return;
    if (!state.isServerMode || state.isOffline || !state.isAuthenticated) {
      setState(() {
        _serverReceiptsError =
            'Conecte-se à sua instância self-hosted para enviar comprovantes cifrados.';
      });
      return;
    }
    setState(() {
      _uploadingReceipt = true;
      _serverReceiptsError = null;
    });
    try {
      final picked = await state.appLock.runWithExternalActivity(
        ExternalActivityScope.filePicker,
        () => fileTransferDriver.pickFile(
          allowedExtensions: const ['.jpg', '.jpeg', '.png', '.webp', '.pdf', '.xml'],
          maxBytes: maxReceiptFileBytes,
        ),
      );
      if (picked == null || !mounted) return;
      validateFileExtension(
        picked.fileName,
        const ['.jpg', '.jpeg', '.png', '.webp', '.pdf', '.xml'],
      );
      validateFileSize(picked.bytes.length, maxReceiptFileBytes);
      final targetTxUuid = _selectedTxId != null
          ? state.transactionUuidFor(_selectedTxId!)
          : null;
      final mimeType = (picked.mimeType != null && picked.mimeType!.isNotEmpty)
          ? picked.mimeType!
          : inferMimeTypeFromFileName(picked.fileName);
      final created = await _reportsClientFor(state).uploadReceipt(
        fileName: picked.fileName,
        contentType: mimeType,
        bytes: picked.bytes,
        transactionId: targetTxUuid,
      );
      if (!mounted) return;
      setState(() {
        _receiptsRequestSeq++;
        _loadingReceipts = false;
        _serverReceipts = [
          created,
          ..._serverReceipts.where((r) => r.id != created.id),
        ];
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Comprovante "${created.fileName}" salvo cifrado no servidor.',
          ),
        ),
      );
    } on FileTransferException catch (error) {
      if (!mounted) return;
      setState(() => _serverReceiptsError = error.message);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _serverReceiptsError = error.message);
    } finally {
      if (mounted) setState(() => _uploadingReceipt = false);
    }
  }

  Future<void> _downloadServerReceipt(
    AppState state,
    ServerReceipt receipt,
  ) async {
    if (_busyReceiptIds.contains(receipt.id)) return;
    if (!state.isServerMode || state.isOffline || !state.isAuthenticated) {
      return;
    }
    setState(() {
      _busyReceiptIds.add(receipt.id);
      _serverReceiptsError = null;
    });
    try {
      final file = await _reportsClientFor(state).downloadReceipt(
        receipt.id,
        fallbackFileName: receipt.fileName,
        fallbackContentType: receipt.contentType,
      );
      if (!mounted) return;
      final saved = await state.appLock.runWithExternalActivity(
        ExternalActivityScope.fileSave,
        () => fileTransferDriver.saveBytes(
          fileName: file.fileName,
          bytes: file.bytes,
          mimeType: file.contentType,
        ),
        preserveReturnGraceOnError: _isFileSaveCancelled,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(describeFileSaveSuccess(saved))),
      );
    } on FileTransferException catch (error) {
      if (!mounted) return;
      setState(() => _serverReceiptsError = error.message);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _serverReceiptsError = error.message);
    } finally {
      if (mounted) setState(() => _busyReceiptIds.remove(receipt.id));
    }
  }

  Future<void> _confirmAndDeleteServerReceipt(
    AppState state,
    ServerReceipt receipt,
  ) async {
    if (_busyReceiptIds.contains(receipt.id)) return;
    if (!state.isServerMode || state.isOffline || !state.isAuthenticated) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir comprovante'),
        content: Text(
          'Deseja remover "${receipt.fileName}" da sua instância? '
          'Essa ação apaga o arquivo cifrado no servidor.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('confirm_delete_receipt_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Excluir comprovante'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (!state.isServerMode || state.isOffline || !state.isAuthenticated) {
      return;
    }

    setState(() {
      _busyReceiptIds.add(receipt.id);
      _serverReceiptsError = null;
    });
    try {
      await _reportsClientFor(state).deleteReceipt(receipt.id);
      if (!mounted) return;
      setState(() {
        _receiptsRequestSeq++;
        _loadingReceipts = false;
        _serverReceipts = _serverReceipts
            .where((r) => r.id != receipt.id)
            .toList(growable: false);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Comprovante "${receipt.fileName}" excluído.')),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _serverReceiptsError = error.message);
    } finally {
      if (mounted) setState(() => _busyReceiptIds.remove(receipt.id));
    }
  }

  Future<void> _applyServerReceiptSplits(
    AppState state,
    ServerReceipt receipt, {
    int? fallbackSelectedTxId,
  }) async {
    if (_busyReceiptIds.contains(receipt.id)) return;
    if (!state.isServerMode || state.isOffline || !state.isAuthenticated) {
      return;
    }
    final candidateTxId = _selectedTxId ?? fallbackSelectedTxId;
    final resolvedTxUuid =
        receipt.transactionId ??
        (candidateTxId != null
            ? state.transactionUuidFor(candidateTxId)
            : null);
    if (resolvedTxUuid == null || resolvedTxUuid.isEmpty) {
      setState(() {
        _serverReceiptsError =
            'Selecione uma transação de destino sincronizada antes de aplicar a divisão.';
      });
      return;
    }

    setState(() {
      _busyReceiptIds.add(receipt.id);
      _serverReceiptsError = null;
    });
    try {
      final result = await _reportsClientFor(state).applyReceiptSplits(
        receipt.id,
        transactionId: resolvedTxUuid,
      );
      if (!mounted) return;
      setState(() {
        _receiptsRequestSeq++;
        _loadingReceipts = false;
        _serverReceipts = _serverReceipts
            .map(
              (r) => r.id == receipt.id
                  ? r.copyWith(transactionId: result.transactionId)
                  : r,
            )
            .toList(growable: false);
      });
      var syncFailed = false;
      try {
        await state.syncFromServer(triggerBankSync: false);
      } on ApiException {
        syncFailed = true;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            syncFailed
                ? '${result.splitsApplied} item(ns) aplicados no servidor. Atualize o extrato para ver a mudança.'
                : '${result.splitsApplied} item(ns) aplicados como divisão no servidor.',
          ),
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _serverReceiptsError = error.message);
    } finally {
      if (mounted) setState(() => _busyReceiptIds.remove(receipt.id));
    }
  }

  ReportsReceiptsClient _reportsClientFor(AppState state) {
    final injected = widget.reportsReceiptsClient;
    if (injected != null) return injected;
    if (_cachedReportsClient == null || _cachedApiClient != state.apiClient) {
      _cachedApiClient = state.apiClient;
      _cachedReportsClient = ReportsReceiptsClient.fromApiClient(state.apiClient);
    }
    return _cachedReportsClient!;
  }

  void _shiftReportMonth(int delta) {
    final current = _reportMonth ?? DateTime.now();
    final candidate = DateTime(current.year, current.month + delta);
    final minMonth = DateTime(1900, 1);
    final maxMonth = DateTime(2100, 12);
    final clamped = candidate.isBefore(minMonth)
        ? minMonth
        : (candidate.isAfter(maxMonth) ? maxMonth : candidate);
    setState(() {
      _reportMonth = clamped;
    });
  }

  String _escapeHtml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');

  String _buildLocalMonthlyReportHtml(AppState state, DateTime month) {
    final monthTitle = _escapeHtml(formatMonthYear(month));
    final totals = summary(state.effectiveDataset, month);
    final monthTxs = state.effectiveTransactions
        .where(
          (tx) => tx.date.year == month.year && tx.date.month == month.month,
        )
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final receivedCents = totals.receivedCents;
    final spentCents = totals.spentCents;
    final leftoverCents = totals.leftoverCents;

    final rows = StringBuffer();
    if (monthTxs.isEmpty) {
      rows.writeln(
        '<tr><td colspan="4">Nenhum lançamento registrado neste mês.</td></tr>',
      );
    } else {
      for (final tx in monthTxs) {
        final dateText = _escapeHtml(formatFullDate(tx.date));
        final desc = _escapeHtml(tx.description);
        final cat = _escapeHtml(spendingCategoryLabel(tx.category));
        final amount = _escapeHtml(formatBrl(tx.amountCents));
        rows.writeln(
          '<tr><td>$dateText</td><td>$desc</td><td>$cat</td><td class="num">$amount</td></tr>',
        );
      }
    }

    return '<!DOCTYPE html>\n'
        '<html lang="pt-BR">\n'
        '<head>\n'
        '  <meta charset="utf-8" />\n'
        '  <meta name="viewport" content="width=device-width, initial-scale=1" />\n'
        '  <title>GranaPaCá — Relatório de $monthTitle</title>\n'
        '  <style>'
        'body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;background:#FAF7F2;color:#1F1B18;margin:0;padding:24px;}'
        '.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:12px;margin:16px 0;}'
        '.card{background:#fff;border:1px solid #E6DDD2;border-radius:10px;padding:12px;}'
        'table{width:100%;border-collapse:collapse;background:#fff;border:1px solid #E6DDD2;}'
        'th,td{padding:8px 10px;border-bottom:1px solid #E6DDD2;text-align:left;font-size:13px;}'
        '.num{text-align:right;white-space:nowrap;}'
        '</style>\n'
        '</head>\n'
        '<body>\n'
        '  <h1>GranaPaCá — Relatório de $monthTitle</h1>\n'
        '  <div class="grid">\n'
        '    <div class="card"><div>Entradas</div><strong>${_escapeHtml(formatBrl(receivedCents))}</strong></div>\n'
        '    <div class="card"><div>Saídas</div><strong>${_escapeHtml(formatBrl(spentCents))}</strong></div>\n'
        '    <div class="card"><div>Resultado</div><strong>${_escapeHtml(formatBrl(leftoverCents))}</strong></div>\n'
        '  </div>\n'
        '  <table>\n'
        '    <thead><tr><th>Data</th><th>Descrição</th><th>Categoria</th><th class="num">Valor</th></tr></thead>\n'
        '    <tbody>\n$rows    </tbody>\n'
        '  </table>\n'
        '</body>\n'
        '</html>';
  }

  Future<void> _generateMonthlyReportHtml(AppState state) async {
    if (_loadingMonthlyReport) return;
    final requestId = ++_exportRequestSeq;
    final targetMonth = _reportMonth ?? state.selectedMonth;
    final monthParam = ReportsReceiptsClient.formatMonthParam(targetMonth);
    final monthLabel = formatMonthYear(targetMonth);

    setState(() => _loadingMonthlyReport = true);
    try {
      String html;
      if (state.isServerMode && !state.isOffline && state.isAuthenticated) {
        html = await _reportsClientFor(state).exportMonthlyReportHtml(
          month: monthParam,
        );
      } else {
        html = _buildLocalMonthlyReportHtml(state, targetMonth);
      }
      if (!mounted || requestId != _exportRequestSeq) return;
      setState(() {
        _exportFormatLabel = 'Relatório mensal ($monthLabel · HTML)';
        _exportFileName = 'granapaca-relatorio-$monthParam.html';
        _exportMimeType = 'text/html; charset=utf-8';
        _exportPreview = html;
        _revealExportPreview = false;
      });
    } on ApiException catch (error) {
      if (!mounted || requestId != _exportRequestSeq) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _loadingMonthlyReport = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _selectedTxId = widget.targetTransactionId;
  }

  @override
  void dispose() {
    if (_scanningNfceQr) {
      nfceQrScanner.cancelActiveScan();
    }
    _activeNfceScanToken?.release(revokeGrace: true);
    _activeNfceScanToken = null;
    _nfceController.dispose();
    super.dispose();
  }

  Future<void> _scanNfceQr(AppState state) async {
    if (_scanningNfceQr || _submittingServer) return;
    setState(() {
      _scanningNfceQr = true;
      _nfceScannerNotice = null;
    });
    final scanToken = state.appLock.acquireExternalActivity(
      ExternalActivityScope.nfceCamera,
    );
    _activeNfceScanToken = scanToken;
    var revokeGrace = false;
    try {
      final result = await nfceQrScanner.scan(context);
      if (!mounted || _submittingServer) return;
      switch (result.status) {
        case NfceQrScanStatus.scanned:
          final normalized = validateAndNormalizeScannedNfce(
            result.rawValue ?? '',
          );
          if (normalized == null) {
            setState(() {
              _nfceError =
                  'O QR Code lido não parece ser uma URL da SEFAZ, chave de 44 dígitos ou XML válido de NFC-e.';
            });
            return;
          }
          setState(() {
            _nfceController.text = normalized;
            _nfceError = null;
            _nfceScannerNotice = null;
          });
          if (state.receiptConsentAccepted) {
            await _parseNfce(state);
          } else {
            setState(() {
              _nfceScannerNotice =
                  'QR Code capturado. Confirme o consentimento acima para analisar os itens da nota.';
            });
          }
        case NfceQrScanStatus.cancelled:
          break;
        case NfceQrScanStatus.unsupported:
        case NfceQrScanStatus.permissionDenied:
        case NfceQrScanStatus.error:
          setState(() {
            _nfceError = null;
            _nfceScannerNotice =
                result.message ?? nfceQrScanner.unsupportedReason;
          });
      }
    } catch (_) {
      revokeGrace = true;
      rethrow;
    } finally {
      scanToken.release(revokeGrace: revokeGrace);
      if (identical(_activeNfceScanToken, scanToken)) {
        _activeNfceScanToken = null;
      }
      if (mounted) setState(() => _scanningNfceQr = false);
    }
  }

  Future<void> _parseNfce(AppState state) async {
    if (!state.receiptConsentAccepted) {
      setState(() {
        _nfceError =
            'Confirme primeiro o consentimento acima para ler e armazenar '
            'itens detalhados de notas fiscais.';
      });
      return;
    }

    try {
      final result = parseNfceInput(_nfceController.text);
      setState(() {
        _parsedReceipt = result;
        _nfceError = null;
      });

      if (state.isServerMode && !state.isOffline && state.isAuthenticated) {
        setState(() => _submittingServer = true);
        try {
          final serverTxUuid = _selectedTxId != null
              ? state.transactionUuidFor(_selectedTxId!)
              : null;
          final serverJson = await state.apiClient.submitNfceReceipt(
            rawInput: _nfceController.text.trim(),
            transactionId: serverTxUuid,
          );
          if (mounted && serverJson.isNotEmpty) {
            setState(() {
              _parsedReceipt = GranaPaCaApiClient.parseServerNfceResponse(
                serverJson,
                sourceType: result.sourceType,
              );
            });
          }
        } on ApiException catch (error) {
          if (mounted) {
            setState(() => _nfceError = error.message);
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(error.message)));
          }
        } finally {
          if (mounted) setState(() => _submittingServer = false);
        }
      }
    } on FormatException catch (error) {
      setState(() {
        _parsedReceipt = null;
        _nfceError = error.message;
      });
    }
  }

  void _applyReceiptAsSplits(AppState state) {
    final receipt = _parsedReceipt;
    if (receipt == null) return;

    final spendingTxs = state.effectiveTransactions
        .where((t) => isSpendingKind(t.kind))
        .toList(growable: false);
    if (spendingTxs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nenhuma transação de gasto disponível para dividir.'),
        ),
      );
      return;
    }

    final targetId = _selectedTxId ?? spendingTxs.first.id;
    final targetTx = state.effectiveById(targetId);
    final splits = receiptItemsToSplits(receipt.items, targetTx.amountCents);
    final ok = state.replaceSplits(targetTx.id, splits);
    if (ok) {
      state.recordNfceMetadataForTransaction(
        targetTx.id,
        issuerCnpj: receipt.issuerCnpj,
      );
    }

    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível aplicar a divisão. Verifique a conexão e os '
            'valores dos itens.',
          ),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${splits.length} item(ns) aplicados como divisão em '
          '"${targetTx.description}" (soma exata em centavos).',
        ),
      ),
    );
  }

  void _applyCategorySplits(AppState state) {
    final receipt = _parsedReceipt;
    if (receipt == null || receipt.suggestedCategorySplits.isEmpty) return;

    final spendingTxs = state.effectiveTransactions
        .where((t) => isSpendingKind(t.kind))
        .toList(growable: false);
    if (spendingTxs.isEmpty) return;

    final targetId = _selectedTxId ?? spendingTxs.first.id;
    final targetTx = state.effectiveById(targetId);
    final scaledCatSplits = buildProportionalNfceCategorySplits(
      [
        for (final s in receipt.suggestedCategorySplits)
          ReceiptItem(
            description: s.category.label,
            amountCents: s.totalCents,
            suggestedCategory: s.category,
            suggestedEssentiality: s.essentiality,
          ),
      ],
      targetTx.amountCents,
    );
    final txSplits = suggestedCategorySplitsToTxSplits(scaledCatSplits);
    final ok = state.replaceSplits(targetTx.id, txSplits);
    if (!mounted || !ok) return;

    state.recordNfceMetadataForTransaction(
      targetTx.id,
      issuerCnpj: receipt.issuerCnpj,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Rateio proporcional em ${txSplits.length} categoria(s) aplicado em '
          '"${targetTx.description}".',
        ),
      ),
    );
  }

  Future<void> _generateIrpfExport(AppState state, String format) async {
    final requestId = ++_exportRequestSeq;
    final normalized = switch (format.trim().toLowerCase()) {
      'csv' => 'csv',
      'html' => 'html',
      _ => 'json',
    };
    final year = state.selectedIrpfYear;
    final content = await state.generateIrpfExport(normalized);
    if (!mounted || requestId != _exportRequestSeq) return;
    setState(() {
      _exportFormatLabel = 'Dossiê IRPF $year (${normalized.toUpperCase()})';
      _exportFileName = 'granapaca-irpf-$year.$normalized';
      _exportMimeType = inferMimeTypeFromFileName(_exportFileName!);
      _exportPreview = content;
      _revealExportPreview = false;
    });
  }

  Future<void> _generateCsv(AppState state) async {
    final requestId = ++_exportRequestSeq;
    String csv;
    if (state.isServerMode && !state.isOffline && state.isAuthenticated) {
      try {
        csv = await state.apiClient.exportTransactionsCsv();
      } on ApiException {
        csv = buildTransactionsCsv(
          state.effectiveTransactions,
          state.effectiveDataset,
        );
      }
    } else {
      csv = buildTransactionsCsv(
        state.effectiveTransactions,
        state.effectiveDataset,
      );
    }
    if (!mounted || requestId != _exportRequestSeq) return;
    final now = DateTime.now();
    final dateTag =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    setState(() {
      _exportFormatLabel = 'CSV (RFC 4180)';
      _exportFileName = 'granapaca-transacoes-$dateTag.csv';
      _exportMimeType = 'text/csv; charset=utf-8';
      _exportPreview = csv;
      _revealExportPreview = false;
    });
  }

  Future<void> _generateJson(AppState state) async {
    final requestId = ++_exportRequestSeq;
    String buildLocalBackup() {
      final splitsByTxId = <int, List<TxSplit>>{
        for (final tx in state.effectiveTransactions)
          if (tx.splits.isNotEmpty) tx.id: tx.splits,
      };
      final profileAnswers = state.profileAnswers;
      final profileJson = profileAnswers.isEmpty
          ? const <String, dynamic>{}
          : <String, dynamic>{
              'occupations': [for (final o in profileAnswers.occupations) o.name],
              'homeTraits': [for (final h in profileAnswers.homeTraits) h.name],
              'transportModes': [
                for (final t in profileAnswers.transportModes) t.name,
              ],
            };
      return buildBackupJson(
        dataset: state.originalDataset,
        rules: state.rules,
        adjustments: state.adjustments,
        budgets: state.budgets,
        goals: state.goals,
        alertRules: state.spendingAlertRules,
        modeLabel: state.mode.name,
        splitsByTxId: splitsByTxId,
        profileAnswersJson: profileJson,
        receiptConsentAccepted: state.receiptConsentAccepted,
      );
    }

    String jsonText;
    if (state.isServerMode && !state.isOffline && state.isAuthenticated) {
      try {
        jsonText = await state.apiClient.exportBackupJson();
      } on ApiException {
        jsonText = buildLocalBackup();
      }
    } else {
      jsonText = buildLocalBackup();
    }
    if (!mounted || requestId != _exportRequestSeq) return;
    final now = DateTime.now();
    final dateTag =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    setState(() {
      _exportFormatLabel = 'Backup JSON completo';
      _exportFileName = 'granapaca-backup-$dateTag.json';
      _exportMimeType = 'application/json; charset=utf-8';
      _exportPreview = jsonText;
      _revealExportPreview = false;
    });
  }

  Future<void> _downloadExportPreview() async {
    final content = _exportPreview;
    if (content == null || content.isEmpty) return;
    final fileName = _exportFileName ?? 'granapaca-export.txt';
    final mimeType = _exportMimeType ?? inferMimeTypeFromFileName(fileName);
    try {
      final appLock = AppScope.readMaybe(context)?.appLock;
      final result = appLock != null
          ? await appLock.runWithExternalActivity(
              ExternalActivityScope.fileSave,
              () => saveTextFile(
                fileName: fileName,
                content: content,
                mimeType: mimeType,
              ),
              preserveReturnGraceOnError: _isFileSaveCancelled,
            )
          : await saveTextFile(
              fileName: fileName,
              content: content,
              mimeType: mimeType,
            );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(describeFileSaveSuccess(result))),
      );
    } on FileTransferException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    }
  }

  Future<void> _openImportDialog(BuildContext context, AppState state) {
    final messenger = ScaffoldMessenger.of(context);
    return showDialog<void>(
      context: context,
      builder: (_) =>
          _StatementImportDialog(state: state, messenger: messenger),
    );
  }

  Future<void> _openRestoreBackupDialog(BuildContext context, AppState state) {
    final messenger = ScaffoldMessenger.of(context);
    return showDialog<void>(
      context: context,
      builder: (_) =>
          _RestoreBackupDialog(state: state, messenger: messenger),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    final spendingTxs = state.effectiveTransactions
        .where((t) => isSpendingKind(t.kind))
        .toList(growable: false);
    final effectiveSelectedTxId =
        spendingTxs.any((t) => t.id == _selectedTxId)
        ? _selectedTxId
        : (spendingTxs.isNotEmpty ? spendingTxs.first.id : null);
    final dropdownTxs = spendingTxs.take(20).toList();
    if (effectiveSelectedTxId != null &&
        !dropdownTxs.any((t) => t.id == effectiveSelectedTxId)) {
      final selectedTx = spendingTxs
          .where((t) => t.id == effectiveSelectedTxId)
          .firstOrNull;
      if (selectedTx != null) {
        dropdownTxs.insert(0, selectedTx);
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Comprovantes, NFC-e e Exportação')),
      body: Column(
        children: [
          if (state.isDemoMode)
            const DemoBanner()
          else if (state.isServerMode && state.isOffline)
            OfflineBanner(
              lastSyncedAt: state.lastSyncedAt,
              onRetry: state.syncFromServer,
            ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: GranaSpacing.maxContentWidth,
                ),
                child: ListView(
                  padding: const EdgeInsets.all(GranaSpacing.lg),
                  children: [
                    // First-time dietary / item-level consent prompt (#17)
                    if (!state.receiptConsentAccepted)
                      Card(
                        key: const Key('receipt_consent_card'),
                        color: scheme.tertiaryContainer.withValues(alpha: 0.65),
                        child: Padding(
                          padding: const EdgeInsets.all(GranaSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.privacy_tip_outlined,
                                    color: scheme.onTertiaryContainer,
                                  ),
                                  const SizedBox(width: GranaSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      'Consentimento para leitura de itens da nota',
                                      style: textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: scheme.onTertiaryContainer,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: GranaSpacing.sm),
                              Text(
                                'Ao ler uma NFC-e, o app extrai os produtos da '
                                'compra (como alimentos, bebidas ou itens de '
                                'farmácia) para sugerir divisões por categoria. '
                                'Esses detalhes ficam somente no seu dispositivo '
                                'ou na sua própria instância self-hosted.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onTertiaryContainer,
                                ),
                              ),
                              const SizedBox(height: GranaSpacing.md),
                              FilledButton.icon(
                                key: const Key('receipt_consent_accept_button'),
                                onPressed: state.acceptReceiptConsent,
                                icon: const Icon(Icons.verified_user_outlined),
                                label: const Text(
                                  'Entendi e autorizo ler itens',
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      Card(
                        color: tokens.mata.withValues(alpha: 0.12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: GranaSpacing.md,
                            vertical: GranaSpacing.sm,
                          ),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final stackAction =
                                  MediaQuery.textScalerOf(context).scale(1.0) >=
                                      1.5 ||
                                  constraints.maxWidth < 340;
                              final info = Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Leitura de itens de NFC-e autorizada',
                                    style: TextStyle(
                                      fontFamily: granaBrandFontFamily,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    state.isLocalDeviceMode
                                        ? 'Dados permanecem cifrados apenas neste aparelho.'
                                        : 'Dados permanecem apenas na sua instância.',
                                    style: TextStyle(
                                      fontFamily: granaUiFontFamily,
                                      fontSize: 13,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              );
                              final revokeBtn = TextButton(
                                onPressed: state.revokeReceiptConsent,
                                child: const Text('Revogar'),
                              );
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Icon(
                                      Icons.verified_user_outlined,
                                      color: tokens.mata,
                                    ),
                                  ),
                                  const SizedBox(width: GranaSpacing.md),
                                  Expanded(
                                    child: stackAction
                                        ? Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              info,
                                              const SizedBox(
                                                height: GranaSpacing.xs,
                                              ),
                                              revokeBtn,
                                            ],
                                          )
                                        : Row(
                                            children: [
                                              Expanded(child: info),
                                              const SizedBox(
                                                width: GranaSpacing.sm,
                                              ),
                                              revokeBtn,
                                            ],
                                          ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    const SizedBox(height: GranaSpacing.lg),

                    Text(
                      'Ler nota fiscal (NFC-e)',
                      style: textTheme.titleMedium?.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: GranaSpacing.xs),
                    const _NfceQrGuideCard(),
                    const SizedBox(height: GranaSpacing.sm),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(GranaSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Cole o XML completo da NFC-e ou a URL do QR Code '
                              'da SEFAZ (suporte nativo a 9 UFs: ES, SP, RJ, MG, '
                              'PR, RS, BA, SC e DF) para extrair itens e dividir '
                              'uma transação em centavos exatos.',
                              style: TextStyle(
                                fontFamily: granaUiFontFamily,
                                fontSize: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: GranaSpacing.sm),
                            Wrap(
                              key: const Key('nfce_multi_uf_badges'),
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final uf in supportedNfceUfs)
                                  ChoiceChip(
                                    key: Key('nfce_uf_chip_$uf'),
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.padded,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 10,
                                    ),
                                    label: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minWidth: 26,
                                        minHeight: 20,
                                      ),
                                      child: Center(
                                        widthFactor: 1.0,
                                        heightFactor: 1.0,
                                        child: Semantics(
                                          label:
                                              'Carregar exemplo de NFC-e de $uf',
                                          excludeSemantics: true,
                                          child: Text(
                                            uf,
                                            style: const TextStyle(
                                              fontFamily: granaUiFontFamily,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    selected: _selectedSampleUf == uf,
                                    onSelected: (_) {
                                      setState(() {
                                        _selectedSampleUf = uf;
                                        _nfceController.text =
                                            buildSampleNfceXmlForUf(uf);
                                        _nfceError = null;
                                        _nfceScannerNotice = null;
                                      });
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: GranaSpacing.md),
                            TextField(
                              key: const Key('nfce_input_field'),
                              controller: _nfceController,
                              maxLines: 3,
                              decoration: const InputDecoration(
                                labelText: 'XML da NFC-e ou URL do QR Code',
                                hintText: 'Cole o XML ou link do QR Code',
                              ),
                            ),
                            const SizedBox(height: GranaSpacing.md),
                            Wrap(
                              spacing: GranaSpacing.sm,
                              runSpacing: GranaSpacing.sm,
                              children: [
                                FilledButton.icon(
                                  key: const Key('nfce_parse_button'),
                                  onPressed:
                                      (_submittingServer || _scanningNfceQr)
                                      ? null
                                      : () => _parseNfce(state),
                                  icon: const Icon(
                                    Icons.document_scanner_outlined,
                                  ),
                                  label: const Text('Analisar nota'),
                                ),
                                OutlinedButton.icon(
                                  key: const Key('nfce_load_sample_button'),
                                  onPressed: () {
                                    setState(() {
                                      _nfceController.text = _sampleNfceXml;
                                      _nfceError = null;
                                      _nfceScannerNotice = null;
                                    });
                                  },
                                  icon: const Icon(Icons.description_outlined),
                                  label: const Text(
                                    'Carregar exemplo fictício',
                                  ),
                                ),
                                NfceQrScanButton(
                                  busy: _scanningNfceQr,
                                  disabled: _submittingServer,
                                  onPressed: () => _scanNfceQr(state),
                                ),
                              ],
                            ),
                            if (_nfceScannerNotice != null) ...[
                              const SizedBox(height: GranaSpacing.sm),
                              Text(
                                _nfceScannerNotice!,
                                key: const Key('nfce_qr_scanner_notice'),
                                style: TextStyle(
                                  fontFamily: granaUiFontFamily,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                            if (_nfceError != null) ...[
                              const SizedBox(height: GranaSpacing.md),
                              Text(
                                _nfceError!,
                                key: const Key('nfce_error_text'),
                                style: TextStyle(
                                  color: scheme.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    if (_parsedReceipt != null) ...[
                      const SizedBox(height: GranaSpacing.lg),
                      Card(
                        key: const Key('nfce_preview_card'),
                        child: Padding(
                          padding: const EdgeInsets.all(GranaSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _parsedReceipt!.issuerName,
                                          style: textTheme.titleSmall?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        if (_parsedReceipt!.state != null ||
                                            _parsedReceipt!.issuerCnpj != null)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 2,
                                            ),
                                            child: Text(
                                              [
                                                if (_parsedReceipt!.state !=
                                                    null)
                                                  'UF: ${_parsedReceipt!.state}',
                                                if (_parsedReceipt!
                                                        .issuerCnpj !=
                                                    null)
                                                  'CNPJ: ${_parsedReceipt!.issuerCnpj}',
                                                if (_parsedReceipt!
                                                        .qrPortalHost !=
                                                    null)
                                                  _parsedReceipt!.qrPortalHost!,
                                              ].join(' · '),
                                              style: TextStyle(
                                                fontFamily: granaUiFontFamily,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: scheme.primary,
                                              ),
                                            ),
                                          ),
                                        if (_parsedReceipt!.accessKey != null)
                                          Text(
                                            'Chave: ${_parsedReceipt!.accessKey}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (_parsedReceipt!.totalCents > 0) ...[
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: MoneyText(
                                        cents: _parsedReceipt!.totalCents,
                                        hideValues: state.hideValues,
                                        style: tokens.valorGrande,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: GranaSpacing.md),
                              if (_parsedReceipt!.items.isEmpty)
                                Text(
                                  'Chave da NFC-e identificada. Na instância '
                                  'self-hosted o servidor consulta os itens '
                                  'detalhados na SEFAZ.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                )
                              else
                                for (final item in _parsedReceipt!.items)
                                  ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(item.description),
                                    subtitle: Text(
                                      '${spendingCategoryLabel(item.suggestedCategory)} · '
                                      '${item.suggestedEssentiality?.label ?? 'Automático'}',
                                    ),
                                    trailing: MoneyText(
                                      cents: item.amountCents,
                                      hideValues: state.hideValues,
                                    ),
                                  ),
                              if (_parsedReceipt!
                                  .suggestedCategorySplits
                                  .isNotEmpty) ...[
                                const Divider(height: 22),
                                Container(
                                  key: const Key(
                                    'nfce_category_splits_section',
                                  ),
                                  padding: const EdgeInsets.all(
                                    GranaSpacing.md,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.surfaceContainerLow,
                                    borderRadius: BorderRadius.circular(
                                      GranaRadius.card,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        'Rateio proporcional por categoria',
                                        style: textTheme.labelLarge?.copyWith(
                                          fontFamily: granaBrandFontFamily,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      for (final sp
                                          in _parsedReceipt!
                                              .suggestedCategorySplits)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 2,
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  '${sp.category.label} · ${sp.essentiality.label} (${sp.itemCount} item(ns))',
                                                  style: const TextStyle(
                                                    fontFamily:
                                                        granaUiFontFamily,
                                                    fontSize: 12.5,
                                                  ),
                                                ),
                                              ),
                                              MoneyText(
                                                cents: sp.totalCents,
                                                hideValues: state.hideValues,
                                                style: tokens.valorLinha
                                                    .copyWith(fontSize: 13),
                                              ),
                                            ],
                                          ),
                                        ),
                                      if (spendingTxs.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        FilledButton.tonalIcon(
                                          key: const Key(
                                            'nfce_apply_category_splits_button',
                                          ),
                                          onPressed: () =>
                                              _applyCategorySplits(state),
                                          icon: const Icon(
                                            Icons.pie_chart_outline_rounded,
                                            size: 17,
                                          ),
                                          label: const Text(
                                            'Aplicar rateio por categoria',
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                              if (spendingTxs.isNotEmpty) ...[
                                const Divider(height: 24),
                                Text(
                                  'Transação de destino para divisão (RN-24)',
                                  style: textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: GranaSpacing.sm),
                                DropdownButtonFormField<int>(
                                  key: const Key('nfce_target_tx_dropdown'),
                                  initialValue: effectiveSelectedTxId,
                                  isExpanded: true,
                                  items: [
                                    for (final tx in dropdownTxs)
                                      DropdownMenuItem(
                                        value: tx.id,
                                        child: Text(
                                          '${formatShortDate(tx.date)} · '
                                          '${tx.description} '
                                          '(${state.hideValues ? r'R$ •••' : formatBrl(tx.amountCents.abs())})',
                                          semanticsLabel: state.hideValues
                                              ? '${formatShortDate(tx.date)} · ${tx.description} (valor oculto)'
                                              : null,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (val) =>
                                      setState(() => _selectedTxId = val),
                                ),
                                const SizedBox(height: GranaSpacing.md),
                                FilledButton.icon(
                                  key: const Key('nfce_apply_splits_button'),
                                  onPressed: () => _applyReceiptAsSplits(state),
                                  icon: const Icon(Icons.call_split_rounded),
                                  label: const Text(
                                    'Aplicar como divisão na transação',
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: GranaSpacing.lg),

                    // Annual IRPF Dossier section (ORD-0005 Block 6)
                    _IrpfDossierCard(
                      state: state,
                      onExport: (fmt) => _generateIrpfExport(state, fmt),
                    ),

                    if (state.isServerMode) ...[
                      const SizedBox(height: GranaSpacing.lg),
                      _ServerReceiptsCard(
                        state: state,
                        receipts: _serverReceipts,
                        spendingTxs: dropdownTxs,
                        selectedTxId: effectiveSelectedTxId,
                        onSelectTx: (val) =>
                            setState(() => _selectedTxId = val),
                        loading: _loadingReceipts,
                        uploading: _uploadingReceipt,
                        busyIds: _busyReceiptIds,
                        error: _serverReceiptsError,
                        onRefresh: () => _loadServerReceipts(state),
                        onUpload: () => _uploadServerReceipt(state),
                        onDownload: (r) => _downloadServerReceipt(state, r),
                        onDelete: (r) =>
                            _confirmAndDeleteServerReceipt(state, r),
                        onApplySplits: (r) => _applyServerReceiptSplits(
                          state,
                          r,
                          fallbackSelectedTxId: effectiveSelectedTxId,
                        ),
                      ),
                    ],

                    const SizedBox(height: GranaSpacing.lg),

                    Text(
                      'Exportação e importação',
                      style: textTheme.titleMedium?.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: GranaSpacing.xs),
                    const _StatementDownloadGuideCard(),
                    const SizedBox(height: GranaSpacing.sm),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(GranaSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Seus dados pertencem a você. Exporte o extrato '
                              'em CSV padrão RFC 4180, faça ou restaure um '
                              'backup completo em JSON (ideal para trocar de '
                              'celular no modo local) ou importe extratos '
                              'OFX/CSV do seu banco.',
                              style: TextStyle(
                                fontFamily: granaUiFontFamily,
                                fontSize: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: GranaSpacing.sm),
                            Wrap(
                              spacing: GranaSpacing.sm,
                              runSpacing: GranaSpacing.sm,
                              children: [
                                FilledButton.tonalIcon(
                                  key: const Key('export_csv_button'),
                                  onPressed: () => _generateCsv(state),
                                  icon: const Icon(Icons.table_chart_outlined),
                                  label: const Text('Gerar CSV (RFC 4180)'),
                                ),
                                FilledButton.tonalIcon(
                                  key: const Key('export_json_button'),
                                  onPressed: () => _generateJson(state),
                                  icon: const Icon(Icons.data_object_rounded),
                                  label: const Text('Gerar Backup JSON'),
                                ),
                                OutlinedButton.icon(
                                  key: const Key('restore_json_backup_button'),
                                  onPressed: () =>
                                      _openRestoreBackupDialog(context, state),
                                  icon: const Icon(Icons.restore_rounded),
                                  label: const Text('Restaurar backup JSON'),
                                ),
                                OutlinedButton.icon(
                                  key: const Key('import_statement_button'),
                                  onPressed: () =>
                                      _openImportDialog(context, state),
                                  icon: const Icon(Icons.file_upload_outlined),
                                  label: const Text('Importar OFX / CSV'),
                                ),
                              ],
                            ),
                            const Divider(height: GranaSpacing.xl),
                            Text(
                              'Relatório mensal para impressão ou arquivo (HTML)',
                              style: textTheme.labelLarge?.copyWith(
                                fontFamily: granaBrandFontFamily,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: GranaSpacing.xs),
                            Wrap(
                              spacing: GranaSpacing.sm,
                              runSpacing: GranaSpacing.sm,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Wrap(
                                  key: const Key('export_report_month_picker'),
                                  spacing: 2,
                                  runSpacing: 2,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    IconButton(
                                      key: const Key('export_report_prev_month'),
                                      tooltip: 'Mês anterior',
                                      onPressed: _loadingMonthlyReport
                                          ? null
                                          : () => _shiftReportMonth(-1),
                                      icon: const Icon(
                                        Icons.chevron_left_rounded,
                                      ),
                                    ),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minWidth: 110,
                                      ),
                                      child: Text(
                                        formatMonthYear(
                                          _reportMonth ?? state.selectedMonth,
                                        ),
                                        key: const Key(
                                          'export_report_month_label',
                                        ),
                                        textAlign: TextAlign.center,
                                        style: textTheme.labelLarge?.copyWith(
                                          fontFamily: granaBrandFontFamily,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      key: const Key('export_report_next_month'),
                                      tooltip: 'Próximo mês',
                                      onPressed: _loadingMonthlyReport
                                          ? null
                                          : () => _shiftReportMonth(1),
                                      icon: const Icon(
                                        Icons.chevron_right_rounded,
                                      ),
                                    ),
                                  ],
                                ),
                                FilledButton.tonalIcon(
                                  key: const Key('export_monthly_html_button'),
                                  onPressed: _loadingMonthlyReport
                                      ? null
                                      : () => _generateMonthlyReportHtml(state),
                                  icon: const Icon(Icons.summarize_outlined),
                                  label: Text(
                                    _loadingMonthlyReport
                                        ? 'Gerando relatório...'
                                        : 'Relatório mensal HTML',
                                  ),
                                ),
                              ],
                            ),
                            if (_exportPreview != null) ...[
                              const SizedBox(height: GranaSpacing.lg),
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final stackHeader =
                                      MediaQuery.textScalerOf(context).scale(1.0) >=
                                          1.5 ||
                                      constraints.maxWidth < 460;
                                  final title = Text(
                                    'Prévia: $_exportFormatLabel',
                                    key: const Key('export_preview_title'),
                                    softWrap: true,
                                    style: textTheme.labelLarge?.copyWith(
                                      fontFamily: granaBrandFontFamily,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  );
                                  final actions = Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      FilledButton.tonalIcon(
                                        key: const Key('export_download_button'),
                                        onPressed: _downloadExportPreview,
                                        icon: const Icon(
                                          Icons.download_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Baixar arquivo'),
                                      ),
                                      TextButton.icon(
                                        key: const Key('export_copy_button'),
                                        onPressed: () async {
                                          await SensitiveClipboard.copy(
                                            _exportPreview!,
                                            label:
                                                _exportFormatLabel ??
                                                'Exportação',
                                          );
                                          if (!context.mounted) return;
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                '$_exportFormatLabel copiado para a '
                                                'área de transferência.',
                                              ),
                                            ),
                                          );
                                        },
                                        icon: const Icon(Icons.copy_rounded),
                                        label: const Text('Copiar'),
                                      ),
                                    ],
                                  );
                                  if (stackHeader) {
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        title,
                                        const SizedBox(height: GranaSpacing.xs),
                                        actions,
                                      ],
                                    );
                                  }
                                  return Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      Expanded(child: title),
                                      const SizedBox(width: GranaSpacing.sm),
                                      Flexible(child: actions),
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: GranaSpacing.xs),
                              if (state.hideValues && !_revealExportPreview)
                                Container(
                                  key: const Key('export_preview_hidden_notice'),
                                  padding: const EdgeInsets.all(GranaSpacing.md),
                                  decoration: BoxDecoration(
                                    color: scheme.surfaceContainer,
                                    borderRadius: BorderRadius.circular(
                                      GranaRadius.field,
                                    ),
                                    border: Border.all(
                                      color: scheme.outlineVariant,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.visibility_off_outlined,
                                            size: 18,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                          const SizedBox(width: GranaSpacing.sm),
                                          const Expanded(
                                            child: Text(
                                              'Prévia ocultada porque o modo '
                                              '"Esconder valores" está ativo. '
                                              'Você ainda pode baixar, copiar '
                                              'o conteúdo ou revelar temporariamente.',
                                              style: TextStyle(fontSize: 13),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: GranaSpacing.sm),
                                      TextButton.icon(
                                        key: const Key(
                                          'export_preview_reveal_button',
                                        ),
                                        onPressed: () => setState(
                                          () => _revealExportPreview = true,
                                        ),
                                        icon: const Icon(
                                          Icons.visibility_outlined,
                                        ),
                                        label: const Text(
                                          'Mostrar prévia temporariamente',
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                Container(
                                  padding: const EdgeInsets.all(GranaSpacing.md),
                                  decoration: BoxDecoration(
                                    color: scheme.surfaceContainer,
                                    borderRadius: BorderRadius.circular(
                                      GranaRadius.field,
                                    ),
                                    border: Border.all(
                                      color: scheme.outlineVariant,
                                    ),
                                  ),
                                  constraints: const BoxConstraints(
                                    maxHeight: 240,
                                  ),
                                  child: SingleChildScrollView(
                                    child: SelectableText(
                                      _exportPreview!,
                                      key: const Key('export_preview_text'),
                                      style: tokens.monospaceStyle,
                                    ),
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RestoreBackupDialog extends StatefulWidget {
  const _RestoreBackupDialog({required this.state, required this.messenger});

  final AppState state;
  final ScaffoldMessengerState messenger;

  @override
  State<_RestoreBackupDialog> createState() => _RestoreBackupDialogState();
}

class _RestoreBackupDialogState extends State<_RestoreBackupDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _selectedFileLabel;
  String? _error;
  bool _restoring = false;

  Future<void> _pickBackupFile() async {
    setState(() => _error = null);
    try {
      final picked = await widget.state.appLock.runWithExternalActivity(
        ExternalActivityScope.filePicker,
        () => fileTransferDriver.pickFile(
          allowedExtensions: const ['.json'],
          maxBytes: maxStatementFileBytes,
        ),
      );
      if (picked == null || !mounted) return;
      validateFileExtension(picked.fileName, const ['.json']);
      validateFileSize(picked.bytes.length, maxStatementFileBytes);
      final text = picked.decodeUtf8();
      if (text.trim().isEmpty) {
        throw const FileTransferException(
          code: 'empty_file',
          message: 'O arquivo selecionado está vazio.',
        );
      }
      setState(() {
        _controller.text = text;
        _selectedFileLabel =
            '${picked.fileName} (${formatByteSizePtBr(picked.bytes.length)})';
      });
    } on FileTransferException catch (error) {
      if (!mounted) return;
      setState(() {
        _controller.clear();
        _selectedFileLabel = null;
        _error = error.message;
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    setState(() {
      _error = null;
      _restoring = true;
    });
    try {
      final count = await widget.state.restoreFromBackupJson(_controller.text);
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Backup restaurado com sucesso ($count transação(ões) salvas '
            'cifradas neste aparelho).',
          ),
        ),
      );
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } on CacheIntegrityException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error =
            'Não foi possível restaurar o backup neste aparelho. Seus dados '
            'atuais foram preservados.',
      );
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Restaurar backup JSON'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Selecione um arquivo JSON gerado pelo botão "Gerar Backup '
                'JSON" ou cole o conteúdo abaixo. Todos os bancos, contas, '
                'transações, regras, orçamentos e metas serão restaurados e '
                'salvos cifrados neste aparelho.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: GranaSpacing.md),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('restore_backup_pick_file_button'),
                  onPressed: _restoring ? null : _pickBackupFile,
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: const Text('Escolher arquivo JSON'),
                ),
              ),
              if (_selectedFileLabel != null) ...[
                const SizedBox(height: GranaSpacing.xs),
                Text(
                  'Arquivo selecionado: $_selectedFileLabel',
                  key: const Key('restore_backup_selected_file_label'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
              const SizedBox(height: GranaSpacing.sm),
              TextField(
                key: const Key('restore_backup_json_field'),
                controller: _controller,
                maxLines: 7,
                decoration: const InputDecoration(
                  labelText: 'Conteúdo do Backup JSON (ou cole aqui)',
                  hintText: 'Cole o JSON do backup aqui...',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: GranaSpacing.sm),
                Text(
                  _error!,
                  key: const Key('restore_backup_error_text'),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _restoring ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('restore_backup_confirm_button'),
          onPressed: _restoring ? null : _restore,
          child: Text(_restoring ? 'Restaurando...' : 'Restaurar dados'),
        ),
      ],
    );
  }
}

class _StatementImportDialog extends StatefulWidget {
  const _StatementImportDialog({required this.state, required this.messenger});

  final AppState state;
  final ScaffoldMessengerState messenger;

  @override
  State<_StatementImportDialog> createState() => _StatementImportDialogState();
}

class _StatementImportDialogState extends State<_StatementImportDialog> {
  final TextEditingController _controller = TextEditingController();
  List<Transaction> _preview = const [];
  String? _selectedAccountId;
  String? _selectedFileLabel;
  String? _error;

  Future<void> _pickStatementFile(String fallbackAccountId) async {
    setState(() => _error = null);
    try {
      final picked = await widget.state.appLock.runWithExternalActivity(
        ExternalActivityScope.filePicker,
        () => fileTransferDriver.pickFile(
          allowedExtensions: const ['.ofx', '.csv', '.txt'],
          maxBytes: maxStatementFileBytes,
        ),
      );
      if (picked == null || !mounted) return;
      validateFileExtension(picked.fileName, const ['.ofx', '.csv', '.txt']);
      validateFileSize(picked.bytes.length, maxStatementFileBytes);
      final text = picked.decodeUtf8(allowLatin1Fallback: true);
      if (text.trim().isEmpty) {
        throw const FileTransferException(
          code: 'empty_file',
          message: 'O arquivo selecionado está vazio.',
        );
      }
      final accounts = _selectableAccounts(widget.state);
      final resolvedAccountId =
          accounts.any((a) => a.id == _selectedAccountId)
          ? _selectedAccountId!
          : fallbackAccountId;
      final parsed = parseStatementImport(text, accountId: resolvedAccountId);
      setState(() {
        _controller.text = text;
        _selectedFileLabel =
            '${picked.fileName} (${formatByteSizePtBr(picked.bytes.length)})';
        _preview = parsed;
        _error = parsed.isEmpty
            ? 'Nenhuma transação reconhecida neste arquivo. Confira o formato OFX ou CSV (data,descrição,valor).'
            : null;
      });
    } on FileTransferException catch (error) {
      if (!mounted) return;
      setState(() {
        _controller.clear();
        _selectedFileLabel = null;
        _preview = const [];
        _error = error.message;
      });
    }
  }

  List<Account> _selectableAccounts(AppState state) {
    final all = state.originalDataset.accounts;
    if (!state.isServerMode) return all;
    // Server `/api/v1/imports/{ofx,csv}` only accepts checking, savings, or
    // credit_card; physical-cash wallets must not be offered as server import targets.
    return all
        .where((a) => a.kind != AccountKind.cash)
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    final accounts = _selectableAccounts(widget.state);
    final preferred = accounts
        .where((a) => a.kind != AccountKind.cash)
        .firstOrNull;
    _selectedAccountId =
        preferred?.id ??
        (accounts.isNotEmpty ? accounts.first.id : AppState.cashAccountId);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final accounts = _selectableAccounts(state);
    final targetAccountId =
        accounts.any((a) => a.id == _selectedAccountId)
        ? _selectedAccountId!
        : (accounts.isNotEmpty ? accounts.first.id : AppState.cashAccountId);

    return AlertDialog(
      title: const Text('Importar extrato (OFX ou CSV)'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                state.isDemoMode
                    ? 'Cole um trecho OFX (<STMTTRN>) ou CSV '
                          '(data,descrição,valor) para pré-visualizar e '
                          'importar localmente na demonstração.'
                    : state.isLocalDeviceMode
                    ? 'Cole um trecho OFX (<STMTTRN>) ou CSV '
                          '(data,descrição,valor) para importar direto neste '
                          'aparelho (salvo cifrado).'
                    : 'Cole um trecho OFX ou CSV para importar na sua '
                          'instância self-hosted.',
                style: const TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              Container(
                key: const Key('import_dialog_quick_tip'),
                padding: const EdgeInsets.all(GranaSpacing.sm),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(GranaRadius.field),
                  border: Border.fromBorderSide(
                    granaLuxuryBorderSide(Theme.of(context).colorScheme),
                  ),
                ),
                child: Text(
                  'Passo rápido: no app ou site do banco, exporte o extrato '
                  'em OFX ou CSV, escolha o arquivo abaixo (ou cole o texto) '
                  'e confira a prévia antes de importar.',
                  style: TextStyle(
                    fontFamily: granaUiFontFamily,
                    fontSize: 12,
                    height: 1.38,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (accounts.length > 1) ...[
                const SizedBox(height: GranaSpacing.md),
                DropdownButtonFormField<String>(
                  key: const Key('import_target_account_dropdown'),
                  initialValue: targetAccountId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Conta de destino',
                    isDense: true,
                  ),
                  items: [
                    for (final acct in accounts)
                      DropdownMenuItem(
                        value: acct.id,
                        child: Text(
                          '${state.originalDataset.bank(acct.bankId).name} · ${acct.name}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (val) => setState(() {
                    _selectedAccountId = val;
                    _preview = const [];
                  }),
                ),
              ],
              const SizedBox(height: GranaSpacing.md),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('import_statement_pick_file_button'),
                  onPressed: () => _pickStatementFile(targetAccountId),
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: const Text('Escolher arquivo OFX / CSV'),
                ),
              ),
              if (_selectedFileLabel != null) ...[
                const SizedBox(height: GranaSpacing.xs),
                Text(
                  'Arquivo selecionado: $_selectedFileLabel',
                  key: const Key('import_statement_selected_file_label'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
              const SizedBox(height: GranaSpacing.sm),
              TextField(
                key: const Key('import_statement_field'),
                controller: _controller,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Conteúdo OFX ou CSV (ou cole aqui)',
                  hintText:
                      '2026-03-26,Mercado Bairro,-45.90\n'
                      '2026-03-27,Padaria Central,-18.50',
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('import_statement_preview_button'),
                  onPressed: () {
                    final parsed = parseStatementImport(
                      _controller.text,
                      accountId: targetAccountId,
                    );
                    setState(() {
                      _preview = parsed;
                      _error = parsed.isEmpty
                          ? 'Nenhuma transação reconhecida. Confira o '
                                'formato OFX ou CSV (data,descrição,valor).'
                          : null;
                    });
                  },
                  icon: const Icon(Icons.preview_outlined),
                  label: const Text('Pré-visualizar'),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: GranaSpacing.sm),
                Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (_preview.isNotEmpty) ...[
                const SizedBox(height: GranaSpacing.md),
                Text(
                  '${_preview.length} transação(ões) pronta(s) para importar:',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: GranaSpacing.xs),
                for (final tx in _preview.take(6))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(tx.description),
                    subtitle: Text(formatFullDate(tx.date)),
                    trailing: MoneyText(
                      cents: tx.amountCents,
                      hideValues: state.hideValues,
                      useUnicodeMinus: true,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('import_statement_confirm_button'),
          onPressed: _preview.isEmpty
              ? null
              : () async {
                  final raw = _controller.text.trim();
                  final isOfx = looksLikeOfx(raw);
                  if (state.isServerMode &&
                      !state.isOffline &&
                      state.isAuthenticated) {
                    final targetAccount =
                        accounts
                            .where((a) => a.id == targetAccountId)
                            .firstOrNull ??
                        (accounts.isNotEmpty ? accounts.first : null);
                    final targetBank = targetAccount != null
                        ? state.originalDataset.banks
                              .where((b) => b.id == targetAccount.bankId)
                              .firstOrNull
                        : null;
                    final safeKind =
                        targetAccount != null &&
                            targetAccount.kind != AccountKind.cash
                        ? targetAccount.kind
                        : AccountKind.checking;
                    try {
                      final res = await state.apiClient.importStatement(
                        format: isOfx ? 'ofx' : 'csv',
                        content: raw,
                        institutionName:
                            targetBank?.name ?? 'Instituição importada',
                        accountName: targetAccount?.name ?? 'Conta importada',
                        accountKind: safeKind,
                      );
                      await state.syncFromServer(triggerBankSync: false);
                      final inserted =
                          (res['inserted'] as num?)?.toInt() ?? _preview.length;
                      if (!context.mounted) return;
                      Navigator.of(context).pop();
                      widget.messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            '$inserted transação(ões) importada(s) no servidor '
                            'com sucesso.',
                          ),
                        ),
                      );
                    } on ApiException catch (error) {
                      if (!mounted) return;
                      setState(() => _error = error.message);
                      widget.messenger.showSnackBar(
                        SnackBar(content: Text(error.message)),
                      );
                    }
                    return;
                  }
                  final count = state.importStatementTransactions(_preview);
                  if (!context.mounted) return;
                  Navigator.of(context).pop();
                  widget.messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        '$count transação(ões) importada(s) com sucesso.',
                      ),
                    ),
                  );
                },
          child: const Text('Importar transações'),
        ),
      ],
    );
  }
}

class _ServerReceiptsCard extends StatelessWidget {
  const _ServerReceiptsCard({
    required this.state,
    required this.receipts,
    required this.spendingTxs,
    required this.selectedTxId,
    required this.onSelectTx,
    required this.loading,
    required this.uploading,
    required this.busyIds,
    required this.error,
    required this.onRefresh,
    required this.onUpload,
    required this.onDownload,
    required this.onDelete,
    required this.onApplySplits,
  });

  final AppState state;
  final List<ServerReceipt> receipts;
  final List<EffectiveTransaction> spendingTxs;
  final int? selectedTxId;
  final ValueChanged<int?> onSelectTx;
  final bool loading;
  final bool uploading;
  final Set<String> busyIds;
  final String? error;
  final VoidCallback onRefresh;
  final VoidCallback onUpload;
  final ValueChanged<ServerReceipt> onDownload;
  final ValueChanged<ServerReceipt> onDelete;
  final ValueChanged<ServerReceipt> onApplySplits;

  String _friendlyTypeLabel(String contentType) {
    final normalized = contentType.split(';').first.trim().toLowerCase();
    return switch (normalized) {
      'application/pdf' => 'PDF',
      'application/xml' || 'text/xml' => 'XML NFC-e',
      'image/jpeg' || 'image/png' || 'image/webp' => 'Imagem',
      _ => 'Arquivo',
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final canReachServer = !state.isOffline && state.isAuthenticated;

    return Card(
      key: const Key('server_receipts_section'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        side: granaLuxuryBorderSide(scheme),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'ARMAZENAMENTO CIFRADO NA INSTÂNCIA',
              style: granaSectionEyebrowStyle(scheme),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Comprovantes no servidor',
                    style: textTheme.titleMedium?.copyWith(
                      fontFamily: granaBrandFontFamily,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('receipts_refresh_button'),
                  tooltip: 'Atualizar comprovantes',
                  onPressed: (!canReachServer || loading) ? null : onRefresh,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Envie fotos (JPEG, PNG, WebP), PDFs ou XMLs de NFC-e (até 10 MB) '
              'para guardar cifrados na sua instância self-hosted.',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 12.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: GranaSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                key: const Key('receipts_upload_button'),
                onPressed: (!canReachServer || uploading) ? null : onUpload,
                icon: const Icon(Icons.upload_file_outlined, size: 18),
                label: Text(
                  uploading ? 'Enviando...' : 'Anexar comprovante',
                ),
              ),
            ),
            if (!canReachServer) ...[
              const SizedBox(height: GranaSpacing.sm),
              Text(
                state.isOffline
                    ? 'Você está offline. Reconecte para gerenciar comprovantes no servidor.'
                    : 'Entre na sua instância para gerenciar comprovantes cifrados.',
                style: TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: GranaSpacing.sm),
              Text(
                error!,
                key: const Key('receipts_server_error_text'),
                style: TextStyle(
                  color: scheme.error,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (loading) ...[
              const SizedBox(height: GranaSpacing.md),
              const LinearProgressIndicator(),
            ] else if (canReachServer && receipts.isEmpty) ...[
              const SizedBox(height: GranaSpacing.md),
              Text(
                'Nenhum comprovante cifrado salvo no servidor ainda.',
                key: const Key('receipts_empty_text'),
                style: TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontSize: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ] else if (receipts.isNotEmpty) ...[
              if (spendingTxs.isNotEmpty &&
                  receipts.any(
                    (r) => r.items.isNotEmpty && r.transactionId == null,
                  )) ...[
                const SizedBox(height: GranaSpacing.md),
                DropdownButtonFormField<int>(
                  key: const Key('server_receipts_target_tx_dropdown'),
                  initialValue: selectedTxId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Transação de destino para aplicar divisão',
                    isDense: true,
                  ),
                  items: [
                    for (final tx in spendingTxs)
                      DropdownMenuItem(
                        value: tx.id,
                        child: Text(
                          '${formatShortDate(tx.date)} · ${tx.description}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: canReachServer ? onSelectTx : null,
                ),
              ],
              const SizedBox(height: GranaSpacing.md),
              for (final receipt in receipts)
                Container(
                  key: Key('receipt_item_${receipt.id}'),
                  margin: const EdgeInsets.only(bottom: GranaSpacing.sm),
                  padding: const EdgeInsets.all(GranaSpacing.md),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(GranaRadius.card),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final title = Text(
                            receipt.issuerName?.trim().isNotEmpty == true
                                ? receipt.issuerName!.trim()
                                : receipt.fileName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: granaUiFontFamily,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          );
                          final hasTotal =
                              receipt.totalCents != null &&
                              receipt.totalCents! > 0;
                          if (!hasTotal) return title;
                          final amount = MoneyText(
                            cents: receipt.totalCents!,
                            hideValues: state.hideValues,
                            style: tokens.valorLinha.copyWith(fontSize: 13),
                          );
                          if (MediaQuery.textScalerOf(context).scale(1.0) >=
                              1.5) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                title,
                                const SizedBox(height: 2),
                                amount,
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: title),
                              const SizedBox(width: 8),
                              amount,
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          _friendlyTypeLabel(receipt.contentType),
                          formatByteSizePtBr(receipt.fileSizeBytes),
                          formatFullDate(
                            (receipt.issuedOn ?? receipt.createdAt).toLocal(),
                          ),
                          if (receipt.items.isNotEmpty)
                            '${receipt.items.length} item(ns)',
                        ].join(' · '),
                        style: TextStyle(
                          fontFamily: granaUiFontFamily,
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: GranaSpacing.sm),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (receipt.hasStoredFile)
                            OutlinedButton.icon(
                              key: Key('receipt_download_${receipt.id}'),
                              onPressed:
                                  (!canReachServer ||
                                      busyIds.contains(receipt.id))
                                  ? null
                                  : () => onDownload(receipt),
                              icon: const Icon(
                                Icons.download_rounded,
                                size: 17,
                              ),
                              label: const Text('Baixar'),
                            ),
                          if (receipt.items.isNotEmpty)
                            FilledButton.tonalIcon(
                              key: Key('receipt_apply_splits_${receipt.id}'),
                              onPressed:
                                  (!canReachServer ||
                                      busyIds.contains(receipt.id))
                                  ? null
                                  : () => onApplySplits(receipt),
                              icon: const Icon(
                                Icons.call_split_rounded,
                                size: 17,
                              ),
                              label: const Text('Aplicar divisão'),
                            ),
                          TextButton.icon(
                            key: Key('receipt_delete_${receipt.id}'),
                            onPressed:
                                (!canReachServer ||
                                    busyIds.contains(receipt.id))
                                ? null
                                : () => onDelete(receipt),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 17,
                            ),
                            label: const Text('Excluir'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IrpfDossierCard extends StatelessWidget {
  const _IrpfDossierCard({required this.state, required this.onExport});

  final AppState state;
  final ValueChanged<String> onExport;

  @override
  Widget build(BuildContext context) {
    final dossier = state.irpfDossierReport;
    final years = state.availableIrpfYears;
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      key: const Key('irpf_dossier_section'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        side: granaLuxuryBorderSide(scheme),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'ORGANIZAÇÃO FISCAL ANUAL',
              style: granaSectionEyebrowStyle(scheme),
            ),
            const SizedBox(height: 2),
            Text(
              'Dossiê anual para IRPF (${dossier.year})',
              style: textTheme.titleMedium?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Separa despesas de Saúde e Educação entre confirmadas, '
              'prováveis dedutíveis e itens que exigem revisão fiscal (como '
              'farmácia ou cursos livres).',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 12.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: GranaSpacing.sm),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final y in years)
                  ChoiceChip(
                    key: Key('irpf_year_chip_$y'),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 10,
                    ),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 20,
                      ),
                      child: Center(
                        widthFactor: 1.0,
                        heightFactor: 1.0,
                        child: Text(
                          '$y',
                          style: const TextStyle(
                            fontFamily: granaUiFontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    selected: state.selectedIrpfYear == y,
                    onSelected: (_) => state.setIrpfYear(y),
                  ),
              ],
            ),
            const SizedBox(height: GranaSpacing.md),
            Wrap(
              spacing: GranaSpacing.xl,
              runSpacing: GranaSpacing.sm,
              children: [
                _IrpfSummaryStat(
                  label: 'Saúde confirmada',
                  cents: dossier.confirmedHealthCents,
                  hideValues: state.hideValues,
                  color: tokens.mata,
                ),
                _IrpfSummaryStat(
                  label: 'Educação confirmada',
                  cents: dossier.confirmedEducationCents,
                  hideValues: state.hideValues,
                  color: tokens.mata,
                ),
                _IrpfSummaryStat(
                  label: 'Prováveis dedutíveis',
                  cents: dossier.suggestedProbableTotalCents,
                  hideValues: state.hideValues,
                ),
                _IrpfSummaryStat(
                  label: 'Revisão fiscal',
                  cents: dossier.suggestedReviewNeededCents,
                  hideValues: state.hideValues,
                  color: scheme.brightness == Brightness.dark
                      ? tokens.milho
                      : tokens.sobreMilho,
                ),
              ],
            ),
            const SizedBox(height: GranaSpacing.md),
            Container(
              padding: const EdgeInsets.all(GranaSpacing.md),
              decoration: BoxDecoration(
                color: tokens.milho.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(GranaRadius.card),
              ),
              child: Text(
                maskCurrencyText(
                  dossier.educationAnnualCapWarningNote,
                  state.hideValues,
                ),
                semanticsLabel: maskedSemanticsLabel(
                  dossier.educationAnnualCapWarningNote,
                  state.hideValues,
                ),
                style: TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.brightness == Brightness.dark
                      ? tokens.milho
                      : tokens.sobreMilho,
                ),
              ),
            ),
            if (dossier.allActiveItems.isNotEmpty) ...[
              const Divider(height: 22),
              Text(
                'Lançamentos do ano (${dossier.allActiveItems.length})',
                style: textTheme.labelLarge?.copyWith(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              for (final item in dossier.allActiveItems.take(12))
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(GranaSpacing.md),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(GranaRadius.card),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${formatShortDate(item.occurredOn)} · ${item.description}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: granaUiFontFamily,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: MoneyText(
                              cents: item.amountCents,
                              hideValues: state.hideValues,
                              style: tokens.valorLinha.copyWith(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${item.deductionCategoryLabel} · ${item.beneficiaryLabel} · '
                        '${item.statusLabel}'
                        '${item.merchantCnpj != null ? ' · CNPJ ${item.merchantCnpj}' : ' · Sem CNPJ'}'
                        '${item.hasReceipt ? ' · Com comprovante' : ''}',
                        style: TextStyle(
                          fontFamily: granaUiFontFamily,
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (item.localTxId != null) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (item.eligibilityStatus != 'confirmed')
                              FilledButton.tonalIcon(
                                key: Key('irpf_confirm_${item.localTxId}'),
                                onPressed: () => state.upsertIrpfDeductionMark(
                                  txId: item.localTxId!,
                                  isDeductible: true,
                                  deductionCategory: item.deductionCategory,
                                  beneficiaryKind: item.beneficiaryKind,
                                  hasReceipt: true,
                                ),
                                icon: const Icon(Icons.check_rounded, size: 15),
                                label: const Text('Confirmar dedutível'),
                              ),
                            OutlinedButton(
                              key: Key('irpf_beneficiary_${item.localTxId}'),
                              onPressed: () => state.upsertIrpfDeductionMark(
                                txId: item.localTxId!,
                                isDeductible: true,
                                deductionCategory: item.deductionCategory,
                                beneficiaryKind:
                                    item.beneficiaryKind == 'titular'
                                    ? 'dependent'
                                    : 'titular',
                                hasReceipt: item.hasReceipt,
                              ),
                              child: Text(
                                item.beneficiaryKind == 'titular'
                                    ? 'Mudar p/ Dependente'
                                    : 'Mudar p/ Titular',
                              ),
                            ),
                            TextButton(
                              key: Key('irpf_exclude_${item.localTxId}'),
                              onPressed: () => state.upsertIrpfDeductionMark(
                                txId: item.localTxId!,
                                isDeductible: false,
                                deductionCategory: item.deductionCategory,
                              ),
                              child: const Text('Descartar'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
            ],
            const SizedBox(height: GranaSpacing.md),
            Wrap(
              spacing: GranaSpacing.sm,
              runSpacing: GranaSpacing.sm,
              children: [
                FilledButton.tonalIcon(
                  key: const Key('irpf_export_csv_button'),
                  onPressed: () => onExport('csv'),
                  icon: const Icon(Icons.table_view_outlined, size: 17),
                  label: const Text('Exportar IRPF CSV'),
                ),
                FilledButton.tonalIcon(
                  key: const Key('irpf_export_html_button'),
                  onPressed: () => onExport('html'),
                  icon: const Icon(Icons.print_outlined, size: 17),
                  label: const Text('Relatório HTML'),
                ),
                OutlinedButton.icon(
                  key: const Key('irpf_export_json_button'),
                  onPressed: () => onExport('json'),
                  icon: const Icon(Icons.data_object_rounded, size: 17),
                  label: const Text('Dossiê JSON'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _IrpfSummaryStat extends StatelessWidget {
  const _IrpfSummaryStat({
    required this.label,
    required this.cents,
    required this.hideValues,
    this.color,
  });

  final String label;
  final int cents;
  final bool hideValues;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: granaUiFontFamily,
            fontSize: 11.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        MoneyText(
          cents: cents,
          hideValues: hideValues,
          colorOverride: color,
          style: tokens.valorLinha.copyWith(
            fontFamily: granaBrandFontFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _NfceQrGuideCard extends StatelessWidget {
  const _NfceQrGuideCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    const steps = [
      (
        number: '1',
        title: 'Ache o QR Code na notinha',
        description:
            'Procure o quadrado pontilhado no rodapé do cupom fiscal.',
      ),
      (
        number: '2',
        title: 'Leia o QR e copie o link',
        description:
            'Aponte a câmera do celular para o QR Code e copie o endereço (URL).',
      ),
      (
        number: '3',
        title: 'Cole e toque em "Analisar nota"',
        description:
            'Cole o link (ou XML da nota) no campo abaixo e toque em "Analisar nota".',
      ),
      (
        number: '4',
        title: 'Divida os itens em 1 toque',
        description:
            'O app separa loja, estado e itens para dividir seu gasto na hora.',
      ),
    ];

    return Card(
      key: const Key('nfce_qr_guided_card'),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: GranaSpacing.md,
          vertical: GranaSpacing.sm + 2,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Como ler o QR Code de uma NFC-e sem complicação',
              style: textTheme.titleSmall?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: GranaSpacing.xs + 2),
            _ResponsiveStepGrid(steps: steps),
          ],
        ),
      ),
    );
  }
}

class _StatementDownloadGuideCard extends StatelessWidget {
  const _StatementDownloadGuideCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    const steps = [
      (
        number: '1',
        title: 'Abra o app ou site do banco',
        description: 'Entre na conta corrente ou na fatura do cartão.',
      ),
      (
        number: '2',
        title: 'Vá em Extrato > Exportar',
        description:
            'Escolha o mês desejado e toque em "Exportar" ou "Baixar".',
      ),
      (
        number: '3',
        title: 'Prefira OFX (ou CSV)',
        description:
            'OFX já vem pronto; se só existir CSV, baixe o CSV mesmo.',
      ),
      (
        number: '4',
        title: 'Toque em "Importar OFX / CSV"',
        description:
            'Cole o texto do arquivo, clique em "Pré-visualizar" e confirme.',
      ),
    ];

    return Card(
      key: const Key('statement_download_guided_card'),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: GranaSpacing.md,
          vertical: GranaSpacing.sm + 2,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Como baixar o extrato (CSV ou OFX) no app do banco',
              style: textTheme.titleSmall?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: GranaSpacing.xs + 2),
            _ResponsiveStepGrid(steps: steps),
          ],
        ),
      ),
    );
  }
}

class _ResponsiveStepGrid extends StatelessWidget {
  const _ResponsiveStepGrid({required this.steps});

  final List<({String number, String title, String description})> steps;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final useTwoCols = constraints.maxWidth >= 680 && textScale < 1.5;
        if (!useTwoCols) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (idx, step) in steps.indexed) ...[
                if (idx > 0) const SizedBox(height: GranaSpacing.sm),
                _ReceiptGuideStep(
                  number: step.number,
                  title: step.title,
                  description: step.description,
                ),
              ],
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < steps.length; i += 2) ...[
              if (i > 0) const SizedBox(height: GranaSpacing.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _ReceiptGuideStep(
                      number: steps[i].number,
                      title: steps[i].title,
                      description: steps[i].description,
                    ),
                  ),
                  const SizedBox(width: GranaSpacing.md),
                  Expanded(
                    child: i + 1 < steps.length
                        ? _ReceiptGuideStep(
                            number: steps[i + 1].number,
                            title: steps[i + 1].title,
                            description: steps[i + 1].description,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ReceiptGuideStep extends StatelessWidget {
  const _ReceiptGuideStep({
    required this.number,
    required this.title,
    required this.description,
  });

  final String number;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label: 'Passo $number: $title. $description',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 13,
              backgroundColor: scheme.primaryContainer,
              child: Text(
                number,
                style: TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
            const SizedBox(width: GranaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: granaBrandFontFamily,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: TextStyle(
                      fontFamily: granaUiFontFamily,
                      fontSize: 13,
                      height: 1.38,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
