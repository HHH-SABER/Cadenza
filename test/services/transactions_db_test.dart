import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:subs_tracker/models/currency.dart';
import 'package:subs_tracker/models/daily_transaction.dart';
import 'package:subs_tracker/services/transactions_db.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'TransactionsDb supports insert, getAll ordering, update and delete',
    () async {
      final db = TransactionsDb(
        dbPath: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      await db.open();

      final older = DailyTransaction(
        id: 'tx-1',
        amount: 25.5,
        type: TransactionType.expense,
        category: 'food',
        date: DateTime(2026, 12, 1, 12),
        note: 'Lunch',
      );
      final newer = DailyTransaction(
        id: 'tx-2',
        amount: 3000,
        type: TransactionType.income,
        category: 'salary',
        date: DateTime(2026, 12, 5, 9),
        note: 'Payday',
      );

      await db.insert(older);
      await db.insert(newer);

      var items = await db.getAll();
      expect(items.length, 2);
      expect(items.first.id, 'tx-2');
      expect(items.last.id, 'tx-1');

      final updated = older.copyWith(amount: 32, note: 'Dinner');
      await db.update(updated);
      items = await db.getAll();
      expect(items.last.amount, 32);
      expect(items.last.note, 'Dinner');

      await db.delete('tx-2');
      items = await db.getAll();
      expect(items.length, 1);
      expect(items.first.id, 'tx-1');

      await db.close();
    },
  );

  test(
    'summarizeTransactions aggregates expense, income and descending categories',
    () {
      final items = [
        DailyTransaction(
          id: '1',
          amount: 40,
          type: TransactionType.expense,
          category: 'food',
          date: DateTime(2026, 12, 2),
        ),
        DailyTransaction(
          id: '2',
          amount: 120,
          type: TransactionType.expense,
          category: 'shopping',
          date: DateTime(2026, 12, 3),
        ),
        DailyTransaction(
          id: '3',
          amount: 20,
          type: TransactionType.expense,
          category: 'food',
          date: DateTime(2026, 12, 10),
        ),
        DailyTransaction(
          id: '4',
          amount: 500,
          type: TransactionType.income,
          category: 'bonus',
          date: DateTime(2026, 12, 11),
        ),
        DailyTransaction(
          id: '5',
          amount: 999,
          type: TransactionType.expense,
          category: 'housing',
          date: DateTime(2026, 11, 28),
        ),
      ];

      final summary = summarizeTransactions(
        items,
        start: DateTime(2026, 12),
        endExclusive: DateTime(2027),
      );

      expect(summary.totalExpense, 180);
      expect(summary.totalIncome, 500);
      expect(summary.net, 320);
      expect(summary.expenseCount, 3);
      expect(summary.incomeCount, 1);
      expect(summary.expenseByCategory.length, 2);
      expect(summary.expenseByCategory[0].category, 'shopping');
      expect(summary.expenseByCategory[0].amount, 120);
      expect(summary.expenseByCategory[1].category, 'food');
      expect(summary.expenseByCategory[1].amount, 60);
      expect(summary.expenseByCategory[1].count, 2);
    },
  );

  test(
    'keeps the charge-time currency and rate through a round trip',
    () async {
      final db = TransactionsDb(
        dbPath: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      await db.open();

      await db.insert(
        DailyTransaction(
          id: 'fx-1',
          amount: 20,
          type: TransactionType.expense,
          category: 'other',
          date: DateTime(2026, 12, 10),
          currency: Currency.usd,
          fxRateAtCharge: 7.12,
        ),
      );

      final stored = (await db.getAll()).single;
      expect(stored.currency, Currency.usd);
      expect(stored.fxRateAtCharge, 7.12);
      expect(stored.amountInMain(Currency.cny), closeTo(142.4, 0.001));

      await db.close();
    },
  );

  test('migrates a v1 database and keeps existing rows', () async {
    final dir = await Directory.systemTemp.createTemp('tx-migration');
    final path = p.join(dir.path, 'transactions.db');
    final legacy = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE transactions (
              id TEXT PRIMARY KEY,
              amount REAL NOT NULL,
              type TEXT NOT NULL,
              category TEXT NOT NULL,
              date TEXT NOT NULL,
              note TEXT NOT NULL DEFAULT ''
            )
          ''');
        },
      ),
    );
    await legacy.insert('transactions', {
      'id': 'old-1',
      'amount': 20.0,
      'type': 'expense',
      'category': 'other',
      'date': DateTime(2026, 12, 10).toIso8601String(),
      'note': 'legacy',
    });
    await legacy.close();

    final db = TransactionsDb(dbPath: path, factory: databaseFactoryFfi);
    await db.open();

    final items = await db.getAll();
    expect(items.single.id, 'old-1');
    expect(items.single.currency, isNull);
    expect(items.single.fxRateAtCharge, isNull);
    expect(items.single.amountInMain(Currency.cny), 20);

    await db.update(
      items.single.copyWith(currency: Currency.usd, fxRateAtCharge: 7.1),
    );
    expect((await db.getAll()).single.fxRateAtCharge, 7.1);

    await db.close();
    await dir.delete(recursive: true);
  });

  test('summarizeTransactions uses frozen rates and counts missing ones', () {
    final items = [
      DailyTransaction(
        id: '1',
        amount: 20,
        type: TransactionType.expense,
        category: 'other',
        date: DateTime(2026, 12, 2),
        currency: Currency.usd,
        fxRateAtCharge: 7.2,
      ),
      DailyTransaction(
        id: '2',
        amount: 100,
        type: TransactionType.expense,
        category: 'food',
        date: DateTime(2026, 12, 3),
      ),
      DailyTransaction(
        id: '3',
        amount: 50,
        type: TransactionType.expense,
        category: 'food',
        date: DateTime(2026, 12, 4),
        currency: Currency.eur,
      ),
    ];

    final summary = summarizeTransactions(
      items,
      start: DateTime(2026, 12),
      endExclusive: DateTime(2027),
      amountOf: (tx) => tx.amountInMain(Currency.cny),
    );

    expect(summary.totalExpense, closeTo(244, 0.001));
    expect(summary.expenseCount, 2);
    expect(summary.missingRateCount, 1);
  });
}
