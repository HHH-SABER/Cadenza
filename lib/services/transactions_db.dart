import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/daily_transaction.dart';

class TransactionsDb {
  TransactionsDb({String? dbPath, DatabaseFactory? factory})
    : _dbPath = dbPath,
      _factory = factory;

  static const tableName = 'transactions';
  static const dbFileName = 'transactions.db';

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
        version: 3,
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
              fx_base_currency TEXT
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_transactions_date ON $tableName(date DESC)',
          );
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
        },
      ),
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

  Future<void> insert(DailyTransaction tx) async {
    final db = await _ensureOpen();
    await db.insert(
      tableName,
      tx.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> update(DailyTransaction tx) async {
    final db = await _ensureOpen();
    await db.update(
      tableName,
      tx.toMap(),
      where: 'id = ?',
      whereArgs: [tx.id],
    );
  }

  Future<void> delete(String id) async {
    final db = await _ensureOpen();
    await db.delete(tableName, where: 'id = ?', whereArgs: [id]);
  }
}
