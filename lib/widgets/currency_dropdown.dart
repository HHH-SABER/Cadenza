import 'package:flutter/material.dart';

import '../models/currency.dart';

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
            DropdownMenuItem(value: c, child: Text(c.code)),
        ],
        onChanged: (c) {
          if (c != null) onChanged(c);
        },
      ),
    );
  }
}
