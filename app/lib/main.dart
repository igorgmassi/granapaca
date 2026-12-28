import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api/api_models.dart';
import 'api/granapaca_api_client.dart';
import 'finance/model.dart';
import 'screens/app_lock_screen.dart';
import 'screens/app_shell.dart';
import 'screens/onboarding_screen.dart';
import 'screens/server_auth_screen.dart';
import 'security/app_lock.dart';
import 'state/app_state.dart';
import 'state/preferences_store.dart';
import 'state/vault_and_shared_state.dart';
import 'storage/encrypted_cache.dart';
import 'theme/grana_theme.dart';
import 'widgets/toca_launch_intro.dart';
import 'widgets/toca_motion.dart';

void main() {
  runApp(const GranaPaCaApp());
}

class GranaPaCaApp extends StatefulWidget {
  const GranaPaCaApp({
    super.key,
    this.dataset,
    this.preferencesStore,
    this.apiClient,
    this.encryptedCache,
    this.appLock,
    this.simulateNoConnections = false,
    this.startInOnboarding = false,
    this.startInServerAuth = false,
    this.initialMode,
    this.initialServerUrl,
    this.initialConnections,
    this.initialOffline = false,
    this.initialLastSyncedAt,
  });

  final Dataset? dataset;
  final PreferencesStore? preferencesStore;
  final GranaPaCaApiClient? apiClient;
  final EncryptedCacheStore? encryptedCache;
  final AppLockController? appLock;
  final bool simulateNoConnections;
  final bool startInOnboarding;
  final bool startInServerAuth;
  final AppMode? initialMode;
  final String? initialServerUrl;
  final List<BankConnectionInfo>? initialConnections;
  final bool initialOffline;
  final DateTime? initialLastSyncedAt;

  @override
  State<GranaPaCaApp> createState() => _GranaPaCaAppState();
}

class _GranaPaCaAppState extends State<GranaPaCaApp>
    with WidgetsBindingObserver {
  late final AppState _state;
  late final VaultAndSharedController _vaultController;
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  String? _lastSessionClearedNotice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _state = AppState(
      dataset: widget.dataset,
      preferencesStore: widget.preferencesStore,
      apiClient: widget.apiClient,
      encryptedCache: widget.encryptedCache,
      appLock: widget.appLock,
      simulateNoConnections: widget.simulateNoConnections,
      initialMode: widget.initialMode,
      initialServerUrl: widget.initialServerUrl,
      initialConnections: widget.initialConnections,
      initialOffline: widget.initialOffline,
      initialLastSyncedAt: widget.initialLastSyncedAt,
    );
    _lastSessionClearedNotice = _state.sessionClearedNotice;
    _vaultController = VaultAndSharedScope.forState(
      _state,
      autoHydrate: false,
    );
    _state.addListener(_handleStateChange);
    unawaited(_state.initialize());
  }

  void _handleStateChange() {
    final notice = _state.sessionClearedNotice;
    if (notice != null && notice != _lastSessionClearedNotice) {
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    _lastSessionClearedNotice = notice;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _state.appLock.handleLifecycleState(state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state.removeListener(_handleStateChange);
    _vaultController.dispose();
    _state.dispose();
    super.dispose();
  }

  Widget _resolveHome() {
    if (_state.isRestoringOfflineCache) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (widget.startInServerAuth ||
        (_state.isServerMode &&
            !_state.isAuthenticated &&
            !_state.isOffline)) {
      return ServerAuthScreen(initialServerUrl: _state.serverUrl);
    }
    if (widget.startInOnboarding) {
      return const OnboardingScreen(profileOnly: false);
    }
    return const AppShell();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: _state,
      child: ListenableBuilder(
        listenable: _state,
        builder: (context, _) => MaterialApp(
          navigatorKey: _navigatorKey,
          title: 'GranaPaCá',
          debugShowCheckedModeBanner: false,
          theme: granaLightTheme(
            ambientGlowEnabled: _state.ambientGlowEnabled,
            highContrast: _state.highContrast,
          ),
          darkTheme: granaDarkTheme(
            ambientGlowEnabled: _state.ambientGlowEnabled,
            highContrast: _state.highContrast,
          ),
          highContrastTheme: granaLightTheme(
            ambientGlowEnabled: false,
            highContrast: true,
          ),
          highContrastDarkTheme: granaDarkTheme(
            ambientGlowEnabled: false,
            highContrast: true,
          ),
          themeMode: _state.themeMode,
          home: TocaLaunchIntroWrapper(
            enabled:
                !_state.appLock.isLocked &&
                !_state.isRestoringOfflineCache &&
                !widget.startInOnboarding &&
                !widget.startInServerAuth &&
                !(_state.isServerMode &&
                    !_state.isAuthenticated &&
                    !_state.isOffline),
            child: _resolveHome(),
          ),
          builder: (context, child) {
            final outerMq = MediaQuery.of(context);
            final isLocked = _state.appLock.isLocked;
            final systemScale = outerMq.textScaler.scale(14.0) / 14.0;
            final appScale = _state.textScaleFactor;
            final effectiveTextScaler = appScale == 1.0
                ? outerMq.textScaler
                : TextScaler.linear((systemScale * appScale).clamp(0.5, 4.0));
            final effectiveDisableAnimations =
                outerMq.disableAnimations || _state.reduceAnimations;
            final needsMqOverride =
                appScale != 1.0 ||
                effectiveDisableAnimations != outerMq.disableAnimations;
            final guarded = Stack(
              fit: StackFit.expand,
              children: [
                Offstage(
                  offstage: isLocked,
                  child: TickerMode(
                    enabled: !isLocked,
                    child: ExcludeSemantics(
                      excluding: isLocked,
                      child: ExcludeFocus(
                        excluding: isLocked,
                        child: IgnorePointer(
                          ignoring: isLocked,
                          child: child ?? const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                ),
                if (isLocked)
                  Positioned.fill(
                    child: HeroControllerScope.none(
                      child: Navigator(
                        key: const ValueKey('app_lock_navigator'),
                        onGenerateRoute: (_) => MaterialPageRoute<void>(
                          builder: (_) => PopScope(
                            canPop: false,
                            child: AppLockScreen(controller: _state.appLock),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
            return TocaSystemMotionScope(
              systemDisableAnimations: outerMq.disableAnimations,
              child: needsMqOverride
                  ? MediaQuery(
                      data: outerMq.copyWith(
                        textScaler: effectiveTextScaler,
                        disableAnimations: effectiveDisableAnimations,
                      ),
                      child: guarded,
                    )
                  : guarded,
            );
          },
        ),
      ),
    );
  }
}
