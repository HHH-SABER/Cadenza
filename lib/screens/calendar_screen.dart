import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:table_calendar/table_calendar.dart';

import '../config/router_config.dart';
import '../models/billing.dart';
import '../models/sub_slice.dart';
import '../providers/settings_controller.dart';
import '../providers/subs_controller.dart';
import '../utils/billing_labels.dart';
import '../widgets/brand_logo.dart';
import '../widgets/cadenza_app_bar.dart';

class CalendarScreen extends HookConsumerWidget {
  const CalendarScreen({super.key});

  static DateTime _dayKey(DateTime day) => DateTime(day.year, day.month, day.day);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subsAsync = ref.watch(subsControllerProvider);
    final mainCurrency = ref.watch(
      settingsControllerProvider.select((s) => s.value?.currency),
    );
    final focusedDay = useState(DateTime.now());
    final selectedDay = useState<DateTime?>(DateTime.now());
    final firstDay = useMemoized(() => DateTime.utc(2020));
    final lastDay = useMemoized(
      () => DateTime.utc(DateTime.now().year + 10, 12, 31),
    );

    final subsList = subsAsync.value ?? const <SubSlice>[];
    final monthEvents = useMemoized(() {
      final map = <DateTime, List<SubSlice>>{};
      if (subsList.isEmpty) return map;
      final active = subsList
          .where(
            (sub) =>
                sub.status != SubStatus.paused &&
                sub.status != SubStatus.cancelled,
          )
          .toList(growable: false);
      if (active.isEmpty) return map;

      final focused = focusedDay.value;
      final start = DateTime(focused.year, focused.month)
          .subtract(const Duration(days: 7));
      final end = DateTime(focused.year, focused.month + 1, 0)
          .add(const Duration(days: 7));

      for (
        var day = start;
        !day.isAfter(end);
        day = DateTime(day.year, day.month, day.day + 1)
      ) {
        final hits = [
          for (final sub in active)
            if (sub.isDueOn(day)) sub,
        ];
        if (hits.isNotEmpty) {
          map[day] = hits;
        }
      }
      return map;
    }, [focusedDay.value.year, focusedDay.value.month, subsList]);

    List<SubSlice> eventsForDay(DateTime day) {
      final key = _dayKey(day);
      final cached = monthEvents[key];
      if (cached != null) return cached;
      // Fallback when `selectedDay` belongs to a month different from `focusedDay`.
      return subsList
          .where(
            (sub) =>
                sub.status != SubStatus.paused &&
                sub.status != SubStatus.cancelled &&
                sub.isDueOn(key),
          )
          .toList(growable: false);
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
              ? const <SubSlice>[]
              : eventsForDay(selected);

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: TableCalendar<SubSlice>(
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
                      calendarBuilders: CalendarBuilders<SubSlice>(
                        markerBuilder: (context, day, events) {
                          if (events.isEmpty) return null;
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: events.take(4).map((sub) {
                              return Container(
                                width: 6,
                                height: 6,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: Color(sub.color),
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
                          final sub = selectedEvents[index];
                          final currency = sub.currency ?? mainCurrency;
                          return ListTile(
                            leading: SubLeadingIcon(
                              name: sub.name,
                              color: Color(sub.color),
                              brand: sub.brand,
                              size: 36,
                            ),
                            title: Text(
                              sub.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${currency?.displaySymbol ?? ''}${sub.amount.toStringAsFixed(2)}',
                            ),
                            trailing: Text(sub.cycleLabel),
                            onTap: () => context.push(
                              Routes.subscription.route,
                              extra: sub.id,
                            ),
                          );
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
