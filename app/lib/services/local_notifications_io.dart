import 'dart:io';

import 'package:flutter/services.dart';

import 'local_notifications_base.dart';

const String localNotificationsChannelName =
    'io.github.igorgmassi.granapaca/local_notifications';

class NativeLocalNotificationService implements LocalNotificationService {
  NativeLocalNotificationService({
    MethodChannel? channel,
    bool Function()? isMobilePlatform,
  }) : _channel = channel ?? const MethodChannel(localNotificationsChannelName),
       _isMobilePlatform =
           isMobilePlatform ?? (() => Platform.isAndroid || Platform.isIOS);

  final MethodChannel _channel;
  final bool Function() _isMobilePlatform;
  bool _disposed = false;
  int _generation = 0;

  @override
  bool get isSupported => _isMobilePlatform();

  @override
  Future<LocalNotificationPermissionStatus> getPermissionStatus() async {
    if (!isSupported || _disposed) {
      return LocalNotificationPermissionStatus.unavailable;
    }
    final generation = _generation;
    try {
      final raw = await _channel.invokeMethod<String>('getPermissionStatus');
      if (_disposed || generation != _generation) {
        return LocalNotificationPermissionStatus.unavailable;
      }
      return _parsePermission(raw);
    } on MissingPluginException {
      return LocalNotificationPermissionStatus.unavailable;
    } on PlatformException {
      return LocalNotificationPermissionStatus.unavailable;
    } catch (_) {
      return LocalNotificationPermissionStatus.unavailable;
    }
  }

  @override
  Future<LocalNotificationPermissionStatus> requestPermission() async {
    if (!isSupported || _disposed) {
      return LocalNotificationPermissionStatus.unavailable;
    }
    final generation = _generation;
    try {
      final raw = await _channel.invokeMethod<String>('requestPermission');
      if (_disposed || generation != _generation) {
        return LocalNotificationPermissionStatus.unavailable;
      }
      return _parsePermission(raw);
    } on MissingPluginException {
      return LocalNotificationPermissionStatus.unavailable;
    } on PlatformException {
      return LocalNotificationPermissionStatus.unavailable;
    } catch (_) {
      return LocalNotificationPermissionStatus.unavailable;
    }
  }

  @override
  Future<LocalNotificationScheduleStatus> schedule(
    LocalNotificationPayload payload,
  ) async {
    if (!isSupported || _disposed) {
      return LocalNotificationScheduleStatus.unavailable;
    }
    final generation = _generation;
    try {
      final args = <String, Object>{
        'id': payload.id,
        'title': payload.title,
        'body': payload.body,
        if (payload.scheduledAt != null)
          'triggerAtEpochMs': payload.scheduledAt!.millisecondsSinceEpoch,
      };
      final raw = await _channel.invokeMethod<String>('schedule', args);
      if (_disposed || generation != _generation) {
        return LocalNotificationScheduleStatus.cancelled;
      }
      return _parseSchedule(raw);
    } on MissingPluginException {
      return LocalNotificationScheduleStatus.unavailable;
    } on PlatformException catch (error) {
      if (_disposed || generation != _generation) {
        return LocalNotificationScheduleStatus.cancelled;
      }
      final code = error.code.trim().toLowerCase();
      if (code == 'denied' || code == 'permission_denied') {
        return LocalNotificationScheduleStatus.denied;
      }
      if (code == 'unavailable') {
        return LocalNotificationScheduleStatus.unavailable;
      }
      return LocalNotificationScheduleStatus.failed;
    } catch (_) {
      if (_disposed || generation != _generation) {
        return LocalNotificationScheduleStatus.cancelled;
      }
      return LocalNotificationScheduleStatus.failed;
    }
  }

  @override
  Future<void> cancel(String id) async {
    if (!isSupported || _disposed) return;
    try {
      await _channel.invokeMethod<void>('cancel', <String, Object>{'id': id});
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    } catch (_) {
      return;
    }
  }

  @override
  Future<void> cancelAll() async {
    if (!isSupported || _disposed) return;
    try {
      await _channel.invokeMethod<void>('cancelAll');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    } catch (_) {
      return;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
  }

  LocalNotificationPermissionStatus _parsePermission(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'granted':
        return LocalNotificationPermissionStatus.granted;
      case 'denied':
        return LocalNotificationPermissionStatus.denied;
      case 'not_determined':
        return LocalNotificationPermissionStatus.notDetermined;
      case 'unavailable':
      default:
        return LocalNotificationPermissionStatus.unavailable;
    }
  }

  LocalNotificationScheduleStatus _parseSchedule(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'scheduled':
        return LocalNotificationScheduleStatus.scheduled;
      case 'denied':
        return LocalNotificationScheduleStatus.denied;
      case 'cancelled':
      case 'canceled':
        return LocalNotificationScheduleStatus.cancelled;
      case 'unavailable':
        return LocalNotificationScheduleStatus.unavailable;
      case 'failed':
      default:
        return LocalNotificationScheduleStatus.failed;
    }
  }
}

LocalNotificationService createDefaultLocalNotificationService() =>
    NativeLocalNotificationService();
