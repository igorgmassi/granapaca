part of 'app_state.dart';

extension _AppStatePreferences on AppState {
  Future<void> _setHideValuesImpl(bool value) async {
    if (_hideValues == value) return;
    _hideValues = value;
    _notify();
    await _preferences.writeHideValues(value);
  }

  Future<void> _setThemeModeImpl(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    _notify();
    await _preferences.writeThemeMode(mode);
  }

  Future<void> _setFloatingPacocaEnabledImpl(bool value) async {
    if (_floatingPacocaEnabled == value) return;
    _floatingPacocaEnabled = value;
    _notify();
    await _preferences.writeFloatingPacocaEnabled(value);
  }

  Future<void> _setDockActionStyleImpl(DockActionStyle style) async {
    if (_dockActionStyle == style) return;
    _dockActionStyle = style;
    _notify();
    await _preferences.writeDockActionStyle(style);
  }

  Future<void> _setDockCompactIconsImpl(bool value) async {
    if (_dockCompactIcons == value) return;
    _dockCompactIcons = value;
    _notify();
    await _preferences.writeDockCompactIcons(value);
  }

  Future<void> _setAmbientGlowEnabledImpl(bool value) async {
    if (_ambientGlowEnabled == value) return;
    _ambientGlowEnabled = value;
    _notify();
    await _preferences.writeAmbientGlowEnabled(value);
  }

  Future<void> _setReduceAnimationsImpl(bool value) async {
    if (_reduceAnimations == value) return;
    _reduceAnimations = value;
    _notify();
    await _preferences.writeReduceAnimations(value);
  }

  Future<void> _setHighContrastImpl(bool value) async {
    if (_highContrast == value) return;
    _highContrast = value;
    _notify();
    await _preferences.writeHighContrast(value);
  }

  Future<void> _setTextScaleFactorImpl(double value) async {
    final normalized = normalizeTextScaleFactor(value);
    if (_textScaleFactor == normalized) return;
    _textScaleFactor = normalized;
    _notify();
    await _preferences.writeTextScaleFactor(normalized);
  }

  Future<void> _setGuideTourCompletedImpl(bool value) async {
    if (_guideTourCompleted == value) return;
    _guideTourCompleted = value;
    _notify();
    await _preferences.writeGuideTourCompleted(value);
  }

  Future<void> _setHomeChecklistDismissedImpl(bool value) async {
    if (_homeChecklistDismissed == value) return;
    _homeChecklistDismissed = value;
    _notify();
    await _preferences.writeHomeChecklistDismissed(value);
  }

  bool _recordGuideChecklistStepLocal(String stepId) {
    final suppressedChanged = _guideChecklistSuppressedSteps.remove(stepId);
    final stepsChanged = _guideChecklistSteps.add(stepId);
    if (!suppressedChanged && !stepsChanged) return false;
    if (stepsChanged) {
      unawaited(
        _preferences.writeGuideChecklistSteps(
          _guideChecklistSteps.toList(growable: false),
        ),
      );
    }
    if (suppressedChanged) {
      unawaited(
        _preferences.writeGuideChecklistSuppressedSteps(
          _guideChecklistSuppressedSteps.toList(growable: false),
        ),
      );
    }
    return true;
  }

  Future<void> _markGuideChecklistStepImpl(
    String stepId, {
    bool done = true,
  }) async {
    final wasDone = _isChecklistStepDone(stepId);
    var stepsChanged = false;
    var suppressedChanged = false;
    if (done) {
      suppressedChanged = _guideChecklistSuppressedSteps.remove(stepId);
      stepsChanged = _guideChecklistSteps.add(stepId);
    } else {
      stepsChanged = _guideChecklistSteps.remove(stepId);
      if (_autoDetectedChecklistStep(stepId)) {
        suppressedChanged = _guideChecklistSuppressedSteps.add(stepId);
      }
    }
    if (wasDone == done && !stepsChanged && !suppressedChanged) return;
    _notify();
    if (stepsChanged) {
      await _preferences.writeGuideChecklistSteps(
        _guideChecklistSteps.toList(growable: false),
      );
    }
    if (suppressedChanged) {
      await _preferences.writeGuideChecklistSuppressedSteps(
        _guideChecklistSuppressedSteps.toList(growable: false),
      );
    }
  }

  Future<void> _resetGuideChecklistImpl() async {
    final nextSuppressed = <String>{
      for (final stepId in const [
        AppState.checklistStepAccount,
        AppState.checklistStepEntry,
        AppState.checklistStepBackup,
      ])
        if (_autoDetectedChecklistStep(stepId)) stepId,
    };
    final stepsChanged = _guideChecklistSteps.isNotEmpty;
    final suppressedChanged =
        nextSuppressed.length != _guideChecklistSuppressedSteps.length ||
        !nextSuppressed.containsAll(_guideChecklistSuppressedSteps);
    final dismissedChanged = _homeChecklistDismissed;
    if (!stepsChanged &&
        !suppressedChanged &&
        !dismissedChanged &&
        guideChecklistCompletedCount == 0) {
      return;
    }
    _guideChecklistSteps.clear();
    _guideChecklistSuppressedSteps
      ..clear()
      ..addAll(nextSuppressed);
    _homeChecklistDismissed = false;
    _notify();
    await _preferences.writeGuideChecklistSteps(const []);
    await _preferences.writeGuideChecklistSuppressedSteps(
      _guideChecklistSuppressedSteps.toList(growable: false),
    );
    await _preferences.writeHomeChecklistDismissed(false);
  }

  void _selectTabImpl(int index) {
    if (_selectedTab == index) return;
    _selectedTab = index;
    _notify();
  }

  void _selectMonthImpl(DateTime month) {
    final normalized = DateTime(month.year, month.month);
    if (_selectedMonth == normalized) return;
    _selectedMonth = normalized;
    _notify();
  }

  void _updateHistoryFilterImpl(TxFilter filter) {
    _historyFilter = filter;
    _historyVisibleCount = AppState.historyPageSize;
    _notify();
  }

  void _clearHistoryFiltersImpl() {
    _historyFilter = const TxFilter();
    _historyVisibleCount = AppState.historyPageSize;
    _notify();
  }

  void _openHistoryWithFilterImpl(TxFilter filter) {
    _historyFilter = filter;
    _historyVisibleCount = AppState.historyPageSize;
    _selectedTab = 1;
    _notify();
  }

  void _loadMoreHistoryImpl() {
    _historyVisibleCount += AppState.historyPageSize;
    _notify();
  }

  void _setSpendingFiltersImpl({
    DateTime? month,
    String? bankId,
    bool clearBank = false,
    String? accountId,
    bool clearAccount = false,
  }) {
    if (month != null) {
      _spendingMonth = DateTime(month.year, month.month);
    }
    if (clearBank) {
      _spendingBankId = null;
    } else if (bankId != null) {
      _spendingBankId = bankId;
    }
    if (clearAccount) {
      _spendingAccountId = null;
    } else if (accountId != null) {
      _spendingAccountId = accountId;
    }
    // Keep account selection consistent with bank selection.
    if (_spendingAccountId != null && _spendingBankId != null) {
      final acct = _dataset.account(_spendingAccountId!);
      if (acct.bankId != _spendingBankId) {
        _spendingAccountId = null;
      }
    }
    _notify();
  }
}
