import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:table_calendar/table_calendar.dart';

import '../config/router_config.dart';
import '../models/billing.dart';
import '../models/currency.dart';
import '../models/installment_plan.dart';
import '../models/sub_slice.dart';
import '../providers/installments_controller.dart';
import '../providers/settings_controller.dart';
import '../providers/subs_controller.dart';
import '../utils/billing_labels.dart';
import '../widgets/brand_logo.dart';
import '../widgets/cadenza_app_bar.dart';
import '../widgets/installment_detail_sheet.dart';

sealed class _CalendarEvent {
  const _CalendarEvent();

  Color get dotColor;
}

class _SubCalendarEvent extends _CalendarEvent {
  const _SubCalendarEvent(this.sub);

  final SubSlice sub;

  @override
  Color get dotColor => Color(sub.color);
}

class _InstallmentCalendarEvent extends _CalendarEvent {
  const _InstallmentCalendarEvent(this.plan, this.schedule);

  final InstallmentPlan plan;
  final InstallmentSchedule schedule;

  @override
  Color get dotColor => Color(plan.providerType.colorValue);
}

class CalendarScreen extends HookConsumerWidget {
  const CalendarScreen({super.key});

  static DateTime _dayKey(DateTime day) => DateTime(day.year, day.month, day.day);

  static DateTime _firstCalendarDay() => DateTime.utc(2020);

  static DateTime _lastCalendarDay() =>
      DateTime.utc(DateTime.now().year + 10, 12, 31);

  static bool _isCalendarInstallment(InstallmentPlanWithSchedules item) {
    return item.plan.status == InstallmentPlanStatus.active ||
        item.schedules.any((schedule) => !schedule.isWaived);
  }

  Map<DateTime, List<_CalendarEvent>> _eventsForMonth(
    DateTime month,
    List<SubSlice> subs,
    List<InstallmentPlanWithSchedules> installments,
  ) {
    final map = <DateTime, List<_CalendarEvent>>{};
    final start = DateTime(
      month.year,
      month.month,
    ).subtract(const Duration(days: 7));
    final end = DateTime(month.year, month.month + 1, 0)
        .add(const Duration(days: 7));
    final firstDay = _dayKey(_firstCalendarDay());
    final lastDay = _dayKey(_lastCalendarDay());

    final activeSubs = subs
        .where(
          (sub) =>
              sub.status != SubStatus.paused &&
              sub.status != SubStatus.cancelled,
        )
        .toList(growable: false);

    for (
      var day = start;
      !day.isAfter(end);
      day = DateTime(day.year, day.month, day.day + 1)
    ) {
      if (day.isBefore(firstDay) || day.isAfter(lastDay)) continue;
      final events = <_CalendarEvent>[
        for (final sub in activeSubs)
          if (sub.isDueOn(day)) _SubCalendarEvent(sub),
      ];
      for (final item in installments) {
        if (!_isCalendarInstallment(item)) continue;
        for (final schedule in item.schedules) {
          if (schedule.isWaived) continue;
          final due = _dayKey(schedule.dueDate);
          if (due == day) {
            events.add(_InstallmentCalendarEvent(item.plan, schedule));
          }
        }
      }
      if (events.isNotEmpty) {
        map[day] = events;
      }
    }
    return map;
  }

  Widget _buildSubTile(
    BuildContext context,
    SubSlice sub,
    Currency? mainCurrency,
  ) {
    final currency = sub.currency ?? mainCurrency;
    return ListTile(
      leading: SubLeadingIcon(
        name: sub.name,
        color: Color(sub.color),
        brand: sub.brand,
        size: 36,
      ),
      title: Text(sub.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${currency?.displaySymbol ?? ''}${sub.amount.toStringAsFixed(2)}',
      ),
      trailing: Text(sub.cycleLabel),
      onTap: () => context.push(Routes.subscription.route, extra: sub.id),
    );
  }

  Widget _buildInstallmentTile(
    BuildContext context,
    InstallmentPlan plan,
    InstallmentSchedule schedule,
    Currency? mainCurrency,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final providerColor = Color(plan.providerType.colorValue);
    final planCurrency = Currency.fromCode(plan.currency) ?? mainCurrency;
    final providerLabel = plan.providerName.trim().isNotEmpty
        ? plan.providerName.trim()
        : 'installments.${plan.providerType.key}'.tr();
    final isOverdue = schedule.isOverdue(DateTime.now());
    final (statusLabel, statusBackground, statusForeground) =
        switch (schedule.status) {
          InstallmentScheduleStatus.paid => (
            'installments.status_paid'.tr(),
            cs.primaryContainer.withValues(alpha: 0.7),
            cs.onPrimaryContainer,
          ),
          InstallmentScheduleStatus.pending when isOverdue => (
            'installments.overdue_tag'.tr(),
            cs.errorContainer.withValues(alpha: 0.8),
            cs.onErrorContainer,
          ),
          _ => (
            'installments.status_pending'.tr(),
            cs.surfaceContainerHighest,
            cs.onSurfaceVariant,
          ),
        };

    return ListTile(
      leading: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: providerColor.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          plan.kind == InstallmentKind.bill
              ? Icons.receipt_long
              : Icons.credit_card,
          color: providerColor,
          size: 20,
        ),
      ),
      title: Text(
        'installments.calendar_due_label'.tr(
          args: [
            plan.title,
            '${schedule.periodIndex}',
            '${plan.totalPeriods}',
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Row(
        children: [
          Flexible(
            child: Text(
              providerLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: statusBackground,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              statusLabel,
              style: theme.textTheme.labelSmall?.copyWith(
                color: statusForeground,
              ),
            ),
          ),
        ],
      ),
      trailing: Text(
        '${planCurrency?.displaySymbol ?? ''}${schedule.totalAmount.toStringAsFixed(2)}',
      ),
      onTap: () {
        unawaited(showInstallmentDetailSheet(context, plan.id));
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subsAsync = ref.watch(subsControllerProvider);
    final mainCurrency = ref.watch(
      settingsControllerProvider.select((s) => s.value?.currency),
    );
    final installmentsList =
        ref.watch(installmentsControllerProvider).value ??
        const <InstallmentPlanWithSchedules>[];
    final focusedDay = useState(DateTime.now());
    final selectedDay = useState<DateTime?>(DateTime.now());
    final firstDay = useMemoized(_firstCalendarDay);
    final lastDay = useMemoized(_lastCalendarDay);

    final subsList = subsAsync.value ?? const <SubSlice>[];
    final monthEvents = useMemoized(
      () => _eventsForMonth(focusedDay.value, subsList, installmentsList),
      [
        focusedDay.value.year,
        focusedDay.value.month,
        subsList,
        installmentsList,
      ],
    );

    List<_CalendarEvent> eventsForDay(DateTime day) {
      final key = _dayKey(day);
      final cached = monthEvents[key];
      if (cached != null) return cached;
      // Fallback when `selectedDay` belongs to a month different from `focusedDay`.
      final events = <_CalendarEvent>[
        for (final sub in subsList)
          if (sub.status != SubStatus.paused &&
              sub.status != SubStatus.cancelled &&
              sub.isDueOn(key))
            _SubCalendarEvent(sub),
      ];
      for (final item in installmentsList) {
        if (!_isCalendarInstallment(item)) continue;
        for (final schedule in item.schedules) {
          if (schedule.isWaived) continue;
          if (_dayKey(schedule.dueDate) == key) {
            events.add(_InstallmentCalendarEvent(item.plan, schedule));
          }
        }
      }
      return events;
    }

    final bottomClearance = 96 + MediaQuery.paddingOf(context).bottom;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      appBar: const CadenzaAppBar(),
      body: subsAsync.when(
        data: (subs) {
          final selected = selectedDay.value;
          final selectedEvents = selected == null
              ? const <_CalendarEvent>[]
              : eventsForDay(selected);

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: TableCalendar<_CalendarEvent>(
                      locale: context.locale.toString(),
                      firstDay: firstDay,
                      lastDay: lastDay,
                      focusedDay: focusedDay.value,
                      selectedDayPredicate: (day) =>
                          isSameDay(selectedDay.value, day),
                      onDaySelected: (sel, focused) {
                        selectedDay.value = sel;
                        focusedDay.value = focused;
                      },
                      onPageChanged: (focused) {
                        focusedDay.value = focused;
                      },
                      eventLoader: eventsForDay,
                      calendarBuilders: CalendarBuilders<_CalendarEvent>(
                        markerBuilder: (context, day, events) {
                          if (events.isEmpty) return null;
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: events.take(4).map((event) {
                              return Container(
                                width: 6,
                                height: 6,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: event.dotColor,
                                  shape: BoxShape.circle,
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
                      calendarStyle: CalendarStyle(
                        cellMargin: const EdgeInsets.all(8),
                        todayDecoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.5),
                          shape: BoxShape.circle,
                        ),
                        selectedDecoration: BoxDecoration(
                          color: cs.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      headerStyle: const HeaderStyle(
                        formatButtonVisible: false,
                        titleCentered: true,
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 8)),
                  if (selectedEvents.isEmpty)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        24,
                        24,
                        24,
                        bottomClearance,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Center(
                          child: Text(
                            'home.upcoming_count'.plural(0),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.only(bottom: bottomClearance),
                      sliver: SliverList.builder(
                        itemCount: selectedEvents.length,
                        itemBuilder: (context, index) {
                          final event = selectedEvents[index];
                          return switch (event) {
                            _SubCalendarEvent(:final sub) => _buildSubTile(
                              context,
                              sub,
                              mainCurrency,
                            ),
                            _InstallmentCalendarEvent(
                              :final plan,
                              :final schedule,
                            ) =>
                              _buildInstallmentTile(
                                context,
                                plan,
                                schedule,
                                mainCurrency,
                              ),
                          };
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(child: Text('Error: $err')),
      ),
    );
  }
}
