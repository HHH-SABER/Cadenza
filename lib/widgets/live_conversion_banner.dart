import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../models/money.dart';
import '../models/settings_view_model.dart';
import 'exchange_rate_dialog.dart';

/// Inline, non-blocking live currency conversion bar shown when a subscription's
/// billing currency differs from the user's preview/display currency.
class LiveConversionBanner extends StatelessWidget {
  const LiveConversionBanner({
    super.key,
    required this.amountText,
    required this.billingCurrency,
    required this.previewCurrency,
    required this.settings,
    required this.isRefreshing,
    required this.onCyclePreviewCurrency,
    required this.onRefreshRates,
    required this.onEditRate,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
  });

  final String amountText;
  final Currency billingCurrency;
  final Currency previewCurrency;
  final SettingsViewModel settings;
  final bool isRefreshing;
  final VoidCallback onCyclePreviewCurrency;
  final VoidCallback onRefreshRates;
  final VoidCallback onEditRate;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final parsed = double.tryParse(amountText.trim().replaceAll(',', '.'));
    final rate = settings.rateBetween(billingCurrency, previewCurrency);
    final converted =
        parsed != null && parsed.isFinite && parsed >= 0 && rate != null
        ? parsed * rate
        : null;

    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(
            Icons.currency_exchange_rounded,
            size: 16,
            color: cs.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: converted != null
                ? Text(
                    '≈ ${previewCurrency.displaySymbol}${converted.toStringAsFixed(2)}  (1 ${billingCurrency.code} = ${formatRate(rate!)} ${previewCurrency.code})',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  )
                : rate != null
                ? Text(
                    '1 ${billingCurrency.code} = ${formatRate(rate)} ${previewCurrency.code}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  )
                : Text(
                    isRefreshing
                        ? 'rates.fetching'.tr()
                        : 'rates.live_missing_preview'.tr(
                            args: [billingCurrency.code, previewCurrency.code],
                          ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
          ),
          InkWell(
            onTap: onCyclePreviewCurrency,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                '→ ${previewCurrency.code}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            tooltip: 'rates.refresh_now'.tr(),
            onPressed: isRefreshing ? null : onRefreshRates,
            icon: isRefreshing
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            tooltip: 'rates.manual_edit'.tr(),
            onPressed: onEditRate,
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
    );
  }
}

/// Computes the next preview currency when cycling through common display options.
Currency nextPreviewCurrency({
  required Currency current,
  required Currency billingCurrency,
  required SettingsViewModel settings,
}) {
  final options = <Currency>{
    Currency.cny,
    settings.effectiveDisplayCurrency,
    settings.currency,
    Currency.usd,
    Currency.eur,
  }.where((c) => c != billingCurrency).toList();
  if (options.isEmpty) return current;
  final idx = options.indexOf(current);
  return options[(idx + 1) % options.length];
}
