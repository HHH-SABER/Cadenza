import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/daily_transaction.dart';
import '../models/installment_plan.dart';

class TransactionsDb {
  TransactionsDb({String? dbPath, DatabaseFactory? factory})
    : _dbPath = dbPath,
      _factory = factory;

  static const tableName = 'transactions';
  static const installmentPlansTable = 'installment_plans';
  static const installmentSchedulesTable = 'installment_schedules';
  static const dbFileName = 'transactions.db';
  static const _dbVersion = 5;

  final String? _dbPath;
  final DatabaseFactory? _factory;
  Database? _db;

  Future<Database> _ensureOpen() async {
    if (_db != null && _db!.isOpen) return _db!;
    await open();
    return _db!;
  }

  Future<void> open() async {
    if (_db != null && _db!.isOpen) return;
    final dbFactory = _factory ?? databaseFactory;
    final path = _dbPath ?? p.join(await dbFactory.getDatabasesPath(), dbFileName);
    _db = await dbFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _dbVersion,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE $tableName (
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
            'CREATE INDEX idx_transactions_date ON $tableName(date DESC)',
          );
          await _createInstallmentTables(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await db.execute('ALTER TABLE $tableName ADD COLUMN currency TEXT');
            await db.execute(
              'ALTER TABLE $tableName ADD COLUMN fx_rate_at_charge REAL',
            );
          }
          if (oldVersion < 3) {
            await db.execute(
              'ALTER TABLE $tableName ADD COLUMN fx_base_currency TEXT',
            );
          }
          if (oldVersion < 4) {
            await db.execute(
              'ALTER TABLE $tableName ADD COLUMN installment_plan_id TEXT',
            );
            await _createInstallmentTables(db);
          }
          if (oldVersion < 5) {
            // Databases older than v4 just received the v5 installment
            // tables above, so only existing v4 tables need the ALTERs.
            if (oldVersion >= 4) {
              await db.execute(
                'ALTER TABLE $installmentPlansTable ADD COLUMN billing_day INTEGER',
              );
              await db.execute(
                'ALTER TABLE $installmentPlansTable ADD COLUMN fee_free_periods INTEGER NOT NULL DEFAULT 0',
              );
              await db.execute(
                'ALTER TABLE $installmentSchedulesTable ADD COLUMN paid_amount REAL NOT NULL DEFAULT 0',
              );
            }
          }
        },
      ),
    );
  }

  static Future<void> _createInstallmentTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $installmentPlansTable (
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
        created_at TEXT NOT NULL,
        billing_day INTEGER,
        fee_free_periods INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $installmentSchedulesTable (
        id TEXT PRIMARY KEY,
        plan_id TEXT NOT NULL,
        period_index INTEGER NOT NULL,
        due_date TEXT NOT NULL,
        principal_amount REAL NOT NULL,
        fee_amount REAL NOT NULL,
        status TEXT NOT NULL,
        paid_date TEXT,
        transaction_id TEXT,
        paid_amount REAL NOT NULL DEFAULT 0
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_installment_schedules_plan_id '
      'ON $installmentSchedulesTable(plan_id, period_index)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_installment_schedules_due_date '
      'ON $installmentSchedulesTable(due_date)',
    );
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  Future<List<DailyTransaction>> getAll() async {
    final db = await _ensureOpen();
    final rows = await db.query(tableName, orderBy: 'date DESC, rowid DESC');
    return rows.map(DailyTransaction.fromMap).toList();
  }

  /// Rows whose date falls in `[start, endExclusive)`, newest first.
  ///
  /// Served by the `idx_transactions_date` index, so a one-month view stays
  /// cheap as the history grows instead of loading the whole table.
  Future<List<DailyTransaction>> getBetween(
    DateTime start,
    DateTime endExclusive,
  ) async {
    final db = await _ensureOpen();
    final rows = await db.query(
      tableName,
      where: 'date >= ? AND date < ?',
      whereArgs: [
        start.toLocal().toIso8601String(),
        endExclusive.toLocal().toIso8601String(),
      ],
      orderBy: 'date DESC, rowid DESC',
    );
    return rows.map(DailyTransaction.fromMap).toList();
  }

  Map<String, Object?> _toDbMap(DailyTransaction tx) {
    final map = tx.toMap();
    map['date'] = tx.date.toLocal().toIso8601String();
    return map;
  }

  Future<void> insert(DailyTransaction tx) async {
    final db = await _ensureOpen();
    await db.insert(
      tableName,
      _toDbMap(tx),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> update(DailyTransaction tx) async {
    final db = await _ensureOpen();
    await db.update(
      tableName,
      _toDbMap(tx),
      where: 'id = ?',
      whereArgs: [tx.id],
    );
  }

  Future<void> delete(String id) async {
    final db = await _ensureOpen();
    await db.delete(tableName, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<InstallmentPlan>> getAllInstallmentPlans() async {
    final db = await _ensureOpen();
    final rows = await db.query(
      installmentPlansTable,
      orderBy: 'created_at DESC',
    );
    return rows.map(InstallmentPlan.fromMap).toList();
  }

  Future<List<InstallmentSchedule>> getAllInstallmentSchedules() async {
    final db = await _ensureOpen();
    final rows = await db.query(
      installmentSchedulesTable,
      orderBy: 'plan_id ASC, period_index ASC',
    );
    return rows.map(InstallmentSchedule.fromMap).toList();
  }

  Future<void> insertInstallmentPlanWithSchedules(
    InstallmentPlan plan,
    List<InstallmentSchedule> schedules,
  ) async {
    final db = await _ensureOpen();
    await db.transaction((txn) async {
      await txn.insert(
        installmentPlansTable,
        plan.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      final batch = txn.batch();
      for (final schedule in schedules) {
        batch.insert(
          installmentSchedulesTable,
          schedule.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> updateInstallmentPlan(InstallmentPlan plan) async {
    final db = await _ensureOpen();
    await db.update(
      installmentPlansTable,
      plan.toMap(),
      where: 'id = ?',
      whereArgs: [plan.id],
    );
  }

  Future<void> updateInstallmentSchedule(InstallmentSchedule schedule) async {
    final db = await _ensureOpen();
    await db.update(
      installmentSchedulesTable,
      schedule.toMap(),
      where: 'id = ?',
      whereArgs: [schedule.id],
    );
  }

  Future<void> updateInstallmentPlanAndSchedules(
    InstallmentPlan plan,
    List<InstallmentSchedule> schedules,
  ) async {
    final db = await _ensureOpen();
    await db.transaction((txn) async {
      await txn.update(
        installmentPlansTable,
        plan.toMap(),
        where: 'id = ?',
        whereArgs: [plan.id],
      );
      for (final schedule in schedules) {
        await txn.update(
          installmentSchedulesTable,
          schedule.toMap(),
          where: 'id = ?',
          whereArgs: [schedule.id],
        );
      }
    });
  }

  Future<void> deleteInstallmentPlan(
    String planId, {
    bool deleteLinkedTransactions = false,
  }) async {
    final db = await _ensureOpen();
    await db.transaction((txn) async {
      await txn.delete(
        installmentSchedulesTable,
        where: 'plan_id = ?',
        whereArgs: [planId],
      );
      await txn.delete(
        installmentPlansTable,
        where: 'id = ?',
        whereArgs: [planId],
      );
      if (deleteLinkedTransactions) {
        await txn.delete(
          tableName,
          where: 'installment_plan_id = ?',
          whereArgs: [planId],
        );
      } else {
        await txn.update(
          tableName,
          {'installment_plan_id': null},
          where: 'installment_plan_id = ?',
          whereArgs: [planId],
        );
      }
    });
  }
}
