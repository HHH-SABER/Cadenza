import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show DateTimeComponents;

import 'mark_paid_payload.dart';
import 'notification_service.dart';

/// One reminder the app wants registered with the OS.
@immutable
class DesiredNotification {
  const DesiredNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.date,
    this.repeat,
    this.markPaid,
  });

  final int id;
  final String title;
  final String body;
  final DateTime date;
  final DateTimeComponents? repeat;
  final MarkPaidAction? markPaid;

  /// Whether the OS already holds exactly this reminder under [id].
  bool matches(DesiredNotification other) =>
      id == other.id &&
      title == other.title &&
      body == other.body &&
      date == other.date &&
      repeat == other.repeat &&
      markPaid?.subId == other.markPaid?.subId &&
      markPaid?.charge == other.markPaid?.charge &&
      markPaid?.label == other.markPaid?.label;

  @override
  bool operator ==(Object other) =>
      other is DesiredNotification && matches(other);

  @override
  int get hashCode => Object.hash(
    id,
    title,
    body,
    date,
    repeat,
    markPaid?.subId,
    markPaid?.charge,
    markPaid?.label,
  );
}

/// Keeps the OS schedule in sync with the desired reminders using as few
/// platform calls as possible.
///
/// The first [apply] of a process reconciles fully — the OS may hold reminders
/// from an earlier run — while every later one only cancels the ids that
/// disappeared and re-schedules the ids whose payload changed. Editing one
/// subscription therefore no longer re-registers every reminder of the app.
class NotificationSync {
  NotificationSync({required this.minId, required this.maxId});

  /// The notification id range this owner is responsible for.
  final int minId;
  final int maxId;

  final Map<int, DesiredNotification> _applied = <int, DesiredNotification>{};
  bool _primed = false;

  /// Platform calls made by the last [apply]; for tests and diagnostics.
  int lastCancelCalls = 0;
  int lastScheduleCalls = 0;

  bool get isPrimed => _primed;

  /// Applies [desired] to [service], touching only what changed.
  Future<void> apply({
    required NotificationService service,
    required List<DesiredNotification> desired,
  }) async {
    final wanted = <int, DesiredNotification>{
      for (final item in desired) item.id: item,
    };
    lastCancelCalls = 0;
    lastScheduleCalls = 0;
    try {
      if (!_primed) {
        await service.cancelNotificationsInRange(minId, maxId);
        lastCancelCalls++;
        for (final item in desired) {
          await _schedule(service, item);
          lastScheduleCalls++;
        }
        _primed = true;
      } else {
        for (final id in _applied.keys) {
          if (wanted.containsKey(id)) continue;
          await service.cancelNotification(id);
          lastCancelCalls++;
        }
        for (final item in desired) {
          final current = _applied[item.id];
          if (current != null && current.matches(item)) continue;
          await _schedule(service, item);
          lastScheduleCalls++;
        }
      }
      _applied
        ..clear()
        ..addAll(wanted);
    } catch (_) {
      // A half-applied sync leaves the OS and this cache disagreeing, so the
      // next run has to reconcile from scratch.
      invalidate();
      rethrow;
    }
  }

  Future<void> _schedule(
    NotificationService service,
    DesiredNotification item,
  ) => service.scheduleNotification(
    id: item.id,
    title: item.title,
    body: item.body,
    scheduledDate: item.date,
    matchDateTimeComponents: item.repeat,
    markPaid: item.markPaid,
  );

  /// Forgets what was applied, so the next [apply] reconciles fully.
  void invalidate() {
    _applied.clear();
    _primed = false;
  }
}
