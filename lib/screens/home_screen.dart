import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../config/router_config.dart';
import '../models/billing.dart';
import '../models/categories.dart';
import '../models/money.dart';
import '../models/settings_view_model.dart';
import '../models/sub_slice.dart';
import '../providers/app_lock.dart';
import '../providers/exchange_rate_provider.dart';
import '../providers/settings_controller.dart';
import '../providers/subs_controller.dart';
import '../providers/wrapped_provider.dart';
import '../utils/app_theme.dart';
import '../utils/billing_labels.dart';
import '../utils/sub_filter.dart';
import '../widgets/add_subs_dialog.dart';
import '../widgets/brand_logo.dart';
import '../widgets/cadenza_app_bar.dart';
import '../widgets/display_currency_sheet.dart';
import '../widgets/status_picker.dart';
import '../widgets/wrapped/wrapped_art.dart';

class HomeScreen extends HookConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slicesAsync = ref.watch(subsControllerProvider);
    final settingsAsync = ref.watch(settingsControllerProvider);

    final showYearly = useState(false);
    final filter = useState(const SubFilter());
    final searchOpen = useState(false);

    // Open Wrapped once per season, never over the lock screen or onboarding.
    final wrappedYear = ref.watch(
      wrappedStatsProvider.select((stats) => stats?.year),
    );
    final locked = ref.watch(appLockProvider);
    final settings = settingsAsync.value;
    final shouldAutoOpen =
        wrappedYear != null &&
        settings != null &&
        !(settings.isFirstTime ?? false) &&
        // The lock starts asynchronously, so it can't be known to be open yet.
        !settings.appLock &&
        settings.wrappedSeenYear != wrappedYear &&
        !locked;
    final autoOpened = useRef(false);
    useEffect(() {
      if (!shouldAutoOpen || autoOpened.value) return null;
      autoOpened.value = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.push(Routes.wrapped.route);
      });
      return null;
    }, [shouldAutoOpen]);

    return Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: false,
      appBar: CadenzaAppBar(
        trailing: IconButton(
          tooltip: 'home.add_sub'.tr(),
          icon: const Icon(Icons.add),
          onPressed: () => showModalBottomSheet<void>(
            useRootNavigator: true,
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (ctx) => Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: const AddSubsSheet(),
            ),
          ),
        ),
      ),
      body: slicesAsync.when(
        data: (slices) => settingsAsync.when(
          data: (settings) => buildBody(
            slices,
            settings,
            context,
            ref,
            showYearly: showYearly.value,
            onToggleYearly: () => showYearly.value = !showYearly.value,
            filter: filter.value,
            onFilterChanged: (f) => filter.value = f,
            searchOpen: searchOpen.value,
            onToggleSearch: () {
              searchOpen.value = !searchOpen.value;
              // Closing the search clears it.
              if (!searchOpen.value) filter.value = const SubFilter();
            },
          ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, stack) => Center(child: Text('Error: $err')),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(child: Text('Error: $err')),
      ),
    );
  }

  Widget buildBody(
    List<SubSlice> slices,
    SettingsViewModel settings,
    BuildContext context,
    WidgetRef ref, {
    required bool showYearly,
    required VoidCallback onToggleYearly,
    required SubFilter filter,
    required ValueChanged<SubFilter> onFilterChanged,
    required bool searchOpen,
    required VoidCallback onToggleSearch,
  }) {
    if (slices.isEmpty) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Center(child: Text('home.no_subs'.tr())),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () => showModalBottomSheet<void>(
              useRootNavigator: true,
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (ctx) => Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(ctx).viewInsets.bottom,
                ),
                child: const AddSubsSheet(),
              ),
            ),
            child: Text('home.add_sub'.tr()),
          ),
        ],
      );
    }

    // Totals in the user's preferred display currency; subs without a rate are left out.
    final displayCurrency = settings.effectiveDisplayCurrency;
    final converted = settings.inDisplay(slices.activeOnly);
    final activeSlices = converted.subs;
    final total = activeSlices.fold<double>(0, (a, b) => a + b.monthlyAmount);
    final sortedSlices = List<SubSlice>.from(activeSlices)
      ..sort((a, b) => b.monthlyAmount.compareTo(a.monthlyAmount));
    final mostExpensive = sortedSlices.isNotEmpty ? sortedSlices.first : null;
    final now = DateTime.now();
    final upcomingEnd = DateTime(now.year, now.month, now.day + 6);
    final upcoming = activeSlices.chargesBetween(now, upcomingEnd);
    final upcomingUrgent = _collectUpcomingAlerts(
      slices.activeOnly,
      now,
      upcomingEnd,
    );
    final displayBudget = settings.monthlyBudget == null
        ? null
        : settings.convert(
            settings.monthlyBudget!,
            from: settings.currency,
            to: displayCurrency,
          );
    final isRefreshingRates = ref.watch(
      exchangeRateSyncProvider.select((s) => s.isRefreshing),
    );

    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
        children: [
          if (ref.watch(wrappedStatsProvider) case final stats?) ...[
            _WrappedBanner(year: stats.year),
            const SizedBox(height: 8),
          ],
          // Summary Card
          _SummaryCard(
            total: showYearly ? total * 12 : total,
            monthlyTotal: total,
            budget: displayBudget,
            count: slices.activeOnly.length,
            mostExpensive: mostExpensive,
            displayCurrency: displayCurrency,
            showOriginalCurrency: settings.showOriginalCurrency,
            showYearly: showYearly,
            missingRates: converted.missing,
            isRefreshingRates: isRefreshingRates,
            ratesUpdatedAt: settings.exchangeRatesUpdatedAt,
            onPickDisplayCurrency: () =>
                _showDisplayCurrencySheet(context, ref, settings),
            onToggleOriginalCurrency: () => ref
                .read(settingsControllerProvider.notifier)
                .setShowOriginalCurrency(
                  enabled: !settings.showOriginalCurrency,
                ),
            onRefreshRates: () => ref
                .read(exchangeRateSyncProvider.notifier)
                .refresh(force: true),
          ),
          const SizedBox(height: 8),
          _UpcomingCard(
            count: upcoming.count,
            total: upcoming.total,
            currencySymbol: displayCurrency.displaySymbol,
            urgentItems: upcomingUrgent,
            settings: settings,
          ),
          const SizedBox(height: 8),
          // Toolbar: sort + monthly/yearly toggle
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                const _SortButton(),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'home.search_hint'.tr(),
                  onPressed: onToggleSearch,
                  icon: Icon(searchOpen ? Icons.close : Icons.search),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: _LiquidGlassSegmentedControl(
                        showYearly: showYearly,
                        onToggle: onToggleYearly,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (searchOpen)
            _SearchPanel(filter: filter, onChanged: onFilterChanged),
          const SizedBox(height: 8),
          // Compact Subscription List. Reordering only makes sense on the
          // full list, so a filtered list is a plain list.
          Flexible(
            fit: FlexFit.tight,
            child: filter.isActive
                ? _FilteredList(
                    slices: filter.apply(
                      slices,
                      defaultCurrency: settings.currency,
                    ),
                    settings: settings,
                    showYearly: showYearly,
                  )
                : _ActiveList(
                    slices: slices,
                    settings: settings,
                    showYearly: showYearly,
                  ),
          ),
        ],
          ),
        ),
      ),
    );
  }
}

/// Everything but cancelled subscriptions, reorderable, with the archived
/// (cancelled) ones behind a footer button.
class _ActiveList extends ConsumerWidget {
  const _ActiveList({
    required this.slices,
    required this.settings,
    required this.showYearly,
  });

  final List<SubSlice> slices;
  final SettingsViewModel settings;
  final bool showYearly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = [
      for (final s in slices)
        if (s.status != SubStatus.cancelled) s,
    ];
    final archived = [
      for (final s in slices)
        if (s.status == SubStatus.cancelled) s,
    ];
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      footer: archived.isEmpty
          ? null
          : _ArchiveButton(archived: archived, settings: settings),
      padding: EdgeInsets.fromLTRB(
        12,
        0,
        12,
        MediaQuery.paddingOf(context).bottom + 80,
      ),
      onReorder: (oldIndex, newIndex) => ref
          .read(subsControllerProvider.notifier)
          .reorderWithin([for (final s in visible) s.id], oldIndex, newIndex),
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final slice = visible[index];
        return _CompactSubscriptionTile(
          key: ValueKey(slice.id),
          slice: slice,
          index: index,
          settings: settings,
          showYearly: showYearly,
          reorderable: true,
        );
      },
    );
  }
}

/// "Archive (3)": opens the cancelled subscriptions.
class _ArchiveButton extends StatelessWidget {
  const _ArchiveButton({required this.archived, required this.settings});

  final List<SubSlice> archived;
  final SettingsViewModel settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: TextButton.icon(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          builder: (_) => _ArchiveSheet(
            archived: archived,
            settings: settings,
            // The sheet's context is gone once popped; push from here.
            onOpen: (id) => context.push(Routes.subscription.route, extra: id),
          ),
        ),
        icon: const Icon(Icons.inventory_2_outlined, size: 18),
        label: Text('home.archive'.tr(args: ['${archived.length}'])),
        style: TextButton.styleFrom(
          foregroundColor: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ArchiveSheet extends StatelessWidget {
  const _ArchiveSheet({
    required this.archived,
    required this.settings,
    required this.onOpen,
  });

  final List<SubSlice> archived;
  final SettingsViewModel settings;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
              child: Text(
                'home.archive_title'.tr(),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'home.archive_hint'.tr(),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: archived.length,
                itemBuilder: (_, i) {
                  final s = archived[i];
                  final saved = s.savedSinceCancel(DateTime.now()) / s.people;
                  final symbol = settings.currencyOf(s).displaySymbol;
                  return ListTile(
                    leading: _CompactSliceLeading(slice: s),
                    title: Text(
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(s.cycleLabel),
                    trailing: saved > 0
                        ? Text(
                            'home.archive_saved'.tr(
                              args: ['$symbol${saved.toStringAsFixed(2)}'],
                            ),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.tertiary,
                            ),
                          )
                        : null,
                    onTap: () {
                      Navigator.of(context).pop();
                      onOpen(s.id);
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// Search field plus status & ecosystem chips, shown under the toolbar.
class _SearchPanel extends HookWidget {
  const _SearchPanel({required this.filter, required this.onChanged});

  final SubFilter filter;
  final ValueChanged<SubFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController(text: filter.query);
    const statuses = SubStatus.values;
    const ecosystems = SubEcosystem.values;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Column(
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'home.search_hint'.tr(),
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (q) => onChanged(filter.copyWith(query: q)),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final eco in ecosystems) ...[
                    FilterChip(
                      label: Text('ecosystem.${eco.name}'.tr()),
                      selected: filter.ecosystems.contains(eco),
                      visualDensity: VisualDensity.compact,
                      onSelected: (on) => onChanged(
                        filter.copyWith(
                          ecosystems: on
                              ? {...filter.ecosystems, eco}
                              : ({...filter.ecosystems}..remove(eco)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  for (final status in statuses) ...[
                    FilterChip(
                      label: Text('detail.status_${status.name}'.tr()),
                      selected: filter.statuses.contains(status),
                      visualDensity: VisualDensity.compact,
                      onSelected: (on) => onChanged(
                        filter.copyWith(
                          statuses: on
                              ? {...filter.statuses, status}
                              : ({...filter.statuses}..remove(status)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilteredList extends StatelessWidget {
  const _FilteredList({
    required this.slices,
    required this.settings,
    required this.showYearly,
  });

  final List<SubSlice> slices;
  final SettingsViewModel settings;
  final bool showYearly;

  @override
  Widget build(BuildContext context) {
    if (slices.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 32),
        child: Text(
          'home.no_matches'.tr(),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        12,
        0,
        12,
        MediaQuery.paddingOf(context).bottom + 80,
      ),
      itemCount: slices.length,
      itemBuilder: (context, index) {
        final slice = slices[index];
        return _CompactSubscriptionTile(
          key: ValueKey(slice.id),
          slice: slice,
          index: index,
          settings: settings,
          showYearly: showYearly,
        );
      },
    );
  }
}

typedef _UpcomingAlertItem = ({
  SubSlice slice,
  DateTime dueDate,
  int daysLeft,
  bool overdue,
});

List<_UpcomingAlertItem> _collectUpcomingAlerts(
  List<SubSlice> activeSubs,
  DateTime now,
  DateTime windowEnd,
) {
  final today = DateTime(now.year, now.month, now.day);
  final endDay = DateTime(windowEnd.year, windowEnd.month, windowEnd.day);
  final alerts = <_UpcomingAlertItem>[];
  for (final sub in activeSubs) {
    if (sub.isOverdue(now)) {
      final due = sub.unpaidCharge(now) ?? today;
      alerts.add((
        slice: sub,
        dueDate: due,
        daysLeft: due.difference(today).inDays,
        overdue: true,
      ));
      continue;
    }
    final next = sub.nextChargeDate(today);
    final nextDay = DateTime(next.year, next.month, next.day);
    if (!nextDay.isAfter(endDay)) {
      alerts.add((
        slice: sub,
        dueDate: nextDay,
        daysLeft: nextDay.difference(today).inDays,
        overdue: false,
      ));
    }
  }
  alerts.sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
  return alerts;
}

/// Payments due in the next 7 days (today included); shows urgent detail chips
/// and opens the calendar on tap.
class _UpcomingCard extends StatelessWidget {
  const _UpcomingCard({
    required this.count,
    required this.total,
    required this.currencySymbol,
    required this.urgentItems,
    required this.settings,
  });

  final int count;
  final double total;
  final String currencySymbol;
  final List<_UpcomingAlertItem> urgentItems;
  final SettingsViewModel settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final previewItems = urgentItems.take(3).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => context.go(Routes.calendar.route),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.event_outlined,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'home.upcoming_title'.tr(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'home.upcoming_count'.plural(count),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    ),
                    if (count > 0) ...[
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          '$currencySymbol${total.toStringAsFixed(2)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right, size: 18, color: muted),
                  ],
                ),
                if (previewItems.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final item in previewItems)
                        _UpcomingItemChip(item: item, settings: settings),
                    ],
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

class _UpcomingItemChip extends StatelessWidget {
  const _UpcomingItemChip({required this.item, required this.settings});

  final _UpcomingAlertItem item;
  final SettingsViewModel settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final urgent = item.overdue || item.daysLeft <= 1;
    final billing = settings.currencyOf(item.slice);
    final display = settings.effectiveDisplayCurrency;
    final converted = settings.toDisplay(item.slice.myAmount, billing);
    final dueTag = item.overdue
        ? 'home.overdue'.tr()
        : switch (item.daysLeft) {
            0 => 'home.renews_today_badge'.tr(),
            1 => 'home.tomorrow'.tr(),
            _ => 'home.days_left'.tr(args: ['${item.daysLeft}']),
          };
    final amountText = converted != null
        ? '${display.displaySymbol}${converted.toStringAsFixed(2)}'
        : '${billing.displaySymbol}${item.slice.myAmount.toStringAsFixed(2)}';

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () =>
          context.push(Routes.subscription.route, extra: item.slice.id),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: urgent
              ? kCoralAccent.withValues(alpha: 0.12)
              : cs.surfaceContainerHighest.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: urgent
                ? kCoralAccent.withValues(alpha: 0.35)
                : cs.outline.withValues(alpha: 0.15),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              dueTag,
              style: theme.textTheme.labelSmall?.copyWith(
                color: urgent ? kCoralAccent : cs.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                item.slice.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              amountText,
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Unpaid" / "Overdue" for a manually paid subscription.
class _UnpaidBadge extends StatelessWidget {
  const _UnpaidBadge({required this.overdue});

  final bool overdue;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: overdue ? cs.errorContainer : cs.secondaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        overdue ? 'home.overdue'.tr() : 'home.unpaid'.tr(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: overdue ? cs.onErrorContainer : cs.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Monthly spending against the budget; turns red when over it.
class _BudgetBar extends StatelessWidget {
  const _BudgetBar({
    required this.spent,
    required this.budget,
    required this.currencySymbol,
  });

  final double spent;
  final double budget;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final over = spent > budget;
    String money(double v) => '$currencySymbol${v.toStringAsFixed(2)}';
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: Colors.white);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (spent / budget).clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: Colors.white24,
            valueColor: AlwaysStoppedAnimation(
              over ? Colors.red.shade300 : Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            if (over) ...[
              const Icon(
                Icons.warning_amber_rounded,
                size: 16,
                color: Colors.white,
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Text(
                over
                    ? 'home.over_budget'.tr(args: [money(spent - budget)])
                    : 'home.budget'.tr(args: [money(spent), money(budget)]),
                style: style?.copyWith(
                  fontWeight: over ? FontWeight.w600 : null,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// "USD isn't in the total: add an exchange rate" — opens settings.
class _MissingRatesNote extends StatelessWidget {
  const _MissingRatesNote({required this.currencies});

  final List<Currency> currencies;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: Colors.white);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => context.go(Routes.settings.route),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 16, color: Colors.white),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'home.missing_rates'.tr(
                args: [currencies.map((c) => c.code).join(', ')],
              ),
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}

/// Entry to the year-in-review story: a loud poster card in Wrapped's
/// colours (the rest of the app stays calm).
class _WrappedBanner extends StatelessWidget {
  const _WrappedBanner({required this.year});

  final int year;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Material(
        key: const Key('wrapped-banner'),
        color: kWrappedCoral,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(Routes.wrapped.route),
          child: Stack(
            children: [
              const Positioned.fill(child: _WrappedBannerArt()),
              // Compact strip: text on the left, CTA on the right.
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'wrapped.banner_title'.tr(args: ['$year']),
                              maxLines: 1,
                              style: const TextStyle(
                                color: kWrappedSurface,
                                fontSize: 22,
                                height: 1.05,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.8,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'wrapped.banner_subtitle'.tr(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kWrappedSurface,
                              fontSize: 13,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    _WrappedCta(label: 'wrapped.banner_cta'.tr()),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Edge art for the compact banner: a spiky violet burst peeking from the
/// top-right corner behind the CTA and a small checker patch. Static.
class _WrappedBannerArt extends StatelessWidget {
  const _WrappedBannerArt();

  @override
  Widget build(BuildContext context) {
    return const Stack(
      children: [
        Positioned(
          right: -26,
          top: -34,
          child: Burst(
            color: kWrappedViolet,
            size: 96,
            points: 16,
            depth: 0.34,
            child: Burst(color: kWrappedLime, size: 36, points: 10, depth: 0.3),
          ),
        ),
        Positioned(
          right: 64,
          bottom: -30,
          child: Burst(
            color: kWrappedLime,
            size: 54,
            points: 7,
            depth: 0.45,
            outline: true,
          ),
        ),
      ],
    );
  }
}

class _WrappedCta extends StatelessWidget {
  const _WrappedCta({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const ShapeDecoration(
        color: kWrappedSurface,
        shape: StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        child: Text(
          label,
          style: const TextStyle(
            color: kWrappedInk,
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

Future<void> _showDisplayCurrencySheet(
  BuildContext context,
  WidgetRef ref,
  SettingsViewModel settings,
) => showDisplayCurrencySheet(context, ref, settings);

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.total,
    required this.count,
    required this.mostExpensive,
    required this.displayCurrency,
    required this.showOriginalCurrency,
    required this.showYearly,
    required this.missingRates,
    required this.monthlyTotal,
    required this.budget,
    required this.isRefreshingRates,
    required this.ratesUpdatedAt,
    required this.onPickDisplayCurrency,
    required this.onToggleOriginalCurrency,
    required this.onRefreshRates,
  });

  /// Monthly total and budget, for the budget bar (always monthly).
  final double monthlyTotal;
  final double? budget;
  final double total;
  final int count;
  final SubSlice? mostExpensive;
  final Currency displayCurrency;
  final bool showOriginalCurrency;
  final bool showYearly;
  final bool isRefreshingRates;
  final DateTime? ratesUpdatedAt;
  final VoidCallback onPickDisplayCurrency;
  final VoidCallback onToggleOriginalCurrency;
  final VoidCallback onRefreshRates;

  /// Currencies without an exchange rate; their subs aren't in [total].
  final List<Currency> missingRates;

  @override
  Widget build(BuildContext context) {
    final currencySymbol = displayCurrency.displaySymbol;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
            Theme.of(context).colorScheme.primary.withValues(alpha: 0.4),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      showYearly
                          ? 'home.total_spending_yearly'.tr()
                          : 'home.total_spending'.tr(),
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: Colors.white70),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '$currencySymbol${total.toStringAsFixed(2)}',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        onTap: onPickDisplayCurrency,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${displayCurrency.code} ${displayCurrency.displaySymbol}',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                              const SizedBox(width: 2),
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 14,
                                color: Colors.white,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: onToggleOriginalCurrency,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: showOriginalCurrency
                                ? Colors.white
                                : Colors.white24,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            showOriginalCurrency
                                ? 'currency.original_first'.tr()
                                : 'currency.converted_first'.tr(),
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: showOriginalCurrency
                                      ? Theme.of(context).colorScheme.primary
                                      : Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'home.active_count'.tr(args: [count.toString()]),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: isRefreshingRates ? null : onRefreshRates,
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: isRefreshingRates
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Tooltip(
                                  message: ratesUpdatedAt == null
                                      ? 'rates.refresh_now'.tr()
                                      : 'rates.updated_at'.tr(
                                          args: [
                                            DateFormat.Hm().format(
                                              ratesUpdatedAt!.toLocal(),
                                            ),
                                          ],
                                        ),
                                  child: const Icon(
                                    Icons.sync_rounded,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          if (budget != null) ...[
            const SizedBox(height: 10),
            _BudgetBar(
              spent: monthlyTotal,
              budget: budget!,
              currencySymbol: currencySymbol,
            ),
          ],
          if (missingRates.isNotEmpty) ...[
            const SizedBox(height: 8),
            _MissingRatesNote(currencies: missingRates),
          ],
          if (mostExpensive != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white12,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Text(
                    'home.most_expensive'.tr(),
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: Colors.white70),
                  ),
                  Flexible(
                    child: Text(
                      '${mostExpensive!.name} ($currencySymbol${mostExpensive!.amount.toStringAsFixed(2)}${mostExpensive!.shortCycleLabel})',
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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

class _CompactSubscriptionTile extends ConsumerWidget {
  const _CompactSubscriptionTile({
    super.key,
    required this.slice,
    required this.index,
    required this.settings,
    required this.showYearly,
    this.reorderable = false,
  });

  final SubSlice slice;
  final int index;
  final SettingsViewModel settings;
  final bool showYearly;
  final bool reorderable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final platform = Theme.of(context).platform;
    final isDesktop =
        platform == TargetPlatform.windows ||
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.linux ||
        platform == TargetPlatform.fuchsia;
    final showDesktopDragHandle = reorderable && isDesktop;
    // Your share when the cost is split.
    final billingCurrency = settings.currencyOf(slice);
    final displayCurrency = settings.effectiveDisplayCurrency;
    final monthlyOriginal = slice.monthlyAmount / slice.people;
    final originalDisplayAmount =
        showYearly ? monthlyOriginal * 12 : monthlyOriginal;
    final convertedMonthly = settings.toDisplay(monthlyOriginal, billingCurrency);
    final convertedDisplayAmount = convertedMonthly == null
        ? null
        : (showYearly ? convertedMonthly * 12 : convertedMonthly);
    final displaySuffix = showYearly
        ? 'frequency.short.yearly'.tr()
        : 'frequency.short.monthly'.tr();
    final isCrossCurrency = billingCurrency != displayCurrency;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    String primaryAmountText;
    String? secondaryAmountText;
    if (!isCrossCurrency) {
      primaryAmountText =
          '${billingCurrency.displaySymbol}${originalDisplayAmount.toStringAsFixed(2)}$displaySuffix';
    } else if (settings.showOriginalCurrency) {
      primaryAmountText =
          '${billingCurrency.displaySymbol}${originalDisplayAmount.toStringAsFixed(2)}$displaySuffix';
      secondaryAmountText = convertedDisplayAmount != null
          ? '≈ ${displayCurrency.displaySymbol}${convertedDisplayAmount.toStringAsFixed(2)}$displaySuffix'
          : 'rates.missing_badge'.tr();
    } else {
      primaryAmountText = convertedDisplayAmount != null
          ? '${displayCurrency.displaySymbol}${convertedDisplayAmount.toStringAsFixed(2)}$displaySuffix'
          : '${billingCurrency.displaySymbol}${originalDisplayAmount.toStringAsFixed(2)}$displaySuffix';
      secondaryAmountText = convertedDisplayAmount != null
          ? '${billingCurrency.displaySymbol}${originalDisplayAmount.toStringAsFixed(2)}$displaySuffix'
          : 'rates.missing_badge'.tr();
    }

    final tile = Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onTap: () {
          context.push(Routes.subscription.route, extra: slice.id);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: cs.surfaceContainer,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: cs.outline.withValues(alpha: 0.2),
            ),
          ),
          child: Row(
            children: [
              _CompactSliceLeading(slice: slice),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            slice.name,
                            style: theme.textTheme.labelLarge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (slice.unpaidCharge(DateTime.now()) != null) ...[
                          const SizedBox(width: 6),
                          _UnpaidBadge(
                            overdue: slice.isOverdue(DateTime.now()),
                          ),
                        ],
                        if (slice.status != SubStatus.active) ...[
                          const SizedBox(width: 6),
                          StatusBadge(
                            status: slice.status,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            borderRadius: 6,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      // Paused/cancelled subs don't renew: show only the cycle.
                      slice.status == SubStatus.paused ||
                              slice.status == SubStatus.cancelled
                          ? slice.cycleLabel
                          : 'home.renews_info'.tr(
                              args: [
                                DateFormat.Md(
                                  context.locale.toString(),
                                ).format(slice.nextChargeDate(DateTime.now())),
                                slice.cycleLabel,
                              ],
                            ),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (slice.people > 1) ...[
                Icon(
                  Icons.group_outlined,
                  size: 16,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
              ],
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    primaryAmountText,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: cs.primary,
                    ),
                  ),
                  if (secondaryAmountText != null)
                    Text(
                      secondaryAmountText,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: convertedDisplayAmount == null
                            ? cs.error
                            : cs.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              if (showDesktopDragHandle) ...[
                const SizedBox(width: 8),
                ReorderableDragStartListener(
                  index: index,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Icon(
                        Icons.drag_handle,
                        size: 18,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (reorderable && !isDesktop) {
      return ReorderableDelayedDragStartListener(
        index: index,
        child: tile,
      );
    }
    return tile;
  }
}

class _SortButton extends ConsumerWidget {
  const _SortButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'home.sort'.tr(),
      child: Material(
        color: cs.surfaceContainerHigh.withValues(alpha: 0.72),
        shape: StadiumBorder(
          side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => _showSheet(context, ref),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.sort, size: 16, color: cs.onSurface),
                const SizedBox(width: 6),
                Text(
                  'home.sort'.tr(),
                  style: Theme.of(
                    context,
                  ).textTheme.labelMedium?.copyWith(color: cs.onSurface),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showSheet(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(subsControllerProvider.notifier);
    final settings = ref.read(settingsControllerProvider).value;
    // Compare in the main currency when a rate is known.
    double monthly(SubSlice s) =>
        settings?.toMain(s.monthlyAmount, settings.currencyOf(s)) ??
        s.monthlyAmount;
    showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'home.sort_title'.tr(),
                style: Theme.of(
                  ctx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.sort_by_alpha),
              title: Text('home.sort_name_asc'.tr()),
              onTap: () {
                notifier.sortSlices((a, b) => a.name.compareTo(b.name));
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              leading: const Icon(Icons.sort_by_alpha),
              title: Text('home.sort_name_desc'.tr()),
              onTap: () {
                notifier.sortSlices((a, b) => b.name.compareTo(a.name));
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              leading: const Icon(Icons.arrow_upward),
              title: Text('home.sort_amount_asc'.tr()),
              onTap: () {
                notifier.sortSlices((a, b) => monthly(a).compareTo(monthly(b)));
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              leading: const Icon(Icons.arrow_downward),
              title: Text('home.sort_amount_desc'.tr()),
              onTap: () {
                notifier.sortSlices((a, b) => monthly(b).compareTo(monthly(a)));
                Navigator.pop(ctx);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _LiquidGlassSegmentedControl extends StatelessWidget {
  const _LiquidGlassSegmentedControl({
    required this.showYearly,
    required this.onToggle,
  });

  final bool showYearly;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      toggled: showYearly,
      label: '${'home.view_monthly'.tr()} / ${'home.view_yearly'.tr()}',
      child: InkWell(
        borderRadius: BorderRadius.circular(17),
        onTap: onToggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 34),
          child: Stack(
            children: [
              // Drives Stack width without duplicating screen reader output.
              ExcludeSemantics(
                child: Opacity(
                  opacity: 0,
                  child: _LabelsRow(showYearly: showYearly),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(17),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.35),
                    ),
                  ),
                ),
              ),
              // Animated sliding thumb
              Positioned.fill(
                child: AnimatedAlign(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeInOutCubic,
                  alignment: showYearly
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: 0.5,
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: cs.surface.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              ),
              // Visible labels on top
              _LabelsRow(showYearly: showYearly),
            ],
          ),
        ),
      ),
    );
  }
}

class _LabelsRow extends StatelessWidget {
  const _LabelsRow({required this.showYearly});

  final bool showYearly;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SegmentLabel(label: 'home.view_monthly', active: !showYearly),
        _SegmentLabel(label: 'home.view_yearly', active: showYearly),
      ],
    );
  }
}

class _SegmentLabel extends StatelessWidget {
  const _SegmentLabel({required this.label, required this.active});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Text(
        label.tr(),
        maxLines: 1,
        softWrap: false,
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: active ? FontWeight.w600 : FontWeight.normal,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }
}

class _CompactSliceLeading extends StatelessWidget {
  const _CompactSliceLeading({required this.slice});

  final SubSlice slice;

  @override
  Widget build(BuildContext context) {
    return SubLeadingIcon(
      name: slice.name,
      brand: slice.brand,
      color: Color(slice.color),
      size: 40,
    );
  }
}
