import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../models/currency.dart';
import '../utils/currency_labels.dart';

/// Compact currency code picker at the end of an amount field, opening a
/// three-column aligned Material 3 menu panel (`symbol | code | zhName`).
class CurrencyDropdown extends StatelessWidget {
  const CurrencyDropdown({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final Currency value;
  final ValueChanged<Currency> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final locale = context.locale;
    final isZh = showsChineseCurrencyNames(locale);

    final textScale = math.max<double>(
      1,
      MediaQuery.textScalerOf(context).scale(14) / 14,
    );
    final baseWidth = isZh ? 248.0 : 156.0;
    final maxAvailableWidth = math.max<double>(
      140,
      MediaQuery.sizeOf(context).width - 32,
    );
    final menuWidth = math.min(maxAvailableWidth, baseWidth * textScale);

    final availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom -
        120;
    final menuMaxHeight = availableHeight.clamp(180.0, 340.0);

    return MenuAnchor(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(cs.surfaceContainerHigh),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(6),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
        minimumSize: WidgetStatePropertyAll(Size(menuWidth, 0)),
        maximumSize: WidgetStatePropertyAll(Size(menuWidth, menuMaxHeight)),
      ),
      menuChildren: [
        for (final c in Currency.values)
          _buildMenuItem(
            theme: theme,
            cs: cs,
            locale: locale,
            currency: c,
            isSelected: c == value,
            isZh: isZh,
            textScale: textScale,
            menuWidth: menuWidth,
          ),
      ],
      builder: (anchorContext, controller, _) {
        return Semantics(
          button: true,
          label: 'settings.select_currency'.tr(),
          value: value.code,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                if (controller.isOpen) {
                  controller.close();
                  return;
                }
                final box = anchorContext.findRenderObject() as RenderBox?;
                final buttonSize = box?.size ?? const Size(64, 40);
                controller.open(
                  position: Offset(
                    buttonSize.width - menuWidth,
                    buttonSize.height + 4,
                  ),
                );
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        value.code,
                        style: theme.textTheme.labelLarge,
                        maxLines: 1,
                        softWrap: false,
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 20,
                        color: cs.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMenuItem({
    required ThemeData theme,
    required ColorScheme cs,
    required Locale locale,
    required Currency currency,
    required bool isSelected,
    required bool isZh,
    required double textScale,
    required double menuWidth,
  }) {
    final contentWidth = math.max<double>(96, menuWidth - 24);
    return Semantics(
      label: currencyTitle(currency, locale),
      selected: isSelected,
      child: MenuItemButton(
        onPressed: () => onChanged(currency),
        style: ButtonStyle(
          backgroundColor: WidgetStatePropertyAll(
            isSelected ? cs.secondaryContainer.withValues(alpha: 0.45) : null,
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          minimumSize: WidgetStatePropertyAll(Size(menuWidth, 42)),
        ),
        child: SizedBox(
          width: contentWidth,
          child: Row(
            children: [
              SizedBox(
                width: 38 * textScale,
                child: Center(
                  child: Text(
                    currency.displaySymbol,
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: isSelected ? cs.primary : cs.onSurface,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 42 * textScale,
                child: Text(
                  currency.code,
                  maxLines: 1,
                  softWrap: false,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: isSelected ? cs.primary : cs.onSurface,
                  ),
                ),
              ),
              if (isZh) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    currency.zhName,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: isSelected ? cs.onSurface : cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ] else
                const Spacer(),
              const SizedBox(width: 6),
              SizedBox(
                width: 20,
                child: isSelected
                    ? Icon(Icons.check_rounded, size: 18, color: cs.primary)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
