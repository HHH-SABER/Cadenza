import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/currency.dart';
import '../models/installment_plan.dart';
import '../providers/installments_controller.dart';
import '../providers/settings_controller.dart';
import '../utils/installment_notification_plan.dart';

String _formatMoney(double value, String symbol) =>
    '$symbol${value.toStringAsFixed(2)}';

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String _formatDate(DateTime date, String localeTag) {
  try {
    return DateFormat.yMMMd(localeTag).format(date);
  } catch (_) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year.toString().padLeft(4, '0')}-$month-$day';
  }
}

Future<void> showInstallmentDetailSheet(BuildContext context, String planId) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => InstallmentDetailSheet(planId: planId),
  );
}

class InstallmentDetailSheet extends ConsumerWidget {
  const InstallmentDetailSheet({super.key, required this.planId});

  final String planId;

  Future<void> _markPaid(
    ScaffoldMessengerState messenger,
    WidgetRef ref,
    String planId,
    String scheduleId,
  ) async {
    final notifier = ref.read(installmentsControllerProvider.notifier);
    try {
      await notifier.markPeriodPaid(planId, scheduleId);
      messenger.showSnackBar(
        SnackBar(content: Text('installments.paid_toast'.tr())),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _undoPaid(
    ScaffoldMessengerState messenger,
    WidgetRef ref,
    String planId,
    String scheduleId,
  ) async {
    final notifier = ref.read(installmentsControllerProvider.notifier);
    try {
      await notifier.undoPeriodPaid(planId, scheduleId);
      messenger.showSnackBar(
        SnackBar(content: Text('installments.undone_toast'.tr())),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _settleEarly(
    BuildContext context,
    WidgetRef ref,
    InstallmentPlanWithSchedules item,
    String symbol,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(installmentsControllerProvider.notifier);
    final result = await showDialog<_SettleEarlyResult>(
      context: context,
      builder: (dialogContext) => _SettleEarlyDialog(
        symbol: symbol,
        remainingPrincipal: item.remainingPrincipal,
      ),
    );
    if (result == null) return;
    try {
      await notifier.settlePlanEarly(
        item.plan.id,
        settlementFee: result.settlementFee,
        recordSettlementTx: result.recordSettlementTx,
      );
      messenger.showSnackBar(
        SnackBar(content: Text('installments.settled_toast'.tr())),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _deletePlan(
    BuildContext context,
    WidgetRef ref,
    InstallmentPlan plan,
  ) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(installmentsControllerProvider.notifier);
    final deleteWithTransactions = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('installments.delete_plan_title'.tr()),
        content: Text('installments.delete_plan_desc'.tr()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('dialogs.cancel'.tr()),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('installments.delete_keep_tx'.tr()),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text('installments.delete_with_tx'.tr()),
          ),
        ],
      ),
    );
    if (deleteWithTransactions == null) return;
    try {
      await notifier.deletePlan(
        plan.id,
        deleteLinkedTransactions: deleteWithTransactions,
      );
      navigator.pop();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final plansAsync = ref.watch(installmentsControllerProvider);
    final mainCurrency =
        ref.watch(
          settingsControllerProvider.select((s) => s.value?.currency),
        ) ??
        Currency.usd;
    final item = plansAsync.value
        ?.where((entry) => entry.plan.id == planId)
        .firstOrNull;

    if (item == null) {
      return Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SheetHeader(),
                const SizedBox(height: 24),
                if (plansAsync.isLoading)
                  const Center(child: CircularProgressIndicator())
                else ...[
                  Icon(
                    Icons.receipt_long_outlined,
                    size: 40,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'installments.empty_title'.tr(),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    final plan = item.plan;
    final planCurrency = Currency.fromCode(plan.currency) ?? mainCurrency;
    final symbol = planCurrency.displaySymbol;
    final providerLabel = plan.providerName.trim().isNotEmpty
        ? plan.providerName.trim()
        : 'installments.${plan.providerType.key}'.tr();
    final providerColor = Color(plan.providerType.colorValue);
    final apr = estimateEffectiveApr(
      principal: plan.totalPrincipal,
      totalFee: plan.totalFee,
      periods: plan.totalPeriods,
    );
    final localeTag = context.locale.toString();
    final today = DateTime.now();
    final principalText = _formatMoney(item.remainingPrincipal, symbol);
    final feeText = _formatMoney(item.remainingFee, symbol);
    final remainingText = _formatMoney(item.remainingTotal, symbol);

    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SheetHeader(
                providerLabel: providerLabel,
                providerColor: providerColor,
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: cs.outline.withValues(alpha: 0.2),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          plan.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        _StatusPill(status: plan.status),
                        _ProviderBadge(
                          label: providerLabel,
                          color: providerColor,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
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
                        remainingText,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'installments.remaining_principal_fee'.tr(
                        args: [principalText, feeText],
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: item.progress,
                        minHeight: 8,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'installments.progress_label'.tr(
                        args: ['${item.paidCount}', '${plan.totalPeriods}'],
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: plan.totalFee > 0
                          ? _Pill(
                              label: 'installments.estimated_apr'.tr(
                                args: [apr.toStringAsFixed(1)],
                              ),
                              background: cs.primaryContainer.withValues(
                                alpha: 0.6,
                              ),
                              foreground: cs.onPrimaryContainer,
                            )
                          : _Pill(
                              label: 'installments.interest_free_badge'.tr(),
                              background: cs.tertiaryContainer.withValues(
                                alpha: 0.7,
                              ),
                              foreground: cs.onTertiaryContainer,
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'installments.reminder_label'.tr(),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilterChip(
                    label: Text('installments.reminder_none'.tr()),
                    selected: plan.reminderLeadDays.isEmpty,
                    onSelected: (_) {
                      unawaited(
                        ref
                            .read(installmentsControllerProvider.notifier)
                            .updatePlanReminders(plan.id, const <int>[]),
                      );
                    },
                  ),
                  for (final day in kInstallmentSupportedLeadDays)
                    FilterChip(
                      label: Text(
                        day == 0
                            ? 'installments.reminder_same_day'.tr()
                            : 'installments.reminder_days_before'.tr(
                                args: ['$day'],
                              ),
                      ),
                      selected: plan.reminderLeadDays.contains(day),
                      onSelected: (selected) {
                        final nextDays = <int>{...plan.reminderLeadDays};
                        if (selected) {
                          nextDays.add(day);
                        } else {
                          nextDays.remove(day);
                        }
                        final sortedDays = nextDays.toList()..sort();
                        unawaited(
                          ref
                              .read(installmentsControllerProvider.notifier)
                              .updatePlanReminders(plan.id, sortedDays),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                'installments.schedule_list'.tr(),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Column(
                children: [
                  for (final schedule in item.schedules)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _ScheduleCard(
                        schedule: schedule,
                        symbol: symbol,
                        dateText: _formatDate(schedule.dueDate, localeTag),
                        today: today,
                        onMarkPaid: () {
                          unawaited(
                            _markPaid(
                              ScaffoldMessenger.of(context),
                              ref,
                              plan.id,
                              schedule.id,
                            ),
                          );
                        },
                        onUndoPaid: () {
                          unawaited(
                            _undoPaid(
                              ScaffoldMessenger.of(context),
                              ref,
                              plan.id,
                              schedule.id,
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  if (plan.status == InstallmentPlanStatus.active)
                    OutlinedButton.icon(
                      onPressed: () {
                        unawaited(_settleEarly(context, ref, item, symbol));
                      },
                      icon: const Icon(Icons.task_alt_outlined),
                      label: Text('installments.settle_early'.tr()),
                    ),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: cs.error),
                    onPressed: () {
                      unawaited(_deletePlan(context, ref, plan));
                    },
                    icon: const Icon(Icons.delete_outline),
                    label: Text('installments.delete_plan'.tr()),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({this.providerLabel, this.providerColor});

  final String? providerLabel;
  final Color? providerColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = providerLabel;
    final color = providerColor;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'installments.detail_title'.tr(),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (label != null && color != null) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _ProviderBadge(label: label, color: color),
                ),
              ],
            ],
          ),
        ),
        IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
        ),
      ],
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 8, color: color),
          const SizedBox(width: 6),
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

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final InstallmentPlanStatus status;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return switch (status) {
      InstallmentPlanStatus.active => _Pill(
        label: 'installments.status_active'.tr(),
        background: cs.primaryContainer.withValues(alpha: 0.75),
        foreground: cs.onPrimaryContainer,
      ),
      InstallmentPlanStatus.completed => _Pill(
        label: 'installments.status_completed'.tr(),
        background: cs.tertiaryContainer.withValues(alpha: 0.75),
        foreground: cs.onTertiaryContainer,
      ),
      InstallmentPlanStatus.settledEarly => _Pill(
        label: 'installments.status_settled_early'.tr(),
        background: cs.secondaryContainer.withValues(alpha: 0.85),
        foreground: cs.onSecondaryContainer,
      ),
    };
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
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

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.schedule,
    required this.symbol,
    required this.dateText,
    required this.today,
    required this.onMarkPaid,
    required this.onUndoPaid,
  });

  final InstallmentSchedule schedule;
  final String symbol;
  final String dateText;
  final DateTime today;
  final VoidCallback onMarkPaid;
  final VoidCallback onUndoPaid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final todayOnly = _dateOnly(today);
    final dueOnly = _dateOnly(schedule.dueDate);
    final daysUntilDue = dueOnly.difference(todayOnly).inDays;
    final isOverdue = schedule.isOverdue(today);
    final isDueSoon =
        schedule.isPending &&
        !isOverdue &&
        daysUntilDue >= 0 &&
        daysUntilDue <= 7;
    final statusTag = switch (schedule.status) {
      InstallmentScheduleStatus.paid => _Pill(
        label: 'installments.status_paid'.tr(),
        background: cs.primaryContainer.withValues(alpha: 0.7),
        foreground: cs.onPrimaryContainer,
      ),
      InstallmentScheduleStatus.waived => _Pill(
        label: 'installments.status_waived'.tr(),
        background: cs.tertiaryContainer.withValues(alpha: 0.7),
        foreground: cs.onTertiaryContainer,
      ),
      InstallmentScheduleStatus.pending when isOverdue => _Pill(
        label: 'installments.overdue_tag'.tr(),
        background: cs.errorContainer.withValues(alpha: 0.8),
        foreground: cs.onErrorContainer,
      ),
      InstallmentScheduleStatus.pending when isDueSoon => _Pill(
        label: 'installments.due_soon_tag'.tr(),
        background: cs.secondaryContainer.withValues(alpha: 0.8),
        foreground: cs.onSecondaryContainer,
      ),
      InstallmentScheduleStatus.pending => _Pill(
        label: 'installments.status_pending'.tr(),
        background: cs.surfaceContainerHighest,
        foreground: cs.onSurfaceVariant,
      ),
    };
    final settled = schedule.isPaid || schedule.isWaived;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(
          alpha: settled ? 0.28 : 0.45,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isOverdue
              ? cs.error.withValues(alpha: 0.5)
              : cs.outline.withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'installments.period_number'.tr(
                  args: ['${schedule.periodIndex}'],
                ),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              statusTag,
            ],
          ),
          const SizedBox(height: 4),
          Text(
            dateText,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _formatMoney(schedule.totalAmount, symbol),
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'installments.remaining_principal_fee'.tr(
              args: [
                _formatMoney(schedule.principalAmount, symbol),
                _formatMoney(schedule.feeAmount, symbol),
              ],
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          if (schedule.isPending || schedule.isPaid) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  if (schedule.isPending)
                    FilledButton.tonal(
                      onPressed: onMarkPaid,
                      child: Text('installments.mark_paid'.tr()),
                    )
                  else
                    TextButton(
                      onPressed: onUndoPaid,
                      child: Text('installments.undo_paid'.tr()),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SettleEarlyResult {
  const _SettleEarlyResult({
    required this.settlementFee,
    required this.recordSettlementTx,
  });

  final double settlementFee;
  final bool recordSettlementTx;
}

class _SettleEarlyDialog extends StatefulWidget {
  const _SettleEarlyDialog({
    required this.symbol,
    required this.remainingPrincipal,
  });

  final String symbol;
  final double remainingPrincipal;

  @override
  State<_SettleEarlyDialog> createState() => _SettleEarlyDialogState();
}

class _SettleEarlyDialogState extends State<_SettleEarlyDialog> {
  final TextEditingController _feeCtrl = TextEditingController();
  bool _recordTx = true;

  double get _settlementFee {
    final normalized = _feeCtrl.text.trim().replaceAll(',', '.');
    final parsed = double.tryParse(normalized);
    if (parsed == null || !parsed.isFinite || parsed < 0) return 0;
    return parsed;
  }

  @override
  void dispose() {
    _feeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('installments.settle_early_title'.tr()),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'installments.settle_early_desc'.tr(
                args: [
                  _formatMoney(widget.remainingPrincipal, widget.symbol),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _feeCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'installments.settlement_fee_label'.tr(),
                hintText: '0',
                prefixText: widget.symbol.isEmpty ? null : '${widget.symbol} ',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 6),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('installments.record_settlement_tx'.tr()),
              value: _recordTx,
              onChanged: (value) => setState(() => _recordTx = value),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('dialogs.cancel'.tr()),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            _SettleEarlyResult(
              settlementFee: _settlementFee,
              recordSettlementTx: _recordTx,
            ),
          ),
          child: Text('installments.settle_confirm'.tr()),
        ),
      ],
    );
  }
}
