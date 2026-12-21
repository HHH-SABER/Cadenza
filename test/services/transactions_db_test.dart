import 'dart:io';

import 'package:cadenza/models/currency.dart';
import 'package:cadenza/models/daily_transaction.dart';
import 'package:cadenza/models/installment_plan.dart';
import 'package:cadenza/services/transactions_db.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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

  test('getBetween returns only the rows inside the range, newest first', () async {
    final db = TransactionsDb(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    await db.open();

    await db.insert(
      DailyTransaction(
        id: 'nov',
        amount: 10,
        type: TransactionType.expense,
        category: 'food',
        date: DateTime(2026, 11, 30, 23, 59),
      ),
    );
    await db.insert(
      DailyTransaction(
        id: 'dec-early',
        amount: 20,
        type: TransactionType.expense,
        category: 'food',
        date: DateTime(2026, 12, 1, 9),
      ),
    );
    await db.insert(
      DailyTransaction(
        id: 'dec-late',
        amount: 30,
        type: TransactionType.expense,
        category: 'food',
        date: DateTime(2026, 12, 31, 23, 59),
      ),
    );
    await db.insert(
      DailyTransaction(
        id: 'jan',
        amount: 40,
        type: TransactionType.expense,
        category: 'food',
        date: DateTime(2027, 1, 1, 9),
      ),
    );

    final december = await db.getBetween(DateTime(2026, 12), DateTime(2027));
    expect(december.map((tx) => tx.id), ['dec-late', 'dec-early']);

    final empty = await db.getBetween(DateTime(2026, 10), DateTime(2026, 11));
    expect(empty, isEmpty);

    await db.close();
  });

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

  test('migrates a v2 database and keeps existing rows', () async {
    final dir = await Directory.systemTemp.createTemp('tx-migration-v3');
    final path = p.join(dir.path, 'transactions.db');
    final v2 = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE transactions (
              id TEXT PRIMARY KEY,
              amount REAL NOT NULL,
              type TEXT NOT NULL,
              category TEXT NOT NULL,
              date TEXT NOT NULL,
              note TEXT NOT NULL DEFAULT '',
              currency TEXT,
              fx_rate_at_charge REAL
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_transactions_date ON transactions(date DESC)',
          );
        },
      ),
    );
    await v2.insert('transactions', {
      'id': 'v2-1',
      'amount': 20.0,
      'type': 'expense',
      'category': 'other',
      'date': DateTime(2026, 12, 10).toIso8601String(),
      'note': 'v2 row',
      'currency': 'usd',
      'fx_rate_at_charge': 7.1,
    });
    await v2.close();

    final db = TransactionsDb(dbPath: path, factory: databaseFactoryFfi);
    await db.open();

    final items = await db.getAll();
    expect(items.single.id, 'v2-1');
    expect(items.single.currency, Currency.usd);
    expect(items.single.fxRateAtCharge, 7.1);
    // Pre-v3 rows carry no base; their frozen rate stays main-relative.
    expect(items.single.fxBaseCurrency, isNull);
    expect(items.single.amountInMain(Currency.cny), closeTo(142, 0.001));

    // The new column survives a write and a re-read.
    await db.update(items.single.copyWith(fxBaseCurrency: Currency.cny));
    expect((await db.getAll()).single.fxBaseCurrency, Currency.cny);

    await db.close();
    await dir.delete(recursive: true);
  });

  test(
    'amountInMain crosses through the frozen base after a main switch',
    () {
      final tx = DailyTransaction(
        id: 'fx-2',
        amount: 20,
        type: TransactionType.expense,
        category: 'other',
        date: DateTime(2026, 12, 10),
        currency: Currency.usd,
        fxRateAtCharge: 7.1, // USD -> CNY at charge time
        fxBaseCurrency: Currency.cny,
      );
      double? cross(Currency from, Currency to) =>
          from == Currency.cny && to == Currency.eur ? 0.13 : null;

      // Main is now EUR: 20 USD -> CNY at the frozen rate, then CNY -> EUR.
      expect(
        tx.amountInMain(Currency.eur, convertBase: cross),
        closeTo(20 * 7.1 * 0.13, 0.001),
      );
      // The frozen CNY amount must never be read as EUR without a usable
      // cross rate.
      expect(tx.amountInMain(Currency.eur), isNull);
      expect(tx.amountInMain(Currency.gbp, convertBase: cross), isNull);
      expect(
        tx.amountInMain(Currency.eur, convertBase: (from, to) => -0.2),
        isNull,
      );
      expect(
        tx.amountInMain(Currency.eur, convertBase: (from, to) => double.nan),
        isNull,
      );
      // The frozen base itself still converts directly.
      expect(tx.amountInMain(Currency.cny), closeTo(142, 0.001));

      // A legacy row without a base keeps the old main-relative meaning.
      final legacy = DailyTransaction(
        id: 'fx-3',
        amount: 20,
        type: TransactionType.expense,
        category: 'other',
        date: DateTime(2026, 12, 10),
        currency: Currency.usd,
        fxRateAtCharge: 7.1,
      );
      expect(legacy.amountInMain(Currency.cny), closeTo(142, 0.001));
    },
  );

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

  test('migrates a v3 database to v4 and keeps existing rows', () async {
    final dir = await Directory.systemTemp.createTemp('tx-migration-v4');
    final path = p.join(dir.path, 'transactions.db');
    final v3 = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE transactions (
              id TEXT PRIMARY KEY,
              amount REAL NOT NULL,
              type TEXT NOT NULL,
              category TEXT NOT NULL,
              date TEXT NOT NULL,
              note TEXT NOT NULL DEFAULT '',
              currency TEXT,
              fx_rate_at_charge REAL,
              fx_base_currency TEXT
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_transactions_date ON transactions(date DESC)',
          );
        },
      ),
    );
    await v3.insert('transactions', {
      'id': 'v3-1',
      'amount': 88.5,
      'type': 'expense',
      'category': 'shopping',
      'date': DateTime(2026, 12, 11, 10).toIso8601String(),
      'note': 'v3 row',
      'currency': 'usd',
      'fx_rate_at_charge': 7.15,
      'fx_base_currency': 'cny',
    });
    await v3.close();

    final db = TransactionsDb(dbPath: path, factory: databaseFactoryFfi);
    await db.open();

    final items = await db.getAll();
    expect(items.single.id, 'v3-1');
    expect(items.single.amount, 88.5);
    expect(items.single.note, 'v3 row');
    expect(items.single.currency, Currency.usd);
    expect(items.single.fxRateAtCharge, 7.15);
    expect(items.single.fxBaseCurrency, Currency.cny);
    expect(items.single.installmentPlanId, isNull);

    final plan = _buildPlan(
      id: 'plan-v4',
      createdAt: DateTime(2026, 12, 11, 11),
    );
    final schedules = [
      _buildSchedule(
        id: 'plan-v4-2',
        planId: plan.id,
        periodIndex: 2,
        dueDate: DateTime(2027, 2, 10),
      ),
      _buildSchedule(
        id: 'plan-v4-1',
        planId: plan.id,
        periodIndex: 1,
        dueDate: DateTime(2027, 1, 10),
      ),
    ];
    await db.insertInstallmentPlanWithSchedules(plan, schedules);

    expect((await db.getAllInstallmentPlans()).single, plan);
    final storedSchedules = await db.getAllInstallmentSchedules();
    expect(storedSchedules.map((s) => s.id), ['plan-v4-1', 'plan-v4-2']);

    await db.update(items.single.copyWith(installmentPlanId: plan.id));
    expect((await db.getAll()).single.installmentPlanId, plan.id);

    await db.close();
    await dir.delete(recursive: true);
  });

  test('migrates a v4 database to v5 and keeps existing rows', () async {
    final dir = await Directory.systemTemp.createTemp('tx-migration-v5');
    final path = p.join(dir.path, 'transactions.db');
    final v4 = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE transactions (
              id TEXT PRIMARY KEY,
              amount REAL NOT NULL,
              type TEXT NOT NULL,
              category TEXT NOT NULL,
              date TEXT NOT NULL,
              note TEXT NOT NULL DEFAULT '',
              currency TEXT,
              fx_rate_at_charge REAL,
              fx_base_currency TEXT,
              installment_plan_id TEXT
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_transactions_date ON transactions(date DESC)',
          );
          await db.execute('''
            CREATE TABLE installment_plans (
              id TEXT PRIMARY KEY,
              kind TEXT NOT NULL,
              provider_type TEXT NOT NULL,
              provider_name TEXT NOT NULL,
              title TEXT NOT NULL,
              category TEXT NOT NULL,
              currency TEXT,
              total_principal REAL NOT NULL,
              down_payment REAL NOT NULL,
              total_fee REAL NOT NULL,
              fee_mode TEXT NOT NULL,
              monthly_rate REAL,
              total_periods INTEGER NOT NULL,
              purchase_date TEXT NOT NULL,
              first_due_date TEXT NOT NULL,
              repayment_day INTEGER NOT NULL,
              accounting_mode TEXT NOT NULL,
              reminder_lead_days TEXT NOT NULL,
              status TEXT NOT NULL,
              note TEXT NOT NULL,
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE installment_schedules (
              id TEXT PRIMARY KEY,
              plan_id TEXT NOT NULL,
              period_index INTEGER NOT NULL,
              due_date TEXT NOT NULL,
              principal_amount REAL NOT NULL,
              fee_amount REAL NOT NULL,
              status TEXT NOT NULL,
              paid_date TEXT,
              transaction_id TEXT
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_installment_schedules_plan_id '
            'ON installment_schedules(plan_id, period_index)',
          );
          await db.execute(
            'CREATE INDEX idx_installment_schedules_due_date '
            'ON installment_schedules(due_date)',
          );
        },
      ),
    );
    await v4.insert('transactions', {
      'id': 'v4-tx',
      'amount': 612.0,
      'type': 'expense',
      'category': 'shopping',
      'date': DateTime(2026, 12, 1, 10).toIso8601String(),
      'note': 'v4 row',
      'installment_plan_id': 'plan-v4-legacy',
    });
    await v4.insert('installment_plans', {
      'id': 'plan-v4-legacy',
      'kind': 'purchase',
      'provider_type': 'huabei',
      'provider_name': 'Huabei',
      'title': 'Legacy Phone',
      'category': 'shopping',
      'currency': 'cny',
      'total_principal': 1200.0,
      'down_payment': 0.0,
      'total_fee': 24.0,
      'fee_mode': 'per_period_fee',
      'monthly_rate': null,
      'total_periods': 2,
      'purchase_date': DateTime(2026, 12).toIso8601String(),
      'first_due_date': DateTime(2027, 1, 10).toIso8601String(),
      'repayment_day': 10,
      'accounting_mode': 'per_period_full',
      'reminder_lead_days': '1,3',
      'status': 'active',
      'note': 'legacy plan',
      'created_at': DateTime(2026, 12, 1, 9).toIso8601String(),
    });
    await v4.insert('installment_schedules', {
      'id': 'plan-v4-legacy-1',
      'plan_id': 'plan-v4-legacy',
      'period_index': 1,
      'due_date': DateTime(2027, 1, 10).toIso8601String(),
      'principal_amount': 600.0,
      'fee_amount': 12.0,
      'status': 'pending',
      'paid_date': null,
      'transaction_id': null,
    });
    await v4.close();

    final db = TransactionsDb(dbPath: path, factory: databaseFactoryFfi);
    await db.open();

    final legacyPlan = (await db.getAllInstallmentPlans()).single;
    expect(legacyPlan.id, 'plan-v4-legacy');
    expect(legacyPlan.title, 'Legacy Phone');
    expect(legacyPlan.note, 'legacy plan');
    expect(legacyPlan.totalPrincipal, 1200);
    expect(legacyPlan.billingDay, isNull);
    expect(legacyPlan.feeFreePeriods, 0);

    final legacySchedule = (await db.getAllInstallmentSchedules()).single;
    expect(legacySchedule.id, 'plan-v4-legacy-1');
    expect(legacySchedule.planId, 'plan-v4-legacy');
    expect(legacySchedule.principalAmount, 600);
    expect(legacySchedule.feeAmount, 12);
    expect(legacySchedule.paidAmount, 0.0);

    final legacyTx = (await db.getAll()).single;
    expect(legacyTx.id, 'v4-tx');
    expect(legacyTx.installmentPlanId, 'plan-v4-legacy');

    final newPlan = _buildPlan(
      id: 'plan-v5',
      createdAt: DateTime(2026, 12, 12, 9),
    ).copyWith(billingDay: 11, feeFreePeriods: 8);
    final newSchedule = _buildSchedule(
      id: 'plan-v5-1',
      planId: newPlan.id,
      periodIndex: 1,
      dueDate: DateTime(2027, 1, 10),
    ).copyWith(paidAmount: 30.5);
    await db.insertInstallmentPlanWithSchedules(newPlan, [newSchedule]);

    final plans = await db.getAllInstallmentPlans();
    final storedPlan = plans.firstWhere((plan) => plan.id == newPlan.id);
    expect(storedPlan, newPlan);
    expect(storedPlan.billingDay, 11);
    expect(storedPlan.feeFreePeriods, 8);

    final schedules = await db.getAllInstallmentSchedules();
    final storedSchedule = schedules.firstWhere(
      (schedule) => schedule.id == newSchedule.id,
    );
    expect(storedSchedule, newSchedule);
    expect(storedSchedule.paidAmount, 30.5);

    await db.close();
    await dir.delete(recursive: true);
  });

  test('installment plans and schedules support CRUD', () async {
    final db = TransactionsDb(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    await db.open();

    final olderPlan = _buildPlan(
      id: 'plan-a',
      createdAt: DateTime(2026, 11, 1, 9),
    );
    final newerPlan = _buildPlan(
      id: 'plan-b',
      createdAt: DateTime(2026, 12, 1, 9),
    );
    await db.insertInstallmentPlanWithSchedules(olderPlan, [
      _buildSchedule(
        id: 'plan-a-2',
        planId: olderPlan.id,
        periodIndex: 2,
        dueDate: DateTime(2027, 2, 10),
      ),
      _buildSchedule(
        id: 'plan-a-1',
        planId: olderPlan.id,
        periodIndex: 1,
        dueDate: DateTime(2027, 1, 10),
      ),
    ]);
    await db.insertInstallmentPlanWithSchedules(newerPlan, [
      _buildSchedule(
        id: 'plan-b-1',
        planId: newerPlan.id,
        periodIndex: 1,
        dueDate: DateTime(2027, 1, 20),
      ),
    ]);

    var plans = await db.getAllInstallmentPlans();
    expect(plans.map((plan) => plan.id), ['plan-b', 'plan-a']);
    expect(plans.last, olderPlan);

    var schedules = await db.getAllInstallmentSchedules();
    expect(schedules.map((schedule) => schedule.id), [
      'plan-a-1',
      'plan-a-2',
      'plan-b-1',
    ]);

    await db.updateInstallmentPlan(olderPlan.copyWith(note: 'updated plan'));
    plans = await db.getAllInstallmentPlans();
    expect(plans.last.note, 'updated plan');

    final firstSchedule = schedules.first;
    final paidFirst = firstSchedule.copyWith(
      status: InstallmentScheduleStatus.paid,
      paidDate: DateTime(2027, 1, 10),
      transactionId: 'tx-linked',
    );
    await db.updateInstallmentSchedule(paidFirst);
    schedules = await db.getAllInstallmentSchedules();
    expect(schedules.first, paidFirst);

    final settledPlan = olderPlan.copyWith(
      note: 'updated plan',
      status: InstallmentPlanStatus.completed,
    );
    final paidSecond = schedules[1].copyWith(
      status: InstallmentScheduleStatus.paid,
      paidDate: DateTime(2027, 2, 10),
      transactionId: 'tx-linked-2',
    );
    await db.updateInstallmentPlanAndSchedules(settledPlan, [paidSecond]);

    plans = await db.getAllInstallmentPlans();
    expect(plans.last, settledPlan);
    expect(plans.last.status, InstallmentPlanStatus.completed);
    schedules = await db.getAllInstallmentSchedules();
    expect(schedules[1], paidSecond);
    expect(schedules[0], paidFirst);

    await db.close();
  });

  test('deleteInstallmentPlan unlinks or removes linked transactions', () async {
    final db = TransactionsDb(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    await db.open();

    final unlinkedTx = DailyTransaction(
      id: 'tx-plain',
      amount: 15,
      type: TransactionType.expense,
      category: 'food',
      date: DateTime(2026, 12, 1, 8),
    );
    final planA = _buildPlan(
      id: 'plan-a',
      createdAt: DateTime(2026, 12, 1, 9),
    );
    await db.insert(unlinkedTx);
    await db.insert(
      DailyTransaction(
        id: 'tx-a',
        amount: 612,
        type: TransactionType.expense,
        category: 'shopping',
        date: DateTime(2026, 12, 1, 10),
        installmentPlanId: planA.id,
      ),
    );
    await db.insertInstallmentPlanWithSchedules(planA, [
      _buildSchedule(
        id: 'plan-a-1',
        planId: planA.id,
        periodIndex: 1,
        dueDate: DateTime(2027, 1, 10),
      ),
    ]);

    await db.deleteInstallmentPlan(planA.id);
    expect(await db.getAllInstallmentPlans(), isEmpty);
    expect(await db.getAllInstallmentSchedules(), isEmpty);
    var txs = await db.getAll();
    expect(txs.map((tx) => tx.id), ['tx-a', 'tx-plain']);
    expect(
      txs.firstWhere((tx) => tx.id == 'tx-a').installmentPlanId,
      isNull,
    );

    final planB = _buildPlan(
      id: 'plan-b',
      createdAt: DateTime(2026, 12, 2, 9),
    );
    await db.insert(
      DailyTransaction(
        id: 'tx-b',
        amount: 612,
        type: TransactionType.expense,
        category: 'shopping',
        date: DateTime(2026, 12, 2, 10),
        installmentPlanId: planB.id,
      ),
    );
    await db.insertInstallmentPlanWithSchedules(planB, [
      _buildSchedule(
        id: 'plan-b-1',
        planId: planB.id,
        periodIndex: 1,
        dueDate: DateTime(2027, 1, 20),
      ),
    ]);

    await db.deleteInstallmentPlan(planB.id, deleteLinkedTransactions: true);
    expect(await db.getAllInstallmentPlans(), isEmpty);
    expect(await db.getAllInstallmentSchedules(), isEmpty);
    txs = await db.getAll();
    expect(txs.map((tx) => tx.id), ['tx-a', 'tx-plain']);

    await db.close();
  });

  test('normalizes UTC dates to local ISO-8601 for range queries', () async {
    final db = TransactionsDb(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    await db.open();

    final utcDate = DateTime.utc(2026, 12, 1, 0, 30);
    await db.insert(
      DailyTransaction(
        id: 'utc-1',
        amount: 42,
        type: TransactionType.expense,
        category: 'other',
        date: utcDate,
      ),
    );

    final local = utcDate.toLocal();
    final monthStart = DateTime(local.year, local.month);
    final monthEnd = DateTime(local.year, local.month + 1);
    final hits = await db.getBetween(monthStart, monthEnd);
    expect(hits.map((tx) => tx.id), ['utc-1']);

    await db.close();
  });
}

InstallmentPlan _buildPlan({
  required String id,
  required DateTime createdAt,
  InstallmentPlanStatus status = InstallmentPlanStatus.active,
}) => InstallmentPlan(
  id: id,
  providerType: InstallmentProviderType.huabei,
  providerName: 'Huabei',
  title: 'Phone',
  category: 'shopping',
  currency: 'cny',
  totalPrincipal: 1200,
  totalFee: 24,
  feeMode: InstallmentFeeMode.perPeriodFee,
  totalPeriods: 2,
  purchaseDate: DateTime(2026, 12),
  firstDueDate: DateTime(2027, 1, 10),
  repaymentDay: 10,
  reminderLeadDays: const [1, 3],
  status: status,
  createdAt: createdAt,
);

InstallmentSchedule _buildSchedule({
  required String id,
  required String planId,
  required int periodIndex,
  required DateTime dueDate,
}) => InstallmentSchedule(
  id: id,
  planId: planId,
  periodIndex: periodIndex,
  dueDate: dueDate,
  principalAmount: 600,
  feeAmount: 12,
);
