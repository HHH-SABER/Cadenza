import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../models/currency.dart';
import '../utils/currency_labels.dart';

/// Compact currency code picker, shown at the end of an amount field.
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
    return DropdownButtonHideUnderline(
      child: DropdownButton<Currency>(
        value: value,
        isDense: true,
        style: Theme.of(context).textTheme.labelLarge,
        items: [
          for (final c in Currency.values)
            DropdownMenuItem(
              value: c,
              child: Text(currencyTitle(c, context.locale)),
            ),
        ],
        // The field already shows the symbol; the button stays narrow.
        selectedItemBuilder: (context) => [
          for (final c in Currency.values) Text(c.code),
        ],
        onChanged: (c) {
          if (c != null) onChanged(c);
        },
      ),
    );
  }
}
