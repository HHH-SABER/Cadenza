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
  final current = settings.effectiveDisplayCurrency;
  return showModalBottomSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.72,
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
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      ref
                          .read(exchangeRateSyncProvider.notifier)
                          .refresh(force: true);
                    },
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: Text('rates.refresh_now'.tr()),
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
                    args: [settings.currency.code],
                  ),
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Consumer(
              builder: (context, innerRef, _) {
                final latest =
                    innerRef.watch(settingsControllerProvider).value ??
                    settings;
                return SwitchListTile.adaptive(
                  dense: true,
                  title: Text('currency.show_original_title'.tr()),
                  subtitle: Text('currency.show_original_desc'.tr()),
                  value: latest.showOriginalCurrency,
                  onChanged: (v) => innerRef
                      .read(settingsControllerProvider.notifier)
                      .setShowOriginalCurrency(enabled: v),
                );
              },
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final c in Currency.values)
                    ListTile(
                      leading: SizedBox(
                        width: 40,
                        child: Center(
                          child: Text(
                            c.displaySymbol,
                            style: Theme.of(ctx).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      title: Text(currencyName(c, ctx.locale)),
                      subtitle: c == settings.currency
                          ? Text('currency.main_accounting_tag'.tr())
                          : (settings.rateBetween(c, settings.currency) != null
                                ? null
                                : Text(
                                    'rates.missing_badge'.tr(),
                                    style: TextStyle(
                                      color: Theme.of(ctx).colorScheme.error,
                                    ),
                                  )),
                      trailing: current == c
                          ? Icon(
                              Icons.check_circle_rounded,
                              color: Theme.of(ctx).colorScheme.primary,
                            )
                          : null,
                      onTap: () {
                        ref
                            .read(settingsControllerProvider.notifier)
                            .updateDisplayCurrency(
                              c == settings.currency ? null : c,
                            );
                        if (c != settings.currency && !settings.hasRate(c)) {
                          ref
                              .read(exchangeRateSyncProvider.notifier)
                              .refresh(requiredCurrency: c);
                        }
                        Navigator.pop(ctx);
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}
