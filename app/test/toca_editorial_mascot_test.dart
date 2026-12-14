import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/main.dart';
import 'package:granapaca/screens/alerts_screen.dart';
import 'package:granapaca/screens/app_lock_screen.dart';
import 'package:granapaca/screens/onboarding_screen.dart';
import 'package:granapaca/screens/server_auth_screen.dart';
import 'package:granapaca/security/app_lock.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/theme/pacoca_mascot.dart';
import 'package:granapaca/widgets/toca_clay_art.dart';
import 'package:granapaca/widgets/toca_launch_intro.dart';

class _StubTransport extends HttpTransport {
  _StubTransport(this._handler);

  final Future<HttpTransportResponse> Function(HttpTransportRequest) _handler;

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) =>
      _handler(request);
}

Future<void> _scrollIntoView(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    240,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('Toca Editorial theme tokens & Option 1 brand mark', () {
    test('light and dark schemes and typography match Toca Editorial tokens', () {
      expect(granaLightColorScheme.surface, const Color(0xFFF6F6F8));
      expect(granaLightColorScheme.primary, const Color(0xFFE84E10));
      expect(granaLightColorScheme.onSurface, const Color(0xFF111114));
      expect(granaLightColorScheme.surfaceDim, const Color(0xFFEAEAEF));
      expect(granaLightColorScheme.surfaceBright, const Color(0xFFFFFFFF));
      expect(granaLightColorScheme.inverseSurface, const Color(0xFF141417));
      expect(granaLightColorScheme.onInverseSurface, const Color(0xFFFAFAFA));
      expect(granaLightColorScheme.inversePrimary, const Color(0xFFFF6B2B));
      expect(granaLightColorScheme.surfaceTint, const Color(0xFFE84E10));
      expect(GranaTokens.light.mata, const Color(0xFF12805C));

      expect(granaDarkColorScheme.surface, const Color(0xFF09090B));
      expect(granaDarkColorScheme.surfaceContainerLow, const Color(0xFF141417));
      expect(granaDarkColorScheme.primary, const Color(0xFFFF6B2B));
      expect(granaDarkColorScheme.onSurface, const Color(0xFFFAFAFA));
      expect(granaDarkColorScheme.surfaceDim, const Color(0xFF09090B));
      expect(granaDarkColorScheme.surfaceBright, const Color(0xFF2A2A30));
      expect(granaDarkColorScheme.inverseSurface, const Color(0xFFFAFAFA));
      expect(granaDarkColorScheme.onInverseSurface, const Color(0xFF111114));
      expect(granaDarkColorScheme.inversePrimary, const Color(0xFFE84E10));
      expect(granaDarkColorScheme.surfaceTint, const Color(0xFFFF6B2B));
      expect(GranaTokens.dark.mata, const Color(0xFF34D399));

      final lightTheme = granaLightTheme();
      expect(lightTheme.textTheme.displayMedium?.fontFamily, 'Outfit');
      expect(lightTheme.textTheme.displayMedium?.fontSize, 36);
      expect(lightTheme.textTheme.headlineSmall?.fontFamily, 'Outfit');
      expect(lightTheme.textTheme.headlineSmall?.fontSize, 18);
      expect(lightTheme.textTheme.titleLarge?.fontFamily, 'Nunito Sans');
      expect(lightTheme.textTheme.titleLarge?.fontSize, 20);
      expect(lightTheme.textTheme.bodyMedium?.fontFamily, 'Nunito Sans');
      expect(lightTheme.textTheme.bodyMedium?.fontSize, 14);
      expect(lightTheme.textTheme.labelSmall?.fontFamily, 'Nunito Sans');
      expect(lightTheme.textTheme.labelSmall?.fontSize, 11);

      expect(GranaTokens.light.valorDestaque.fontSize, 38);
      expect(GranaTokens.light.valorDestaque.fontWeight, FontWeight.w700);
      expect(GranaTokens.light.valorGrande.fontSize, 24);
      expect(GranaTokens.light.valorGrande.fontWeight, FontWeight.w600);
      expect(GranaTokens.light.valorLinha.fontSize, 16);
      expect(GranaTokens.light.valorLinha.fontWeight, FontWeight.w600);
      expect(GranaTokens.light.falaPacoca.fontFamily, 'Outfit');
      expect(GranaTokens.light.falaPacoca.fontSize, 16);
      expect(GranaTokens.light.falaPacoca.fontWeight, FontWeight.w500);
    });

    testWidgets('GranaPacaLogo and RestingPacaMark render in Light and Dark', (
      tester,
    ) async {
      for (final theme in [granaLightTheme(), granaDarkTheme()]) {
        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: const Scaffold(
                body: Column(
                  children: [
                    GranaPacaLogo(showTagline: true),
                    GranaPacaLogo(compact: true),
                    RestingPacaMark(size: 56),
                    EditorialStepDots(total: 5, currentIndex: 2),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(GranaPacaLogo), findsNWidgets(2));
          expect(find.byType(RestingPacaMark), findsNWidgets(3));
          expect(find.byType(EditorialStepDots), findsOneWidget);
          expect(
            find.bySemanticsLabel('Grana PaCá. Toda a sua grana, pra cá.'),
            findsOneWidget,
          );
          expect(find.bySemanticsLabel('Grana PaCá'), findsOneWidget);

          final richTexts = tester
              .widgetList<RichText>(
                find.descendant(
                  of: find.byType(GranaPacaLogo).first,
                  matching: find.byType(RichText),
                ),
              )
              .toList();
          final wordmarkRich = richTexts.firstWhere(
            (rt) => rt.text.toPlainText() == 'GranaPaCá',
          );
          final rootSpan = wordmarkRich.text as TextSpan;
          expect(rootSpan.style?.fontFamily, 'Outfit');
          expect(rootSpan.style?.fontWeight, FontWeight.w800);
          final innerSpan =
              (rootSpan.children!.length == 1 &&
                  (rootSpan.children!.first as TextSpan).children != null)
              ? rootSpan.children!.first as TextSpan
              : rootSpan;
          final spans = innerSpan.children!.cast<TextSpan>();
          expect(spans[0].text, 'Grana');
          expect(spans[0].style?.color, theme.colorScheme.onSurface);
          expect(spans[1].text, 'PaCá');
          expect(spans[1].style?.color, theme.colorScheme.primary);
        } finally {
          semanticsHandle.dispose();
        }
      }
    });

    testWidgets(
      'GranaPacaLogo handles narrow 390px AppBar and TextScaler 2.0x without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final theme in [granaLightTheme(), granaDarkTheme()]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: child!,
              ),
              home: Scaffold(
                appBar: AppBar(
                  title: const GranaPacaLogo(compact: true),
                  actions: const [
                    Icon(Icons.notifications_none_rounded),
                    SizedBox(width: 12),
                    Icon(Icons.lock_outline_rounded),
                    SizedBox(width: 12),
                  ],
                ),
                body: const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: GranaPacaLogo(showTagline: true),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(GranaPacaLogo), findsNWidgets(2));
        }
      },
    );

    test(
      'GranaPacaMonogramPainter enforces opaque corners for fullBleedOpaque and transparent corners for squircle',
      () async {
        expect(GranaPacaMonogramPainter.pacaEyeAndThreeSpots.length, 4);
        final gPath = GranaPacaMonogramPainter.buildMonogramGPath();
        // Outer G left wall is filled; outside canvas margin and inner negative-space paca are empty.
        expect(gPath.contains(const Offset(46, 128)), isTrue);
        expect(gPath.contains(const Offset(18, 128)), isFalse);
        expect(gPath.contains(const Offset(118, 112)), isFalse);
        expect(gPath.contains(const Offset(170, 136)), isTrue); // G crossbar

        final opaqueRgba = await _rasterizeMonogramRgba(
          64,
          const GranaPacaMonogramPainter(
            shape: GranaPacaIconShape.fullBleedOpaque,
          ),
        );
        // Check all 4 extreme corner pixels (alpha must be 255).
        for (final idx in [
          0,
          (64 - 1) * 4,
          (64 * (64 - 1)) * 4,
          (64 * 64 - 1) * 4,
        ]) {
          expect(opaqueRgba[idx + 3], 255);
        }

        final squircleRgba = await _rasterizeMonogramRgba(
          64,
          const GranaPacaMonogramPainter(shape: GranaPacaIconShape.squircle),
        );
        expect(squircleRgba[3], 0); // top-left outer corner is transparent
        final centerIdx = ((32 * 64) + 32) * 4;
        expect(squircleRgba[centerIdx + 3], 255); // center is opaque
      },
    );

    test(
      'Multi-platform icon rasterizer generates all 33 platform icons when GRANAPACA_REGEN_ICONS=1',
      () async {
        if (Platform.environment['GRANAPACA_REGEN_ICONS'] != '1') {
          return;
        }
        await _regenerateAllPlatformIcons();
      },
    );

    testWidgets(
      'Visual PNG evidence generator captures brand showcase when GRANAPACA_EVIDENCE_DIR is set',
      (tester) async {
        final outDir = Platform.environment['GRANAPACA_EVIDENCE_DIR'];
        if (outDir == null || outDir.trim().isEmpty) {
          return;
        }
        await _captureBrandEvidenceSheets(tester, Directory(outDir.trim()));
      },
    );
  });

  group('AnimatedPacocaMascot — all 5 account creation animations', () {
    testWidgets(
      'reacts cleanly across mode, email, password, peek, 2FA, error, and completion',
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
            case '/api/v1/auth/setup':
              ownerConfigured = true;
              return HttpTransportResponse(
                statusCode: 201,
                body: jsonEncode({
                  'ownerId': 'own-1',
                  'householdId': 'hh-1',
                  'email': 'bia@exemplo.local',
                  'displayName': 'Bia',
                }),
              );
            case '/api/v1/auth/login':
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'status': 'totp_setup_required',
                  'pendingToken': 'pending-tok-1',
                }),
              );
            case '/api/v1/auth/totp/setup':
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'manualKey': 'JBSWY3DPEHPK3PXP',
                  'otpauthUri':
                      'otpauth://totp/GranaPaCa:bia@exemplo.local?secret=JBSWY3DPEHPK3PXP&issuer=GranaPaCa',
                }),
              );
            case '/api/v1/auth/totp/confirm':
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'status': 'authenticated',
                  'accessToken': 'tok-access',
                  'refreshToken': 'tok-refresh',
                  'expiresAt': '2026-12-29T12:00:00Z',
                  'sessionId': 'sess-1',
                  'owner': {
                    'id': 'own-1',
                    'householdId': 'hh-1',
                    'email': 'bia@exemplo.local',
                    'displayName': 'Bia',
                  },
                  'recoveryCodes': ['AAAA-1111', 'BBBB-2222'],
                }),
              );
            default:
              return const HttpTransportResponse(statusCode: 404, body: '{}');
          }
        });

        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          apiClient: GranaPaCaApiClient(transport: transport),
        );

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaLightTheme(),
              home: const ServerAuthScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        AnimatedPacocaMascot readMascot() =>
            tester.widget<AnimatedPacocaMascot>(
              find.byKey(const Key('auth_pacoca_mascot')),
            );

        // 1. Directional mode selection gaze
        expect(readMascot().mood, PacocaMood.welcome);
        expect(readMascot().gazeX, lessThan(0));

        await _scrollIntoView(tester, find.byKey(const Key('mode_demo_card')));
        await tester.tap(find.byKey(const Key('mode_demo_card')));
        await tester.pumpAndSettle();
        expect(readMascot().gazeX, greaterThan(0));

        // Validate server -> enters owner account creation
        await _scrollIntoView(
          tester,
          find.byKey(const Key('server_url_field')),
        );
        await tester.enterText(
          find.byKey(const Key('server_url_field')),
          'https://toca.exemplo.ts.net',
        );
        await tester.pumpAndSettle();
        expect(readMascot().mood, PacocaMood.trackingInput);

        await _scrollIntoView(
          tester,
          find.byKey(const Key('server_validate_button')),
        );
        await tester.tap(find.byKey(const Key('server_validate_button')));
        await tester.pumpAndSettle();

        // 2. Email / Name eye tracking
        await _scrollIntoView(
          tester,
          find.byKey(const Key('setup_name_field')),
        );
        await tester.tap(find.byKey(const Key('setup_name_field')));
        await tester.enterText(
          find.byKey(const Key('setup_name_field')),
          'Bia',
        );
        await tester.pumpAndSettle();
        expect(readMascot().mood, PacocaMood.trackingInput);
        final shortGaze = readMascot().gazeX;

        await tester.tap(find.byKey(const Key('setup_email_field')));
        await tester.enterText(
          find.byKey(const Key('setup_email_field')),
          'bia.silva@exemplo.com.br',
        );
        await tester.pumpAndSettle();
        expect(readMascot().mood, PacocaMood.trackingInput);
        expect(readMascot().gazeX, greaterThan(shortGaze));

        // 3. Password focus -> covers both eyes!
        await _scrollIntoView(
          tester,
          find.byKey(const Key('setup_password_field')),
        );
        await tester.tap(find.byKey(const Key('setup_password_field')));
        await tester.pumpAndSettle();
        expect(readMascot().mood, PacocaMood.coveringEyes);

        // 3b. Tap "Mostrar senha" -> shy one-paw peek!
        await tester.tap(
          find.byKey(const Key('setup_password_visibility_toggle')),
        );
        await tester.pumpAndSettle();
        expect(readMascot().mood, PacocaMood.peekingPassword);

        // Hide password again -> back to covering eyes
        await tester.tap(
          find.byKey(const Key('setup_password_visibility_toggle')),
        );
        await tester.pumpAndSettle();
        expect(readMascot().mood, PacocaMood.coveringEyes);

        // Enter strong password & mismatched confirmation -> calmError MUST
        // appear immediately even while the password field remains focused!
        await tester.enterText(
          find.byKey(const Key('setup_password_field')),
          'SenhaForte!2026',
        );
        await _scrollIntoView(
          tester,
          find.byKey(const Key('setup_confirm_password_field')),
        );
        await tester.tap(find.byKey(const Key('setup_confirm_password_field')));
        await tester.enterText(
          find.byKey(const Key('setup_confirm_password_field')),
          'OutraSenha!2026',
        );
        await tester.pump();
        expect(readMascot().mood, PacocaMood.coveringEyes);

        await _scrollIntoView(
          tester,
          find.byKey(const Key('setup_owner_submit_button')),
        );
        await tester.tap(find.byKey(const Key('setup_owner_submit_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('auth_error_banner')), findsOneWidget);
        expect(readMascot().mood, PacocaMood.calmError);
        expect(readMascot().errorSignal, greaterThan(0));

        // Typing in the focused confirmation password field clears the error
        // immediately and returns Paçoca to coveringEyes.
        await _scrollIntoView(
          tester,
          find.byKey(const Key('setup_confirm_password_field')),
        );
        await tester.enterText(
          find.byKey(const Key('setup_confirm_password_field')),
          'SenhaForte!2026',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('auth_error_banner')), findsNothing);
        expect(readMascot().mood, PacocaMood.coveringEyes);

        await _scrollIntoView(
          tester,
          find.byKey(const Key('setup_owner_submit_button')),
        );
        await tester.tap(find.byKey(const Key('setup_owner_submit_button')));
        await tester.pumpAndSettle();

        await _scrollIntoView(
          tester,
          find.byKey(const Key('login_submit_button')),
        );
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pumpAndSettle();

        // 4. Security shield step: short code triggers calmError, then typing
        // clears the error and restores securityShield with digit progress.
        expect(readMascot().mood, PacocaMood.securityShield);
        await _scrollIntoView(
          tester,
          find.byKey(const Key('totp_confirm_code_field')),
        );
        await tester.enterText(
          find.byKey(const Key('totp_confirm_code_field')),
          '123',
        );
        await _scrollIntoView(
          tester,
          find.byKey(const Key('totp_confirm_button')),
        );
        await tester.tap(find.byKey(const Key('totp_confirm_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('auth_error_banner')), findsOneWidget);
        expect(readMascot().mood, PacocaMood.calmError);

        await _scrollIntoView(
          tester,
          find.byKey(const Key('totp_confirm_code_field')),
        );
        await tester.enterText(
          find.byKey(const Key('totp_confirm_code_field')),
          '481920',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('auth_error_banner')), findsNothing);
        expect(readMascot().mood, PacocaMood.securityShield);
        expect(readMascot().securityProgress, closeTo(1.0, 0.01));

        // 5. Complete 2FA -> celebration jump + 3 coin dots
        await _scrollIntoView(
          tester,
          find.byKey(const Key('totp_confirm_button')),
        );
        await tester.tap(find.byKey(const Key('totp_confirm_button')));
        await tester.pumpAndSettle();
        expect(readMascot().mood, PacocaMood.celebrating);
      },
    );

    testWidgets('respects MediaQuery disableAnimations across every mood', (
      tester,
    ) async {
      for (final mood in PacocaMood.values) {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              theme: granaDarkTheme(),
              home: Scaffold(
                body: Center(
                  child: AnimatedPacocaMascot(
                    mood: mood,
                    gazeX: 0.5,
                    securityProgress: 0.67,
                    errorSignal: 1,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(AnimatedPacocaMascot), findsOneWidget);
      }
    });

    testWidgets('OnboardingScreen shows Paçoca peek preview and celebration', (
      tester,
    ) async {
      final state = AppState(preferencesStore: InMemoryPreferencesStore());
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const OnboardingScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('onboarding_pacoca_mascot')), findsOneWidget);
      expect(find.byType(GranaPacaLogo), findsOneWidget);

      await _scrollIntoView(
        tester,
        find.byKey(const Key('onboarding_mode_self_hosted')),
      );
      await tester.tap(find.byKey(const Key('onboarding_mode_self_hosted')));
      await tester.pumpAndSettle();

      // Advance to Server (step 2) and Login (step 3)
      await tester.tap(find.byKey(const Key('onboarding_continue_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('onboarding_continue_button')));
      await tester.pumpAndSettle();

      AnimatedPacocaMascot mascot() => tester.widget<AnimatedPacocaMascot>(
        find.byKey(const Key('onboarding_pacoca_mascot')),
      );
      expect(mascot().mood, PacocaMood.coveringEyes);

      await _scrollIntoView(
        tester,
        find.byKey(const Key('demo_password_peek_toggle')),
      );
      final centerBefore = tester.getCenter(
        find.byKey(const Key('onboarding_pacoca_mascot')),
      );
      await tester.tap(find.byKey(const Key('demo_password_peek_toggle')));
      await tester.pumpAndSettle();
      expect(mascot().mood, PacocaMood.peekingPassword);
      final centerAfter = tester.getCenter(
        find.byKey(const Key('onboarding_pacoca_mascot')),
      );
      expect(centerAfter, centerBefore);
    });

    testWidgets(
      'AppLockScreen animates Paçoca shield and calm error on wrong PIN',
      (tester) async {
        final lock = AppLockController(hashIterations: 100);
        await lock.configurePin('123456');

        await tester.pumpWidget(
          MaterialApp(
            theme: granaDarkTheme(),
            home: AppLockScreen(controller: lock),
          ),
        );
        await tester.pumpAndSettle();

        AnimatedPacocaMascot mascot() => tester.widget<AnimatedPacocaMascot>(
          find.byKey(const Key('app_lock_pacoca_mascot')),
        );
        expect(mascot().mood, PacocaMood.securityShield);

        for (final d in ['9', '9', '9', '9', '9', '9']) {
          await tester.tap(find.byKey(Key('pin_key_$d')));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(mascot().mood, PacocaMood.calmError);
        expect(mascot().errorSignal, 1);
      },
    );

    testWidgets(
      'HomeScreen displays compact Toca Editorial Paçoca insight strip with falaPacoca',
      (tester) async {
        await tester.pumpWidget(
          GranaPaCaApp(
            preferencesStore: InMemoryPreferencesStore(),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('home_pacoca_insight_card')),
          findsOneWidget,
        );
        final insightText = tester.widget<Text>(
          find.byKey(const Key('home_pacoca_insight_text')),
        );
        expect(insightText.style?.fontFamily, 'Outfit');
        expect(insightText.style?.fontSize, 16);
        expect(insightText.style?.fontWeight, FontWeight.w500);
      },
    );

    testWidgets(
      'ServerAuthScreen shows calmError immediately while login 2FA field is '
      'focused and recovers to securityShield when editing',
      (tester) async {
        final transport = _StubTransport((req) async {
          if (req.uri.path == '/api/v1/server-info') {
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
          }
          if (req.uri.path == '/api/v1/auth/login') {
            return HttpTransportResponse(
              statusCode: 401,
              body: jsonEncode({'message': 'Código 2FA inválido.'}),
            );
          }
          return const HttpTransportResponse(statusCode: 404, body: '{}');
        });

        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          apiClient: GranaPaCaApiClient(transport: transport),
        );

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaLightTheme(),
              home: const ServerAuthScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        AnimatedPacocaMascot readMascot() =>
            tester.widget<AnimatedPacocaMascot>(
              find.byKey(const Key('auth_pacoca_mascot')),
            );

        await _scrollIntoView(
          tester,
          find.byKey(const Key('server_url_field')),
        );
        await tester.enterText(
          find.byKey(const Key('server_url_field')),
          'https://toca.exemplo.ts.net',
        );
        await _scrollIntoView(
          tester,
          find.byKey(const Key('server_validate_button')),
        );
        await tester.tap(find.byKey(const Key('server_validate_button')));
        await tester.pumpAndSettle();

        await _scrollIntoView(
          tester,
          find.byKey(const Key('login_email_field')),
        );
        await tester.enterText(
          find.byKey(const Key('login_email_field')),
          'bia@exemplo.local',
        );
        await _scrollIntoView(
          tester,
          find.byKey(const Key('login_password_field')),
        );
        await tester.enterText(
          find.byKey(const Key('login_password_field')),
          'SenhaForte!2026',
        );
        await _scrollIntoView(
          tester,
          find.byKey(const Key('login_totp_field')),
        );
        await tester.tap(find.byKey(const Key('login_totp_field')));
        await tester.enterText(
          find.byKey(const Key('login_totp_field')),
          '000000',
        );
        await tester.pump();
        expect(readMascot().mood, PacocaMood.securityShield);

        // Submit while login_totp_field stays focused -> calmError immediately!
        await _scrollIntoView(
          tester,
          find.byKey(const Key('login_submit_button')),
        );
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('auth_error_banner')), findsOneWidget);
        expect(readMascot().mood, PacocaMood.calmError);

        // Editing the 2FA code clears the error and restores securityShield.
        await _scrollIntoView(
          tester,
          find.byKey(const Key('login_totp_field')),
        );
        await tester.enterText(
          find.byKey(const Key('login_totp_field')),
          '123456',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('auth_error_banner')), findsNothing);
        expect(readMascot().mood, PacocaMood.securityShield);
        expect(readMascot().securityProgress, closeTo(1.0, 0.01));
      },
    );
  });

  group('TocaLaunchIntroWrapper & PacocaClayArtwork reliability', () {
    testWidgets(
      'PacocaClayArtwork enables gaplessPlayback and renders 3D Clay asset directly without legacy 2D fallback',
      (tester) async {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();

        await tester.pumpWidget(
          MaterialApp(
            theme: granaDarkTheme(),
            home: const Scaffold(
              body: Center(
                child: PacocaClayArtwork(
                  size: 94,
                  pose: PacocaClayPose.welcome,
                  fallbackMood: PacocaMood.welcome,
                ),
              ),
            ),
          ),
        );

        final image = tester.widget<Image>(find.byType(Image));
        expect(image.gaplessPlayback, isTrue);
        final provider = image.image as AssetImage;
        expect(provider.assetName, 'assets/clay/pacoca_clay.png');
        expect(find.byType(AnimatedPacocaMascot), findsNothing);
      },
    );

    testWidgets(
      'TocaLaunchIntroWrapper never renders an empty orb, runs unhurriedly, and unmounts on settle',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: granaDarkTheme(),
            home: const TocaLaunchIntroWrapper(
              enabled: true,
              child: Scaffold(body: Center(child: Text('Home pronto'))),
            ),
          ),
        );

        // Child is mounted from frame 0 while the intro overlay is active.
        expect(find.text('Home pronto'), findsOneWidget);
        expect(find.byKey(const Key('toca_launch_intro_overlay')), findsOneWidget);

        // Advance past the preload safety cap into the active choreography.
        await tester.pump(const Duration(milliseconds: 2700));
        await tester.pump(const Duration(milliseconds: 900));

        // Intro is still playing calmly around mid-flight and renders Paçoca
        // (either preloaded RawImage or PacocaClayArtwork with vector fallback).
        expect(find.byKey(const Key('toca_launch_intro_overlay')), findsOneWidget);
        expect(find.text('trazendo sua grana pra cá'), findsOneWidget);
        final hasMascot =
            find.byType(RawImage).evaluate().isNotEmpty ||
            find.byType(PacocaClayArtwork).evaluate().isNotEmpty;
        expect(hasMascot, isTrue);

        // Settles cleanly and unmounts overlay once finished.
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('toca_launch_intro_overlay')), findsNothing);
        expect(find.text('Home pronto'), findsOneWidget);
      },
    );

    testWidgets(
      'TocaLaunchIntroWrapper is non-skippable on tap and honors OS disableAnimations',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: granaDarkTheme(),
            home: const TocaLaunchIntroWrapper(
              enabled: true,
              child: Scaffold(body: Center(child: Text('Home pronto'))),
            ),
          ),
        );

        expect(find.byKey(const Key('toca_launch_intro_overlay')), findsOneWidget);
        expect(find.text('Toque para pular'), findsNothing);
        // Tapping during the intro must not dismiss it prematurely.
        await tester.tap(
          find.byKey(const Key('toca_launch_intro_overlay')),
          warnIfMissed: false,
        );
        await tester.pump();
        expect(find.byKey(const Key('toca_launch_intro_overlay')), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('toca_launch_intro_overlay')), findsNothing);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              theme: granaDarkTheme(),
              home: const TocaLaunchIntroWrapper(
                enabled: true,
                child: Scaffold(body: Center(child: Text('Sem animação'))),
              ),
            ),
          ),
        );
        expect(find.byKey(const Key('toca_launch_intro_overlay')), findsNothing);
        expect(find.text('Sem animação'), findsOneWidget);
      },
    );

    testWidgets(
      'Settings layout customization toggles icon-only dock, ambient glow, and reduceAnimations (keeping launch intro active) and persists',
      (tester) async {
        tester.view.physicalSize = const Size(412, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = InMemoryPreferencesStore(themeMode: ThemeMode.dark);
        await tester.pumpWidget(GranaPaCaApp(preferencesStore: store));
        await tester.pumpAndSettle();

        final navBar = find.byType(NavigationBar);
        expect(
          find.descendant(of: navBar, matching: find.text('Ajustes')),
          findsOneWidget,
        );

        // Open Settings tab via dock.
        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Ajustes')),
        );
        await tester.pumpAndSettle();

        // Brand-locked options must not exist.
        expect(find.text('Cor de destaque'), findsNothing);
        expect(find.text('Paçoca no cartão de saldo'), findsNothing);
        expect(find.text('Animação de abertura'), findsNothing);

        // 1. Enable icon-only navigation dock -> text labels disappear cleanly.
        await _scrollIntoView(
          tester,
          find.byKey(const Key('settings_dock_compact_icons_switch')),
        );
        await tester.tap(
          find.byKey(const Key('settings_dock_compact_icons_switch')),
        );
        await tester.pumpAndSettle();
        expect(store.readDockCompactIcons(), isTrue);
        expect(
          find.descendant(of: navBar, matching: find.text('Início')),
          findsNothing,
        );
        expect(
          find.descendant(of: navBar, matching: find.text('Ajustes')),
          findsNothing,
        );

        // 2. Toggle Ambient Glow off.
        await _scrollIntoView(
          tester,
          find.byKey(const Key('settings_ambient_glow_switch')),
        );
        await tester.tap(find.byKey(const Key('settings_ambient_glow_switch')));
        await tester.pumpAndSettle();
        expect(store.readAmbientGlowEnabled(), isFalse);

        // 3. Toggle Desativar animações on -> disables in-app MediaQuery animations.
        await _scrollIntoView(
          tester,
          find.byKey(const Key('settings_reduce_animations_switch')),
        );
        await tester.tap(
          find.byKey(const Key('settings_reduce_animations_switch')),
        );
        await tester.pumpAndSettle();
        expect(store.readReduceAnimations(), isTrue);
        final settingsElement = tester.element(
          find.byKey(const Key('settings_reduce_animations_switch')),
        );
        expect(MediaQuery.disableAnimationsOf(settingsElement), isTrue);

        // 4. Cold restart with reduceAnimations=true -> launch intro STILL plays,
        // while in-app animations stay disabled and icon-only dock persists!
        await tester.pumpWidget(
          GranaPaCaApp(
            key: const ValueKey('restarted'),
            preferencesStore: store,
          ),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('toca_launch_intro_overlay')),
          findsOneWidget,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('toca_launch_intro_overlay')), findsNothing);
        expect(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Início'),
          ),
          findsNothing,
        );
        final homeElement = tester.element(find.text('Saldo do mês'));
        expect(MediaQuery.disableAnimationsOf(homeElement), isTrue);
      },
    );

    testWidgets(
      'Immersive OnboardingScreen renders all 9 steps cleanly at 390x844 with live rule unlock feedback and zero overflow',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(themeMode: ThemeMode.dark),
        );
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaDarkTheme(),
              home: const OnboardingScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Step 1: Welcome hero with free-standing unified 3D Paçoca + "Vamos lá"
        expect(find.byKey(const Key('onboarding_pacoca_mascot')), findsOneWidget);
        expect(find.text('Boas-vindas ao GranaPaCá'), findsOneWidget);
        expect(find.text('Vamos lá'), findsOneWidget);
        await _scrollIntoView(
          tester,
          find.byKey(const Key('onboarding_mode_self_hosted')),
        );
        await tester.tap(find.byKey(const Key('onboarding_mode_self_hosted')));
        await tester.pumpAndSettle();
        expect(find.text('Etapa 1 de 9'), findsOneWidget);
        await tester.tap(find.byKey(const Key('onboarding_continue_button')));
        await tester.pumpAndSettle();

        // Step 2: Server with free-standing Paçoca + speech bubble
        expect(find.byKey(const Key('onboarding_pacoca_mascot')), findsOneWidget);
        expect(find.text('https://demo.granapaca.local'), findsOneWidget);
        await tester.tap(find.byKey(const Key('onboarding_continue_button')));
        await tester.pumpAndSettle();

        // Step 3: Login with cover_eyes Paçoca
        expect(find.byKey(const Key('onboarding_pacoca_mascot')), findsOneWidget);
        await tester.tap(find.byKey(const Key('onboarding_continue_button')));
        await tester.pumpAndSettle();

        // Step 4: 2FA shield Paçoca + 6 glowing code boxes
        expect(find.byKey(const Key('onboarding_pacoca_mascot')), findsOneWidget);
        expect(find.text('123 456'), findsOneWidget);
        await tester.tap(find.byKey(const Key('onboarding_continue_button')));
        await tester.pumpAndSettle();

        // Step 5: Work & study spending -> spacious full-canvas choices (no
        // mascot crowding the top!) + live rule unlock pill!
        expect(find.byKey(const Key('onboarding_pacoca_mascot')), findsNothing);
        expect(
          find.text('Quais gastos entram na sua rotina de trabalho ou estudo?'),
          findsOneWidget,
        );
        await tester.tap(find.text('Home office / trabalho no computador'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('2 regra(s) inteligente(s) pronta(s)'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('onboarding_continue_button')));
        await tester.pumpAndSettle();

        // Step 6: Home routine (spacious choices, no mascot crowding top)
        expect(find.byKey(const Key('onboarding_pacoca_mascot')), findsNothing);
        expect(
          find.text('O que pesa todo mês na rotina da sua casa?'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('onboarding_skip_button')));
        await tester.pumpAndSettle();

        // Step 7: Transport spending -> select ownVehicle, then tap "Não gasto
        // com transporte" to verify mutual exclusion & flexible rule!
        expect(find.byKey(const Key('onboarding_pacoca_mascot')), findsNothing);
        expect(
          find.text('Como você gasta com transporte no mês?'),
          findsOneWidget,
        );
        await tester.tap(find.text('Combustível / veículo próprio'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('3 regra(s) inteligente(s) pronta(s)'),
          findsOneWidget,
        );
        await _scrollIntoView(tester, find.text('Não gasto com transporte'));
        await tester.tap(find.text('Não gasto com transporte'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('3 regra(s) inteligente(s) pronta(s)'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('onboarding_continue_button')));
        await tester.pumpAndSettle();

        // Step 8: Review rules (2 home office + 1 no-transport flexible rideshare)
        expect(find.text('Revisão das regras'), findsOneWidget);
        expect(find.text('3 de 3 ativa(s)'), findsOneWidget);
        await tester.tap(find.byKey(const Key('onboarding_apply_rules')));
        await tester.pumpAndSettle();

        // Step 9: Connect banks finale with celebrating 3D Paçoca!
        expect(find.byKey(const Key('onboarding_pacoca_mascot')), findsOneWidget);
        expect(find.text('Banco Aurora'), findsOneWidget);
        expect(find.text('Banco Siriema'), findsOneWidget);
      },
    );

    testWidgets(
      'AnimatedPacocaMascot renders bundled 3D Clay poses for every PacocaMood',
      (tester) async {
        final expectedAssets = <PacocaMood, String>{
          PacocaMood.welcome: 'assets/clay/pacoca_clay.png',
          PacocaMood.trackingInput: 'assets/clay/pacoca_thinking.png',
          PacocaMood.coveringEyes: 'assets/clay/pacoca_cover_eyes.png',
          PacocaMood.peekingPassword: 'assets/clay/pacoca_peek.png',
          PacocaMood.securityShield: 'assets/clay/pacoca_shield.png',
          PacocaMood.calmError: 'assets/clay/pacoca_thinking.png',
          PacocaMood.celebrating: 'assets/clay/pacoca_celebrate.png',
          PacocaMood.portrait: 'assets/clay/pacoca_clay.png',
        };

        for (final entry in expectedAssets.entries) {
          await tester.pumpWidget(
            MaterialApp(
              theme: granaDarkTheme(),
              home: Scaffold(
                body: Center(
                  child: AnimatedPacocaMascot(
                    mood: entry.key,
                    size: 96,
                    securityProgress: 0.75,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final image = tester.widget<Image>(find.byType(Image));
          final provider = image.image as AssetImage;
          expect(provider.assetName, entry.value);
        }
      },
    );

    testWidgets(
      'Dragging Floating Paçoca morphs the dock "+" into "×" with magnetic focus blur and offers Undo',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = InMemoryPreferencesStore(
          themeMode: ThemeMode.dark,
          floatingPacocaEnabled: true,
        );
        await tester.pumpWidget(GranaPaCaApp(preferencesStore: store));
        await tester.pumpAndSettle();

        final orbFinder = find.byKey(const Key('floating_pacoca_button'));
        final rotFinder = find.byKey(const Key('dock_center_plus_rotation'));
        final blurFinder = find.byKey(const Key('pacoca_magnetic_blur_layer'));
        expect(orbFinder, findsOneWidget);
        expect(rotFinder, findsOneWidget);
        expect(blurFinder, findsOneWidget);

        // Idle state: dock center icon is "+" (0.0 turns) and background blur is off
        expect(tester.widget<AnimatedRotation>(rotFinder).turns, 0.0);
        expect(tester.widget<ImageFiltered>(blurFinder).enabled, isFalse);

        final startCenter = tester.getCenter(orbFinder);
        final gesture = await tester.startGesture(startCenter);
        // Cross pan touch slop -> dock "+" morphs 45° (0.125 turns) into "×" with no caption pill
        await gesture.moveBy(const Offset(-28, 0));
        await tester.pump(const Duration(milliseconds: 260));
        expect(
          tester.widget<AnimatedRotation>(rotFinder).turns,
          closeTo(0.125, 0.0001),
        );
        expect(find.text('Arraste até o × para desativar'), findsNothing);
        expect(tester.widget<ImageFiltered>(blurFinder).enabled, isFalse);

        // Drag onto the morphed dock "+" -> "×" orb -> magnetic blur activates cleanly
        final dismissTarget = tester.getCenter(
          find.byKey(const Key('floating_pacoca_dismiss_zone')),
        );
        expect(
          dismissTarget,
          tester.getCenter(find.byKey(const Key('quick_actions_button'))),
        );
        await gesture.moveTo(dismissTarget);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.text('Solte para desativar'), findsNothing);
        expect(tester.widget<ImageFiltered>(blurFinder).enabled, isTrue);

        await gesture.up();
        await tester.pumpAndSettle();

        expect(store.readFloatingPacocaEnabled(), isFalse);
        expect(find.byKey(const Key('floating_pacoca_button')), findsNothing);
        expect(find.text('Desfazer'), findsOneWidget);
        // After drop, dock center icon returns to "+" (0.0 turns) and blur turns off
        expect(tester.widget<AnimatedRotation>(rotFinder).turns, 0.0);
        expect(tester.widget<ImageFiltered>(blurFinder).enabled, isFalse);
      },
    );

    testWidgets(
      'Outflow transactions render in semantic red matching green inflows',
      (tester) async {
        expect(GranaTokens.dark.outflow, const Color(0xFFF87171));
        expect(GranaTokens.light.outflow, const Color(0xFFDC2626));
        expect(
          GranaTokens.dark.colorForTransactionAmount(
            kind: TxKind.expense,
            amountCents: -3401,
            scheme: granaDarkColorScheme,
          ),
          GranaTokens.dark.outflow,
        );
        expect(
          GranaTokens.dark.colorForTransactionAmount(
            kind: TxKind.income,
            amountCents: 120000,
            scheme: granaDarkColorScheme,
          ),
          GranaTokens.dark.mata,
        );
        expect(
          GranaTokens.light.colorForTransactionAmount(
            kind: TxKind.billPayment,
            amountCents: -14489,
            scheme: granaLightColorScheme,
          ),
          GranaTokens.light.outflow,
        );
      },
    );

    testWidgets(
      'AlertsScreen filters unread/read alerts, marks all read, and shows cozy empty state',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(themeMode: ThemeMode.dark),
        );
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaDarkTheme(),
              home: const AlertsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Alertas e notificações'), findsOneWidget);
        expect(find.text('2 aviso(s) aguardando você'), findsOneWidget);

        // Tap "Ler tudo" -> clears all unread alerts cleanly!
        await tester.tap(find.byKey(const Key('alerts_mark_all_read')));
        await tester.pumpAndSettle();
        expect(find.text('Tudo em dia por aqui'), findsOneWidget);

        // Filter to "Não lidos" -> cozy empty state + custom rules below
        await tester.tap(find.byKey(const Key('alerts_filter_unread')));
        await tester.pumpAndSettle();
        expect(find.text('Nenhum aviso não lido'), findsOneWidget);
        await _scrollIntoView(
          tester,
          find.text('ALERTAS PERSONALIZADOS ATIVOS'),
        );
        expect(find.text('ALERTAS PERSONALIZADOS ATIVOS'), findsOneWidget);
      },
    );

    test(
      'Smart 3D Clay icon resolvers map TxKinds, merchants, and future goals cleanly',
      () {
        Transaction tx(
          String desc,
          TxKind kind, [
          SpendingCategory? cat,
        ]) => Transaction(
          id: 1,
          accountId: 'aurora-cc',
          date: DateTime(2026, 3, 28),
          description: desc,
          amountCents: -1000,
          kind: kind,
          category: cat,
        );

        expect(
          clayAssetForTransaction(tx('Salário', TxKind.income)),
          'assets/clay/clay_income.png',
        );
        expect(
          clayAssetForTransaction(tx('Pix para Siriema', TxKind.ownTransfer)),
          'assets/clay/clay_transfer.png',
        );
        expect(
          clayAssetForTransaction(
            tx('Pagamento da fatura', TxKind.billPayment),
          ),
          'assets/clay/clay_credit_card.png',
        );
        expect(
          clayAssetForTransaction(tx('Saque', TxKind.cashWithdrawal)),
          'assets/clay/clay_cash.png',
        );
        expect(
          clayAssetForTransaction(tx('Aplicação CDB', TxKind.investment)),
          'assets/clay/clay_investment.png',
        );
        expect(
          clayAssetForTransaction(
            tx('Posto Estrada Real', TxKind.expense, SpendingCategory.transport),
          ),
          'assets/clay/clay_fuel.png',
        );
        expect(
          clayAssetForTransaction(
            tx('Corrida de app', TxKind.expense, SpendingCategory.transport),
          ),
          'assets/clay/clay_rideshare.png',
        );
        expect(
          clayAssetForTransaction(
            tx('Academia Movimento', TxKind.expense, SpendingCategory.health),
          ),
          'assets/clay/clay_gym.png',
        );
        expect(
          clayAssetForTransaction(
            tx('Notebook Loja Byte', TxKind.expense, SpendingCategory.shopping),
          ),
          'assets/clay/clay_laptop.png',
        );
        expect(
          clayAssetForTransaction(
            tx('Supermercado Bom Preço', TxKind.expense, SpendingCategory.food),
          ),
          'assets/clay/clay_grocery.png',
        );
        expect(
          clayAssetForGoalName('Viagem nas férias'),
          'assets/clay/clay_travel.png',
        );
        expect(
          clayAssetForGoalName('Reserva de emergência'),
          'assets/clay/clay_piggy_bank.png',
        );
      },
    );
  });
}

Future<ui.Image> _renderMonogramImage(
  int size,
  GranaPacaMonogramPainter painter,
) async {
  // Supersample small icons (< 128px) at 4x for crisp anti-aliased edges while
  // keeping fullBleedOpaque 100% alpha=255 on every pixel.
  final factor = size < 128 ? 4 : 1;
  final hiSize = size * factor;

  final hiRecorder = ui.PictureRecorder();
  final hiCanvas = Canvas(hiRecorder);
  painter.paint(hiCanvas, Size(hiSize.toDouble(), hiSize.toDouble()));
  final hiPicture = hiRecorder.endRecording();
  final hiImage = await hiPicture.toImage(hiSize, hiSize);
  hiPicture.dispose();

  if (factor == 1) {
    return hiImage;
  }

  final outRecorder = ui.PictureRecorder();
  final outCanvas = Canvas(outRecorder);
  if (painter.shape == GranaPacaIconShape.fullBleedOpaque) {
    outCanvas.drawRect(
      Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
      Paint()
        ..color = painter.gradientBottomLeft
        ..isAntiAlias = false,
    );
  }
  outCanvas.drawImageRect(
    hiImage,
    Rect.fromLTWH(0, 0, hiSize.toDouble(), hiSize.toDouble()),
    Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    Paint()
      ..filterQuality = FilterQuality.medium
      ..isAntiAlias = painter.shape != GranaPacaIconShape.fullBleedOpaque,
  );
  final outPicture = outRecorder.endRecording();
  final outImage = await outPicture.toImage(size, size);
  outPicture.dispose();
  hiImage.dispose();
  return outImage;
}

Future<Uint8List> _rasterizeMonogramRgba(
  int size,
  GranaPacaMonogramPainter painter,
) async {
  final image = await _renderMonogramImage(size, painter);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  image.dispose();
  return data!.buffer.asUint8List();
}

Future<Uint8List> _rasterizeMonogramPng(
  int size,
  GranaPacaMonogramPainter painter, {
  bool verifyFullOpaque = false,
}) async {
  final image = await _renderMonogramImage(size, painter);
  if (verifyFullOpaque) {
    final raw = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    final bytes = raw!.buffer.asUint8List();
    for (var i = 3; i < bytes.length; i += 4) {
      if (bytes[i] != 255) {
        image.dispose();
        throw StateError('Expected 100% opaque pixel at byte $i, got ${bytes[i]}');
      }
    }
  }
  final pngData = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return pngData!.buffer.asUint8List();
}

Uint8List _encodeBmpDibFrameForIco(int size, Uint8List straightRgba) {
  final xorLength = size * size * 4;
  final andRowStride = ((size + 31) ~/ 32) * 4;
  final andLength = andRowStride * size;
  final total = 40 + xorLength + andLength;
  final out = Uint8List(total);
  final bd = ByteData.sublistView(out);

  // BITMAPINFOHEADER (40 bytes)
  bd.setUint32(0, 40, Endian.little);
  bd.setInt32(4, size, Endian.little);
  bd.setInt32(8, size * 2, Endian.little); // XOR + AND height
  bd.setUint16(12, 1, Endian.little); // planes
  bd.setUint16(14, 32, Endian.little); // 32-bit BGRA
  bd.setUint32(16, 0, Endian.little); // BI_RGB
  bd.setUint32(20, xorLength + andLength, Endian.little);

  var dst = 40;
  final andOffset = 40 + xorLength;
  for (var row = 0; row < size; row++) {
    final srcY = size - 1 - row;
    final andRowStart = andOffset + row * andRowStride;
    for (var x = 0; x < size; x++) {
      final srcIdx = (srcY * size + x) * 4;
      final r = straightRgba[srcIdx];
      final g = straightRgba[srcIdx + 1];
      final b = straightRgba[srcIdx + 2];
      final a = straightRgba[srcIdx + 3];
      out[dst++] = b;
      out[dst++] = g;
      out[dst++] = r;
      out[dst++] = a;
      if (a == 0) {
        out[andRowStart + (x >> 3)] |= 1 << (7 - (x & 7));
      }
    }
  }
  return out;
}

Uint8List _packWindowsIco(List<(int, Uint8List)> frames) {
  final count = frames.length;
  final headerBytes = 6 + count * 16;
  var totalBytes = headerBytes;
  for (final (_, payload) in frames) {
    totalBytes += payload.length;
  }

  final out = Uint8List(totalBytes);
  final bd = ByteData.sublistView(out);
  bd.setUint16(0, 0, Endian.little);
  bd.setUint16(2, 1, Endian.little); // ICO type
  bd.setUint16(4, count, Endian.little);

  var offset = headerBytes;
  for (var i = 0; i < count; i++) {
    final (size, payload) = frames[i];
    final entry = 6 + i * 16;
    out[entry] = size >= 256 ? 0 : size;
    out[entry + 1] = size >= 256 ? 0 : size;
    out[entry + 2] = 0;
    out[entry + 3] = 0;
    bd.setUint16(entry + 4, 1, Endian.little);
    bd.setUint16(entry + 6, 32, Endian.little);
    bd.setUint32(entry + 8, payload.length, Endian.little);
    bd.setUint32(entry + 12, offset, Endian.little);
    out.setRange(offset, offset + payload.length, payload);
    offset += payload.length;
  }
  return out;
}

Future<void> _regenerateAllPlatformIcons() async {
  final appRoot = File('pubspec.yaml').existsSync()
      ? Directory.current
      : Directory('app');

  Future<void> writeIcon(
    String relativePath,
    int size,
    GranaPacaMonogramPainter painter, {
    bool verifyFullOpaque = false,
  }) async {
    final bytes = await _rasterizeMonogramPng(
      size,
      painter,
      verifyFullOpaque: verifyFullOpaque,
    );
    final file = File('${appRoot.path}/$relativePath');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes, flush: true);

    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, size, reason: relativePath);
    expect(frame.image.height, size, reason: relativePath);
    frame.image.dispose();
  }

  // 1. Web (5 files)
  const webSquircle = GranaPacaMonogramPainter(
    shape: GranaPacaIconShape.squircle,
  );
  const webMaskable = GranaPacaMonogramPainter(
    shape: GranaPacaIconShape.fullBleedOpaque,
    monogramScale: 0.80,
  );
  await writeIcon('web/favicon.png', 32, webSquircle);
  await writeIcon('web/icons/Icon-192.png', 192, webSquircle);
  await writeIcon('web/icons/Icon-512.png', 512, webSquircle);
  await writeIcon(
    'web/icons/Icon-maskable-192.png',
    192,
    webMaskable,
    verifyFullOpaque: true,
  );
  await writeIcon(
    'web/icons/Icon-maskable-512.png',
    512,
    webMaskable,
    verifyFullOpaque: true,
  );

  // 2. Android launcher mipmaps (5 files)
  const androidPainter = GranaPacaMonogramPainter(
    shape: GranaPacaIconShape.paddedSquircle,
    insetFraction: 0.06,
  );
  const androidTargets = <(String, int)>[
    ('android/app/src/main/res/mipmap-mdpi/ic_launcher.png', 48),
    ('android/app/src/main/res/mipmap-hdpi/ic_launcher.png', 72),
    ('android/app/src/main/res/mipmap-xhdpi/ic_launcher.png', 96),
    ('android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png', 144),
    ('android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png', 192),
  ];
  for (final (rel, px) in androidTargets) {
    await writeIcon(rel, px, androidPainter);
  }

  // 3. iOS AppIcon.appiconset (15 files, 100% opaque full-bleed)
  const iosPainter = GranaPacaMonogramPainter(
    shape: GranaPacaIconShape.fullBleedOpaque,
  );
  const iosTargets = <(String, int)>[
    ('Icon-App-20x20@1x.png', 20),
    ('Icon-App-20x20@2x.png', 40),
    ('Icon-App-20x20@3x.png', 60),
    ('Icon-App-29x29@1x.png', 29),
    ('Icon-App-29x29@2x.png', 58),
    ('Icon-App-29x29@3x.png', 87),
    ('Icon-App-40x40@1x.png', 40),
    ('Icon-App-40x40@2x.png', 80),
    ('Icon-App-40x40@3x.png', 120),
    ('Icon-App-60x60@2x.png', 120),
    ('Icon-App-60x60@3x.png', 180),
    ('Icon-App-76x76@1x.png', 76),
    ('Icon-App-76x76@2x.png', 152),
    ('Icon-App-83.5x83.5@2x.png', 167),
    ('Icon-App-1024x1024@1x.png', 1024),
  ];
  for (final (name, px) in iosTargets) {
    await writeIcon(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/$name',
      px,
      iosPainter,
      verifyFullOpaque: true,
    );
  }

  // 4. macOS AppIcon.appiconset (7 files, HIG padded squircle)
  const macosPainter = GranaPacaMonogramPainter(
    shape: GranaPacaIconShape.paddedSquircle,
    insetFraction: 0.095,
  );
  for (final px in [16, 32, 64, 128, 256, 512, 1024]) {
    await writeIcon(
      'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$px.png',
      px,
      macosPainter,
    );
  }

  // 5. Windows multi-frame ICO (16, 32, 48, 64 DIB + 256 PNG)
  const winPainter = GranaPacaMonogramPainter(
    shape: GranaPacaIconShape.squircle,
  );
  final icoFrames = <(int, Uint8List)>[];
  for (final px in [16, 32, 48, 64]) {
    final rgba = await _rasterizeMonogramRgba(px, winPainter);
    icoFrames.add((px, _encodeBmpDibFrameForIco(px, rgba)));
  }
  final png256 = await _rasterizeMonogramPng(256, winPainter);
  icoFrames.add((256, png256));
  final icoBytes = _packWindowsIco(icoFrames);
  final icoFile = File('${appRoot.path}/windows/runner/resources/app_icon.ico');
  icoFile.writeAsBytesSync(icoBytes, flush: true);
  expect(icoBytes.length, greaterThan(4096));
}

Future<void> _loadRealBrandFonts() async {
  const fontMap = <String, List<String>>{
    'Outfit': [
      'assets/fonts/Outfit-Medium.ttf',
      'assets/fonts/Outfit-SemiBold.ttf',
      'assets/fonts/Outfit-Bold.ttf',
      'assets/fonts/Outfit-ExtraBold.ttf',
    ],
    'Nunito Sans': [
      'assets/fonts/NunitoSans-Regular.ttf',
      'assets/fonts/NunitoSans-Medium.ttf',
      'assets/fonts/NunitoSans-SemiBold.ttf',
      'assets/fonts/NunitoSans-Bold.ttf',
    ],
  };

  for (final entry in fontMap.entries) {
    final loader = FontLoader(entry.key);
    for (final asset in entry.value) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
  }
}

Future<void> _captureRepaintPng(
  WidgetTester tester,
  GlobalKey boundaryKey,
  File outFile, {
  double pixelRatio = 2.0,
}) async {
  await tester.pumpAndSettle();
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await tester.runAsync(
    () => boundary.toImage(pixelRatio: pixelRatio),
  );
  final byteData = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  image!.dispose();
  outFile.parent.createSync(recursive: true);
  outFile.writeAsBytesSync(byteData!.buffer.asUint8List(), flush: true);
}

Future<void> _captureBrandEvidenceSheets(
  WidgetTester tester,
  Directory outDir,
) async {
  await tester.runAsync(_loadRealBrandFonts);

  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  // Sheet 1: Full Option 1 Showcase (Dark Hero matching reference + Standalone Dark/Light Cards + Light Full Lockup)
  final key1 = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: granaDarkTheme(),
      home: Scaffold(
        backgroundColor: const Color(0xFF14110F),
        body: RepaintBoundary(
          key: key1,
          child: Container(
            width: 1280,
            height: 900,
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.0, -0.05),
                radius: 0.72,
                colors: [Color(0xFF3E2215), Color(0xFF14110F)],
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 64, vertical: 48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Hero horizontal lockup (scaled 2.8x for crisp visual comparison with reference)
                Expanded(
                  child: Center(
                    child: Transform.scale(
                      scale: 2.8,
                      child: const GranaPacaLogo(),
                    ),
                  ),
                ),
                // Standalone Dark & Light icon cards + Light surface lockup card
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 210,
                      height: 210,
                      decoration: BoxDecoration(
                        color: const Color(0xFF171412),
                        borderRadius: BorderRadius.circular(32),
                        border: Border.all(
                          color: const Color(0xFF2D2723),
                          width: 2,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: const RestingPacaMark(size: 126),
                    ),
                    const SizedBox(width: 36),
                    Container(
                      width: 210,
                      height: 210,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAF8F5),
                        borderRadius: BorderRadius.circular(32),
                      ),
                      alignment: Alignment.center,
                      child: const RestingPacaMark(size: 126),
                    ),
                    const SizedBox(width: 36),
                    Theme(
                      data: granaLightTheme(),
                      child: Container(
                        height: 210,
                        padding: const EdgeInsets.symmetric(horizontal: 40),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFAF8F5),
                          borderRadius: BorderRadius.circular(32),
                        ),
                        alignment: Alignment.center,
                        child: Transform.scale(
                          scale: 1.25,
                          child: const GranaPacaLogo(showTagline: true),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await _captureRepaintPng(
    tester,
    key1,
    File('${outDir.path}/01_logo_full_dark_and_light.png'),
  );

  // Sheet 2: Compact AppBar in Light & Dark + Tagline + TextScaler 2.0x (390px)
  final key2 = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: granaDarkTheme(),
      home: Scaffold(
        backgroundColor: const Color(0xFF0E0D0F),
        body: RepaintBoundary(
          key: key2,
          child: Container(
            width: 1280,
            height: 900,
            color: const Color(0xFF14110F),
            padding: const EdgeInsets.all(40),
            child: Row(
              children: [
                Expanded(
                  child: _AppBarPreviewColumn(
                    label: 'Dark Theme — AppBar Compact & 2.0x TextScaler',
                    theme: granaDarkTheme(),
                  ),
                ),
                const SizedBox(width: 32),
                Expanded(
                  child: _AppBarPreviewColumn(
                    label: 'Light Theme — AppBar Compact & 2.0x TextScaler',
                    theme: granaLightTheme(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await _captureRepaintPng(
    tester,
    key2,
    File('${outDir.path}/02_logo_compact_appbar_light_dark.png'),
  );

  // Sheet 3: Multi-platform icon shapes preview (Web, Maskable 80%, iOS Opaque, Android, macOS, Favicon)
  final key3 = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: granaDarkTheme(),
      home: Scaffold(
        backgroundColor: const Color(0xFF14110F),
        body: RepaintBoundary(
          key: key3,
          child: Container(
            width: 1280,
            height: 900,
            color: const Color(0xFF14110F),
            padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'GranaPaCá — Matriz de Ícones Multiplataforma (Opção 1: Monograma G + Paca)',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFFAF8F5),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Squircle UI/Web · PWA Maskable (safe-zone 80%) · iOS 1024 Opaque (alpha=255) · Android Launcher · macOS HIG · Favicon 32',
                  style: TextStyle(
                    fontFamily: 'Nunito Sans',
                    fontSize: 15,
                    color: Color(0xFFC4B8AE),
                  ),
                ),
                const SizedBox(height: 36),
                Expanded(
                  child: GridView.count(
                    crossAxisCount: 3,
                    mainAxisSpacing: 24,
                    crossAxisSpacing: 24,
                    childAspectRatio: 1.15,
                    physics: const NeverScrollableScrollPhysics(),
                    children: const [
                      _IconSpecTile(
                        title: 'Web / Windows Squircle (512px)',
                        subtitle: 'rx = 23.5% · #F25C19 -> #A84C19',
                        painter: GranaPacaMonogramPainter(
                          shape: GranaPacaIconShape.squircle,
                        ),
                      ),
                      _IconSpecTile(
                        title: 'Web PWA Maskable (512px)',
                        subtitle: 'Full-bleed opaque · safe-zone 80%',
                        painter: GranaPacaMonogramPainter(
                          shape: GranaPacaIconShape.fullBleedOpaque,
                          monogramScale: 0.80,
                        ),
                        showMaskableGuide: true,
                      ),
                      _IconSpecTile(
                        title: 'iOS AppIcon (1024px)',
                        subtitle: '100% opaque square (alpha = 255)',
                        painter: GranaPacaMonogramPainter(
                          shape: GranaPacaIconShape.fullBleedOpaque,
                        ),
                      ),
                      _IconSpecTile(
                        title: 'Android ic_launcher (192px)',
                        subtitle: 'Padded squircle (6% inset)',
                        painter: GranaPacaMonogramPainter(
                          shape: GranaPacaIconShape.paddedSquircle,
                          insetFraction: 0.06,
                        ),
                      ),
                      _IconSpecTile(
                        title: 'macOS AppIcon (1024px)',
                        subtitle: 'HIG padded squircle (9.5% inset)',
                        painter: GranaPacaMonogramPainter(
                          shape: GranaPacaIconShape.paddedSquircle,
                          insetFraction: 0.095,
                        ),
                      ),
                      _IconSpecTile(
                        title: 'Favicon 32x32 & 16x16',
                        subtitle: 'Legibilidade em tamanho reduzido',
                        painter: GranaPacaMonogramPainter(
                          shape: GranaPacaIconShape.squircle,
                        ),
                        previewSize: 48,
                        showTiny16: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await _captureRepaintPng(
    tester,
    key3,
    File('${outDir.path}/03_platform_icons_preview.png'),
  );
}

class _AppBarPreviewColumn extends StatelessWidget {
  const _AppBarPreviewColumn({required this.label, required this.theme});

  final String label;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final scheme = theme.colorScheme;
    return Theme(
      data: theme,
      child: Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
            // 1. Standard 390px AppBar with compact: true
            Center(
              child: Container(
                width: 390,
                height: 64,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: GranaPacaLogo(compact: true),
                      ),
                    ),
                    Text(
                      'Ativa',
                      style: TextStyle(
                        fontFamily: 'Nunito Sans',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // 2. Full lockup with tagline
            const Center(child: GranaPacaLogo(showTagline: true)),
            // 3. Narrow 390px AppBar under TextScaler 2.0x accessibility stress
            Center(
              child: MediaQuery(
                data: const MediaQueryData(
                  textScaler: TextScaler.linear(2.0),
                ),
                child: Container(
                  width: 390,
                  height: 76,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: GranaPacaLogo(compact: true),
                        ),
                      ),
                      Text(
                        '2.0x',
                        style: TextStyle(
                          fontFamily: 'Nunito Sans',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconSpecTile extends StatelessWidget {
  const _IconSpecTile({
    required this.title,
    required this.subtitle,
    required this.painter,
    this.showMaskableGuide = false,
    this.previewSize = 164,
    this.showTiny16 = false,
  });

  final String title;
  final String subtitle;
  final GranaPacaMonogramPainter painter;
  final bool showMaskableGuide;
  final double previewSize;
  final bool showTiny16;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1D1917),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF332B27)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: previewSize,
                    height: previewSize,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Checkerboard subtle frame to show transparency vs opaque corners
                        Container(
                          width: previewSize,
                          height: previewSize,
                          decoration: BoxDecoration(
                            color: const Color(0xFF2A2421),
                            border: Border.all(
                              color: const Color(0xFF473D38),
                              width: 1,
                            ),
                          ),
                        ),
                        CustomPaint(
                          size: Size(previewSize, previewSize),
                          painter: painter,
                        ),
                        if (showMaskableGuide)
                          Container(
                            width: previewSize * 0.80,
                            height: previewSize * 0.80,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xCCFFFFFF),
                                width: 1.5,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (showTiny16) ...[
                    const SizedBox(width: 20),
                    CustomPaint(
                      size: const Size(32, 32),
                      painter: painter,
                    ),
                    const SizedBox(width: 16),
                    CustomPaint(
                      size: const Size(16, 16),
                      painter: painter,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFFFAF8F5),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(
              fontFamily: 'Nunito Sans',
              fontSize: 12.5,
              color: Color(0xFFB8ACA2),
            ),
          ),
        ],
      ),
    );
  }
}
