import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../models/daily_transaction.dart';
import '../services/transactions_db.dart';

part 'transactions_controller.g.dart';

@Riverpod(keepAlive: true)
Future<TransactionsDb> transactionsDb(Ref ref) async {
  final db = TransactionsDb();
  await db.open();
  ref.onDispose(db.close);
  return db;
}

@Riverpod(keepAlive: true)
class TransactionsController extends _$TransactionsController {
  @override
  FutureOr<List<DailyTransaction>> build() async {
    final db = await ref.watch(transactionsDbProvider.future);
    return db.getAll();
  }

  List<DailyTransaction> _sorted(List<DailyTransaction> list) =>
      [...list]..sort((a, b) => b.date.compareTo(a.date));

  Future<void> addTransaction({
    required double amount,
    required TransactionType type,
    required String category,
    required DateTime date,
    String note = '',
  }) async {
    final db = await ref.read(transactionsDbProvider.future);
    final tx = DailyTransaction(
      id: DailyTransaction.newId(),
      amount: amount,
      type: type,
      category: category,
      date: date,
      note: note.trim(),
    );
    await db.insert(tx);
    final current = state.value ?? const <DailyTransaction>[];
    state = AsyncData(_sorted([tx, ...current]));
  }

  Future<void> updateTransaction(DailyTransaction updated) async {
    final db = await ref.read(transactionsDbProvider.future);
    await db.update(updated);
    final current = state.value ?? const <DailyTransaction>[];
    state = AsyncData(
      _sorted([
        for (final item in current)
          if (item.id == updated.id) updated else item,
      ]),
    );
  }

  Future<void> deleteTransaction(String id) async {
    final db = await ref.read(transactionsDbProvider.future);
    await db.delete(id);
    final current = state.value ?? const <DailyTransaction>[];
    state = AsyncData([
      for (final item in current)
        if (item.id != id) item,
    ]);
  }
}
