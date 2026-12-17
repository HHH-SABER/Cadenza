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

enum _InstallmentStatusFilter { all, bill, purchase, settled }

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plansAsync = ref.watch(installmentsControllerProvider);
    final settings = ref.watch(
      settingsControllerProvider.select((s) => s.value),
    );
    final statusFilter = useState(_InstallmentStatusFilter.all);
    final providerFilter = useState<InstallmentProviderType?>(null);

    return plansAsync.when(
      data: (plans) {
        final today = DateTime.now();
        final overview = summarizeInstallments(
          plans: plans,
          today: today,
          toMain: (amount, code) {
            if (code == null) return amount;
            final from = Currency.fromCode(code);
            final currentSettings = settings;
            if (from == null || currentSettings == null) return amount;
            return currentSettings.convert(
              amount,
              from: from,
              to: currentSettings.currency,
            );
          },
        );
        final visible = [
          for (final item in plans)
            if (_matchesStatusFilter(statusFilter.value, item.plan) &&
                (providerFilter.value == null ||
                    item.plan.providerType == providerFilter.value))
              item,
        ];
        final mainSymbol = settings?.currency.displaySymbol ?? '';
        final bottomClearance = 164 + MediaQuery.paddingOf(context).bottom;

        return CustomScrollView(
          slivers: [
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
          ],
        );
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _OverviewMetric(
                  label: 'installments.total_remaining'.tr(),
                  value: money(overview.totalRemainingAmount),
                  detail: 'installments.remaining_principal_fee'.tr(
                    args: [
                      money(overview.totalRemainingPrincipal),
                      money(overview.totalRemainingFee),
                    ],
                  ),
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _OverviewMetric(
                  label: 'installments.this_month_due'.tr(),
                  value: money(overview.thisMonthDueAmount),
                  detail: 'installments.active_count'.tr(
                    args: ['${overview.activePlanCount}'],
                  ),
                  color: kCoralAccent,
                ),
              ),
            ],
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
    required this.detail,
    required this.color,
  });

  final String label;
  final String value;
  final String detail;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
        const SizedBox(height: 2),
        Text(
          detail,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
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
      ],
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
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text('installments.filter_all'.tr()),
                selected: providerFilter == null,
                onSelected: (_) => onProviderChanged(null),
              ),
              for (final type in InstallmentProviderType.values)
                ChoiceChip(
                  label: Text('installments.${type.key}'.tr()),
                  selected: providerFilter == type,
                  onSelected: (_) => onProviderChanged(type),
                ),
            ],
          ),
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
    final providerLabel = plan.providerName.trim().isNotEmpty
        ? plan.providerName.trim()
        : 'installments.${plan.providerType.key}'.tr();
    final title = plan.title.trim().isEmpty ? providerLabel : plan.title.trim();
    final currencySymbol =
        Currency.fromCode(plan.currency)?.displaySymbol ??
        fallbackCurrencySymbol;
    final kindLabel = plan.kind == InstallmentKind.bill
        ? 'installments.filter_bill'.tr()
        : 'installments.filter_purchase'.tr();
    final next = item.nextPendingSchedule;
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
                                    '${'installments.period_number'.tr(args: ['${next.periodIndex}'])} · ${_formatMoney(next.totalAmount, currencySymbol)}',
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
