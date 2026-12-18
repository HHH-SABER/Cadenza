import 'dart:async';

import 'package:cadenza/utils/mark_paid_payload.dart';
import 'package:cadenza/utils/notification_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Records scheduling calls instead of talking to the platform plugin.
class FakeNotificationService implements NotificationService {
  final scheduled =
      <
        ({
          int id,
          String body,
          DateTime date,
          DateTimeComponents? repeat,
          MarkPaidAction? markPaid,
        })
      >[];
  final shown = <({int id, String body})>[];
  int cancelAllCount = 0;
  int cancelRangeCalls = 0;
  int permissionRequests = 0;

  /// Emit here to simulate a "Paid" tap on a notification.
  // ignore: close_sinks, lives as long as the test.
  final markPaidTaps = StreamController<MarkPaidRequest>.broadcast();

  @override
  Future<void> init() async {}

  @override
  Future<void> requestPermission() async => permissionRequests++;

  @override
  Future<void> scheduleNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledDate,
    DateTimeComponents? matchDateTimeComponents,
    MarkPaidAction? markPaid,
  }) async {
    // The OS replaces a pending notification registered under the same id.
    scheduled.removeWhere((item) => item.id == id);
    scheduled.add((
      id: id,
      body: body,
      date: scheduledDate,
      repeat: matchDateTimeComponents,
      markPaid: markPaid,
    ));
  }

  @override
  Stream<MarkPaidRequest> get markPaidRequests => markPaidTaps.stream;

  @override
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    shown.add((id: id, body: body));
  }

  @override
  Future<bool?> exactRemindersAllowed() async => null;

  @override
  Future<void> requestExactReminders() async {}

  @override
  Future<void> cancelNotification(int id) async {
    scheduled.removeWhere((item) => item.id == id);
  }

  @override
  Future<void> cancelNotificationsInRange(int minId, int maxId) async {
    cancelRangeCalls++;
    scheduled.removeWhere((item) => item.id >= minId && item.id <= maxId);
  }

  @override
  Future<void> cancelAllNotifications() async {
    cancelAllCount++;
    scheduled.clear();
  }
}
