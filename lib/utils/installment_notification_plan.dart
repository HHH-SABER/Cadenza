import '../models/installment_plan.dart';

/// First notification ID reserved for scheduled installment reminders.
const int kInstallmentNotificationIdStart = 20000;

/// iOS keeps at most 64 pending local notifications per app.
const int kInstallmentMaxScheduledNotifications = 64;

/// Last notification ID reserved for scheduled installment reminders.
const int kInstallmentNotificationIdEnd = 20999;

/// First notification ID reserved for desktop same-day sweep popups.
const int kInstallmentDesktopSweepIdStart = 30000;

/// Lead days (days before the due date) the UI offers for installment
/// reminders.
const List<int> kInstallmentSupportedLeadDays = <int>[0, 1, 3, 7];

class PlannedInstallmentReminder {
  const PlannedInstallmentReminder({
    required this.id,
    required this.planId,
    required this.scheduleId,
    required this.periodIndex,
    required this.totalPeriods,
    required this.providerName,
    required this.title,
    required this.dueDate,
    required this.amount,
    required this.currency,
    required this.leadDays,
    required this.fireAt,
  });

  final int id;
  final String planId;
  final String scheduleId;
  final int periodIndex;
  final int totalPeriods;
  final String providerName;
  final String title;
  final DateTime dueDate;
  final double amount;
  final String? currency;
  final int leadDays;
  final DateTime fireAt;
}

/// A pending installment period that the desktop sweep should show a popup
/// for when the app starts or resumes.
class DueInstallmentSweepItem {
  const DueInstallmentSweepItem({
    required this.plan,
    required this.schedule,
    required this.daysUntilDue,
  });

  final InstallmentPlan plan;
  final InstallmentSchedule schedule;

  /// Calendar days from today to the due date (0 = due today, negative when
  /// overdue).
  final int daysUntilDue;
}

typedef _Draft = ({
  InstallmentPlan plan,
  InstallmentSchedule schedule,
  int leadDays,
  DateTime fireAt,
});

/// Pure scheduling plan: which installment reminders to register at [now],
/// firing at [reminderMinutes] after midnight.
///
/// Every pending period of an active plan with reminder lead days gets one
/// reminder per selected lead day. Reminders already in the past are skipped
/// (the plan is rebuilt on every launch and edit, so a passed time must not
/// fire again). The result is sorted by fire time and limited to the
/// [maxCount] soonest reminders, with IDs starting at
/// [kInstallmentNotificationIdStart].
List<PlannedInstallmentReminder> planInstallmentReminders({
  required List<InstallmentPlanWithSchedules> plans,
  required DateTime now,
  required int reminderMinutes,
  int maxCount = kInstallmentMaxScheduledNotifications,
}) {
  if (maxCount <= 0) return const <PlannedInstallmentReminder>[];
  final hour = (reminderMinutes ~/ 60) % 24;
  final minute = reminderMinutes % 60;
  final drafts = <_Draft>[];

  for (final item in plans) {
    final plan = item.plan;
    if (plan.status != InstallmentPlanStatus.active) continue;
    if (plan.reminderLeadDays.isEmpty) continue;
    for (final schedule in item.schedules) {
      if (!schedule.isPending) continue;
      final due = schedule.dueDate;
      for (final leadDay in plan.reminderLeadDays) {
        final fireAt = DateTime(
          due.year,
          due.month,
          due.day - leadDay,
          hour,
          minute,
        );
        if (!fireAt.isAfter(now)) continue;
        drafts.add((
          plan: plan,
          schedule: schedule,
          leadDays: leadDay,
          fireAt: fireAt,
        ));
      }
    }
  }

  drafts.sort((a, b) {
    final byTime = a.fireAt.compareTo(b.fireAt);
    if (byTime != 0) return byTime;
    final byDue = a.schedule.dueDate.compareTo(b.schedule.dueDate);
    if (byDue != 0) return byDue;
    final byPeriod = a.schedule.periodIndex.compareTo(b.schedule.periodIndex);
    if (byPeriod != 0) return byPeriod;
    final byLead = a.leadDays.compareTo(b.leadDays);
    if (byLead != 0) return byLead;
    final byPlan = a.plan.id.compareTo(b.plan.id);
    if (byPlan != 0) return byPlan;
    return a.schedule.id.compareTo(b.schedule.id);
  });

  return [
    for (final (index, draft) in drafts.take(maxCount).indexed)
      PlannedInstallmentReminder(
        id: kInstallmentNotificationIdStart + index,
        planId: draft.plan.id,
        scheduleId: draft.schedule.id,
        periodIndex: draft.schedule.periodIndex,
        totalPeriods: draft.plan.totalPeriods,
        providerName: draft.plan.providerName,
        title: draft.plan.title,
        dueDate: draft.schedule.dueDate,
        amount: draft.schedule.totalAmount,
        currency: draft.plan.currency,
        leadDays: draft.leadDays,
        fireAt: draft.fireAt,
      ),
  ];
}

/// Pending installment periods worth a desktop sweep popup at [now]: due
/// today, overdue, or landing exactly on one of the plan's selected lead
/// days.
List<DueInstallmentSweepItem> dueInstallmentSweeps({
  required List<InstallmentPlanWithSchedules> plans,
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final items = <DueInstallmentSweepItem>[];
  for (final item in plans) {
    final plan = item.plan;
    if (plan.status != InstallmentPlanStatus.active) continue;
    if (plan.reminderLeadDays.isEmpty) continue;
    for (final schedule in item.schedules) {
      if (!schedule.isPending) continue;
      final due = schedule.dueDate;
      final dueOnly = DateTime(due.year, due.month, due.day);
      final daysUntilDue = dueOnly.difference(today).inDays;
      if (daysUntilDue <= 0 || plan.reminderLeadDays.contains(daysUntilDue)) {
        items.add(
          DueInstallmentSweepItem(
            plan: plan,
            schedule: schedule,
            daysUntilDue: daysUntilDue,
          ),
        );
      }
    }
  }
  return items;
}
