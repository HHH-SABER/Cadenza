import 'settings_view_model.dart';
import 'sub_slice.dart';

extension SettingsMoney on SettingsViewModel {
  /// The currency a subscription is billed in (main currency if unset).
  Currency currencyOf(SubSlice sub) => sub.currency ?? currency;

  /// Target currency used when presenting totals and converted previews.
  Currency get effectiveDisplayCurrency => displayCurrency ?? currency;

  /// User-entered or live-fetched rate of [c] in the main currency, if any.
  double? rateFor(Currency c) => exchangeRates[c];

  bool hasRate(Currency c) => c == currency || exchangeRates.containsKey(c);

  int get rateCount => exchangeRates.length;

  /// Exchange rate for converting 1 unit of [from] into [to] using [currency]
  /// as the pivot, or null when either side lacks a rate.
  double? rateBetween(Currency from, Currency to) {
    if (from == to) return 1;
    if (to == currency) return exchangeRates[from];
    if (from == currency) {
      final targetRate = exchangeRates[to];
      return targetRate == null || targetRate <= 0 ? null : 1.0 / targetRate;
    }
    final fromToMain = exchangeRates[from];
    final toToMain = exchangeRates[to];
    if (fromToMain == null || toToMain == null || toToMain <= 0) return null;
    return fromToMain / toToMain;
  }

  /// Converts [amount] from [from] into [to], or null when rates are missing.
  double? convert(
    double amount, {
    required Currency from,
    required Currency to,
  }) {
    final rate = rateBetween(from, to);
    return rate == null ? null : amount * rate;
  }

  /// [amount] in [from], converted to the main currency, or null when no rate
  /// is available for [from].
  double? toMain(double amount, Currency from) =>
      convert(amount, from: from, to: currency);

  /// [amount] in [from], converted to [effectiveDisplayCurrency].
  double? toDisplay(double amount, Currency from) =>
      convert(amount, from: from, to: effectiveDisplayCurrency);

  /// Spending relative to [monthlyBudget] (1.0 = exactly on budget), or
  /// null without a budget.
  double? budgetUsage(double monthlyTotal) {
    final budget = monthlyBudget;
    return budget == null ? null : monthlyTotal / budget;
  }

  /// Copies of [subs] with your share of each amount, converted to [target].
  /// Subs whose currency lacks a conversion path are left out and listed in `missing`.
  ({List<SubSlice> subs, List<Currency> missing}) inCurrency(
    Iterable<SubSlice> subs,
    Currency target,
  ) {
    final converted = <SubSlice>[];
    final missing = <Currency>{};
    for (final s in subs) {
      final from = currencyOf(s);
      // Your share of a cost split between several people.
      final amount = convert(s.myAmount, from: from, to: target);
      if (amount == null) {
        missing.add(from);
      } else {
        converted.add(
          s.copyWith(amount: amount, currency: null, sharedWith: 1),
        );
      }
    }
    return (subs: converted, missing: missing.toList());
  }

  /// Copies of [subs] with your share of each amount, converted to the main
  /// currency, for totals, sorting, charts and the home widget. Subs whose currency has no
  /// rate are left out and their currencies listed in `missing`.
  ({List<SubSlice> subs, List<Currency> missing}) inMain(
    Iterable<SubSlice> subs,
  ) => inCurrency(subs, currency);

  /// Copies of [subs] converted to [effectiveDisplayCurrency].
  ({List<SubSlice> subs, List<Currency> missing}) inDisplay(
    Iterable<SubSlice> subs,
  ) => inCurrency(subs, effectiveDisplayCurrency);
}

/// Re-expresses [rates] (relative to [from]) relative to [to]. Needs the
/// rate of [to]; without it the old rates are meaningless and are dropped.
Map<Currency, double> rebaseRates(
  Map<Currency, double> rates, {
  required Currency from,
  required Currency to,
}) {
  if (from == to) return rates;
  final pivot = rates[to];
  if (pivot == null) return {};
  return {
    for (final MapEntry(:key, :value) in rates.entries)
      if (key != to) key: value / pivot,
    from: 1 / pivot,
  };
}
