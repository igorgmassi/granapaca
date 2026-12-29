import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/screens/app_lock_screen.dart';
import 'package:granapaca/security/app_lock.dart';
import 'package:granapaca/security/biometric_authenticator_io.dart';
import 'package:granapaca/theme/grana_theme.dart';

class _ControllableCancellableBiometric
    implements CancellableBiometricAuthenticator {
  bool available = true;
  int authenticateCalls = 0;
  int cancelCalls = 0;
  Completer<BiometricAuthResult>? pending;
  BiometricAuthResult? nextResult;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<BiometricAuthResult> authenticate({
    required String localizedReason,
  }) {
    authenticateCalls++;
    final immediate = nextResult;
    if (immediate != null) {
      return Future<BiometricAuthResult>.value(immediate);
    }
    final completer = Completer<BiometricAuthResult>();
    pending = completer;
    return completer.future;
  }

  @override
  void cancel() {
    cancelCalls++;
    final current = pending;
    pending = null;
    if (current != null && !current.isCompleted) {
      current.complete(BiometricAuthResult.cancelled);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(biometricAuthChannelName);

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('NativeBiometricAuthenticator MethodChannel', () {
    test('returns unavailable without touching channel on non-mobile platforms', () async {
      var channelCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            channelCalls++;
            return true;
          });

      final auth = NativeBiometricAuthenticator(
        channel: channel,
        isMobilePlatform: () => false,
      );

      expect(await auth.isAvailable(), isFalse);
      expect(
        await auth.authenticate(localizedReason: 'Desbloquear'),
        BiometricAuthResult.unavailable,
      );
      auth.cancel();
      expect(channelCalls, 0);
    });

    test('maps isAvailable responses and plugin errors safely', () async {
      final auth = NativeBiometricAuthenticator(
        channel: channel,
        isMobilePlatform: () => true,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => true);
      expect(await auth.isAvailable(), isTrue);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => false);
      expect(await auth.isAvailable(), isFalse);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => throw MissingPluginException(),
          );
      expect(await auth.isAvailable(), isFalse);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => throw PlatformException(code: 'error'),
          );
      expect(await auth.isAvailable(), isFalse);
    });

    test('maps all native authenticate outcomes and exceptions', () async {
      final auth = NativeBiometricAuthenticator(
        channel: channel,
        isMobilePlatform: () => true,
      );

      final cases = <(Object?, BiometricAuthResult)>[
        ('authenticated', BiometricAuthResult.authenticated),
        ('cancelled', BiometricAuthResult.cancelled),
        ('canceled', BiometricAuthResult.cancelled),
        ('failed', BiometricAuthResult.failed),
        ('unavailable', BiometricAuthResult.unavailable),
        ('unexpected', BiometricAuthResult.failed),
        (null, BiometricAuthResult.failed),
      ];

      for (final (raw, expected) in cases) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              expect(call.method, 'authenticate');
              final args = Map<Object?, Object?>.from(call.arguments as Map);
              expect(args['title'], 'Desbloquear GranaPaCá');
              expect(args['localizedReason'], 'Motivo teste');
              expect(args['negativeButtonText'], 'Usar PIN');
              return raw;
            });
        expect(
          await auth.authenticate(localizedReason: 'Motivo teste'),
          expected,
        );
      }

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => throw MissingPluginException(),
          );
      expect(
        await auth.authenticate(localizedReason: 'Motivo'),
        BiometricAuthResult.unavailable,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => throw PlatformException(code: 'user_cancel'),
          );
      expect(
        await auth.authenticate(localizedReason: 'Motivo'),
        BiometricAuthResult.cancelled,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => throw PlatformException(code: 'not_enrolled'),
          );
      expect(
        await auth.authenticate(localizedReason: 'Motivo'),
        BiometricAuthResult.unavailable,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => throw PlatformException(code: 'lockout'),
          );
      expect(
        await auth.authenticate(localizedReason: 'Motivo'),
        BiometricAuthResult.failed,
      );
    });

    test('cancel completes in-flight prompt and ignores late native response', () async {
      final nativeCompleter = Completer<String?>();
      final methods = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            methods.add(call.method);
            if (call.method == 'authenticate') {
              return nativeCompleter.future;
            }
            return null;
          });

      final auth = NativeBiometricAuthenticator(
        channel: channel,
        isMobilePlatform: () => true,
      );

      final future = auth.authenticate(localizedReason: 'Desbloquear');
      auth.cancel();
      expect(await future, BiometricAuthResult.cancelled);

      nativeCompleter.complete('authenticated');
      await Future<void>.delayed(Duration.zero);
      expect(methods, containsAll(<String>['authenticate', 'cancelAuthenticate']));
    });

    test('overlapping authenticate cancels the previous prompt cleanly', () async {
      final firstCompleter = Completer<String?>();
      final secondCompleter = Completer<String?>();
      final methods = <String>[];
      var callIndex = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            methods.add(call.method);
            if (call.method == 'authenticate') {
              callIndex++;
              return callIndex == 1
                  ? firstCompleter.future
                  : secondCompleter.future;
            }
            return null;
          });

      final auth = NativeBiometricAuthenticator(
        channel: channel,
        isMobilePlatform: () => true,
      );

      final first = auth.authenticate(localizedReason: 'Primeira');
      final second = auth.authenticate(localizedReason: 'Segunda');

      expect(await first, BiometricAuthResult.cancelled);

      secondCompleter.complete('authenticated');
      firstCompleter.complete('failed');
      expect(await second, BiometricAuthResult.authenticated);
      expect(methods, ['authenticate', 'cancelAuthenticate', 'authenticate']);
    });
  });

  group('AppLockController biometric states, vault guard, and cancellation', () {
    test('handles authenticated, cancelled, failed, and unavailable with PIN fallback', () async {
      final bio = _ControllableCancellableBiometric();
      var bioUnlockedCalls = 0;
      final lock = AppLockController(
        biometricAuthenticator: bio,
        hashIterations: 50,
        onBiometricUnlocked: () => bioUnlockedCalls++,
      );
      await lock.configurePin('246810', enableBiometric: true);

      for (final outcome in const [
        BiometricAuthResult.cancelled,
        BiometricAuthResult.failed,
        BiometricAuthResult.unavailable,
      ]) {
        lock.lockNow();
        bio.nextResult = outcome;
        expect(await lock.tryBiometricUnlock(), outcome);
        expect(lock.isLocked, isTrue);
        expect(lock.verifyPin('246810'), isTrue);
        expect(lock.isLocked, isFalse);
      }

      lock.lockNow();
      bio.nextResult = BiometricAuthResult.authenticated;
      expect(await lock.tryBiometricUnlock(), BiometricAuthResult.authenticated);
      expect(lock.isLocked, isFalse);
      expect(bioUnlockedCalls, 1);
    });

    test('blocks biometric when isPinRequiredForVault is true before or during prompt', () async {
      var pinRequired = true;
      final bio = _ControllableCancellableBiometric();
      final lock = AppLockController(
        biometricAuthenticator: bio,
        hashIterations: 50,
        isPinRequiredForVault: () async => pinRequired,
      );
      await lock.configurePin('135790', enableBiometric: true);

      lock.lockNow();
      await Future<void>.delayed(Duration.zero);
      expect(await lock.tryBiometricUnlock(), BiometricAuthResult.unavailable);
      expect(bio.authenticateCalls, 0);
      expect(lock.isLocked, isTrue);

      pinRequired = false;
      bio.nextResult = null;
      final pendingFuture = lock.tryBiometricUnlock();
      await Future<void>.delayed(Duration.zero);
      expect(bio.authenticateCalls, 1);

      pinRequired = true;
      bio.pending!.complete(BiometricAuthResult.authenticated);
      expect(await pendingFuture, BiometricAuthResult.unavailable);
      expect(lock.isLocked, isTrue);
      expect(lock.requiresPinToUnlock, isTrue);
    });

    test('cancelPendingBiometric and dispose ignore late authenticated result', () async {
      final bio = _ControllableCancellableBiometric();
      final lock = AppLockController(
        biometricAuthenticator: bio,
        hashIterations: 50,
      );
      await lock.configurePin('112233', enableBiometric: true);
      lock.lockNow();
      final baselineCancels = bio.cancelCalls;

      var notifications = 0;
      lock.addListener(() => notifications++);

      final cancelledAttempt = lock.tryBiometricUnlock();
      await Future<void>.delayed(Duration.zero);
      lock.cancelPendingBiometric();
      expect(await cancelledAttempt, BiometricAuthResult.cancelled);
      expect(bio.cancelCalls, baselineCancels + 1);
      expect(lock.isLocked, isTrue);

      final disposedAttempt = lock.tryBiometricUnlock();
      await Future<void>.delayed(Duration.zero);
      final beforeDispose = notifications;
      lock.dispose();
      expect(await disposedAttempt, BiometricAuthResult.cancelled);
      expect(bio.cancelCalls, baselineCancels + 2);
      expect(notifications, beforeDispose);
    });
  });

  group('AppLockScreen biometric UI states and disposal', () {
    Widget wrapLockScreen(AppLockController lock, VoidCallback onUnlocked) {
      return MaterialApp(
        theme: granaLightTheme(),
        home: AppLockScreen(controller: lock, onUnlocked: onUnlocked),
      );
    }

    testWidgets('shows feedback for cancelled, failed, and unavailable and falls back to PIN', (
      tester,
    ) async {
      final bio = _ControllableCancellableBiometric();
      var unlockedCount = 0;
      final lock = AppLockController(
        biometricAuthenticator: bio,
        hashIterations: 50,
      );
      addTearDown(lock.dispose);
      await lock.configurePin('123456', enableBiometric: true);
      lock.lockNow();

      await tester.pumpWidget(wrapLockScreen(lock, () => unlockedCount++));
      await tester.pumpAndSettle();

      bio.nextResult = BiometricAuthResult.cancelled;
      await tester.tap(find.byKey(const Key('pin_biometric_button')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Biometria cancelada. Digite seu PIN de 6 dígitos para entrar.',
        ),
        findsOneWidget,
      );
      expect(lock.isLocked, isTrue);

      bio.nextResult = BiometricAuthResult.failed;
      await tester.tap(find.byKey(const Key('pin_biometric_button')));
      await tester.pumpAndSettle();
      expect(
        find.text('Não foi possível validar a biometria. Digite seu PIN.'),
        findsOneWidget,
      );

      bio.nextResult = BiometricAuthResult.unavailable;
      await tester.tap(find.byKey(const Key('pin_biometric_button')));
      await tester.pumpAndSettle();
      expect(
        find.text('Biometria indisponível neste dispositivo. Use o seu PIN.'),
        findsOneWidget,
      );

      for (final digit in ['1', '2', '3', '4', '5', '6']) {
        await tester.tap(find.byKey(Key('pin_key_$digit')));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(lock.isLocked, isFalse);
      expect(unlockedCount, 1);
    });

    testWidgets('unlocks when biometric returns authenticated and cancels on dispose', (
      tester,
    ) async {
      final bio = _ControllableCancellableBiometric();
      var unlockedCount = 0;
      final lock = AppLockController(
        biometricAuthenticator: bio,
        hashIterations: 50,
      );
      addTearDown(lock.dispose);
      await lock.configurePin('654321', enableBiometric: true);
      lock.lockNow();

      await tester.pumpWidget(wrapLockScreen(lock, () => unlockedCount++));
      await tester.pumpAndSettle();

      bio.nextResult = BiometricAuthResult.authenticated;
      await tester.tap(find.byKey(const Key('pin_biometric_button')));
      await tester.pumpAndSettle();
      expect(lock.isLocked, isFalse);
      expect(unlockedCount, 1);

      lock.lockNow();
      bio.nextResult = null;
      await tester.pumpWidget(wrapLockScreen(lock, () => unlockedCount++));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('pin_biometric_button')));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      expect(bio.cancelCalls, greaterThanOrEqualTo(1));
      expect(lock.isLocked, isTrue);
    });
  });
}
