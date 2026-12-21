import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/daily_transaction.dart';
import '../models/installment_plan.dart';
import '../models/money.dart';
import '../models/settings_view_model.dart';
import '../services/transactions_db.dart';
import '../utils/installment_notification_plan.dart';
import '../utils/notification_plan.dart';
import '../utils/notification_service.dart';
import '../utils/notification_sync.dart';
import 'settings_controller.dart';
import 'transactions_controller.dart';

/// Hand-written (no build_runner) provider for installment plans and their
/// per-period schedules.
final installmentsControllerProvider = AsyncNotifierProvider<
  InstallmentsController,
  List<InstallmentPlanWithSchedules>
>(InstallmentsController.new);

double _round2(double v) => (v * 100).round() / 100;

List<String> _splitTxIds(String? raw) {
  final ids = <String>[];
  if (raw == null) return ids;
  for (final part in raw.split(',')) {
    final trimmed = part.trim();
    if (trimmed.isNotEmpty && !ids.contains(trimmed)) {
      ids.add(trimmed);
    }
  }
  return ids;
}

String? _appendTxId(String? existing, String? added) {
  if (added == null || added.isEmpty) return existing;
  final ids = _splitTxIds(existing);
  if (!ids.contains(added)) ids.add(added);
  return ids.join(',');
}

class InstallmentsController
    extends AsyncNotifier<List<InstallmentPlanWithSchedules>> {
  /// SharedPreferences key remembering the last day the desktop sweep ran.
  static const desktopSweepDateKey = 'installment_desktop_sweep_date';

  @override
  Future<List<InstallmentPlanWithSchedules>> build() async {
    final db = await ref.watch(transactionsDbProvider.future);
    return _loadAll(db);
  }

  Future<List<InstallmentPlanWithSchedules>> _loadAll(TransactionsDb db) async {
    final plans = await db.getAllInstallmentPlans();
    final schedules = await db.getAllInstallmentSchedules();
    final schedulesByPlan = <String, List<InstallmentSchedule>>{};
    for (final schedule in schedules) {
      schedulesByPlan.putIfAbsent(schedule.planId, () => []).add(schedule);
    }
    return _sorted([
      for (final plan in plans)
        InstallmentPlanWithSchedules(
          plan: plan,
          schedules: schedulesByPlan[plan.id] ?? const <InstallmentSchedule>[],
        ),
    ]);
  }

  List<InstallmentPlanWithSchedules> get _currentPlans =>
      state.value ?? const <InstallmentPlanWithSchedules>[];

  InstallmentPlanWithSchedules? _planById(String planId) {
    for (final item in _currentPlans) {
      if (item.plan.id == planId) return item;
    }
    return null;
  }

  List<InstallmentPlanWithSchedules> _sorted(
    List<InstallmentPlanWithSchedules> items,
  ) => [...items]..sort(_compareItems);

  int _compareItems(
    InstallmentPlanWithSchedules a,
    InstallmentPlanWithSchedules b,
  ) {
    final aActive = a.plan.status == InstallmentPlanStatus.active;
    final bActive = b.plan.status == InstallmentPlanStatus.active;
    if (aActive != bActive) return aActive ? -1 : 1;
    if (aActive) {
      final aDue = a.nextPendingSchedule?.dueDate;
      final bDue = b.nextPendingSchedule?.dueDate;
      if (aDue != null && bDue != null) {
        final byDue = aDue.compareTo(bDue);
        if (byDue != 0) return byDue;
      } else if (aDue != null) {
        return -1;
      } else if (bDue != null) {
        return 1;
      }
    }
    final byCreated = b.plan.createdAt.compareTo(a.plan.createdAt);
    if (byCreated != 0) return byCreated;
    return a.plan.id.compareTo(b.plan.id);
  }

  void _setPlans(List<InstallmentPlanWithSchedules> plans) {
    state = AsyncData(_sorted(plans));
  }

  void _replaceItem(InstallmentPlanWithSchedules item) {
    final current = _currentPlans;
    final exists = current.any((entry) => entry.plan.id == item.plan.id);
    _setPlans([
      if (exists)
        for (final entry in current)
          if (entry.plan.id == item.plan.id) item else entry
      else ...[...current, item],
    ]);
  }

  List<int> _normalizeLeadDays(Iterable<int> days) {
    final normalized = days.where((day) => day >= 0).toSet().toList()..sort();
    return normalized;
  }

  /// Records an expense linked to [plan] straight through the transactions
  /// database.
  ///
  /// `TransactionsController.addTransaction` currently accepts no
  /// `installmentPlanId` and returns `void`, so this controller inserts the
  /// [DailyTransaction] itself (freezing the charge-time rate the same way)
  /// and refreshes the transactions controller after the write.
  Future<String?> _recordLinkedTransaction({
    required InstallmentPlan plan,
    required double amount,
    required DateTime date,
    required String note,
  }) async {
    if (amount <= 0) return null;
    final db = await ref.read(transactionsDbProvider.future);
    final currency = Currency.fromCode(plan.currency);
    final settings = ref.read(settingsControllerProvider).value;
    double? rate;
    Currency? base;
    if (settings != null && currency != null && currency != settings.currency) {
      rate = settings.rateFor(currency);
      base = rate == null ? null : settings.currency;
    }
    final tx = DailyTransaction(
      id: DailyTransaction.newId(),
      amount: amount,
      type: TransactionType.expense,
      category: plan.category,
      date: date,
      note: note.trim(),
      currency: currency,
      fxRateAtCharge: rate,
      fxBaseCurrency: base,
      installmentPlanId: plan.id,
    );
    await db.insert(tx);
    ref.invalidate(transactionsControllerProvider);
    ref.invalidate(transactionsInRangeProvider);
    await ref.read(transactionsControllerProvider.future);
    return tx.id;
  }

  Future<InstallmentPlanWithSchedules> createPlan({
    required InstallmentPlan plan,
    int initialPaidCount = 0,
    bool recordDownPaymentTx = false,
    bool recordUpfrontPurchaseTx = false,
    List<double>? customPeriodAmounts,
    List<DateTime>? customDueDates,
  }) async {
    final List<InstallmentSchedule> schedules;
    final InstallmentPlan normalizedPlan;
    if (customPeriodAmounts != null && customPeriodAmounts.isNotEmpty) {
      schedules = generateCustomSchedules(
        plan: plan,
        periodAmounts: customPeriodAmounts,
        initialPaidCount: initialPaidCount,
        dueDates: customDueDates,
      );
      normalizedPlan = plan.copyWith(
        totalPrincipal: _round2(
          schedules.fold<double>(0, (sum, s) => sum + s.principalAmount),
        ),
        totalFee: 0,
        feeMode: InstallmentFeeMode.interestFree,
        feeFreePeriods: 0,
        totalPeriods: customPeriodAmounts.length,
        reminderLeadDays: _normalizeLeadDays(plan.reminderLeadDays),
        status: deriveInstallmentPlanStatus(schedules),
      );
    } else {
      schedules = generateInstallmentSchedules(
        plan: plan,
        initialPaidCount: initialPaidCount,
      );
      normalizedPlan = plan.copyWith(
        reminderLeadDays: _normalizeLeadDays(plan.reminderLeadDays),
        status: deriveInstallmentPlanStatus(schedules),
      );
    }
    final db = await ref.read(transactionsDbProvider.future);
    await db.insertInstallmentPlanWithSchedules(normalizedPlan, schedules);

    if (normalizedPlan.kind == InstallmentKind.purchase &&
        recordDownPaymentTx &&
        normalizedPlan.downPayment > 0) {
      await _recordLinkedTransaction(
        plan: normalizedPlan,
        amount: normalizedPlan.downPayment,
        date: normalizedPlan.purchaseDate,
        note: 'installments.tx_note_down_payment'.tr(
          args: [normalizedPlan.providerName, normalizedPlan.title],
        ),
      );
    }

    if (normalizedPlan.kind == InstallmentKind.purchase &&
        normalizedPlan.accountingMode ==
            InstallmentAccountingMode.purchaseUpfront &&
        recordUpfrontPurchaseTx &&
        normalizedPlan.totalPrincipal > 0) {
      final amount =
          normalizedPlan.totalPrincipal +
          (recordDownPaymentTx ? 0 : normalizedPlan.downPayment);
      await _recordLinkedTransaction(
        plan: normalizedPlan,
        amount: amount,
        date: normalizedPlan.purchaseDate,
        note: 'installments.tx_note_upfront'.tr(
          args: [normalizedPlan.providerName, normalizedPlan.title],
        ),
      );
    }

    final item = InstallmentPlanWithSchedules(
      plan: normalizedPlan,
      schedules: schedules,
    );
    _replaceItem(item);
    unawaited(scheduleNotifications());
    return item;
  }

  Future<void> markPeriodPaid(
    String planId,
    String scheduleId, {
    DateTime? paidDate,
  }) async {
    final item = _planById(planId);
    if (item == null) return;
    final schedule = item.schedules
        .where((candidate) => candidate.id == scheduleId)
        .firstOrNull;
    if (schedule == null || !schedule.isPending) return;

    final plan = item.plan;
    final actualDate = paidDate ?? DateTime.now();
    final remaining = schedule.remainingAmount;
    final txAmount = remaining <= 0.0001
        ? 0.0
        : switch (plan.accountingMode) {
            InstallmentAccountingMode.perPeriodFull => remaining,
            InstallmentAccountingMode.feeOnly ||
            InstallmentAccountingMode.purchaseUpfront =>
              schedule.remainingFee,
          };
    String? txId;
    if (txAmount > 0) {
      txId = await _recordLinkedTransaction(
        plan: plan,
        amount: txAmount,
        date: actualDate,
        note: 'installments.tx_note_period'.tr(
          args: [
            plan.providerName,
            '${schedule.periodIndex}',
            '${plan.totalPeriods}',
            plan.title.trim(),
          ],
        ),
      );
    }

    final updatedSchedule = schedule.copyWith(
      status: InstallmentScheduleStatus.paid,
      paidAmount: schedule.totalAmount,
      paidDate: actualDate,
      transactionId: _appendTxId(schedule.transactionId, txId),
    );
    final updatedSchedules = [
      for (final candidate in item.schedules)
        if (candidate.id == schedule.id) updatedSchedule else candidate,
    ];
    final updatedPlan = plan.copyWith(
      status: deriveInstallmentPlanStatus(updatedSchedules),
    );
    final db = await ref.read(transactionsDbProvider.future);
    await db.updateInstallmentPlanAndSchedules(updatedPlan, [
      updatedSchedule,
    ]);
    _replaceItem(
      InstallmentPlanWithSchedules(
        plan: updatedPlan,
        schedules: updatedSchedules,
      ),
    );
    unawaited(scheduleNotifications());
  }

  Future<void> recordPartialPayment(
    String planId,
    String scheduleId, {
    required double amount,
    DateTime? paidDate,
  }) async {
    if (amount <= 0) return;
    final item = _planById(planId);
    if (item == null) return;
    final schedule = item.schedules
        .where((candidate) => candidate.id == scheduleId)
        .firstOrNull;
    if (schedule == null ||
        !schedule.isPending ||
        schedule.remainingAmount <= 0.0001) {
      return;
    }

    final plan = item.plan;
    final actualDate = paidDate ?? DateTime.now();
    final applied = _round2(math.min(amount, schedule.remainingAmount));
    if (applied <= 0) return;
    final txAmount = switch (plan.accountingMode) {
      InstallmentAccountingMode.perPeriodFull => applied,
      InstallmentAccountingMode.feeOnly ||
      InstallmentAccountingMode.purchaseUpfront => math.min(
        applied,
        schedule.remainingFee,
      ),
    };
    String? txId;
    if (txAmount > 0) {
      txId = await _recordLinkedTransaction(
        plan: plan,
        amount: txAmount,
        date: actualDate,
        note: 'installments.tx_note_partial'.tr(
          args: [
            plan.providerName,
            '${schedule.periodIndex}',
            '${plan.totalPeriods}',
            plan.title.trim(),
          ],
        ),
      );
    }

    final nextPaidAmount = _round2(schedule.effectivePaidAmount + applied);
    final isFullyPaid = nextPaidAmount >= schedule.totalAmount - 0.001;
    final updatedSchedule = schedule.copyWith(
      status: isFullyPaid
          ? InstallmentScheduleStatus.paid
          : InstallmentScheduleStatus.pending,
      paidAmount: isFullyPaid ? schedule.totalAmount : nextPaidAmount,
      paidDate: actualDate,
      transactionId: _appendTxId(schedule.transactionId, txId),
    );
    final updatedSchedules = [
      for (final candidate in item.schedules)
        if (candidate.id == schedule.id) updatedSchedule else candidate,
    ];
    final updatedPlan = plan.copyWith(
      status: deriveInstallmentPlanStatus(updatedSchedules),
    );
    final db = await ref.read(transactionsDbProvider.future);
    await db.updateInstallmentPlanAndSchedules(updatedPlan, [
      updatedSchedule,
    ]);
    _replaceItem(
      InstallmentPlanWithSchedules(
        plan: updatedPlan,
        schedules: updatedSchedules,
      ),
    );
    unawaited(scheduleNotifications());
  }

  Future<void> undoPeriodPaid(String planId, String scheduleId) async {
    final item = _planById(planId);
    if (item == null) return;
    final schedule = item.schedules
        .where((candidate) => candidate.id == scheduleId)
        .firstOrNull;
    if (schedule == null || (!schedule.isPaid && !schedule.isPartiallyPaid)) {
      return;
    }

    final txIds = _splitTxIds(schedule.transactionId);
    if (txIds.isNotEmpty) {
      await ref.read(transactionsControllerProvider.future);
      final transactionsController = ref.read(
        transactionsControllerProvider.notifier,
      );
      for (final txId in txIds) {
        try {
          await transactionsController.deleteTransaction(txId);
        } catch (e) {
          debugPrint('Failed to delete installment transaction $txId: $e');
        }
      }
    }

    final updatedSchedule = InstallmentSchedule(
      id: schedule.id,
      planId: schedule.planId,
      periodIndex: schedule.periodIndex,
      dueDate: schedule.dueDate,
      principalAmount: schedule.principalAmount,
      feeAmount: schedule.feeAmount,
    );
    final updatedSchedules = [
      for (final candidate in item.schedules)
        if (candidate.id == schedule.id) updatedSchedule else candidate,
    ];
    final updatedPlan = item.plan.copyWith(
      status: deriveInstallmentPlanStatus(updatedSchedules),
    );
    final db = await ref.read(transactionsDbProvider.future);
    await db.updateInstallmentPlanAndSchedules(updatedPlan, [
      updatedSchedule,
    ]);
    _replaceItem(
      InstallmentPlanWithSchedules(
        plan: updatedPlan,
        schedules: updatedSchedules,
      ),
    );
    unawaited(scheduleNotifications());
  }

  Future<void> settlePlanEarly(
    String planId, {
    double settlementFee = 0,
    DateTime? settleDate,
    bool recordSettlementTx = true,
  }) async {
    final item = _planById(planId);
    if (item == null) return;
    final plan = item.plan;
    if (plan.status != InstallmentPlanStatus.active) return;
    final pendingSchedules = item.schedules
        .where((schedule) => schedule.isPending)
        .toList();
    if (pendingSchedules.isEmpty) return;

    final actualDate = settleDate ?? DateTime.now();
    final remainingPrincipal = _round2(
      pendingSchedules.fold<double>(
        0,
        (sum, schedule) => sum + schedule.remainingPrincipal,
      ),
    );
    final updatedSchedules = [
      for (final schedule in item.schedules)
        if (schedule.isPending)
          schedule.copyWith(
            status: InstallmentScheduleStatus.waived,
            paidDate: actualDate,
          )
        else
          schedule,
    ];
    final updatedPlan = plan.copyWith(
      status: InstallmentPlanStatus.settledEarly,
    );

    if (recordSettlementTx) {
      final amount = switch (plan.accountingMode) {
        InstallmentAccountingMode.perPeriodFull =>
          remainingPrincipal + settlementFee,
        InstallmentAccountingMode.feeOnly ||
        InstallmentAccountingMode.purchaseUpfront => settlementFee,
      };
      if (amount > 0) {
        await _recordLinkedTransaction(
          plan: updatedPlan,
          amount: amount,
          date: actualDate,
          note: 'installments.tx_note_early_settle'.tr(
            args: [plan.providerName, plan.title],
          ),
        );
      }
    }

    final db = await ref.read(transactionsDbProvider.future);
    await db.updateInstallmentPlanAndSchedules(updatedPlan, updatedSchedules);
    _replaceItem(
      InstallmentPlanWithSchedules(
        plan: updatedPlan,
        schedules: updatedSchedules,
      ),
    );
    unawaited(scheduleNotifications());
  }

  Future<void> updateScheduleEntry(
    String planId,
    String scheduleId, {
    required double principalAmount,
    required double feeAmount,
    required DateTime dueDate,
  }) async {
    final item = _planById(planId);
    if (item == null) return;
    final schedule = item.schedules
        .where((candidate) => candidate.id == scheduleId)
        .firstOrNull;
    if (schedule == null) return;

    final newPrincipal = _round2(principalAmount);
    final newFee = _round2(feeAmount);
    final newTotal = _round2(newPrincipal + newFee);
    var nextPaidAmount = schedule.effectivePaidAmount.clamp(0.0, newTotal);
    var nextStatus = schedule.status;
    if (schedule.isPending && nextPaidAmount >= newTotal - 0.001) {
      nextStatus = InstallmentScheduleStatus.paid;
      nextPaidAmount = newTotal;
    } else if (schedule.isPaid && newTotal > nextPaidAmount + 0.001) {
      nextStatus = InstallmentScheduleStatus.pending;
    }
    final updatedSchedule = schedule.copyWith(
      principalAmount: newPrincipal,
      feeAmount: newFee,
      dueDate: DateTime(dueDate.year, dueDate.month, dueDate.day),
      paidAmount: nextPaidAmount,
      status: nextStatus,
    );
    final updatedSchedules = [
      for (final candidate in item.schedules)
        if (candidate.id == schedule.id) updatedSchedule else candidate,
    ];
    final billableSchedules = updatedSchedules.where(
      (candidate) => !candidate.isWaived,
    );
    final totalPrincipal = _round2(
      billableSchedules.fold<double>(
        0,
        (sum, candidate) => sum + candidate.principalAmount,
      ),
    );
    final totalFee = _round2(
      billableSchedules.fold<double>(
        0,
        (sum, candidate) => sum + candidate.feeAmount,
      ),
    );
    final updatedPlan = item.plan.copyWith(
      totalPrincipal: totalPrincipal,
      totalFee: totalFee,
      status: deriveInstallmentPlanStatus(updatedSchedules),
    );
    final db = await ref.read(transactionsDbProvider.future);
    await db.updateInstallmentPlanAndSchedules(updatedPlan, [updatedSchedule]);
    _replaceItem(
      InstallmentPlanWithSchedules(
        plan: updatedPlan,
        schedules: updatedSchedules,
      ),
    );
    unawaited(scheduleNotifications());
  }

  Future<void> updatePlanDetails(
    String planId, {
    String? title,
    int? billingDay,
    bool clearBillingDay = false,
    int? repaymentDay,
    String? note,
  }) async {
    final item = _planById(planId);
    if (item == null) return;
    final trimmedTitle = title?.trim();
    final updatedPlan = item.plan.copyWith(
      title: trimmedTitle == null || trimmedTitle.isEmpty ? null : trimmedTitle,
      billingDay: billingDay,
      clearBillingDay: clearBillingDay,
      repaymentDay: repaymentDay,
      note: note,
    );
    final db = await ref.read(transactionsDbProvider.future);
    await db.updateInstallmentPlan(updatedPlan);
    _replaceItem(
      InstallmentPlanWithSchedules(
        plan: updatedPlan,
        schedules: item.schedules,
      ),
    );
    unawaited(scheduleNotifications());
  }

  Future<void> updatePlanReminders(
    String planId,
    List<int> reminderLeadDays,
  ) async {
    final item = _planById(planId);
    if (item == null) return;
    final updatedPlan = item.plan.copyWith(
      reminderLeadDays: _normalizeLeadDays(reminderLeadDays),
    );
    final db = await ref.read(transactionsDbProvider.future);
    await db.updateInstallmentPlan(updatedPlan);
    _replaceItem(
      InstallmentPlanWithSchedules(
        plan: updatedPlan,
        schedules: item.schedules,
      ),
    );
    unawaited(scheduleNotifications());
  }

  Future<void> deletePlan(
    String planId, {
    bool deleteLinkedTransactions = false,
  }) async {
    final db = await ref.read(transactionsDbProvider.future);
    await db.deleteInstallmentPlan(
      planId,
      deleteLinkedTransactions: deleteLinkedTransactions,
    );
    // Linked rows were either deleted or had their plan id cleared.
    ref.invalidate(transactionsControllerProvider);
    ref.invalidate(transactionsInRangeProvider);
    await ref.read(transactionsControllerProvider.future);
    _setPlans([
      for (final item in _currentPlans)
        if (item.plan.id != planId) item,
    ]);
    unawaited(scheduleNotifications());
  }

  Future<void> _scheduleChain = Future<void>.value();

  /// Installment reminders own their own id range, so a subscription edit
  /// never touches them.
  final _notificationSync = NotificationSync(
    minId: kInstallmentNotificationIdStart,
    maxId: kInstallmentNotificationIdEnd,
  );

  Future<SettingsViewModel?> _settingsWhenLoaded() {
    final loaded = ref.read(settingsControllerProvider).value;
    if (loaded != null) return Future<SettingsViewModel?>.value(loaded);
    return ref
        .read(settingsControllerProvider.future)
        .then<SettingsViewModel?>((s) => s)
        .timeout(const Duration(seconds: 10))
        .catchError((Object _) => null);
  }

  Future<void> scheduleNotifications() {
    final list = _currentPlans;
    final service = ref.read(notificationServiceProvider);
    final settings = _settingsWhenLoaded();
    return _scheduleChain = _scheduleChain.then((_) async {
      try {
        final s = await settings;
        final fireMinutes = s?.reminderMinutes ?? defaultReminderMinutes;
        final title = 'installments.notif_title'.tr();
        final reminders = planInstallmentReminders(
          plans: list,
          now: DateTime.now(),
          reminderMinutes: fireMinutes,
        );
        await _notificationSync.apply(
          service: service,
          desired: [
            for (final reminder in reminders)
              DesiredNotification(
                id: reminder.id,
                title: title,
                body: _reminderBody(reminder),
                date: reminder.fireAt,
              ),
          ],
        );
      } catch (e) {
        debugPrint('Failed to schedule installment reminders: $e');
      }
    });
  }

  /// Drops the incremental reminder cache and re-schedules from scratch,
  /// e.g. after Android exact-alarm precision changes.
  Future<void> forceRescheduleNotifications() {
    _notificationSync.invalidate();
    return scheduleNotifications();
  }

  String _reminderBody(PlannedInstallmentReminder reminder) => _bodyFor(
    title: reminder.title,
    periodIndex: reminder.periodIndex,
    totalPeriods: reminder.totalPeriods,
    leadDays: reminder.leadDays,
  );

  String _bodyFor({
    required String title,
    required int periodIndex,
    required int totalPeriods,
    required int leadDays,
  }) {
    final period = '$periodIndex/$totalPeriods';
    if (leadDays <= 0) {
      return 'installments.notif_body_due_today'.tr(args: [title, period]);
    }
    return 'installments.notif_body_due_in'.tr(
      args: [title, period, '$leadDays'],
    );
  }

  Future<void> sweepDesktopReminders() async {
    if (!isDesktopPlatform) return;
    final plans = state.value;
    if (plans == null) return;
    final now = DateTime.now();
    final day =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(desktopSweepDateKey) == day) return;
      await prefs.setString(desktopSweepDateKey, day);
      final service = ref.read(notificationServiceProvider);
      final title = 'installments.notif_title'.tr();
      final items = dueInstallmentSweeps(plans: plans, now: now);
      for (final (index, item) in items.indexed) {
        await service.showNotification(
          id: kInstallmentDesktopSweepIdStart + index,
          title: title,
          body: _bodyFor(
            title: item.plan.title,
            periodIndex: item.schedule.periodIndex,
            totalPeriods: item.plan.totalPeriods,
            leadDays: item.daysUntilDue,
          ),
        );
      }
    } catch (e) {
      debugPrint('Failed to show desktop installment reminders: $e');
    }
  }
}
