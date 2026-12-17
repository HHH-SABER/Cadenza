import 'dart:async';
import 'dart:io';

import 'package:cadenza/models/daily_transaction.dart';
import 'package:cadenza/models/installment_plan.dart';
import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/models/sub_slice.dart';
import 'package:cadenza/providers/installments_controller.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/providers/subs_controller.dart';
import 'package:cadenza/providers/transactions_controller.dart';
import 'package:cadenza/services/transactions_db.dart';
import 'package:cadenza/utils/installment_notification_plan.dart';
import 'package:cadenza/utils/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/fake_notification_service.dart';

class _FakeSettingsController extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() => const SettingsViewModel(
    theme: ThemeMode.light,
    currency: Currency.cny,
    exchangeRates: {Currency.usd: 7.1},
    reminderMinutes: 9 * 60,
  );
}

class _TestSubsController extends SubsController {
  @override
  Future<List<SubSlice>> build() async => <SubSlice>[];
}

class _Harness {
  _Harness(this.container, this.notifications, this.db);

  final ProviderContainer container;
  final FakeNotificationService notifications;
  final TransactionsDb db;

  InstallmentsController get controller =>
      container.read(installmentsControllerProvider.notifier);

  List<InstallmentPlanWithSchedules> get plans =>
      container.read(installmentsControllerProvider).value!;

  List<DailyTransaction> get transactions =>
      container.read(transactionsControllerProvider).value!;
}

InstallmentPlan _plan({
  String id = 'plan-1',
  InstallmentKind kind = InstallmentKind.bill,
  String providerName = 'Provider',
  String title = 'Phone',
  String category = 'shopping',
  String? currency = 'cny',
  double totalPrincipal = 300,
  double downPayment = 0,
  double totalFee = 0,
  int totalPeriods = 3,
  DateTime? purchaseDate,
  DateTime? firstDueDate,
  int repaymentDay = 10,
  InstallmentAccountingMode accountingMode =
      InstallmentAccountingMode.perPeriodFull,
  List<int> reminderLeadDays = const <int>[],
  DateTime? createdAt,
}) {
  return InstallmentPlan(
    id: id,
    kind: kind,
    providerName: providerName,
    title: title,
    category: category,
    currency: currency,
    totalPrincipal: totalPrincipal,
    downPayment: downPayment,
    totalFee: totalFee,
    totalPeriods: totalPeriods,
    purchaseDate: purchaseDate ?? DateTime(2026),
    firstDueDate: firstDueDate ?? DateTime(2026, 2, 10),
    repaymentDay: repaymentDay,
    accountingMode: accountingMode,
    reminderLeadDays: reminderLeadDays,
    createdAt: createdAt ?? DateTime(2026),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<_Harness> loaded() async {
    final dir = await Directory.systemTemp.createTemp('installments-controller');
    final db = TransactionsDb(
      dbPath: p.join(dir.path, 'transactions.db'),
      factory: databaseFactoryFfi,
    );
    await db.open();
    final notifications = FakeNotificationService();
    final container = ProviderContainer(
      overrides: [
        transactionsDbProvider.overrideWith((ref) => db),
        settingsControllerProvider.overrideWith(_FakeSettingsController.new),
        subsControllerProvider.overrideWith(_TestSubsController.new),
        subsStorageProvider.overrideWith(
          (ref) => Storage<String, String>.inMemory(),
        ),
        notificationServiceProvider.overrideWithValue(notifications),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
      await dir.delete(recursive: true);
    });
    await container.read(settingsControllerProvider.future);
    await container.read(transactionsControllerProvider.future);
    await container.read(subsControllerProvider.future);
    await container.read(installmentsControllerProvider.future);
    return _Harness(container, notifications, db);
  }

  test('createPlan builds schedules, derives status and sorts active plans', () async {
    final h = await loaded();
    final planB = await h.controller.createPlan(
      plan: _plan(
        id: 'plan-b',
        firstDueDate: DateTime(2026, 2, 10),
        createdAt: DateTime(2026),
      ),
    );
    final planA = await h.controller.createPlan(
      plan: _plan(
        id: 'plan-a',
        firstDueDate: DateTime(2026, 3, 10),
        createdAt: DateTime(2026, 1, 2),
      ),
    );
    final planC = await h.controller.createPlan(
      plan: _plan(id: 'plan-c', totalPeriods: 2, createdAt: DateTime(2026, 1, 3)),
      initialPaidCount: 2,
    );
    final planD = await h.controller.createPlan(
      plan: _plan(id: 'plan-d', totalPeriods: 1, createdAt: DateTime(2026, 1, 4)),
      initialPaidCount: 1,
    );

    expect(planB.plan.status, InstallmentPlanStatus.active);
    expect(planB.schedules, hasLength(3));
    expect(planB.paidCount, 0);
    expect(planA.plan.status, InstallmentPlanStatus.active);
    expect(planC.plan.status, InstallmentPlanStatus.completed);
    expect(planC.paidCount, 2);
    expect(planD.plan.status, InstallmentPlanStatus.completed);

    expect(h.plans.map((item) => item.plan.id).toList(), [
      'plan-b',
      'plan-a',
      'plan-d',
      'plan-c',
    ]);

    h.container.invalidate(installmentsControllerProvider);
    final reloaded = await h.container.read(
      installmentsControllerProvider.future,
    );
    expect(reloaded.map((item) => item.plan.id).toList(), [
      'plan-b',
      'plan-a',
      'plan-d',
      'plan-c',
    ]);
  });

  test('createPlan records linked down payment and upfront purchase expenses', () async {
    final h = await loaded();
    final purchaseDate = DateTime(2026, 1, 5);
    final withBoth = await h.controller.createPlan(
      plan: _plan(
        id: 'purchase-both',
        kind: InstallmentKind.purchase,
        currency: 'usd',
        title: 'Laptop',
        providerName: 'Bank',
        totalPrincipal: 300,
        downPayment: 50,
        totalFee: 30,
                purchaseDate: purchaseDate,
        accountingMode: InstallmentAccountingMode.purchaseUpfront,
      ),
      recordDownPaymentTx: true,
      recordUpfrontPurchaseTx: true,
    );
    final bothRows = h.transactions
        .where((tx) => tx.installmentPlanId == withBoth.plan.id)
        .toList();
    expect(bothRows.map((tx) => tx.amount).toSet(), {50.0, 300.0});
    expect(bothRows.every((tx) => tx.type == TransactionType.expense), isTrue);
    expect(bothRows.every((tx) => tx.category == 'shopping'), isTrue);
    expect(bothRows.every((tx) => tx.date == purchaseDate), isTrue);
    expect(bothRows.every((tx) => tx.currency == Currency.usd), isTrue);
    expect(bothRows.every((tx) => tx.fxRateAtCharge == 7.1), isTrue);
    expect(bothRows.every((tx) => tx.fxBaseCurrency == Currency.cny), isTrue);

    final onlyUpfront = await h.controller.createPlan(
      plan: _plan(
        id: 'purchase-upfront-only',
        kind: InstallmentKind.purchase,
        totalPrincipal: 300,
        downPayment: 50,
                purchaseDate: purchaseDate,
        accountingMode: InstallmentAccountingMode.purchaseUpfront,
      ),
      recordUpfrontPurchaseTx: true,
    );
    final upfrontRow = h.transactions.singleWhere(
      (tx) => tx.installmentPlanId == onlyUpfront.plan.id,
    );
    expect(upfrontRow.amount, 350);
  });

  test('markPeriodPaid books totals or fees only and undo restores it', () async {
    final h = await loaded();
    final full = await h.controller.createPlan(
      plan: _plan(
        id: 'full',
        totalPrincipal: 300,
        totalFee: 30,
                      ),
    );
    final first = full.schedules.first;
    await h.controller.markPeriodPaid(
      'full',
      first.id,
      paidDate: DateTime(2026, 2, 12),
    );
    var item = h.plans.singleWhere((entry) => entry.plan.id == 'full');
    expect(item.schedules.first.status, InstallmentScheduleStatus.paid);
    expect(item.schedules.first.paidDate, DateTime(2026, 2, 12));
    expect(item.schedules.first.transactionId, isNotNull);
    final firstTx = h.transactions.singleWhere(
      (tx) => tx.id == item.schedules.first.transactionId,
    );
    expect(firstTx.amount, 110);
    expect(firstTx.installmentPlanId, 'full');

    await h.controller.markPeriodPaid('full', first.id);
    expect(
      h.transactions.where((tx) => tx.installmentPlanId == 'full'),
      hasLength(1),
    );

    for (final schedule in item.schedules.where((s) => s.isPending).toList()) {
      await h.controller.markPeriodPaid(
        'full',
        schedule.id,
        paidDate: DateTime(2026, 3, 10),
      );
    }
    item = h.plans.singleWhere((entry) => entry.plan.id == 'full');
    expect(item.plan.status, InstallmentPlanStatus.completed);
    expect(item.paidCount, 3);

    final last = item.schedules.last;
    final lastTxId = last.transactionId!;
    await h.controller.undoPeriodPaid('full', last.id);
    item = h.plans.singleWhere((entry) => entry.plan.id == 'full');
    expect(item.plan.status, InstallmentPlanStatus.active);
    final undone = item.schedules.singleWhere((s) => s.id == last.id);
    expect(undone.status, InstallmentScheduleStatus.pending);
    expect(undone.paidDate, isNull);
    expect(undone.transactionId, isNull);
    expect(h.transactions.any((tx) => tx.id == lastTxId), isFalse);

    final feeOnly = await h.controller.createPlan(
      plan: _plan(
        id: 'fee-only',
        totalPrincipal: 300,
        totalFee: 30,
                accountingMode: InstallmentAccountingMode.feeOnly,
      ),
    );
    await h.controller.markPeriodPaid(
      'fee-only',
      feeOnly.schedules.first.id,
      paidDate: DateTime(2026, 2, 12),
    );
    final feeTx = h.transactions.singleWhere(
      (tx) => tx.installmentPlanId == 'fee-only',
    );
    expect(feeTx.amount, 10);

    final freeOnly = await h.controller.createPlan(
      plan: _plan(
        id: 'fee-zero',
        totalPrincipal: 300,
        totalFee: 0,
        totalPeriods: 1,
        accountingMode: InstallmentAccountingMode.feeOnly,
      ),
    );
    await h.controller.markPeriodPaid(
      'fee-zero',
      freeOnly.schedules.first.id,
      paidDate: DateTime(2026, 2, 12),
    );
    final zeroItem = h.plans.singleWhere((entry) => entry.plan.id == 'fee-zero');
    expect(zeroItem.plan.status, InstallmentPlanStatus.completed);
    expect(zeroItem.schedules.first.transactionId, isNull);
    expect(h.transactions.any((tx) => tx.installmentPlanId == 'fee-zero'), isFalse);
  });

  test('settlePlanEarly waives pending periods and books the right amount', () async {
    final h = await loaded();
    final full = await h.controller.createPlan(
      plan: _plan(
        id: 'settle-full',
        totalPrincipal: 300,
        totalFee: 30,
                      ),
    );
    await h.controller.markPeriodPaid(
      'settle-full',
      full.schedules.first.id,
      paidDate: DateTime(2026, 2, 10),
    );
    final settleDate = DateTime(2026, 3);
    await h.controller.settlePlanEarly(
      'settle-full',
      settlementFee: 5,
      settleDate: settleDate,
    );
    var item = h.plans.singleWhere((entry) => entry.plan.id == 'settle-full');
    expect(item.plan.status, InstallmentPlanStatus.settledEarly);
    expect(item.schedules.where((s) => s.isPaid), hasLength(1));
    expect(item.schedules.where((s) => s.isWaived), hasLength(2));
    expect(
      item.schedules.where((s) => s.isWaived).every((s) => s.paidDate == settleDate),
      isTrue,
    );
    expect(item.remainingCount, 0);
    final settleRows = h.transactions
        .where((tx) => tx.installmentPlanId == 'settle-full')
        .toList();
    expect(settleRows.map((tx) => tx.amount).toSet(), {110.0, 205.0});

    await h.controller.settlePlanEarly(
      'settle-full',
      settlementFee: 5,
      settleDate: settleDate,
    );
    expect(
      h.transactions.where((tx) => tx.installmentPlanId == 'settle-full'),
      hasLength(2),
    );

    await h.controller.createPlan(
      plan: _plan(
        id: 'settle-fee',
        totalPrincipal: 300,
        totalFee: 30,
                accountingMode: InstallmentAccountingMode.feeOnly,
      ),
    );
    await h.controller.settlePlanEarly(
      'settle-fee',
      settlementFee: 5,
      settleDate: settleDate,
    );
    item = h.plans.singleWhere((entry) => entry.plan.id == 'settle-fee');
    expect(item.plan.status, InstallmentPlanStatus.settledEarly);
    final feeRows = h.transactions
        .where((tx) => tx.installmentPlanId == 'settle-fee')
        .toList();
    expect(feeRows.single.amount, 5);
  });

  test('updatePlanReminders normalizes lead days and reschedules', () async {
    final h = await loaded();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final firstDue = DateTime(today.year, today.month, today.day + 20);
    final created = await h.controller.createPlan(
      plan: _plan(
        id: 'reminders',
        totalPeriods: 1,
        firstDueDate: firstDue,
        repaymentDay: firstDue.day,
        reminderLeadDays: [3],
      ),
    );
    expect(created.plan.reminderLeadDays, [3]);

    await h.controller.updatePlanReminders('reminders', [7, 1, 3, 1, -2]);
    final item = h.plans.single;
    expect(item.plan.reminderLeadDays, [1, 3, 7]);
    final stored = await h.db.getAllInstallmentPlans();
    expect(stored.single.reminderLeadDays, [1, 3, 7]);

    await h.controller.scheduleNotifications();
    expect(h.notifications.scheduled, hasLength(3));
    final ids = h.notifications.scheduled.map((n) => n.id).toList()..sort();
    expect(ids, [20000, 20001, 20002]);
    final expected = <DateTime>[
      for (final lead in [1, 3, 7])
        DateTime(firstDue.year, firstDue.month, firstDue.day - lead, 9),
    ]..sort();
    final actual = h.notifications.scheduled.map((n) => n.date).toList()
      ..sort();
    expect(actual, expected);
  });

  test('deletePlan unlinks or deletes linked transactions', () async {
    final h = await loaded();
    final keep = await h.controller.createPlan(
      plan: _plan(
        id: 'keep-tx',
        kind: InstallmentKind.purchase,
        totalPrincipal: 300,
        downPayment: 50,
              ),
      recordDownPaymentTx: true,
    );
    expect(
      h.transactions.where((tx) => tx.installmentPlanId == keep.plan.id),
      hasLength(1),
    );
    await h.controller.deletePlan(keep.plan.id);
    expect(h.plans, isEmpty);
    final keptTx = h.transactions.singleWhere((tx) => tx.amount == 50);
    expect(keptTx.installmentPlanId, isNull);

    final drop = await h.controller.createPlan(
      plan: _plan(
        id: 'drop-tx',
        kind: InstallmentKind.purchase,
        totalPrincipal: 200,
        downPayment: 20,
        totalPeriods: 2,
      ),
      recordDownPaymentTx: true,
    );
    final dropTxId = h.transactions
        .singleWhere((tx) => tx.installmentPlanId == drop.plan.id)
        .id;
    await h.controller.deletePlan(drop.plan.id, deleteLinkedTransactions: true);
    expect(h.transactions.any((tx) => tx.id == dropTxId), isFalse);
    expect(h.transactions, hasLength(1));
    expect(await h.db.getAllInstallmentPlans(), isEmpty);
  });

  test('scheduleNotifications plans every lead day in the 20000 range', () async {
    final h = await loaded();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final firstDue = DateTime(today.year, today.month, today.day + 20);
    final created = await h.controller.createPlan(
      plan: _plan(
        id: 'multi',
        totalPeriods: 2,
        firstDueDate: firstDue,
        repaymentDay: firstDue.day,
        reminderLeadDays: [7, 0, 3, 1, 1],
      ),
    );
    await h.controller.scheduleNotifications();

    expect(created.plan.reminderLeadDays, [0, 1, 3, 7]);
    expect(h.notifications.cancelRangeCalls, greaterThanOrEqualTo(1));
    expect(h.notifications.scheduled, hasLength(8));
    expect(
      h.notifications.scheduled.map((n) => n.id).toSet(),
      {for (var i = 0; i < 8; i++) kInstallmentNotificationIdStart + i},
    );
    final expectedDates = <DateTime>[
      for (final schedule in created.schedules)
        for (final lead in created.plan.reminderLeadDays)
          DateTime(
            schedule.dueDate.year,
            schedule.dueDate.month,
            schedule.dueDate.day - lead,
            9,
          ),
    ]..sort();
    final actualDates = h.notifications.scheduled.map((n) => n.date).toList()
      ..sort();
    expect(actualDates, expectedDates);
    expect(h.notifications.scheduled.every((n) => n.body.isNotEmpty), isTrue);

    await h.controller.scheduleNotifications();
    expect(h.notifications.scheduled, hasLength(8));
  });

  test('subscription rescheduling never clears installment reminders', () async {
    final h = await loaded();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final firstDue = DateTime(today.year, today.month, today.day + 20);
    await h.controller.createPlan(
      plan: _plan(
        id: 'isolated',
        totalPeriods: 1,
        firstDueDate: firstDue,
        repaymentDay: firstDue.day,
        reminderLeadDays: [0],
      ),
    );
    await h.controller.scheduleNotifications();
    expect(h.notifications.scheduled.single.id, 20000);

    await h.container.read(subsControllerProvider.notifier).scheduleNotifications();
    expect(h.notifications.cancelAllCount, 0);
    expect(h.notifications.scheduled.any((n) => n.id == 20000), isTrue);
    expect(h.notifications.scheduled, hasLength(1));
  });

  test('desktop sweep shows due periods once per day in its own range', () async {
    final h = await loaded();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await h.controller.createPlan(
      plan: _plan(
        id: 'due-today',
        totalPeriods: 1,
        firstDueDate: today,
        repaymentDay: today.day,
        reminderLeadDays: [0],
      ),
    );
    await h.controller.sweepDesktopReminders();
    if (!isDesktopPlatform) {
      expect(h.notifications.shown, isEmpty);
      return;
    }
    expect(h.notifications.shown, isNotEmpty);
    final shownCount = h.notifications.shown.length;
    expect(h.notifications.shown.map((n) => n.id).toList(), [
      for (var i = 0; i < shownCount; i++) kInstallmentDesktopSweepIdStart + i,
    ]);
    await h.controller.sweepDesktopReminders();
    expect(h.notifications.shown, hasLength(shownCount));
  });

  test('createPlan with custom period amounts builds matching schedules', () async {
    final h = await loaded();
    final created = await h.controller.createPlan(
      plan: _plan(
        id: 'custom-amounts',
        title: 'Custom',
        totalPrincipal: 999,
        totalFee: 55,
        totalPeriods: 5,
      ),
      customPeriodAmounts: const [138.83, 138.74, 121.49],
    );

    expect(created.plan.totalPrincipal, 399.06);
    expect(created.plan.totalFee, 0.0);
    expect(created.plan.totalPeriods, 3);
    expect(created.plan.feeMode, InstallmentFeeMode.interestFree);
    expect(created.plan.feeFreePeriods, 0);
    expect(created.plan.status, InstallmentPlanStatus.active);
    expect(
      created.schedules.map((s) => s.periodIndex).toList(),
      [1, 2, 3],
    );
    expect(
      created.schedules.map((s) => s.principalAmount).toList(),
      [138.83, 138.74, 121.49],
    );
    expect(created.schedules.every((s) => s.feeAmount == 0), isTrue);
    expect(created.schedules.map((s) => s.dueDate).toList(), [
      DateTime(2026, 2, 10),
      DateTime(2026, 3, 10),
      DateTime(2026, 4, 10),
    ]);

    final stored = (await h.db.getAllInstallmentPlans()).single;
    expect(stored.totalPrincipal, 399.06);
    expect(stored.totalFee, 0.0);
    expect(stored.totalPeriods, 3);
  });

  test('partial payments accumulate and undo deletes every linked row', () async {
    final h = await loaded();
    final created = await h.controller.createPlan(
      plan: _plan(id: 'partial', totalPrincipal: 100, totalPeriods: 1),
    );
    final scheduleId = created.schedules.single.id;

    await h.controller.recordPartialPayment(
      'partial',
      scheduleId,
      amount: 40,
      paidDate: DateTime(2026, 2, 12),
    );
    var item = h.plans.singleWhere((entry) => entry.plan.id == 'partial');
    var schedule = item.schedules.single;
    expect(schedule.status, InstallmentScheduleStatus.pending);
    expect(schedule.paidAmount, 40);
    expect(schedule.remainingAmount, 60);
    expect(schedule.isPartiallyPaid, isTrue);
    final firstRows = h.transactions
        .where((tx) => tx.installmentPlanId == 'partial')
        .toList();
    expect(firstRows, hasLength(1));
    expect(firstRows.single.amount, 40);
    final firstTxId = firstRows.single.id;
    expect(schedule.transactionId, firstTxId);

    await h.controller.recordPartialPayment(
      'partial',
      scheduleId,
      amount: 60,
      paidDate: DateTime(2026, 2, 13),
    );
    item = h.plans.singleWhere((entry) => entry.plan.id == 'partial');
    schedule = item.schedules.single;
    expect(schedule.status, InstallmentScheduleStatus.paid);
    expect(schedule.paidAmount, 100);
    expect(schedule.remainingAmount, 0);
    expect(schedule.isPartiallyPaid, isFalse);
    final secondRows = h.transactions
        .where((tx) => tx.installmentPlanId == 'partial')
        .toList();
    expect(secondRows, hasLength(2));
    expect(secondRows.map((tx) => tx.amount).toSet(), {40.0, 60.0});
    final secondTxId = secondRows.singleWhere((tx) => tx.id != firstTxId).id;
    expect(schedule.transactionId, isNotNull);
    final linkedIds = schedule.transactionId!.split(',');
    expect(linkedIds, hasLength(2));
    expect(linkedIds, containsAll(<String>[firstTxId, secondTxId]));
    expect(item.plan.status, InstallmentPlanStatus.completed);

    await h.controller.undoPeriodPaid('partial', scheduleId);
    item = h.plans.singleWhere((entry) => entry.plan.id == 'partial');
    schedule = item.schedules.single;
    expect(item.plan.status, InstallmentPlanStatus.active);
    expect(schedule.status, InstallmentScheduleStatus.pending);
    expect(schedule.paidAmount, 0);
    expect(schedule.isPartiallyPaid, isFalse);
    expect(schedule.paidDate, isNull);
    expect(schedule.transactionId, isNull);
    expect(schedule.remainingAmount, 100);
    expect(
      h.transactions.where((tx) => tx.installmentPlanId == 'partial'),
      isEmpty,
    );
    expect(
      (await h.db.getAll()).where((tx) => tx.installmentPlanId == 'partial'),
      isEmpty,
    );
    final storedSchedule = (await h.db.getAllInstallmentSchedules()).single;
    expect(storedSchedule.status, InstallmentScheduleStatus.pending);
    expect(storedSchedule.paidAmount, 0);
    expect(storedSchedule.transactionId, isNull);
  });

  test('updateScheduleEntry recomputes totals and auto-pays covered periods', () async {
    final h = await loaded();
    final created = await h.controller.createPlan(
      plan: _plan(id: 'edit-schedule', totalFee: 30),
    );
    final firstId = created.schedules[0].id;
    final secondId = created.schedules[1].id;

    await h.controller.updateScheduleEntry(
      'edit-schedule',
      firstId,
      principalAmount: 150,
      feeAmount: 20,
      dueDate: DateTime(2026, 2, 20),
    );
    var item = h.plans.singleWhere((entry) => entry.plan.id == 'edit-schedule');
    expect(item.plan.totalPrincipal, 350);
    expect(item.plan.totalFee, 40);
    var edited = item.schedules.singleWhere((s) => s.id == firstId);
    expect(edited.principalAmount, 150);
    expect(edited.feeAmount, 20);
    expect(edited.dueDate, DateTime(2026, 2, 20));

    h.container.invalidate(installmentsControllerProvider);
    var reloaded = await h.container.read(
      installmentsControllerProvider.future,
    );
    item = reloaded.singleWhere((entry) => entry.plan.id == 'edit-schedule');
    expect(item.plan.totalPrincipal, 350);
    expect(item.plan.totalFee, 40);
    edited = item.schedules.singleWhere((s) => s.id == firstId);
    expect(edited.principalAmount, 150);
    expect(edited.feeAmount, 20);
    expect(edited.dueDate, DateTime(2026, 2, 20));

    await h.controller.recordPartialPayment(
      'edit-schedule',
      secondId,
      amount: 40,
      paidDate: DateTime(2026, 3, 5),
    );
    item = h.plans.singleWhere((entry) => entry.plan.id == 'edit-schedule');
    var second = item.schedules.singleWhere((s) => s.id == secondId);
    expect(second.isPartiallyPaid, isTrue);
    expect(second.paidAmount, 40);

    await h.controller.updateScheduleEntry(
      'edit-schedule',
      secondId,
      principalAmount: 40,
      feeAmount: 0,
      dueDate: DateTime(2026, 3, 18),
    );
    item = h.plans.singleWhere((entry) => entry.plan.id == 'edit-schedule');
    second = item.schedules.singleWhere((s) => s.id == secondId);
    expect(second.status, InstallmentScheduleStatus.paid);
    expect(second.paidAmount, 40);
    expect(second.remainingAmount, 0);
    expect(second.dueDate, DateTime(2026, 3, 18));
    expect(item.plan.totalPrincipal, 290);
    expect(item.plan.totalFee, 30);

    h.container.invalidate(installmentsControllerProvider);
    reloaded = await h.container.read(installmentsControllerProvider.future);
    item = reloaded.singleWhere((entry) => entry.plan.id == 'edit-schedule');
    expect(item.plan.totalPrincipal, 290);
    expect(item.plan.totalFee, 30);
    final stored = item.schedules.singleWhere((s) => s.id == secondId);
    expect(stored.principalAmount, 40);
    expect(stored.feeAmount, 0);
    expect(stored.status, InstallmentScheduleStatus.paid);
    expect(stored.paidAmount, 40);
    expect(stored.dueDate, DateTime(2026, 3, 18));
  });

  test('updatePlanDetails persists edits and clears billing day', () async {
    final h = await loaded();
    await h.controller.createPlan(
      plan: _plan(
        id: 'details',
        title: 'Old',
      ).copyWith(billingDay: 5, note: 'initial'),
    );

    await h.controller.updatePlanDetails(
      'details',
      title: '  New Title  ',
      billingDay: 15,
      repaymentDay: 20,
      note: 'updated note',
    );
    var item = h.plans.singleWhere((entry) => entry.plan.id == 'details');
    expect(item.plan.title, 'New Title');
    expect(item.plan.billingDay, 15);
    expect(item.plan.repaymentDay, 20);
    expect(item.plan.note, 'updated note');

    h.container.invalidate(installmentsControllerProvider);
    var reloaded = await h.container.read(
      installmentsControllerProvider.future,
    );
    item = reloaded.singleWhere((entry) => entry.plan.id == 'details');
    expect(item.plan.title, 'New Title');
    expect(item.plan.billingDay, 15);
    expect(item.plan.repaymentDay, 20);
    expect(item.plan.note, 'updated note');

    await h.controller.updatePlanDetails('details', clearBillingDay: true);
    item = h.plans.singleWhere((entry) => entry.plan.id == 'details');
    expect(item.plan.billingDay, isNull);
    expect(item.plan.title, 'New Title');
    expect(item.plan.repaymentDay, 20);
    expect(item.plan.note, 'updated note');

    h.container.invalidate(installmentsControllerProvider);
    reloaded = await h.container.read(installmentsControllerProvider.future);
    item = reloaded.singleWhere((entry) => entry.plan.id == 'details');
    expect(item.plan.billingDay, isNull);
    expect(item.plan.title, 'New Title');
    expect(item.plan.repaymentDay, 20);
    expect(item.plan.note, 'updated note');
    final stored = (await h.db.getAllInstallmentPlans()).single;
    expect(stored.billingDay, isNull);
    expect(stored.title, 'New Title');
    expect(stored.repaymentDay, 20);
    expect(stored.note, 'updated note');
  });
}
