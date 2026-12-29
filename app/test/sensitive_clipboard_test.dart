import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/security/sensitive_clipboard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const nativeChannel = MethodChannel(SensitiveClipboard.channelName);

  group('SensitiveClipboard', () {
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(nativeChannel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    test('invokes Android native channel with text and label', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(nativeChannel, (call) async {
        calls.add(call);
        return true;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call);
        return null;
      });

      final copied = await SensitiveClipboard.copy(
        'FAKE-TOTP-KEY',
        label: 'Chave manual',
      );

      expect(copied, isTrue);
      expect(calls, hasLength(1));
      expect(calls.single.method, 'setSensitiveText');
      expect(calls.single.arguments, {
        'text': 'FAKE-TOTP-KEY',
        'label': 'Chave manual',
      });
    });

    test('falls back cleanly when native channel throws MissingPluginException', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final platformCalls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(nativeChannel, (call) async {
        throw MissingPluginException('missing');
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        platformCalls.add(call);
        return null;
      });

      final copied = await SensitiveClipboard.copy(
        'otpauth://totp/demo',
        label: 'Link otpauth://',
      );

      expect(copied, isTrue);
      expect(platformCalls, hasLength(1));
      expect(platformCalls.single.method, 'Clipboard.setData');
      expect(platformCalls.single.arguments, {'text': 'otpauth://totp/demo'});
    });

    test('falls back cleanly when native channel throws PlatformException', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      String? stored;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(nativeChannel, (call) async {
        throw PlatformException(code: 'ERR', message: 'failed');
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          stored = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });

      final copied = await SensitiveClipboard.copy(
        'FAKE-RECOVERY-CODE',
        label: 'Códigos de recuperação',
      );

      expect(copied, isTrue);
      expect(stored, 'FAKE-RECOVERY-CODE');
    });

    test('clears clipboard only when current content matches secret', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      String? stored = 'FAKE-SECRET';
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          return {'text': stored};
        }
        if (call.method == 'Clipboard.setData') {
          stored = (call.arguments as Map)['text'] as String?;
          return null;
        }
        return null;
      });

      final preserved = await SensitiveClipboard.clearIfMatches('OTHER-VALUE');
      expect(preserved, isFalse);
      expect(stored, 'FAKE-SECRET');

      final cleared = await SensitiveClipboard.clearIfMatches('FAKE-SECRET');
      expect(cleared, isTrue);
      expect(stored, '');
    });

    test('clearIfMatches delegates to Android native channel and respects false', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(nativeChannel, (call) async {
        calls.add(call);
        return false;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call);
        return {'text': 'FAKE-SECRET'};
      });

      final cleared = await SensitiveClipboard.clearIfMatches('FAKE-SECRET');

      expect(cleared, isFalse);
      expect(calls, hasLength(1));
      expect(calls.single.method, 'clearIfMatches');
      expect(calls.single.arguments, {'expectedText': 'FAKE-SECRET'});
    });

    testWidgets('auto-clears after delay and cancels on dispose', (tester) async {
      final clearedSecrets = <String>[];
      final cleaner = SensitiveClipboardCleaner(
        clearAfter: const Duration(seconds: 60),
        clearFn: (secret) async {
          clearedSecrets.add(secret);
          return true;
        },
      );

      cleaner.schedule('SECRET-ONE');
      expect(cleaner.hasPendingClear, isTrue);
      await tester.pump(const Duration(seconds: 59));
      expect(clearedSecrets, isEmpty);

      await tester.pump(const Duration(seconds: 1));
      expect(clearedSecrets, ['SECRET-ONE']);
      expect(cleaner.hasPendingClear, isFalse);

      cleaner.schedule('SECRET-TWO');
      cleaner.schedule('SECRET-THREE');
      await tester.pump(const Duration(seconds: 60));
      expect(clearedSecrets, ['SECRET-ONE', 'SECRET-THREE']);

      cleaner.schedule('SECRET-FOUR');
      expect(cleaner.hasPendingClear, isTrue);
      cleaner.dispose();
      expect(cleaner.hasPendingClear, isFalse);
      await tester.pump(const Duration(seconds: 60));
      expect(clearedSecrets, ['SECRET-ONE', 'SECRET-THREE']);

      cleaner.schedule('SECRET-AFTER-DISPOSE');
      expect(cleaner.hasPendingClear, isFalse);
    });

    test('Android handler configures EXTRA_IS_SENSITIVE and is wired in MainActivity', () {
      final handler = File(
        'android/app/src/main/kotlin/io/github/igorgmassi/granapaca/SensitiveClipboardHandler.kt',
      ).readAsStringSync();
      final mainActivity = File(
        'android/app/src/main/kotlin/io/github/igorgmassi/granapaca/MainActivity.kt',
      ).readAsStringSync();

      expect(handler, contains('ClipDescription.EXTRA_IS_SENSITIVE'));
      expect(handler, contains('Build.VERSION_CODES.TIRAMISU'));
      expect(handler, contains('PersistableBundle'));
      expect(handler, contains('clearPrimaryClip()'));
      expect(mainActivity, contains('SensitiveClipboardHandler(this, messenger)'));
      expect(mainActivity, contains('sensitiveClipboardHandler?.onDestroy()'));
    });
  });
}
