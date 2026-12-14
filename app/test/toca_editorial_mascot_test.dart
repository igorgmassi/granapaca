import 'dart:convert';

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
  group('Toca Editorial theme tokens & Option B brand mark', () {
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
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: Column(
                children: [
                  GranaPacaLogo(showTagline: true),
                  RestingPacaMark(size: 56),
                  EditorialStepDots(total: 5, currentIndex: 2),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(GranaPacaLogo), findsOneWidget);
        expect(find.byType(RestingPacaMark), findsOneWidget);
        expect(find.byType(EditorialStepDots), findsOneWidget);
      }
    });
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
