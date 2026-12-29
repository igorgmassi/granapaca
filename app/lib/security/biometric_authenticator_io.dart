import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'biometric_auth_base.dart';

const String biometricAuthChannelName =
    'io.github.igorgmassi.granapaca/biometric_auth';

class NativeBiometricAuthenticator implements CancellableBiometricAuthenticator {
  NativeBiometricAuthenticator({
    MethodChannel? channel,
    bool Function()? isMobilePlatform,
  }) : _channel = channel ?? const MethodChannel(biometricAuthChannelName),
       _isMobilePlatform =
           isMobilePlatform ?? (() => Platform.isAndroid || Platform.isIOS);

  final MethodChannel _channel;
  final bool Function() _isMobilePlatform;

  Completer<BiometricAuthResult>? _activeCompleter;
  int _generation = 0;

  @override
  Future<bool> isAvailable() async {
    if (!_isMobilePlatform()) return false;
    try {
      return (await _channel.invokeMethod<bool>('isAvailable')) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<BiometricAuthResult> authenticate({
    required String localizedReason,
  }) async {
    if (!_isMobilePlatform()) return BiometricAuthResult.unavailable;

    cancel();
    final generation = ++_generation;
    final completer = Completer<BiometricAuthResult>();
    _activeCompleter = completer;

    unawaited(_invokeAuthenticate(generation, completer, localizedReason));
    return completer.future;
  }

  @override
  void cancel() {
    _generation++;
    final pending = _activeCompleter;
    _activeCompleter = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete(BiometricAuthResult.cancelled);
      if (_isMobilePlatform()) {
        unawaited(_invokeCancelNative());
      }
    }
  }

  Future<void> _invokeAuthenticate(
    int generation,
    Completer<BiometricAuthResult> completer,
    String localizedReason,
  ) async {
    try {
      final rawResult = await _channel.invokeMethod<String>(
        'authenticate',
        <String, Object>{
          'title': 'Desbloquear GranaPaCá',
          'localizedReason': localizedReason,
          'negativeButtonText': 'Usar PIN',
        },
      );
      if (completer.isCompleted || generation != _generation) return;
      completer.complete(_mapResult(rawResult));
    } on MissingPluginException {
      if (!completer.isCompleted && generation == _generation) {
        completer.complete(BiometricAuthResult.unavailable);
      }
    } on PlatformException catch (error) {
      if (!completer.isCompleted && generation == _generation) {
        completer.complete(_mapPlatformException(error));
      }
    } catch (_) {
      if (!completer.isCompleted && generation == _generation) {
        completer.complete(BiometricAuthResult.failed);
      }
    } finally {
      if (generation == _generation &&
          identical(_activeCompleter, completer)) {
        _activeCompleter = null;
      }
    }
  }

  Future<void> _invokeCancelNative() async {
    try {
      await _channel.invokeMethod<void>('cancelAuthenticate');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    } catch (_) {
      return;
    }
  }

  BiometricAuthResult _mapResult(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'authenticated':
        return BiometricAuthResult.authenticated;
      case 'cancelled':
      case 'canceled':
        return BiometricAuthResult.cancelled;
      case 'unavailable':
        return BiometricAuthResult.unavailable;
      case 'failed':
      default:
        return BiometricAuthResult.failed;
    }
  }

  BiometricAuthResult _mapPlatformException(PlatformException error) {
    switch (error.code.trim().toLowerCase()) {
      case 'cancelled':
      case 'canceled':
      case 'user_cancel':
      case 'app_cancel':
      case 'system_cancel':
        return BiometricAuthResult.cancelled;
      case 'unavailable':
      case 'not_available':
      case 'not_enrolled':
      case 'no_hardware':
        return BiometricAuthResult.unavailable;
      default:
        return BiometricAuthResult.failed;
    }
  }
}

BiometricAuthenticator createDefaultBiometricAuthenticator() =>
    NativeBiometricAuthenticator();
