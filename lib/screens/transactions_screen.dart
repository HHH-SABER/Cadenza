import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../models/daily_transaction.dart';
import '../models/installment_plan.dart';
import '../models/money.dart';
import '../providers/installments_controller.dart';
import '../providers/settings_controller.dart';
import '../providers/transactions_controller.dart';
import '../utils/app_theme.dart';
import '../widgets/cadenza_app_bar.dart';
import '../widgets/installment_form_sheet.dart';
import '../widgets/installment_ledger_view.dart';
import '../widgets/transaction_form_sheet.dart';

enum _TxFilter { all, expense, income }

enum _LedgerTab { daily, installments }

class TransactionsScreen extends HookConsumerWidget {
  const TransactionsScreen({super.key});

  Future<void> _pickInstallmentKind(BuildContext context) async {
    final kind = await showModalBottomSheet<InstallmentKind>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => const _InstallmentTypeSheet(),
    );
    if (kind == null || !context.mounted) return;
    await showInstallmentFormSheet(context, initialKind: kind);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final txAsync = ref.watch(transactionsControllerProvider);
    final settings = ref.watch(settingsControllerProvider.select((s) => s.value));
    final activeInstallments = ref.watch(
      installmentsControllerProvider.select(
        (v) =>
            v.value
                ?.where((e) => e.plan.status == InstallmentPlanStatus.active)
                .length ??
            0,
      ),
    );
    final mainCurrency = settings?.currency;
    final currencySymbol = mainCurrency?.displaySymbol ?? '';
    final selectedMonth = useState(
      DateTime(DateTime.now().year, DateTime.now().month),
    );
    final filter = useState(_TxFilter.all);
    final tab = useState(_LedgerTab.daily);
    final localeStr = context.locale.toString();
    final rowDateFmt = useMemoized(
      () => DateFormat.MMMd(localeStr),
      [localeStr],
    );

    final bottomClearance = 164 + MediaQuery.paddingOf(context).bottom;
    final installmentsTabLabel = activeInstallments > 0
        ? '${'ledger.tab_installments'.tr()} ($activeInstallments)'
        : 'ledger.tab_installments'.tr();

    return Scaffold(
      appBar: const CadenzaAppBar(),
      floatingActionButton: Padding(
        padding: EdgeInsets.only(
          bottom: 84 + MediaQuery.paddingOf(context).bottom,
        ),
        child: tab.value == _LedgerTab.daily
            ? FloatingActionButton.extended(
                onPressed: () => showTransactionFormSheet(context),
                icon: const Icon(Icons.add),
                label: Text('ledger.quick_add'.tr()),
              )
            : FloatingActionButton.extended(
                onPressed: () {
                  unawaited(_pickInstallmentKind(context));
                },
                icon: const Icon(Icons.add_card_outlined),
                label: Text('installments.add_installment'.tr()),
              ),
      ),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SegmentedButton<_LedgerTab>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: _LedgerTab.daily,
                          label: Text('ledger.tab_daily'.tr()),
                        ),
                        ButtonSegment(
                          value: _LedgerTab.installments,
                          label: Text(installmentsTabLabel),
                        ),
                      ],
                      selected: {tab.value},
                      onSelectionChanged: (s) => tab.value = s.first,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: tab.value == _LedgerTab.installments
                        ? const InstallmentLedgerView()
                        : txAsync.when(
                            data: (items) {
                              final monthStart = selectedMonth.value;
                              final monthEnd = DateTime(
                                monthStart.year,
                                monthStart.month + 1,
                              );
                              final summary = useMemoized(
                                () => summarizeTransactions(
                                  items,
                                  start: monthStart,
                                  endExclusive: monthEnd,
                                  // Historical rows keep the rate of their charge date.
                                  amountOf: settings == null
                                      ? null
                                      : (tx) => tx.amountInMain(
                                          settings.currency,
                                          convertBase: settings.rateBetween,
                                        ),
                                ),
                                [items, monthStart, monthEnd, settings],
                              );
                              final visible = [
                                for (final item in items)
                                  if (!item.date.isBefore(monthStart) &&
                                      item.date.isBefore(monthEnd) &&
                                      (filter.value == _TxFilter.all ||
                                          (filter.value == _TxFilter.expense &&
                                              item.type ==
                                                  TransactionType.expense) ||
                                          (filter.value == _TxFilter.income &&
                                              item.type ==
                                                  TransactionType.income)))
                                    item,
                              ];

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _MonthHeader(
                                    month: monthStart,
                                    onPrev: () => selectedMonth.value = DateTime(
                                      monthStart.year,
                                      monthStart.month - 1,
                                    ),
                                    onNext: () => selectedMonth.value = DateTime(
                                      monthStart.year,
                                      monthStart.month + 1,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  _LedgerSummaryCard(
                                    summary: summary,
                                    currency: currencySymbol,
                                  ),
                                  const SizedBox(height: 12),
                                  SegmentedButton<_TxFilter>(
                                    segments: [
                                      ButtonSegment(
                                        value: _TxFilter.all,
                                        label: Text('ledger.filter_all'.tr()),
                                      ),
                                      ButtonSegment(
                                        value: _TxFilter.expense,
                                        label: Text('ledger.expense'.tr()),
                                      ),
                                      ButtonSegment(
                                        value: _TxFilter.income,
                                        label: Text('ledger.income'.tr()),
                                      ),
                                    ],
                                    selected: {filter.value},
                                    onSelectionChanged: (s) =>
                                        filter.value = s.first,
                                  ),
                                  const SizedBox(height: 12),
                                  Expanded(
                                    child: visible.isEmpty
                                        ? Center(
                                            child: Text(
                                              'ledger.empty'.tr(),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodyMedium
                                                  ?.copyWith(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                          )
                                        : ListView.builder(
                                            padding: EdgeInsets.only(
                                              bottom: bottomClearance,
                                            ),
                                            itemCount: visible.length,
                                            itemBuilder: (context, index) =>
                                                _TransactionRow(
                                                  tx: visible[index],
                                                  currency: visible[index]
                                                          .currency
                                                          ?.displaySymbol ??
                                                      currencySymbol,
                                                  dateFormat: rowDateFmt,
                                                  onTap: () =>
                                                      showTransactionFormSheet(
                                                        context,
                                                        existing:
                                                            visible[index],
                                                      ),
                                                  onDelete: () =>
                                                      _confirmDelete(
                                                        context,
                                                        ref,
                                                        visible[index],
                                                      ),
                                                ),
                                          ),
                                  ),
                                ],
                              );
                            },
                            loading: () =>
                                const Center(child: CircularProgressIndicator()),
                            error: (_, _) => Center(
                              child: Text('common.error_generic'.tr()),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    DailyTransaction tx,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('ledger.delete_title'.tr()),
        content: Text(
          'ledger.delete_confirm'.tr(
            args: [transactionCategoryLabel(tx.category)],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('dialogs.cancel'.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('home.delete'.tr()),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await ref
          .read(transactionsControllerProvider.notifier)
          .deleteTransaction(tx.id);
    }
  }
}

class _InstallmentTypeSheet extends StatelessWidget {
  const _InstallmentTypeSheet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'installments.choose_type'.tr(),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _InstallmentTypeTile(
              icon: Icons.receipt_long_outlined,
              title: 'installments.bill_title'.tr(),
              subtitle: 'installments.bill_subtitle'.tr(),
              onTap: () => Navigator.of(context).pop(InstallmentKind.bill),
            ),
            const SizedBox(height: 10),
            _InstallmentTypeTile(
              icon: Icons.shopping_bag_outlined,
              title: 'installments.purchase_title'.tr(),
              subtitle: 'installments.purchase_subtitle'.tr(),
              onTap: () => Navigator.of(context).pop(InstallmentKind.purchase),
            ),
          ],
        ),
      ),
    );
  }
}

class _InstallmentTypeTile extends StatelessWidget {
  const _InstallmentTypeTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          leading: CircleAvatar(
            backgroundColor: cs.primaryContainer.withValues(alpha: 0.75),
            child: Icon(icon, color: cs.onPrimaryContainer, size: 20),
          ),
          title: Text(
            title,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            subtitle,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({
    required this.month,
    required this.onPrev,
    required this.onNext,
  });

  final DateTime month;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final monthLabel = DateFormat.yMMM(context.locale.toString()).format(month);

    return Row(
      children: [
        Expanded(
          child: Text(
            'ledger.title'.tr(),
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        IconButton(
          tooltip: MaterialLocalizations.of(context).previousPageTooltip,
          onPressed: onPrev,
          icon: const Icon(Icons.chevron_left),
        ),
        Text(
          monthLabel,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        IconButton(
          tooltip: MaterialLocalizations.of(context).nextPageTooltip,
          onPressed: onNext,
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }
}

class _LedgerSummaryCard extends StatelessWidget {
  const _LedgerSummaryCard({required this.summary, required this.currency});

  final PeriodTransactionSummary summary;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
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
          Row(
            children: [
              Expanded(
                child: _MetricColumn(
                  label: 'ledger.expense'.tr(),
                  value: '$currency${summary.totalExpense.toStringAsFixed(2)}',
                  color: kCoralAccent,
                ),
              ),
              Expanded(
                child: _MetricColumn(
                  label: 'ledger.income'.tr(),
                  value: '$currency${summary.totalIncome.toStringAsFixed(2)}',
                  color: cs.tertiary,
                ),
              ),
              Expanded(
                child: _MetricColumn(
                  label: 'ledger.net'.tr(),
                  value: '$currency${summary.net.toStringAsFixed(2)}',
                  color: cs.onSurface,
                ),
              ),
            ],
          ),
          if (summary.missingRateCount > 0) ...[
            const SizedBox(height: 8),
            Text(
              'ledger.missing_rate'.tr(args: ['${summary.missingRateCount}']),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: cs.error),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricColumn extends StatelessWidget {
  const _MetricColumn({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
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
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _TransactionRow extends StatelessWidget {
  const _TransactionRow({
    required this.tx,
    required this.currency,
    required this.dateFormat,
    required this.onTap,
    required this.onDelete,
  });

  final DailyTransaction tx;
  final String currency;
  final DateFormat dateFormat;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isExpense = tx.type == TransactionType.expense;
    final amountPrefix = isExpense ? '-' : '+';
    final amountColor = isExpense ? kCoralAccent : cs.tertiary;
    final dateStr = dateFormat.format(tx.date);
    final subtitleText = tx.note.isEmpty ? dateStr : '$dateStr · ${tx.note}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          onTap: onTap,
          leading: CircleAvatar(
            backgroundColor: amountColor.withValues(alpha: 0.14),
            child: Icon(
              isExpense ? Icons.shopping_bag_outlined : Icons.payments_outlined,
              color: amountColor,
              size: 20,
            ),
          ),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  transactionCategoryLabel(tx.category),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (tx.installmentPlanId != null) ...[
                const SizedBox(width: 6),
                const _InstallmentBadge(),
              ],
            ],
          ),
          subtitle: Text(
            subtitleText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$amountPrefix$currency${tx.amount.toStringAsFixed(2)}',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: amountColor,
                ),
              ),
              IconButton(
                tooltip: 'home.delete'.tr(),
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InstallmentBadge extends StatelessWidget {
  const _InstallmentBadge();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        'ledger.installment_badge'.tr(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: cs.onPrimaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
