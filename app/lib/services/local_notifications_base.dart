enum LocalNotificationPermissionStatus {
  granted,
  denied,
  notDetermined,
  unavailable,
}

enum LocalNotificationScheduleStatus {
  scheduled,
  denied,
  unavailable,
  cancelled,
  failed,
}

class LocalNotificationPayload {
  const LocalNotificationPayload({
    required this.id,
    required this.title,
    required this.body,
    this.scheduledAt,
  });

  final String id;
  final String title;
  final String body;
  final DateTime? scheduledAt;
}

abstract class LocalNotificationService {
  bool get isSupported;

  Future<LocalNotificationPermissionStatus> getPermissionStatus();

  Future<LocalNotificationPermissionStatus> requestPermission();

  Future<LocalNotificationScheduleStatus> schedule(
    LocalNotificationPayload payload,
  );

  Future<void> cancel(String id);

  Future<void> cancelAll();

  void dispose();
}

class UnavailableLocalNotificationService implements LocalNotificationService {
  const UnavailableLocalNotificationService();

  @override
  bool get isSupported => false;

  @override
  Future<LocalNotificationPermissionStatus> getPermissionStatus() async =>
      LocalNotificationPermissionStatus.unavailable;

  @override
  Future<LocalNotificationPermissionStatus> requestPermission() async =>
      LocalNotificationPermissionStatus.unavailable;

  @override
  Future<LocalNotificationScheduleStatus> schedule(
    LocalNotificationPayload payload,
  ) async => LocalNotificationScheduleStatus.unavailable;

  @override
  Future<void> cancel(String id) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  void dispose() {}
}
