import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';

import 'currency.dart';

enum TransactionType {
  expense,
  income;

  String get dbValue => name;

  static TransactionType fromDb(String raw) =>
      raw == 'income' ? TransactionType.income : TransactionType.expense;
}

const expenseCategoryKeys = <String>[
  'food',
  'transport',
  'shopping',
  'housing',
  'entertainment',
  'health',
  'education',
  'other',
];

const incomeCategoryKeys = <String>[
  'salary',
  'bonus',
  'freelance',
  'investment',
  'gift',
  'other',
];

final _knownCategoryKeys = <String>{
  ...expenseCategoryKeys,
  ...incomeCategoryKeys,
};

String transactionCategoryLabel(String key) =>
    _knownCategoryKeys.contains(key) ? 'ledger.categories.$key'.tr() : key;

@immutable
class DailyTransaction {
  const DailyTransaction({
    required this.id,
    required this.amount,
    required this.type,
    required this.category,
    required this.date,
    this.note = '',
    this.currency,
    this.fxRateAtCharge,
    this.fxBaseCurrency,
    this.installmentPlanId,
  });

  factory DailyTransaction.fromMap(Map<String, Object?> map) {
    final rawDate = map['date'] as String? ?? '';
    return DailyTransaction(
      id: map['id'] as String? ?? '',
      amount: (map['amount'] as num?)?.toDouble() ?? 0,
      type: TransactionType.fromDb(map['type'] as String? ?? 'expense'),
      category: map['category'] as String? ?? 'other',
      date: DateTime.tryParse(rawDate) ?? DateTime.now(),
      note: map['note'] as String? ?? '',
      currency: Currency.fromCode(map['currency'] as String?),
      fxRateAtCharge: (map['fx_rate_at_charge'] as num?)?.toDouble(),
      fxBaseCurrency: Currency.fromCode(map['fx_base_currency'] as String?),
      installmentPlanId: map['installment_plan_id'] as String?,
    );
  }

  static final _rng = Random.secure();

  static String newId() {
    final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = _rng.nextInt(1 << 20).toRadixString(36);
    return '$ts-$rand';
  }

  final String id;
  final double amount;
  final TransactionType type;
  final String category;
  final DateTime date;
  final String note;

  /// Currency [amount] was charged in; null means the main currency.
  final Currency? currency;

  /// How many units of the main currency one [currency] unit was worth on
  /// the charge date, frozen at write time so history doesn't drift.
  final double? fxRateAtCharge;

  /// The main currency [fxRateAtCharge] was expressed in when it was
  /// frozen; null on legacy rows, where the rate is read as main-relative
  /// for backwards compatibility.
  final Currency? fxBaseCurrency;

  /// Id of the installment plan this transaction was generated from, or null
  /// for ordinary transactions.
  final String? installmentPlanId;

  /// [amount] in [main], or null when the charge-time rate is missing.
  ///
  /// When [fxBaseCurrency] differs from [main] (the user switched the main
  /// currency after the charge), [convertBase] must supply the rate from the
  /// frozen base into [main]; the old base amount can never be read as the
  /// new main currency directly.
  double? amountInMain(
    Currency main, {
    double? Function(Currency from, Currency to)? convertBase,
  }) {
    final from = currency;
    if (from == null || from == main) return amount;
    final rate = fxRateAtCharge;
    if (rate == null || rate <= 0) return null;
    final base = fxBaseCurrency;
    if (base == null || base == main) return amount * rate;
    final cross = convertBase?.call(base, main);
    if (cross == null || !cross.isFinite || cross <= 0) return null;
    return amount * rate * cross;
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'amount': amount,
    'type': type.dbValue,
    'category': category,
    'date': date.toIso8601String(),
    'note': note,
    'currency': currency?.name,
    'fx_rate_at_charge': fxRateAtCharge,
    'fx_base_currency': fxBaseCurrency?.name,
    'installment_plan_id': installmentPlanId,
  };

  DailyTransaction copyWith({
    String? id,
    double? amount,
    TransactionType? type,
    String? category,
    DateTime? date,
    String? note,
    Currency? currency,
    double? fxRateAtCharge,
    Currency? fxBaseCurrency,
    String? installmentPlanId,
  }) => DailyTransaction(
    id: id ?? this.id,
    amount: amount ?? this.amount,
    type: type ?? this.type,
    category: category ?? this.category,
    date: date ?? this.date,
    note: note ?? this.note,
    currency: currency ?? this.currency,
    fxRateAtCharge: fxRateAtCharge ?? this.fxRateAtCharge,
    fxBaseCurrency: fxBaseCurrency ?? this.fxBaseCurrency,
    installmentPlanId: installmentPlanId ?? this.installmentPlanId,
  );

  /// Copy with the charge-time rate replaced; null clears it, which
  /// [copyWith] can't do. [baseCurrency] is the main currency the new rate
  /// is expressed in; null clears it too.
  DailyTransaction withRateAtCharge(double? rate, {Currency? baseCurrency}) =>
      DailyTransaction(
        id: id,
        amount: amount,
        type: type,
        category: category,
        date: date,
        note: note,
        currency: currency,
        fxRateAtCharge: rate,
        fxBaseCurrency: baseCurrency,
        installmentPlanId: installmentPlanId,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DailyTransaction &&
          other.id == id &&
          other.amount == amount &&
          other.type == type &&
          other.category == category &&
          other.date == date &&
          other.note == note &&
          other.currency == currency &&
          other.fxRateAtCharge == fxRateAtCharge &&
          other.fxBaseCurrency == fxBaseCurrency &&
          other.installmentPlanId == installmentPlanId;

  @override
  int get hashCode => Object.hash(
    id,
    amount,
    type,
    category,
    date,
    note,
    currency,
    fxRateAtCharge,
    fxBaseCurrency,
    installmentPlanId,
  );
}

class CategorySpend {
  const CategorySpend({
    required this.category,
    required this.amount,
    required this.count,
  });

  final String category;
  final double amount;
  final int count;
}

class PeriodTransactionSummary {
  const PeriodTransactionSummary({
    required this.totalExpense,
    required this.totalIncome,
    required this.expenseCount,
    required this.incomeCount,
    required this.expenseByCategory,
    this.missingRateCount = 0,
  });

  final double totalExpense;
  final double totalIncome;
  final int expenseCount;
  final int incomeCount;
  final List<CategorySpend> expenseByCategory;

  /// Rows left out of the totals because they had no usable amount.
  final int missingRateCount;

  double get net => totalIncome - totalExpense;
}

PeriodTransactionSummary summarizeTransactions(
  List<DailyTransaction> items, {
  required DateTime start,
  required DateTime endExclusive,
  double? Function(DailyTransaction)? amountOf,
}) {
  var totalExpense = 0.0;
  var totalIncome = 0.0;
  var expenseCount = 0;
  var incomeCount = 0;
  var missingRateCount = 0;
  final byCategory = <String, ({double amount, int count})>{};

  for (final tx in items) {
    if (tx.date.isBefore(start) || !tx.date.isBefore(endExclusive)) continue;
    final value = amountOf == null ? tx.amount : amountOf(tx);
    if (value == null) {
      missingRateCount++;
      continue;
    }
    switch (tx.type) {
      case TransactionType.expense:
        totalExpense += value;
        expenseCount++;
        final prev = byCategory[tx.category];
        byCategory[tx.category] = (
          amount: (prev?.amount ?? 0) + value,
          count: (prev?.count ?? 0) + 1,
        );
      case TransactionType.income:
        totalIncome += value;
        incomeCount++;
    }
  }

  final categories = [
    for (final MapEntry(:key, :value) in byCategory.entries)
      CategorySpend(category: key, amount: value.amount, count: value.count),
  ]..sort((a, b) => b.amount.compareTo(a.amount));

  return PeriodTransactionSummary(
    totalExpense: totalExpense,
    totalIncome: totalIncome,
    expenseCount: expenseCount,
    incomeCount: incomeCount,
    expenseByCategory: categories,
    missingRateCount: missingRateCount,
  );
}
