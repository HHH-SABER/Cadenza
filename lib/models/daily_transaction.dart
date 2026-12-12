import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';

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

  Map<String, Object?> toMap() => {
    'id': id,
    'amount': amount,
    'type': type.dbValue,
    'category': category,
    'date': date.toIso8601String(),
    'note': note,
  };

  DailyTransaction copyWith({
    String? id,
    double? amount,
    TransactionType? type,
    String? category,
    DateTime? date,
    String? note,
  }) => DailyTransaction(
    id: id ?? this.id,
    amount: amount ?? this.amount,
    type: type ?? this.type,
    category: category ?? this.category,
    date: date ?? this.date,
    note: note ?? this.note,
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
          other.note == note;

  @override
  int get hashCode => Object.hash(id, amount, type, category, date, note);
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
  });

  final double totalExpense;
  final double totalIncome;
  final int expenseCount;
  final int incomeCount;
  final List<CategorySpend> expenseByCategory;

  double get net => totalIncome - totalExpense;
}

PeriodTransactionSummary summarizeTransactions(
  List<DailyTransaction> items, {
  required DateTime start,
  required DateTime endExclusive,
}) {
  var totalExpense = 0.0;
  var totalIncome = 0.0;
  var expenseCount = 0;
  var incomeCount = 0;
  final byCategory = <String, ({double amount, int count})>{};

  for (final tx in items) {
    if (tx.date.isBefore(start) || !tx.date.isBefore(endExclusive)) continue;
    switch (tx.type) {
      case TransactionType.expense:
        totalExpense += tx.amount;
        expenseCount++;
        final prev = byCategory[tx.category];
        byCategory[tx.category] = (
          amount: (prev?.amount ?? 0) + tx.amount,
          count: (prev?.count ?? 0) + 1,
        );
      case TransactionType.income:
        totalIncome += tx.amount;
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
  );
}
