import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../config/router_config.dart';
import '../models/billing.dart';
import '../models/categories.dart';
import '../models/daily_transaction.dart';
import '../models/money.dart';
import '../models/settings_view_model.dart';
import '../models/sub_slice.dart';
import '../providers/exchange_rate_provider.dart';
import '../providers/settings_controller.dart';
import '../providers/subs_controller.dart';
import '../providers/transactions_controller.dart';
import '../providers/wrapped_provider.dart';
import '../utils/app_theme.dart';
import '../utils/currency_labels.dart';
import '../utils/payment_methods.dart';
import '../widgets/bar_chart.dart';
import '../widgets/cadenza_app_bar.dart';
import '../widgets/display_currency_sheet.dart';
import '../widgets/pie_chart.dart';
import '../widgets/wrapped/wrapped_art.dart';

enum _Period { month, quarter, year }

enum _ChartMode { price, percentage }

enum _BreakdownMode { bySubscription, byCategory }

extension _PeriodX on _Period {
  String get labelKey => switch (this) {
    _Period.month => 'analytics.period_month',
    _Period.quarter => 'analytics.period_quarter',
    _Period.year => 'analytics.period_year',
  };

  String get totalLabelKey => switch (this) {
    _Period.month => 'analytics.total_monthly',
    _Period.quarter => 'analytics.total_quarterly',
    _Period.year => 'analytics.total_yearly',
  };

  double get multiplier => switch (this) {
    _Period.month => 1,
    _Period.quarter => 3,
    _Period.year => 12,
  };
}

class AnalyticsScreen extends HookConsumerWidget {
  const AnalyticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slicesAsync = ref.watch(subsControllerProvider);
    final settingsAsync = ref.watch(settingsControllerProvider);
    final transactions =
        ref.watch(transactionsControllerProvider.select((v) => v.value)) ??
        const <DailyTransaction>[];
    final period = useState(_Period.month);
    final chartMode = useState(_ChartMode.price);
    final breakdownMode = useState(_BreakdownMode.bySubscription);
    final wrappedYear = ref.watch(
      wrappedStatsProvider.select((stats) => stats?.year),
    );
    final now = ref.watch(clockNowProvider);
    final dayKey = DateTime(now.year, now.month, now.day);

    useOnAppLifecycleStateChange((_, state) {
      if (state != AppLifecycleState.resumed) return;
      final current = DateTime.now();
      if (current.year != dayKey.year ||
          current.month != dayKey.month ||
          current.day != dayKey.day) {
        ref.invalidate(clockNowProvider);
      }
    });

    // Sorting, grouping and the ledger summary are the expensive part of this
    // screen; recompute them only when an input actually changes.
    final slices = slicesAsync.value;
    final settings = settingsAsync.value;
    final data = useMemoized(
      () => (slices == null || settings == null)
          ? null
          : _computeAnalyticsData(
              slices: slices,
              transactions: transactions,
              settings: settings,
              period: period.value,
              now: now,
            ),
      [slices, transactions, settings, period.value, dayKey],
    );

    return Scaffold(
      appBar: const CadenzaAppBar(),
      body: slicesAsync.when(
        data: (slices) => settingsAsync.when(
          data: (settings) => data == null
              ? const Center(child: CircularProgressIndicator())
              : _buildBody(
                  slices,
                  settings,
                  context,
                  ref,
                  period,
                  chartMode,
                  breakdownMode,
                  wrappedYear,
                  data,
                ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, stack) =>
              Center(child: Text('common.error_generic'.tr())),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(child: Text('common.error_generic'.tr())),
      ),
    );
  }

  Widget _buildBody(
    List<SubSlice> slices,
    SettingsViewModel settings,
    BuildContext context,
    WidgetRef ref,
    ValueNotifier<_Period> period,
    ValueNotifier<_ChartMode> chartMode,
    ValueNotifier<_BreakdownMode> breakdownMode,
    int? wrappedYear,
    _AnalyticsData data,
  ) {
    if (slices.isEmpty && !data.hasTransactions) {
      return Center(child: Text('analytics.no_data'.tr()));
    }

    final displayCurrency = data.displayCurrency;
    final displaySymbol = data.displaySymbol;
    final isRefreshingRates = ref.watch(
      exchangeRateSyncProvider.select((s) => s.isRefreshing),
    );
    final sorted = data.sorted;
    final multiplier = data.multiplier;
    final total = data.total;
    final saved = data.saved;
    final txSummary = data.txSummary;
    final txDisplaySymbol = data.txDisplaySymbol;
    final hasTxDisplayRate = data.hasTxDisplayRate;
    final ecoGroups = data.ecoGroups;
    final currencyExposures = data.currencyExposures;
    final categoryGroups = data.categoryGroups;
    final missingCurrencies = data.missingCurrencies;

    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          96 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'analytics.title'.tr(),
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                ActionChip(
                  avatar: const Icon(Icons.currency_exchange_rounded, size: 16),
                  label: Text('${displayCurrency.code} $displaySymbol'),
                  onPressed: () =>
                      showDisplayCurrencySheet(context, ref, settings),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'rates.refresh_now'.tr(),
                  onPressed: isRefreshingRates
                      ? null
                      : () => ref
                            .read(exchangeRateSyncProvider.notifier)
                            .refresh(force: true),
                  icon: isRefreshingRates
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SegmentedButton<_Period>(
              segments: _Period.values
                  .map(
                    (p) =>
                        ButtonSegment(value: p, label: Text(p.labelKey.tr())),
                  )
                  .toList(),
              selected: {period.value},
              onSelectionChanged: (s) => period.value = s.first,
            ),
            const SizedBox(height: 16),
            _FixedVsDailyCard(
              fixedTotal: total,
              fixedCount: sorted.length,
              txSummary: txSummary,
              currency: displaySymbol,
              txCurrency: txDisplaySymbol,
              hasTxDisplayRate: hasTxDisplayRate,
            ),
            const SizedBox(height: 16),
            if (wrappedYear != null) ...[
              _WrappedTile(year: wrappedYear),
              const SizedBox(height: 12),
            ],
            if (slices.isNotEmpty) ...[
              _SummaryCard(
                total: total,
                count: sorted.length,
                currency: displaySymbol,
                totalLabel: period.value.totalLabelKey.tr(),
              ),
              if (missingCurrencies.isNotEmpty) ...[
                const SizedBox(height: 8),
                _MissingRatesNote(
                  currencies: missingCurrencies,
                  onRefresh: () => ref
                      .read(exchangeRateSyncProvider.notifier)
                      .refresh(force: true),
                ),
              ],
              if (saved > 0) ...[
                const SizedBox(height: 12),
                _SavedCard(saved: saved, currency: displaySymbol),
              ],
              if (ecoGroups.isNotEmpty) ...[
                const SizedBox(height: 20),
                _EcosystemBreakdownSection(
                  groups: ecoGroups,
                  total: total,
                  currency: displaySymbol,
                ),
              ],
              if (currencyExposures.isNotEmpty) ...[
                const SizedBox(height: 20),
                _CurrencyExposureSection(
                  groups: currencyExposures,
                  displayCurrency: displayCurrency,
                  totalInDisplay: total,
                ),
              ],
              const SizedBox(height: 20),
              Container(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            'analytics.chart_title'.tr(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (chartMode.value == _ChartMode.price) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              period.value.totalLabelKey.tr(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: SegmentedButton<_ChartMode>(
                        segments: [
                          ButtonSegment(
                            value: _ChartMode.price,
                            label: Text('analytics.chart_mode_amount'.tr()),
                          ),
                          ButtonSegment(
                            value: _ChartMode.percentage,
                            label: Text('analytics.chart_mode_share'.tr()),
                          ),
                        ],
                        selected: {chartMode.value},
                        onSelectionChanged: (s) => chartMode.value = s.first,
                      ),
                    ),
                    const SizedBox(height: 12),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      transitionBuilder: (child, animation) =>
                          FadeTransition(opacity: animation, child: child),
                      child: chartMode.value == _ChartMode.price
                          ? SubsBar(
                              key: const ValueKey(_ChartMode.price),
                              slices: sorted,
                              currency: displaySymbol,
                              multiplier: period.value.multiplier,
                            )
                          : SubsPie(
                              key: const ValueKey(_ChartMode.percentage),
                              slices: sorted,
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              _PaymentMethodsSection(
                groups: data.paymentMethodGroups,
                currency: displaySymbol,
                multiplier: multiplier,
              ),
              const SizedBox(height: 32),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Text(
                    'analytics.breakdown'.tr(),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SegmentedButton<_BreakdownMode>(
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: [
                      ButtonSegment(
                        value: _BreakdownMode.bySubscription,
                        label: Text('analytics.by_subscription'.tr()),
                      ),
                      ButtonSegment(
                        value: _BreakdownMode.byCategory,
                        label: Text('analytics.by_category'.tr()),
                      ),
                    ],
                    selected: {breakdownMode.value},
                    onSelectionChanged: (s) => breakdownMode.value = s.first,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (breakdownMode.value == _BreakdownMode.bySubscription)
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: sorted.length,
                  itemBuilder: (context, index) {
                    final slice = sorted[index];
                    final sliceAmount = slice.monthlyAmount * multiplier;
                    final percent = total == 0 ? 0.0 : sliceAmount / total;
                    return _BreakdownItem(
                      slice: slice,
                      amount: sliceAmount,
                      percent: percent,
                      currency: displaySymbol,
                      rank: index + 1,
                    );
                  },
                )
              else
                _CategoryBreakdownList(
                  groups: categoryGroups,
                  total: total,
                  currency: displaySymbol,
                ),
            ],
            if (txSummary.expenseByCategory.isNotEmpty) ...[
              const SizedBox(height: 28),
              _DailyCategorySection(
                summary: txSummary,
                currency: txDisplaySymbol,
              ),
            ],
            if (txSummary.missingRateCount > 0) ...[
              const SizedBox(height: 12),
              Text(
                'ledger.missing_rate'.tr(
                  args: ['${txSummary.missingRateCount}'],
                ),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            if (!hasTxDisplayRate &&
                (txSummary.totalExpense > 0 || txSummary.totalIncome > 0)) ...[
              const SizedBox(height: 8),
              _MissingRatesNote(
                currencies: [settings.currency],
                onRefresh: () => ref
                    .read(exchangeRateSyncProvider.notifier)
                    .refresh(force: true),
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

/// Everything the analytics body needs, computed once per input change.
class _AnalyticsData {
  const _AnalyticsData({
    required this.displayCurrency,
    required this.displaySymbol,
    required this.sorted,
    required this.total,
    required this.multiplier,
    required this.saved,
    required this.missingCurrencies,
    required this.hasTransactions,
    required this.txSummary,
    required this.txDisplaySymbol,
    required this.hasTxDisplayRate,
    required this.ecoGroups,
    required this.currencyExposures,
    required this.categoryGroups,
    required this.paymentMethodGroups,
  });

  final Currency displayCurrency;
  final String displaySymbol;
  final List<SubSlice> sorted;
  final double total;
  final double multiplier;
  final double saved;
  final List<Currency> missingCurrencies;
  final bool hasTransactions;
  final PeriodTransactionSummary txSummary;
  final String txDisplaySymbol;
  final bool hasTxDisplayRate;
  final List<_EcoGroup> ecoGroups;
  final List<_CurrencyExposure> currencyExposures;
  final List<_CategoryGroup> categoryGroups;
  final List<PaymentGroup> paymentMethodGroups;
}

(DateTime start, DateTime endExclusive) _txWindow(_Period period, DateTime now) {
  return switch (period) {
    _Period.month => (
      DateTime(now.year, now.month),
      DateTime(now.year, now.month + 1),
    ),
    _Period.quarter => (
      DateTime(now.year, now.month - 2),
      DateTime(now.year, now.month + 1),
    ),
    _Period.year => (DateTime(now.year), DateTime(now.year + 1)),
  };
}

/// Currency conversion, sorting, grouping and the ledger summary for one set
/// of inputs; kept out of `build` so the screen can memoize it.
_AnalyticsData _computeAnalyticsData({
  required List<SubSlice> slices,
  required List<DailyTransaction> transactions,
  required SettingsViewModel settings,
  required _Period period,
  required DateTime now,
}) {
  final displayCurrency = settings.effectiveDisplayCurrency;
  final displaySymbol = displayCurrency.displaySymbol;
  final activeRaw = slices.activeOnly;
  final converted = settings.inDisplay(activeRaw);
  final sorted = [...converted.subs]
    ..sort((a, b) => b.monthlyAmount.compareTo(a.monthlyAmount));
  final multiplier = period.multiplier;
  final total =
      sorted.fold<double>(0, (a, b) => a + b.monthlyAmount) * multiplier;
  final cancelledOnly = slices
      .where((s) => s.status == SubStatus.cancelled && s.cancelledAt != null)
      .toList(growable: false);
  final saved = cancelledOnly.isEmpty
      ? 0.0
      : settings
            .inDisplay(cancelledOnly)
            .subs
            .fold<double>(0, (a, b) => a + b.savedSinceCancel(now));
  final (txStart, txEnd) = _txWindow(period, now);
  final rawTxSummary = summarizeTransactions(
    transactions,
    start: txStart,
    endExclusive: txEnd,
    amountOf: (tx) => tx.amountInMain(
      settings.currency,
      convertBase: settings.rateBetween,
    ),
  );
  final mainToDisplay = settings.rateBetween(
    settings.currency,
    displayCurrency,
  );
  final hasTxDisplayRate = mainToDisplay != null;
  final txScale = mainToDisplay ?? 1.0;
  final txDisplaySymbol = hasTxDisplayRate
      ? displaySymbol
      : settings.currency.displaySymbol;
  final txSummary = PeriodTransactionSummary(
    totalExpense: rawTxSummary.totalExpense * txScale,
    totalIncome: rawTxSummary.totalIncome * txScale,
    expenseCount: rawTxSummary.expenseCount,
    incomeCount: rawTxSummary.incomeCount,
    expenseByCategory: [
      for (final c in rawTxSummary.expenseByCategory)
        CategorySpend(
          category: c.category,
          amount: c.amount * txScale,
          count: c.count,
        ),
    ],
    missingRateCount: rawTxSummary.missingRateCount,
  );
  return _AnalyticsData(
    displayCurrency: displayCurrency,
    displaySymbol: displaySymbol,
    sorted: sorted,
    total: total,
    multiplier: multiplier,
    saved: saved,
    missingCurrencies: converted.missing,
    hasTransactions: transactions.isNotEmpty,
    txSummary: txSummary,
    txDisplaySymbol: txDisplaySymbol,
    hasTxDisplayRate: hasTxDisplayRate,
    ecoGroups: _groupByEcosystem(activeRaw, settings, multiplier),
    currencyExposures: _groupByBillingCurrency(activeRaw, settings, multiplier),
    categoryGroups: _groupByCategory(sorted, multiplier),
    paymentMethodGroups: groupByPaymentMethod(sorted),
  );
}

class _FixedVsDailyCard extends StatelessWidget {
  const _FixedVsDailyCard({
    required this.fixedTotal,
    required this.fixedCount,
    required this.txSummary,
    required this.currency,
    required this.txCurrency,
    required this.hasTxDisplayRate,
  });

  final double fixedTotal;
  final int fixedCount;
  final PeriodTransactionSummary txSummary;
  final String currency;
  final String txCurrency;
  final bool hasTxDisplayRate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dailyTotal = txSummary.totalExpense;
    final combined = hasTxDisplayRate ? fixedTotal + dailyTotal : null;
    final fixedShare = combined != null && combined > 0
        ? fixedTotal / combined
        : 0.0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outline.withValues(alpha: 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'analytics.fixed_subs'.tr(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$currency${fixedTotal.toStringAsFixed(2)}',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: kCoralAccent,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'analytics.subs_count'.plural(fixedCount),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 1,
                height: 52,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: cs.outline.withValues(alpha: 0.2),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'analytics.daily_spending'.tr(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$txCurrency${dailyTotal.toStringAsFixed(2)}',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'analytics.daily_count'.plural(txSummary.expenseCount),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (combined != null && combined > 0) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 6,
                child: Row(
                  children: [
                    if (fixedShare > 0)
                      Expanded(
                        flex: (fixedShare * 1000).round().clamp(1, 1000),
                        child: Container(color: kCoralAccent),
                      ),
                    if (fixedShare < 1)
                      Expanded(
                        flex: ((1 - fixedShare) * 1000).round().clamp(1, 1000),
                        child: Container(color: cs.primary),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (combined != null) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    'analytics.combined_total'.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '$currency${combined.toStringAsFixed(2)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (txSummary.totalIncome > 0) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    'analytics.daily_income'.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '+$txCurrency${txSummary.totalIncome.toStringAsFixed(2)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: cs.tertiary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DailyCategorySection extends StatelessWidget {
  const _DailyCategorySection({required this.summary, required this.currency});

  final PeriodTransactionSummary summary;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final total = summary.totalExpense;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'analytics.daily_breakdown'.tr(),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cs.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              for (final cat in summary.expenseByCategory)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              transactionCategoryLabel(cat.category),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            '$currency${cat.amount.toStringAsFixed(2)}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: cs.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: total == 0 ? 0 : cat.amount / total,
                          minHeight: 5,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Compact Wrapped entry, in the home banner's poster style.
class _WrappedTile extends StatelessWidget {
  const _WrappedTile({required this.year});

  final int year;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const Key('wrapped-tile'),
      color: kWrappedCoral,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(Routes.wrapped.route),
        child: Stack(
          children: [
            // Flush with the top edge, clear of the rounded corner.
            const Positioned(
              right: 28,
              top: 0,
              child: CheckerBlock(columns: 4, rows: 1, cell: 8),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
              child: Row(
                children: [
                  const Burst(
                    color: kWrappedViolet,
                    size: 48,
                    depth: 0.3,
                    child: Icon(
                      Icons.auto_awesome,
                      size: 20,
                      color: kWrappedLime,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'wrapped.banner_title'.tr(args: ['$year']),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kWrappedSurface,
                        fontSize: 18,
                        height: 1.1,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DecoratedBox(
                    decoration: const ShapeDecoration(
                      color: kWrappedSurface,
                      shape: StadiumBorder(),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      child: Text(
                        'wrapped.banner_cta'.tr(),
                        style: const TextStyle(
                          color: kWrappedInk,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.total,
    required this.count,
    required this.currency,
    required this.totalLabel,
  });

  final double total;
  final int count;
  final String currency;
  final String totalLabel;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outline.withValues(alpha: 0.15)),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 6,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    totalLabel,
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$currency${total.toStringAsFixed(2)}',
                    style: textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: kCoralAccent,
                    ),
                  ),
                ],
              ),
            ),
            VerticalDivider(
              width: 32,
              color: scheme.outline.withValues(alpha: 0.2),
            ),
            Expanded(
              flex: 4,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'analytics.active_subs'.tr(),
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$count',
                    style: textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Divider(
                    height: 20,
                    thickness: 0.5,
                    color: scheme.outline.withValues(alpha: 0.2),
                  ),
                  Text(
                    'analytics.avg_cost'.tr(),
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$currency${(count == 0 ? 0 : total / count).toStringAsFixed(2)}',
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BreakdownItem extends StatelessWidget {
  const _BreakdownItem({
    required this.slice,
    required this.amount,
    required this.percent,
    required this.currency,
    required this.rank,
  });

  final SubSlice slice;
  final double amount;
  final double percent;
  final String currency;
  final int rank;

  @override
  Widget build(BuildContext context) {
    final color = Color(slice.color);
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.22)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '#$rank',
                style: textTheme.bodySmall?.copyWith(
                  color: rank == 1 ? kCoralAccent : scheme.onSurfaceVariant,
                  fontWeight: rank == 1 ? FontWeight.w700 : FontWeight.w500,
                ),
                textAlign: TextAlign.right,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    slice.name,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: percent,
                      minHeight: 5,
                      color: color,
                      backgroundColor: color.withValues(alpha: 0.15),
                      semanticsLabel:
                          '${slice.name}: ${(percent * 100).toStringAsFixed(1)}%',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$currency${amount.toStringAsFixed(2)}',
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelLarge?.copyWith(
                    color: color,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${(percent * 100).toStringAsFixed(1)}%',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Money not spent since cancelling subscriptions in the app.
class _SavedCard extends StatelessWidget {
  const _SavedCard({required this.saved, required this.currency});

  final double saved;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.tertiary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: theme.colorScheme.tertiaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.savings_outlined, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'analytics.saved_total'.tr(),
              style: theme.textTheme.bodyMedium,
            ),
          ),
          Text(
            '$currency${saved.toStringAsFixed(2)}',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Subscriptions in these currencies have no exchange rate and aren't in
/// the totals or charts.
class _MissingRatesNote extends StatelessWidget {
  const _MissingRatesNote({required this.currencies, required this.onRefresh});

  final List<Currency> currencies;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      children: [
        Icon(Icons.info_outline, size: 16, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            'home.missing_rates'.tr(
              args: [currencies.map((c) => c.code).join(', ')],
            ),
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
        TextButton(onPressed: onRefresh, child: Text('rates.refresh_now'.tr())),
      ],
    );
  }
}

/// Monthly (or period) spending per payment method.
class _PaymentMethodsSection extends StatelessWidget {
  const _PaymentMethodsSection({
    required this.groups,
    required this.currency,
    required this.multiplier,
  });

  final List<PaymentGroup> groups;
  final String currency;
  final double multiplier;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < groups.length; i++) {
      final g = groups[i];
      rows.add(
        ListTile(
          dense: true,
          leading: Icon(
            g.method == null && g.card == null
                ? Icons.help_outline
                : Icons.credit_card,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          title: Text(
            paymentLabel(
              g.method,
              g.card,
              notSet: 'analytics.method_not_set'.tr(),
            ),
          ),
          subtitle: Text('analytics.subs_count'.plural(g.count)),
          trailing: Text(
            '$currency${(g.monthly * multiplier).toStringAsFixed(2)}',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
      if (i < groups.length - 1) rows.add(const Divider(height: 1));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'analytics.by_payment_method'.tr(),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(children: rows),
        ),
      ],
    );
  }
}

typedef _EcoGroup = ({SubEcosystem ecosystem, int count, double amount});

typedef _CurrencyExposure = ({
  Currency billingCurrency,
  int count,
  double originalAmount,
  double? convertedAmount,
});

typedef _CategoryGroup = ({String category, int count, double amount});

List<_EcoGroup> _groupByEcosystem(
  List<SubSlice> activeSubs,
  SettingsViewModel settings,
  double multiplier,
) {
  final counts = <SubEcosystem, int>{};
  final amounts = <SubEcosystem, double>{};
  for (final sub in activeSubs) {
    final billing = settings.currencyOf(sub);
    final converted = settings.toDisplay(sub.myAmount, billing);
    if (converted == null) continue;
    final eco = classifySubEcosystem(
      country: sub.brand?.country,
      category: sub.category ?? sub.brand?.category,
      billingCurrency: billing,
    );
    counts[eco] = (counts[eco] ?? 0) + 1;
    final monthly =
        sub.monthlyAmount * (sub.amount == 0 ? 0 : converted / sub.amount);
    amounts[eco] = (amounts[eco] ?? 0) + monthly * multiplier;
  }
  return [
    for (final eco in SubEcosystem.values)
      if ((counts[eco] ?? 0) > 0)
        (ecosystem: eco, count: counts[eco]!, amount: amounts[eco]!),
  ]..sort((a, b) => b.amount.compareTo(a.amount));
}

List<_CurrencyExposure> _groupByBillingCurrency(
  List<SubSlice> activeSubs,
  SettingsViewModel settings,
  double multiplier,
) {
  final counts = <Currency, int>{};
  final originals = <Currency, double>{};
  final convertedTotals = <Currency, double?>{};

  for (final sub in activeSubs) {
    final billing = settings.currencyOf(sub);
    final perMonthOrig = (sub.monthlyAmount / sub.people) * multiplier;
    counts[billing] = (counts[billing] ?? 0) + 1;
    originals[billing] = (originals[billing] ?? 0) + perMonthOrig;

    final converted = settings.toDisplay(perMonthOrig, billing);
    if (converted == null) {
      convertedTotals[billing] = null;
    } else if (!convertedTotals.containsKey(billing) ||
        convertedTotals[billing] != null) {
      convertedTotals[billing] = (convertedTotals[billing] ?? 0) + converted;
    }
  }

  return [
    for (final entry in counts.entries)
      (
        billingCurrency: entry.key,
        count: entry.value,
        originalAmount: originals[entry.key]!,
        convertedAmount: convertedTotals[entry.key],
      ),
  ]..sort((a, b) => (b.convertedAmount ?? 0).compareTo(a.convertedAmount ?? 0));
}

List<_CategoryGroup> _groupByCategory(
  List<SubSlice> convertedSubs,
  double multiplier,
) {
  final counts = <String, int>{};
  final amounts = <String, double>{};
  for (final s in convertedSubs) {
    final cat = (s.category ?? s.brand?.category ?? 'Other').trim();
    final key = cat.isEmpty ? 'Other' : cat;
    counts[key] = (counts[key] ?? 0) + 1;
    amounts[key] = (amounts[key] ?? 0) + s.monthlyAmount * multiplier;
  }
  return [
    for (final e in amounts.entries)
      (category: e.key, count: counts[e.key]!, amount: e.value),
  ]..sort((a, b) => b.amount.compareTo(a.amount));
}

class _EcosystemBreakdownSection extends StatelessWidget {
  const _EcosystemBreakdownSection({
    required this.groups,
    required this.total,
    required this.currency,
  });

  final List<_EcoGroup> groups;
  final double total;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'analytics.ecosystem_title'.tr(),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cs.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              for (final g in groups)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            switch (g.ecosystem) {
                              SubEcosystem.domestic => Icons.home_work_outlined,
                              SubEcosystem.overseasAiVps =>
                                Icons.auto_awesome_rounded,
                              SubEcosystem.overseasOther =>
                                Icons.public_rounded,
                            },
                            size: 18,
                            color: cs.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'ecosystem.${g.ecosystem.name}'.tr(),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            'analytics.subs_count'.plural(g.count),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '$currency${g.amount.toStringAsFixed(2)}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: cs.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: total == 0 ? 0 : g.amount / total,
                          minHeight: 5,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CurrencyExposureSection extends StatelessWidget {
  const _CurrencyExposureSection({
    required this.groups,
    required this.displayCurrency,
    required this.totalInDisplay,
  });

  final List<_CurrencyExposure> groups;
  final Currency displayCurrency;
  final double totalInDisplay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'analytics.currency_exposure_title'.tr(),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        Material(
          color: cs.surfaceContainer,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < groups.length; i++) ...[
                Builder(
                  builder: (context) {
                    final g = groups[i];
                    final share =
                        g.convertedAmount == null || totalInDisplay <= 0
                        ? null
                        : (g.convertedAmount! / totalInDisplay) * 100;
                    return ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: cs.primaryContainer,
                        child: Text(
                          g.billingCurrency.displaySymbol,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: cs.onPrimaryContainer,
                          ),
                        ),
                      ),
                      title: Text(
                        currencyName(g.billingCurrency, context.locale),
                      ),
                      subtitle: Text('analytics.subs_count'.plural(g.count)),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${g.billingCurrency.displaySymbol}${g.originalAmount.toStringAsFixed(2)}',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (g.billingCurrency != displayCurrency &&
                              g.convertedAmount != null)
                            Text(
                              '≈ ${displayCurrency.displaySymbol}${g.convertedAmount!.toStringAsFixed(2)} (${share?.toStringAsFixed(1) ?? '0'}%)',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
                if (i < groups.length - 1) const Divider(height: 1),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _CategoryBreakdownList extends StatelessWidget {
  const _CategoryBreakdownList({
    required this.groups,
    required this.total,
    required this.currency,
  });

  final List<_CategoryGroup> groups;
  final double total;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          for (final g in groups)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          localizedCategoryLabel(g.category),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        'analytics.subs_count'.plural(g.count),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '$currency${g.amount.toStringAsFixed(2)}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: cs.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: total == 0 ? 0 : g.amount / total,
                      minHeight: 5,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
