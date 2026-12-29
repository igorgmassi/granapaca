import 'local_notifications_base.dart';
import 'local_notifications_stub.dart'
    if (dart.library.io) 'local_notifications_io.dart'
    as impl;

export 'local_notifications_base.dart';

LocalNotificationService createDefaultLocalNotificationService() =>
    impl.createDefaultLocalNotificationService();
