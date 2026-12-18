import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../models/currency.dart';
import '../models/installment_plan.dart';
import '../models/money.dart';
import '../providers/installments_controller.dart';
import '../providers/settings_controller.dart';
import '../utils/app_theme.dart';
import 'installment_detail_sheet.dart';
import 'installment_form_sheet.dart';
import 'screenshot_import_sheet.dart';

enum _InstallmentStatusFilter { all, bill, purchase, settled }

enum _InstallmentViewMode { plans, monthly }

enum _MonthBillStatus {
  overdue,
  billed,
  accumulating,
  unbilled,
  pending,
  settled,
}

String _formatMoney(double value, String symbol) =>
    '$symbol${value.toStringAsFixed(2)}';

String _formatDate(DateTime date, String localeTag) {
  try {
    return DateFormat.yMMMd(localeTag).format(date);
  } catch (_) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year.toString().padLeft(4, '0')}-$month-$day';
  }
}

String _formatMonthDay(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$month.$day';
}

String _formatMonthLabel(int year, int month, String localeTag) {
  try {
    return DateFormat.MMMM(localeTag).format(DateTime(year, month));
  } catch (_) {
    return '$year-${month.toString().padLeft(2, '0')}';
  }
}

String? _billingCycleText(InstallmentPlan plan, InstallmentSchedule schedule) {
  final cycle = billingCycleForSchedule(plan, schedule);
  if (cycle == null) return null;
  return '${_formatMonthDay(cycle.start)}–${_formatMonthDay(cycle.end)}';
}

double? _parseAmount(String raw) {
  final normalized = raw.trim().replaceAll(',', '.');
  if (normalized.isEmpty) return null;
  final parsed = double.tryParse(normalized);
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}

String _providerLabelFor(InstallmentPlan plan) {
  final custom = plan.providerName.trim();
  if (custom.isNotEmpty) return custom;
  return 'installments.${plan.providerType.key}'.tr();
}

String _planTitleFor(InstallmentPlan plan, String providerLabel) {
  final title = plan.title.trim();
  return title.isEmpty ? providerLabel : title;
}

String _planCurrencySymbol(InstallmentPlan plan, String fallback) =>
    Currency.fromCode(plan.currency)?.displaySymbol ?? fallback;

bool _matchesStatusFilter(
  _InstallmentStatusFilter filter,
  InstallmentPlan plan,
) {
  return switch (filter) {
    _InstallmentStatusFilter.all => true,
    _InstallmentStatusFilter.bill => plan.kind == InstallmentKind.bill,
    _InstallmentStatusFilter.purchase => plan.kind == InstallmentKind.purchase,
    _InstallmentStatusFilter.settled =>
      plan.status != InstallmentPlanStatus.active,
  };
}

_MonthBillStatus _deriveMonthStatus(
  MonthlyInstallmentGroup group,
  DateTime today,
) {
  if (group.allSettled) return _MonthBillStatus.settled;
  if (group.hasOverdue) return _MonthBillStatus.overdue;
  var hasBilled = false;
  var hasAccumulating = false;
  var hasUnbilled = false;
  for (final entry in group.entries) {
    if (!entry.schedule.isPending) continue;
    if (entry.schedule.remainingAmount <= 0.0001) continue;
    final billingStatus = scheduleBillingStatus(
      entry.plan,
      entry.schedule,
      today,
    );
    if (billingStatus == ScheduleBillingStatus.billed) {
      hasBilled = true;
    } else if (billingStatus == ScheduleBillingStatus.accumulating) {
      hasAccumulating = true;
    } else if (billingStatus == ScheduleBillingStatus.unbilled) {
      hasUnbilled = true;
    }
  }
  if (hasBilled) return _MonthBillStatus.billed;
  if (hasAccumulating) return _MonthBillStatus.accumulating;
  if (hasUnbilled) return _MonthBillStatus.unbilled;
  return _MonthBillStatus.pending;
}

_LedgerPill _billingStatusPill(ColorScheme cs, ScheduleBillingStatus status) {
  return switch (status) {
    ScheduleBillingStatus.billed => _LedgerPill(
      label: 'installments.status_billed'.tr(),
      background: cs.primaryContainer.withValues(alpha: 0.55),
      foreground: cs.onPrimaryContainer,
    ),
    ScheduleBillingStatus.accumulating => _LedgerPill(
      label: 'installments.status_accumulating'.tr(),
      background: cs.secondaryContainer.withValues(alpha: 0.8),
      foreground: cs.onSecondaryContainer,
    ),
    ScheduleBillingStatus.unbilled => _LedgerPill(
      label: 'installments.status_unbilled'.tr(),
      background: cs.surfaceContainerHighest,
      foreground: cs.onSurfaceVariant,
    ),
  };
}

_LedgerPill _monthStatusPill(ColorScheme cs, _MonthBillStatus status) {
  return switch (status) {
    _MonthBillStatus.overdue => _LedgerPill(
      label: 'installments.overdue_tag'.tr(),
      background: cs.errorContainer.withValues(alpha: 0.85),
      foreground: cs.onErrorContainer,
    ),
    _MonthBillStatus.billed => _LedgerPill(
      label: 'installments.status_billed'.tr(),
      background: cs.primaryContainer.withValues(alpha: 0.75),
      foreground: cs.onPrimaryContainer,
    ),
    _MonthBillStatus.accumulating => _LedgerPill(
      label: 'installments.status_accumulating'.tr(),
      background: cs.secondaryContainer.withValues(alpha: 0.8),
      foreground: cs.onSecondaryContainer,
    ),
    _MonthBillStatus.unbilled => _LedgerPill(
      label: 'installments.status_unbilled'.tr(),
      background: cs.surfaceContainerHighest,
      foreground: cs.onSurfaceVariant,
    ),
    _MonthBillStatus.pending => _LedgerPill(
      label: 'installments.status_pending'.tr(),
      background: cs.surfaceContainerHighest,
      foreground: cs.onSurfaceVariant,
    ),
    _MonthBillStatus.settled => _LedgerPill(
      label: 'installments.status_completed'.tr(),
      background: cs.tertiaryContainer.withValues(alpha: 0.75),
      foreground: cs.onTertiaryContainer,
    ),
  };
}

class InstallmentLedgerView extends HookConsumerWidget {
  const InstallmentLedgerView({super.key});

  Future<void> _payNext(
    BuildContext context,
    WidgetRef ref,
    String planId,
    String scheduleId,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(installmentsControllerProvider.notifier)
          .markPeriodPaid(planId, scheduleId);
      messenger.showSnackBar(
        SnackBar(content: Text('installments.paid_toast'.tr())),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _partialPay(
    BuildContext context,
    WidgetRef ref,
    String planId,
    InstallmentSchedule schedule,
    String symbol,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(installmentsControllerProvider.notifier);
    final amount = await showDialog<double>(
      context: context,
      builder: (_) => _PartialPayDialog(
        symbol: symbol,
        remainingAmount: schedule.remainingAmount,
      ),
    );
    if (amount == null) return;
    try {
      await notifier.recordPartialPayment(planId, schedule.id, amount: amount);
      messenger.showSnackBar(
        SnackBar(content: Text('installments.partial_paid_toast'.tr())),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plansAsync = ref.watch(installmentsControllerProvider);
    final settings = ref.watch(
      settingsControllerProvider.select((s) => s.value),
    );
    final viewMode = useState(_InstallmentViewMode.plans);
    final statusFilter = useState(_InstallmentStatusFilter.all);
    final providerFilter = useState<InstallmentProviderType?>(null);
    final settledOnly = useState(false);
    final expandedMonths = useState<Set<String>>(const <String>{});

    return plansAsync.when(
      data: (plans) {
        final today = DateTime.now();
        final localeTag = context.locale.toString();
        final theme = Theme.of(context);
        final cs = theme.colorScheme;
        final mainSymbol = settings?.currency.displaySymbol ?? '';
        final bottomClearance = 164 + MediaQuery.paddingOf(context).bottom;

        double? toMain(double amount, String? code) {
          if (code == null) return amount;
          final from = Currency.fromCode(code);
          final currentSettings = settings;
          if (from == null || currentSettings == null) return amount;
          return currentSettings.convert(
            amount,
            from: from,
            to: currentSettings.currency,
          );
        }

        final overview = summarizeInstallments(
          plans: plans,
          today: today,
          toMain: toMain,
        );
        final providerFiltered = [
          for (final item in plans)
            if (providerFilter.value == null ||
                item.plan.providerType == providerFilter.value)
              item,
        ];
        final visible = [
          for (final item in providerFiltered)
            if (_matchesStatusFilter(statusFilter.value, item.plan)) item,
        ];

        final slivers = <Widget>[
          SliverToBoxAdapter(
            child: _InstallmentOverviewCard(
              overview: overview,
              currencySymbol: mainSymbol,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          const SliverToBoxAdapter(child: _QuickCreateButtons()),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          SliverToBoxAdapter(
            child: _ViewModeSwitcher(
              viewMode: viewMode.value,
              onChanged: (value) => viewMode.value = value,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
        ];

        if (viewMode.value == _InstallmentViewMode.plans) {
          slivers.addAll([
            SliverToBoxAdapter(
              child: _InstallmentFilters(
                statusFilter: statusFilter.value,
                providerFilter: providerFilter.value,
                onStatusChanged: (value) => statusFilter.value = value,
                onProviderChanged: (value) => providerFilter.value = value,
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
            if (visible.isEmpty)
              SliverToBoxAdapter(
                child: _EmptyState(hasPlans: plans.isNotEmpty),
              )
            else
              SliverPadding(
                padding: EdgeInsets.only(bottom: bottomClearance),
                sliver: SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final item = visible[index];
                    return _InstallmentCard(
                      item: item,
                      today: today,
                      fallbackCurrencySymbol: mainSymbol,
                      onTap: () {
                        unawaited(
                          showInstallmentDetailSheet(context, item.plan.id),
                        );
                      },
                      onPayNext: () {
                        final next = item.nextPendingSchedule;
                        if (next == null) return;
                        unawaited(
                          _payNext(context, ref, item.plan.id, next.id),
                        );
                      },
                    );
                  },
                ),
              ),
          ]);
        } else {
          final monthlyGroups = groupInstallmentsByMonth(
            plans: providerFiltered,
            today: today,
            toMain: toMain,
            settledOnly: settledOnly.value,
          );
          slivers.add(
            SliverToBoxAdapter(
              child: _MonthlyBillControls(
                settledOnly: settledOnly.value,
                providerFilter: providerFilter.value,
                onSettledOnlyChanged: (value) => settledOnly.value = value,
                onProviderChanged: (value) => providerFilter.value = value,
              ),
            ),
          );
          slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 12)));
          if (monthlyGroups.isEmpty) {
            slivers.add(
              SliverToBoxAdapter(
                child: _EmptyState(hasPlans: plans.isNotEmpty),
              ),
            );
          } else {
            final monthlyWidgets = <Widget>[];
            int? currentYear;
            for (final group in monthlyGroups) {
              if (group.year != currentYear) {
                currentYear = group.year;
                monthlyWidgets.add(
                  Padding(
                    padding: EdgeInsets.only(
                      top: monthlyWidgets.isEmpty ? 0 : 12,
                      bottom: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.calendar_today_outlined,
                          size: 16,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'installments.year_group_header'.tr(
                              args: ['${group.year}'],
                            ),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final monthKey = '${group.year}-${group.month}';
              monthlyWidgets.add(
                _MonthlyBillCard(
                  group: group,
                  today: today,
                  localeTag: localeTag,
                  fallbackCurrencySymbol: mainSymbol,
                  isExpanded: expandedMonths.value.contains(monthKey),
                  onToggle: () {
                    final nextExpanded = <String>{...expandedMonths.value};
                    if (!nextExpanded.add(monthKey)) {
                      nextExpanded.remove(monthKey);
                    }
                    expandedMonths.value = nextExpanded;
                  },
                  onOpenEntry: (entry) {
                    unawaited(
                      showInstallmentDetailSheet(context, entry.plan.id),
                    );
                  },
                  onMarkPaid: (entry) {
                    unawaited(
                      _payNext(
                        context,
                        ref,
                        entry.plan.id,
                        entry.schedule.id,
                      ),
                    );
                  },
                  onPartialPay: (entry) {
                    final symbol = _planCurrencySymbol(entry.plan, mainSymbol);
                    unawaited(
                      _partialPay(
                        context,
                        ref,
                        entry.plan.id,
                        entry.schedule,
                        symbol,
                      ),
                    );
                  },
                ),
              );
            }
            slivers.add(
              SliverPadding(
                padding: EdgeInsets.only(bottom: bottomClearance),
                sliver: SliverList.list(children: monthlyWidgets),
              ),
            );
          }
        }

        return CustomScrollView(slivers: slivers);
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Center(child: Text('common.error_generic'.tr())),
    );
  }
}

class _InstallmentOverviewCard extends StatelessWidget {
  const _InstallmentOverviewCard({
    required this.overview,
    required this.currencySymbol,
  });

  final InstallmentOverview overview;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    String money(double value) => _formatMoney(value, currencySymbol);

    final thisMonthMetric = _OverviewMetric(
      label: 'installments.this_month_due'.tr(),
      value: money(overview.thisMonthDueAmount),
      color: kCoralAccent,
      detail: 'installments.active_count'.tr(
        args: ['${overview.activePlanCount}'],
      ),
    );
    final nextMonthMetric = _OverviewMetric(
      label: 'installments.next_month_due'.tr(),
      value: money(overview.nextMonthDueAmount),
      color: cs.primary,
    );
    final totalMetric = _OverviewMetric(
      label: 'installments.total_remaining'.tr(),
      value: money(overview.totalRemainingAmount),
      color: cs.onSurface,
      detail: 'installments.remaining_principal_fee'.tr(
        args: [
          money(overview.totalRemainingPrincipal),
          money(overview.totalRemainingFee),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outline.withValues(alpha: 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (overview.overdueCount > 0) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: cs.errorContainer.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: cs.onErrorContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'installments.overdue_banner'.tr(
                        args: ['${overview.overdueCount}'],
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 480) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: thisMonthMetric),
                    const SizedBox(width: 12),
                    Expanded(child: nextMonthMetric),
                    const SizedBox(width: 12),
                    Expanded(child: totalMetric),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: thisMonthMetric),
                      const SizedBox(width: 12),
                      Expanded(child: nextMonthMetric),
                    ],
                  ),
                  const SizedBox(height: 12),
                  totalMetric,
                ],
              );
            },
          ),
          if (overview.missingRateCount > 0) ...[
            const SizedBox(height: 8),
            Text(
              'ledger.missing_rate'.tr(
                args: ['${overview.missingRateCount}'],
              ),
              style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
            ),
          ],
        ],
      ),
    );
  }
}

class _OverviewMetric extends StatelessWidget {
  const _OverviewMetric({
    required this.label,
    required this.value,
    required this.color,
    this.detail,
  });

  final String label;
  final String value;
  final Color color;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detailText = detail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
        if (detailText != null) ...[
          const SizedBox(height: 2),
          Text(
            detailText,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _ViewModeSwitcher extends StatelessWidget {
  const _ViewModeSwitcher({required this.viewMode, required this.onChanged});

  final _InstallmentViewMode viewMode;
  final ValueChanged<_InstallmentViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: SegmentedButton<_InstallmentViewMode>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment<_InstallmentViewMode>(
              value: _InstallmentViewMode.plans,
              icon: const Icon(Icons.view_agenda_outlined),
              label: Text('installments.view_plans'.tr()),
            ),
            ButtonSegment<_InstallmentViewMode>(
              value: _InstallmentViewMode.monthly,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text('installments.view_monthly'.tr()),
            ),
          ],
          selected: <_InstallmentViewMode>{viewMode},
          onSelectionChanged: (selection) => onChanged(selection.first),
        ),
      ),
    );
  }
}

class _QuickCreateButtons extends StatelessWidget {
  const _QuickCreateButtons();

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.tonalIcon(
          onPressed: () {
            unawaited(showInstallmentFormSheet(context));
          },
          icon: const Icon(Icons.receipt_long_outlined),
          label: Text('installments.bill_title'.tr()),
        ),
        FilledButton.tonalIcon(
          onPressed: () {
            unawaited(
              showInstallmentFormSheet(
                context,
                initialKind: InstallmentKind.purchase,
              ),
            );
          },
          icon: const Icon(Icons.shopping_bag_outlined),
          label: Text('installments.purchase_title'.tr()),
        ),
        FilledButton.tonalIcon(
          onPressed: () {
            unawaited(showScreenshotImportSheet(context));
          },
          icon: const Icon(Icons.image_search_outlined),
          label: Text('screenshot_import.title'.tr()),
        ),
      ],
    );
  }
}

class _ProviderFilterChips extends StatelessWidget {
  const _ProviderFilterChips({
    required this.providerFilter,
    required this.onChanged,
  });

  final InstallmentProviderType? providerFilter;
  final ValueChanged<InstallmentProviderType?> onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: Text('installments.filter_all'.tr()),
            selected: providerFilter == null,
            onSelected: (_) => onChanged(null),
          ),
          for (final type in InstallmentProviderType.values)
            ChoiceChip(
              label: Text('installments.${type.key}'.tr()),
              selected: providerFilter == type,
              onSelected: (_) => onChanged(type),
            ),
        ],
      ),
    );
  }
}

class _InstallmentFilters extends StatelessWidget {
  const _InstallmentFilters({
    required this.statusFilter,
    required this.providerFilter,
    required this.onStatusChanged,
    required this.onProviderChanged,
  });

  final _InstallmentStatusFilter statusFilter;
  final InstallmentProviderType? providerFilter;
  final ValueChanged<_InstallmentStatusFilter> onStatusChanged;
  final ValueChanged<InstallmentProviderType?> onProviderChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: Text('installments.filter_all'.tr()),
              selected: statusFilter == _InstallmentStatusFilter.all,
              onSelected: (_) => onStatusChanged(_InstallmentStatusFilter.all),
            ),
            ChoiceChip(
              label: Text('installments.filter_bill'.tr()),
              selected: statusFilter == _InstallmentStatusFilter.bill,
              onSelected: (_) => onStatusChanged(_InstallmentStatusFilter.bill),
            ),
            ChoiceChip(
              label: Text('installments.filter_purchase'.tr()),
              selected: statusFilter == _InstallmentStatusFilter.purchase,
              onSelected: (_) =>
                  onStatusChanged(_InstallmentStatusFilter.purchase),
            ),
            ChoiceChip(
              label: Text('installments.filter_completed'.tr()),
              selected: statusFilter == _InstallmentStatusFilter.settled,
              onSelected: (_) =>
                  onStatusChanged(_InstallmentStatusFilter.settled),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _ProviderFilterChips(
          providerFilter: providerFilter,
          onChanged: onProviderChanged,
        ),
      ],
    );
  }
}

class _MonthlyBillControls extends StatelessWidget {
  const _MonthlyBillControls({
    required this.settledOnly,
    required this.providerFilter,
    required this.onSettledOnlyChanged,
    required this.onProviderChanged,
  });

  final bool settledOnly;
  final InstallmentProviderType? providerFilter;
  final ValueChanged<bool> onSettledOnlyChanged;
  final ValueChanged<InstallmentProviderType?> onProviderChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment<bool>(
                  value: false,
                  label: Text('installments.tab_pending_bills'.tr()),
                ),
                ButtonSegment<bool>(
                  value: true,
                  icon: const Icon(Icons.history),
                  label: Text('installments.tab_history_bills'.tr()),
                ),
              ],
              selected: <bool>{settledOnly},
              onSelectionChanged: (selection) =>
                  onSettledOnlyChanged(selection.first),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _ProviderFilterChips(
          providerFilter: providerFilter,
          onChanged: onProviderChanged,
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.hasPlans});

  final bool hasPlans;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    if (hasPlans) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: Text(
            'installments.empty_title'.tr(),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(
        top: 24,
        bottom: 164 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: 40,
            color: cs.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            'installments.empty_title'.tr(),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'installments.empty_subtitle'.tr(),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          const _QuickCreateButtons(),
        ],
      ),
    );
  }
}

class _MonthlyBillCard extends StatelessWidget {
  const _MonthlyBillCard({
    required this.group,
    required this.today,
    required this.localeTag,
    required this.fallbackCurrencySymbol,
    required this.isExpanded,
    required this.onToggle,
    required this.onOpenEntry,
    required this.onMarkPaid,
    required this.onPartialPay,
  });

  final MonthlyInstallmentGroup group;
  final DateTime today;
  final String localeTag;
  final String fallbackCurrencySymbol;
  final bool isExpanded;
  final VoidCallback onToggle;
  final ValueChanged<MonthlyScheduleEntry> onOpenEntry;
  final ValueChanged<MonthlyScheduleEntry> onMarkPaid;
  final ValueChanged<MonthlyScheduleEntry> onPartialPay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final status = _deriveMonthStatus(group, today);
    final monthLabel = _formatMonthLabel(group.year, group.month, localeTag);
    final subtitle = group.allSettled
        ? 'installments.month_bill_settled_subtitle'.tr(
            args: [
              _formatMoney(group.totalDue, fallbackCurrencySymbol),
            ],
          )
        : 'installments.month_bill_due_subtitle'.tr(
            args: [
              _formatMoney(group.remainingDue, fallbackCurrencySymbol),
              _formatDate(group.earliestDueDate, localeTag),
            ],
          );
    final itemsCountLabel = 'installments.month_items_count'.tr(
      args: ['${group.entries.length}'],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: cs.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: status == _MonthBillStatus.overdue
                ? cs.error.withValues(alpha: 0.45)
                : cs.outline.withValues(alpha: 0.15),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                monthLabel,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              _monthStatusPill(cs, status),
                              _LedgerPill(
                                label: itemsCountLabel,
                                background: cs.surfaceContainerHighest,
                                foreground: cs.onSurfaceVariant,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        isExpanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (isExpanded) ...[
              Divider(
                height: 1,
                thickness: 1,
                color: cs.outline.withValues(alpha: 0.15),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 3),
                child: Column(
                  children: [
                    for (final entry in group.entries)
                      _MonthlyEntryTile(
                        entry: entry,
                        today: today,
                        fallbackCurrencySymbol: fallbackCurrencySymbol,
                        onTap: () => onOpenEntry(entry),
                        onMarkPaid: () => onMarkPaid(entry),
                        onPartialPay: () => onPartialPay(entry),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MonthlyEntryTile extends StatelessWidget {
  const _MonthlyEntryTile({
    required this.entry,
    required this.today,
    required this.fallbackCurrencySymbol,
    required this.onTap,
    required this.onMarkPaid,
    required this.onPartialPay,
  });

  final MonthlyScheduleEntry entry;
  final DateTime today;
  final String fallbackCurrencySymbol;
  final VoidCallback onTap;
  final VoidCallback onMarkPaid;
  final VoidCallback onPartialPay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final plan = entry.plan;
    final schedule = entry.schedule;
    final providerColor = Color(plan.providerType.colorValue);
    final providerLabel = _providerLabelFor(plan);
    final title = _planTitleFor(plan, providerLabel);
    final currencySymbol = _planCurrencySymbol(plan, fallbackCurrencySymbol);
    final isPending = schedule.isPending;
    final isPartiallyPaid = schedule.isPartiallyPaid;
    final isOverdue = schedule.isOverdue(today);
    final billingStatus = isPending
        ? scheduleBillingStatus(plan, schedule, today)
        : null;
    final cycleText = _billingCycleText(plan, schedule);
    final periodLabel = 'installments.period_number'.tr(
      args: ['${schedule.periodIndex}/${plan.totalPeriods}'],
    );
    final amountText = _formatMoney(
      isPending ? schedule.remainingAmount : schedule.totalAmount,
      currencySymbol,
    );
    final statusPill = switch (schedule.status) {
      InstallmentScheduleStatus.paid => _LedgerPill(
        label: 'installments.status_paid'.tr(),
        background: cs.primaryContainer.withValues(alpha: 0.7),
        foreground: cs.onPrimaryContainer,
      ),
      InstallmentScheduleStatus.waived => _LedgerPill(
        label: 'installments.status_waived'.tr(),
        background: cs.tertiaryContainer.withValues(alpha: 0.7),
        foreground: cs.onTertiaryContainer,
      ),
      InstallmentScheduleStatus.pending when isOverdue => _LedgerPill(
        label: 'installments.overdue_tag'.tr(),
        background: cs.errorContainer.withValues(alpha: 0.8),
        foreground: cs.onErrorContainer,
      ),
      InstallmentScheduleStatus.pending => _LedgerPill(
        label: 'installments.status_pending'.tr(),
        background: cs.surfaceContainerHighest,
        foreground: cs.onSurfaceVariant,
      ),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _ProviderBadge(label: providerLabel, color: providerColor),
                    statusPill,
                    if (billingStatus != null)
                      _billingStatusPill(cs, billingStatus),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '$title · $periodLabel',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (cycleText != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'installments.billing_cycle_label'.tr(args: [cycleText]),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    amountText,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: isPending && isOverdue ? cs.error : cs.onSurface,
                    ),
                  ),
                ),
                if (isPartiallyPaid) ...[
                  const SizedBox(height: 2),
                  Text(
                    'installments.paid_partial_info'.tr(
                      args: [
                        _formatMoney(
                          schedule.effectivePaidAmount,
                          currencySymbol,
                        ),
                        _formatMoney(schedule.remainingAmount, currencySymbol),
                      ],
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (isPending) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.tonal(
                          onPressed: onMarkPaid,
                          child: Text(
                            isPartiallyPaid
                                ? 'installments.pay_remaining'.tr()
                                : 'installments.mark_paid'.tr(),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: onPartialPay,
                          child: Text('installments.partial_pay'.tr()),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InstallmentCard extends StatelessWidget {
  const _InstallmentCard({
    required this.item,
    required this.today,
    required this.fallbackCurrencySymbol,
    required this.onTap,
    required this.onPayNext,
  });

  final InstallmentPlanWithSchedules item;
  final DateTime today;
  final String fallbackCurrencySymbol;
  final VoidCallback onTap;
  final VoidCallback onPayNext;

  Widget _buildStatusPill(ColorScheme cs) {
    if (item.hasOverdue(today)) {
      return _LedgerPill(
        label: 'installments.overdue_tag'.tr(),
        background: cs.errorContainer.withValues(alpha: 0.85),
        foreground: cs.onErrorContainer,
      );
    }
    if (item.isDueSoon(today)) {
      return _LedgerPill(
        label: 'installments.due_soon_tag'.tr(),
        background: cs.secondaryContainer.withValues(alpha: 0.85),
        foreground: cs.onSecondaryContainer,
      );
    }
    return switch (item.plan.status) {
      InstallmentPlanStatus.completed => _LedgerPill(
        label: 'installments.status_completed'.tr(),
        background: cs.tertiaryContainer.withValues(alpha: 0.75),
        foreground: cs.onTertiaryContainer,
      ),
      InstallmentPlanStatus.settledEarly => _LedgerPill(
        label: 'installments.status_settled_early'.tr(),
        background: cs.secondaryContainer.withValues(alpha: 0.85),
        foreground: cs.onSecondaryContainer,
      ),
      InstallmentPlanStatus.active => _LedgerPill(
        label: 'installments.status_active'.tr(),
        background: cs.primaryContainer.withValues(alpha: 0.75),
        foreground: cs.onPrimaryContainer,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final plan = item.plan;
    final providerColor = Color(plan.providerType.colorValue);
    final providerLabel = _providerLabelFor(plan);
    final title = _planTitleFor(plan, providerLabel);
    final currencySymbol = _planCurrencySymbol(
      plan,
      fallbackCurrencySymbol,
    );
    final kindLabel = plan.kind == InstallmentKind.bill
        ? 'installments.filter_bill'.tr()
        : 'installments.filter_purchase'.tr();
    final next = item.nextPendingSchedule;
    final nextBillingStatus = next == null
        ? null
        : scheduleBillingStatus(plan, next, today);
    final nextBillingCycleText = next == null
        ? null
        : _billingCycleText(plan, next);
    final nextAmountText = next == null
        ? ''
        : _formatMoney(
            next.isPartiallyPaid ? next.remainingAmount : next.totalAmount,
            currencySymbol,
          );
    final progressLabel = 'installments.progress_label'.tr(
      args: ['${item.paidCount}', '${plan.totalPeriods}'],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Material(
          color: cs.surfaceContainer,
          child: InkWell(
            onTap: onTap,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 4,
                  child: ColoredBox(color: providerColor),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _ProviderBadge(
                            label: providerLabel,
                            color: providerColor,
                          ),
                          _LedgerPill(
                            label: kindLabel,
                            background: cs.surfaceContainerHighest,
                            foreground: cs.onSurfaceVariant,
                          ),
                          _buildStatusPill(cs),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'installments.total_remaining'.tr(),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _formatMoney(item.remainingTotal, currencySymbol),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'installments.remaining_principal_fee'.tr(
                          args: [
                            _formatMoney(
                              item.remainingPrincipal,
                              currencySymbol,
                            ),
                            _formatMoney(item.remainingFee, currencySymbol),
                          ],
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: item.progress,
                          minHeight: 6,
                          color: providerColor,
                          backgroundColor: cs.surfaceContainerHighest,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        progressLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      if (next != null) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'installments.next_due_label'.tr(
                                      args: [
                                        _formatDate(
                                          next.dueDate,
                                          context.locale.toString(),
                                        ),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${'installments.period_number'.tr(args: ['${next.periodIndex}'])} · $nextAmountText',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.tonal(
                              onPressed: onPayNext,
                              child: Text('installments.pay_next'.tr()),
                            ),
                          ],
                        ),
                        if (next.isPartiallyPaid) ...[
                          const SizedBox(height: 6),
                          Text(
                            'installments.paid_partial_info'.tr(
                              args: [
                                _formatMoney(
                                  next.effectivePaidAmount,
                                  currencySymbol,
                                ),
                                _formatMoney(
                                  next.remainingAmount,
                                  currencySymbol,
                                ),
                              ],
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (nextBillingStatus != null ||
                            nextBillingCycleText != null) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (nextBillingStatus != null)
                                _billingStatusPill(cs, nextBillingStatus),
                              if (nextBillingCycleText != null)
                                Text(
                                  'installments.billing_cycle_label'.tr(
                                    args: [nextBillingCycleText],
                                  ),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProviderBadge extends StatelessWidget {
  const _ProviderBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 7, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LedgerPill extends StatelessWidget {
  const _LedgerPill({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _PartialPayDialog extends StatefulWidget {
  const _PartialPayDialog({
    required this.symbol,
    required this.remainingAmount,
  });

  final String symbol;
  final double remainingAmount;

  @override
  State<_PartialPayDialog> createState() => _PartialPayDialogState();
}

class _PartialPayDialogState extends State<_PartialPayDialog> {
  final TextEditingController _amountCtrl = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = _parseAmount(_amountCtrl.text);
    if (parsed == null ||
        parsed <= 0 ||
        parsed > widget.remainingAmount + 0.0001) {
      setState(() {
        _errorText = parsed == null
            ? 'dialogs.invalid_number'.tr()
            : 'installments.validation_invalid_amount'.tr();
      });
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final remainingText = _formatMoney(
      widget.remainingAmount,
      widget.symbol,
    );
    return AlertDialog(
      scrollable: true,
      title: Text('installments.partial_pay_title'.tr()),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'installments.partial_pay_desc'.tr(args: [remainingText]),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _amountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) {
              if (_errorText != null) {
                setState(() => _errorText = null);
              }
            },
            decoration: InputDecoration(
              labelText: 'installments.partial_pay'.tr(),
              hintText: widget.remainingAmount.toStringAsFixed(2),
              prefixText: widget.symbol.isEmpty ? null : '${widget.symbol} ',
              border: const OutlineInputBorder(),
              isDense: true,
              errorText: _errorText,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('dialogs.cancel'.tr()),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text('common.confirm'.tr()),
        ),
      ],
    );
  }
}
