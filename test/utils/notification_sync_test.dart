import 'package:cadenza/utils/notification_sync.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_notification_service.dart';

DesiredNotification _reminder(
  int id, {
  String body = 'body',
  DateTime? date,
}) => DesiredNotification(
  id: id,
  title: 'title',
  body: body,
  date: date ?? DateTime(2026, 12, 20, 9),
);

void main() {
  late FakeNotificationService service;
  late NotificationSync sync;

  setUp(() {
    service = FakeNotificationService();
    sync = NotificationSync(minId: 0, maxId: 9999);
  });

  test('the first apply reconciles the whole range', () async {
    await sync.apply(
      service: service,
      desired: [_reminder(0), _reminder(1), _reminder(2)],
    );

    expect(service.cancelRangeCalls, 1);
    expect(service.scheduled.map((n) => n.id), [0, 1, 2]);
    expect(sync.lastScheduleCalls, 3);
  });

  test('re-applying the same plan touches nothing', () async {
    final desired = [_reminder(0), _reminder(1)];
    await sync.apply(service: service, desired: desired);
    await sync.apply(service: service, desired: desired);

    expect(service.cancelRangeCalls, 1);
    expect(sync.lastCancelCalls, 0);
    expect(sync.lastScheduleCalls, 0);
    expect(service.scheduled.map((n) => n.id), [0, 1]);
  });

  test('only the ids that disappeared are cancelled', () async {
    await sync.apply(
      service: service,
      desired: [_reminder(0), _reminder(1), _reminder(2)],
    );
    await sync.apply(service: service, desired: [_reminder(0), _reminder(2)]);

    expect(sync.lastCancelCalls, 1);
    expect(sync.lastScheduleCalls, 0);
    expect(service.scheduled.map((n) => n.id), [0, 2]);
  });

  test('only the ids whose payload changed are re-scheduled', () async {
    await sync.apply(service: service, desired: [_reminder(0), _reminder(1)]);
    await sync.apply(
      service: service,
      desired: [_reminder(0), _reminder(1, body: 'changed')],
    );

    expect(sync.lastCancelCalls, 0);
    expect(sync.lastScheduleCalls, 1);
    expect(service.scheduled, hasLength(2));
    expect(service.scheduled.firstWhere((n) => n.id == 1).body, 'changed');
  });

  test('a new id is scheduled without touching the others', () async {
    await sync.apply(service: service, desired: [_reminder(0)]);
    await sync.apply(service: service, desired: [_reminder(0), _reminder(1)]);

    expect(sync.lastCancelCalls, 0);
    expect(sync.lastScheduleCalls, 1);
    expect(service.scheduled.map((n) => n.id), [0, 1]);
  });

  test('a failed apply falls back to a full reconcile next time', () async {
    await sync.apply(service: service, desired: [_reminder(0)]);
    sync.invalidate();

    await sync.apply(service: service, desired: [_reminder(0), _reminder(1)]);

    expect(service.cancelRangeCalls, 2);
    expect(service.scheduled.map((n) => n.id), [0, 1]);
  });

  test('invalidate forces a full reconcile even when nothing changed', () async {
    final desired = [_reminder(0), _reminder(1), _reminder(2)];
    await sync.apply(service: service, desired: desired);

    await sync.apply(service: service, desired: desired);
    expect(sync.lastCancelCalls, 0);
    expect(sync.lastScheduleCalls, 0);

    sync.invalidate();
    await sync.apply(service: service, desired: desired);
    expect(sync.lastCancelCalls, 1);
    expect(sync.lastScheduleCalls, desired.length);
  });
}
