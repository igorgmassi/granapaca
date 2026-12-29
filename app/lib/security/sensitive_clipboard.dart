import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class SensitiveClipboard {
  const SensitiveClipboard._();

  static const String channelName =
      'io.github.igorgmassi.granapaca/sensitive_clipboard';
  static const Duration defaultSecretClearDelay = Duration(seconds: 60);
  static const MethodChannel _defaultChannel = MethodChannel(channelName);

  static Future<bool> copy(
    String text, {
    String label = 'GranaPaCá',
    MethodChannel? methodChannel,
  }) async {
    final useNativeChannel =
        methodChannel != null ||
        (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);
    if (useNativeChannel) {
      try {
        final channel = methodChannel ?? _defaultChannel;
        final handled = await channel.invokeMethod<bool>('setSensitiveText', {
          'text': text,
          'label': label,
        });
        if (handled == true) {
          return true;
        }
      } on MissingPluginException {
        // Native handler unavailable; fall back to Flutter clipboard API.
      } on PlatformException {
        // Do not surface or log sensitive payload errors.
      } catch (_) {
        // Keep copying functional without exposing sensitive text.
      }
    }

    try {
      await Clipboard.setData(ClipboardData(text: text));
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> clearIfMatches(
    String expectedText, {
    MethodChannel? methodChannel,
  }) async {
    final useNativeChannel =
        methodChannel != null ||
        (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);
    if (useNativeChannel) {
      try {
        final channel = methodChannel ?? _defaultChannel;
        final cleared = await channel.invokeMethod<bool>('clearIfMatches', {
          'expectedText': expectedText,
        });
        if (cleared != null) {
          return cleared;
        }
      } on MissingPluginException {
        // Native handler unavailable; verify through Flutter clipboard API.
      } on PlatformException {
        // Do not surface or log sensitive payload errors.
      } catch (_) {
        // Keep expiry best-effort without exposing sensitive text.
      }
    }

    try {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      if (current?.text != expectedText) {
        return false;
      }
      await Clipboard.setData(const ClipboardData(text: ''));
      return true;
    } catch (_) {
      return false;
    }
  }
}

class SensitiveClipboardCleaner {
  SensitiveClipboardCleaner({
    this.methodChannel,
    this.clearAfter = SensitiveClipboard.defaultSecretClearDelay,
    this.clearFn,
  });

  final MethodChannel? methodChannel;
  final Duration clearAfter;
  final Future<bool> Function(String expectedText)? clearFn;
  Timer? _timer;
  bool _disposed = false;

  @visibleForTesting
  bool get hasPendingClear => _timer?.isActive ?? false;

  void schedule(String secret, {Duration? delay}) {
    if (_disposed) return;
    cancel();
    _timer = Timer(delay ?? clearAfter, () {
      _timer = null;
      if (_disposed) return;
      final clear =
          clearFn ??
          (String expected) => SensitiveClipboard.clearIfMatches(
            expected,
            methodChannel: methodChannel,
          );
      unawaited(clear(secret));
    });
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    _disposed = true;
    cancel();
  }
}
