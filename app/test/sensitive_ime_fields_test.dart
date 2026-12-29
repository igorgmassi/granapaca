import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport.dart';
import 'package:granapaca/demo/demo_data.dart';
import 'package:granapaca/screens/app_lock_screen.dart';
import 'package:granapaca/screens/assistant_screen.dart';
import 'package:granapaca/screens/server_auth_screen.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:material_ui/material_ui.dart';

class _StubTransport extends HttpTransport {
  _StubTransport(this._handler);

  final Future<HttpTransportResponse> Function(HttpTransportRequest request)
  _handler;

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) =>
      _handler(request);
}

void _expectImeHardened(WidgetTester tester, String keyName, {bool? obscure}) {
  final finder = find.byKey(Key(keyName));
  expect(finder, findsOneWidget, reason: 'Expected TextField($keyName)');
  final field = tester.widget<TextField>(finder);
  expect(
    field.enableSuggestions,
    isFalse,
    reason: '$keyName must disable enableSuggestions',
  );
  expect(
    field.autocorrect,
    isFalse,
    reason: '$keyName must disable autocorrect',
  );
  expect(
    field.enableIMEPersonalizedLearning,
    isFalse,
    reason: '$keyName must disable enableIMEPersonalizedLearning',
  );
  if (obscure != null) {
    expect(
      field.obscureText,
      obscure,
      reason: '$keyName obscureText mismatch',
    );
  }
}

Future<void> _scrollIntoView(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('AppLock setup PIN fields disable IME suggestions and learning', (
    tester,
  ) async {
    final state = AppState(
      dataset: demoDataset(),
      preferencesStore: InMemoryPreferencesStore(),
      initialMode: AppMode.localDevice,
    );
    addTearDown(state.dispose);

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: granaLightTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                key: const Key('open_lock_sheet'),
                onPressed: () => showAppLockSettingsSheet(context),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open_lock_sheet')));
    await tester.pumpAndSettle();

    _expectImeHardened(tester, 'setup_pin_field', obscure: true);
    _expectImeHardened(tester, 'setup_pin_confirm_field', obscure: true);
  });

  testWidgets(
    'ServerAuthScreen password, recovery, and TOTP fields stay hardened even when visible',
    (tester) async {
      var ownerConfigured = false;
      final transport = _StubTransport((req) async {
        switch (req.uri.path) {
          case '/api/v1/server-info':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'app': 'GranaPaCa',
                'version': '2.0.0',
                'apiVersion': 1,
                'ownerConfigured': ownerConfigured,
                'providerMode': 'pluggy',
              }),
            );
          case '/api/v1/auth/login':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'status': 'totp_setup_required',
                'pendingToken': 'pending-tok-demo',
              }),
            );
          case '/api/v1/auth/totp/setup':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'manualKey': 'FAKEBASE32KEYDEMO',
                'otpauthUri':
                    'otpauth://totp/GranaPaCa:demo@exemplo.local?secret=FAKEBASE32KEYDEMO&issuer=GranaPaCa',
              }),
            );
          default:
            return const HttpTransportResponse(statusCode: 404, body: '{}');
        }
      });

      final setupState = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        apiClient: GranaPaCaApiClient(transport: transport),
      );
      addTearDown(setupState.dispose);

      await tester.pumpWidget(
        AppScope(
          state: setupState,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const ServerAuthScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _scrollIntoView(tester, find.byKey(const Key('mode_demo_card')));
      await tester.tap(find.byKey(const Key('mode_demo_card')));
      await tester.pumpAndSettle();

      await _scrollIntoView(tester, find.byKey(const Key('server_url_field')));
      await tester.enterText(
        find.byKey(const Key('server_url_field')),
        'https://toca.exemplo.local',
      );
      await _scrollIntoView(
        tester,
        find.byKey(const Key('server_validate_button')),
      );
      await tester.tap(find.byKey(const Key('server_validate_button')));
      await tester.pumpAndSettle();

      _expectImeHardened(tester, 'setup_password_field', obscure: true);
      _expectImeHardened(tester, 'setup_confirm_password_field', obscure: true);

      await _scrollIntoView(
        tester,
        find.byKey(const Key('setup_password_visibility_toggle')),
      );
      await tester.tap(
        find.byKey(const Key('setup_password_visibility_toggle')),
      );
      await tester.pumpAndSettle();
      _expectImeHardened(tester, 'setup_password_field', obscure: false);
      _expectImeHardened(
        tester,
        'setup_confirm_password_field',
        obscure: false,
      );

      ownerConfigured = true;
      final loginState = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        apiClient: GranaPaCaApiClient(transport: transport),
      );
      addTearDown(loginState.dispose);

      await tester.pumpWidget(
        AppScope(
          key: const ValueKey('login_scope'),
          state: loginState,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const ServerAuthScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _scrollIntoView(tester, find.byKey(const Key('mode_demo_card')));
      await tester.tap(find.byKey(const Key('mode_demo_card')));
      await tester.pumpAndSettle();

      await _scrollIntoView(tester, find.byKey(const Key('server_url_field')));
      await tester.enterText(
        find.byKey(const Key('server_url_field')),
        'https://toca.exemplo.local',
      );
      await _scrollIntoView(
        tester,
        find.byKey(const Key('server_validate_button')),
      );
      await tester.tap(find.byKey(const Key('server_validate_button')));
      await tester.pumpAndSettle();

      _expectImeHardened(tester, 'login_password_field', obscure: true);
      _expectImeHardened(tester, 'login_totp_field');

      await _scrollIntoView(
        tester,
        find.byKey(const Key('login_password_visibility_toggle')),
      );
      await tester.tap(
        find.byKey(const Key('login_password_visibility_toggle')),
      );
      await tester.pumpAndSettle();
      _expectImeHardened(tester, 'login_password_field', obscure: false);

      await _scrollIntoView(
        tester,
        find.byKey(const Key('login_use_recovery_toggle')),
      );
      await tester.tap(find.byKey(const Key('login_use_recovery_toggle')));
      await tester.pumpAndSettle();
      _expectImeHardened(tester, 'login_recovery_field');

      await _scrollIntoView(
        tester,
        find.byKey(const Key('login_email_field')),
      );
      await tester.enterText(
        find.byKey(const Key('login_email_field')),
        'demo@exemplo.local',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'SenhaForte!2026',
      );
      await _scrollIntoView(
        tester,
        find.byKey(const Key('login_submit_button')),
      );
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await tester.pumpAndSettle();
      _expectImeHardened(tester, 'totp_confirm_code_field');
    },
  );

  testWidgets('AssistantScreen AI provider key field disables IME flags', (
    tester,
  ) async {
    final state = AppState(
      dataset: demoDataset(),
      preferencesStore: InMemoryPreferencesStore(),
      initialMode: AppMode.server,
    );
    addTearDown(state.dispose);

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: granaLightTheme(),
          home: const Scaffold(body: AssistantScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('assistant_provider_config_button')));
    await tester.pumpAndSettle();

    final groqCard = find.byKey(const Key('ai_provider_groq'));
    await tester.ensureVisible(groqCard);
    await tester.pumpAndSettle();
    await tester.tap(groqCard);
    await tester.pumpAndSettle();

    final keyField = find.byKey(const Key('ai_provider_key_field'));
    await tester.ensureVisible(keyField);
    await tester.pumpAndSettle();
    _expectImeHardened(tester, 'ai_provider_key_field', obscure: true);
  });

  testWidgets(
    'SettingsScreen export and restore passphrase fields disable IME flags',
    (tester) async {
      final localState = AppState(
        dataset: demoDataset(),
        preferencesStore: InMemoryPreferencesStore(),
        initialMode: AppMode.localDevice,
      );
      addTearDown(localState.dispose);

      await tester.pumpWidget(
        AppScope(
          state: localState,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final exportBtn = find.byKey(const Key('settings_export_gpaca_button'));
      await tester.scrollUntilVisible(
        exportBtn,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(exportBtn);
      await tester.pumpAndSettle();
      await tester.tap(exportBtn);
      await tester.pumpAndSettle();
      _expectImeHardened(tester, 'gpaca_export_passphrase_field', obscure: true);

      await tester.tap(find.text('Fechar').last);
      await tester.pumpAndSettle();

      final restoreBtn = find.byKey(const Key('settings_restore_gpaca_button'));
      await tester.ensureVisible(restoreBtn);
      await tester.pumpAndSettle();
      await tester.tap(restoreBtn);
      await tester.pumpAndSettle();
      _expectImeHardened(
        tester,
        'gpaca_restore_passphrase_field',
        obscure: true,
      );
    },
  );

  testWidgets(
    'SettingsScreen purge password and TOTP fields disable IME flags',
    (tester) async {
      final transport = _StubTransport((req) async {
        switch (req.uri.path) {
          case '/api/v1/server-info':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'app': 'GranaPaCa',
                'version': '2.0.0',
                'apiVersion': 1,
                'ownerConfigured': true,
                'providerMode': 'pluggy',
              }),
            );
          case '/api/v1/auth/login':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'status': 'authenticated',
                'accessToken': 'tok-access-demo',
                'refreshToken': 'tok-refresh-demo',
                'expiresAt': '2026-12-29T18:00:00Z',
                'sessionId': 'sess-demo',
                'owner': {
                  'id': 'own-demo',
                  'householdId': 'hh-demo',
                  'email': 'demo@exemplo.local',
                  'displayName': 'Demo',
                },
              }),
            );
          default:
            return const HttpTransportResponse(statusCode: 404, body: '{}');
        }
      });
      final serverState = AppState(
        dataset: demoDataset(),
        preferencesStore: InMemoryPreferencesStore(),
        apiClient: GranaPaCaApiClient(transport: transport),
        initialMode: AppMode.server,
      );
      addTearDown(serverState.dispose);
      await serverState.validateAndConnectServer('https://toca.exemplo.local');
      await serverState.login(
        email: 'demo@exemplo.local',
        password: 'SenhaForte!2026',
        totpCode: '000000',
      );

      await tester.pumpWidget(
        AppScope(
          state: serverState,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final purgeBtn = find.byKey(const Key('settings_purge_account_button'));
      await tester.scrollUntilVisible(
        purgeBtn,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(purgeBtn);
      await tester.pumpAndSettle();
      await tester.tap(purgeBtn);
      await tester.pumpAndSettle();
      _expectImeHardened(tester, 'purge_password_field', obscure: true);
      _expectImeHardened(tester, 'purge_totp_field');
    },
  );

  test('all 13 sensitive field definitions declare all three IME flags false', () {
    final checks = <String, List<String>>{
      'lib/screens/app_lock_screen.dart': [
        'setup_pin_field',
        'setup_pin_confirm_field',
      ],
      'lib/screens/server_auth_screen.dart': [
        'setup_password_field',
        'setup_confirm_password_field',
        'login_password_field',
        'login_recovery_field',
        'totp_confirm_code_field',
      ],
      'lib/screens/assistant_screen.dart': [
        'ai_provider_key_field',
      ],
      'lib/screens/settings_screen.dart': [
        'gpaca_export_passphrase_field',
        'gpaca_restore_passphrase_field',
        'shared_delta_export_passphrase_field',
        'shared_delta_import_passphrase_field',
        'purge_password_field',
        'purge_totp_field',
      ],
    };

    for (final entry in checks.entries) {
      final source = File(entry.key).readAsStringSync();
      for (final keyName in entry.value) {
        final idx = source.indexOf("'$keyName'");
        expect(idx, greaterThanOrEqualTo(0), reason: 'Missing $keyName');
        final snippet = source.substring(
          idx,
          (idx + 500).clamp(0, source.length),
        );
        expect(
          snippet,
          contains('enableSuggestions: false'),
          reason: '$keyName missing enableSuggestions: false',
        );
        expect(
          snippet,
          contains('autocorrect: false'),
          reason: '$keyName missing autocorrect: false',
        );
        expect(
          snippet,
          contains('enableIMEPersonalizedLearning: false'),
          reason: '$keyName missing enableIMEPersonalizedLearning: false',
        );
      }
    }
  });
}
