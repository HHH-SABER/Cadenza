import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/money.dart';
import '../models/settings_view_model.dart';
import '../providers/exchange_rate_provider.dart';
import '../providers/settings_controller.dart';
import '../utils/currency_labels.dart';

/// Shows a lightweight bottom sheet allowing the user to freely switch
/// between their main accounting currency and any preferred display currency.
Future<void> showDisplayCurrencySheet(
  BuildContext context,
  WidgetRef ref,
  SettingsViewModel settings,
) {
  return showModalBottomSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Consumer(
      builder: (context, sheetRef, _) {
        final latest =
            sheetRef.watch(settingsControllerProvider).value ?? settings;
        final current = latest.effectiveDisplayCurrency;
        final isRefreshing = sheetRef.watch(
          exchangeRateSyncProvider.select((s) => s.isRefreshing),
        );
        final theme = Theme.of(context);
        final cs = theme.colorScheme;

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'currency.select_display_currency'.tr(),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: isRefreshing
                            ? null
                            : () {
                                sheetRef
                                    .read(exchangeRateSyncProvider.notifier)
                                    .refresh(force: true);
                              },
                        icon: isRefreshing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh_rounded, size: 16),
                        label: Text(
                          isRefreshing
                              ? 'rates.fetching'.tr()
                              : 'rates.refresh_now'.tr(),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'currency.display_currency_desc'.tr(
                        args: [latest.currency.code],
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  dense: true,
                  title: Text('currency.show_original_title'.tr()),
                  subtitle: Text('currency.show_original_desc'.tr()),
                  value: latest.showOriginalCurrency,
                  onChanged: (v) => sheetRef
                      .read(settingsControllerProvider.notifier)
                      .setShowOriginalCurrency(enabled: v),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: Currency.values.length,
                    itemBuilder: (context, index) {
                      final c = Currency.values[index];
                      return ListTile(
                        leading: SizedBox(
                          width: 40,
                          child: Center(
                            child: Text(
                              c.displaySymbol,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        title: Text(currencyName(c, context.locale)),
                        subtitle: c == latest.currency
                            ? Text('currency.main_accounting_tag'.tr())
                            : (latest.rateBetween(c, latest.currency) != null
                                  ? null
                                  : Text(
                                      'rates.missing_badge'.tr(),
                                      style: TextStyle(color: cs.error),
                                    )),
                        trailing: current == c
                            ? Icon(Icons.check_circle_rounded, color: cs.primary)
                            : null,
                        onTap: () {
                          sheetRef
                              .read(settingsControllerProvider.notifier)
                              .updateDisplayCurrency(
                                c == latest.currency ? null : c,
                              );
                          if (c != latest.currency && !latest.hasRate(c)) {
                            sheetRef
                                .read(exchangeRateSyncProvider.notifier)
                                .refresh(requiredCurrency: c);
                          }
                          Navigator.pop(context);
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
      },
    ),
  );
}
