import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../models/currency.dart';
import '../models/daily_transaction.dart';
import '../models/money.dart';
import '../services/transactions_db.dart';
import 'settings_controller.dart';

part 'transactions_controller.g.dart';

@Riverpod(keepAlive: true)
Future<TransactionsDb> transactionsDb(Ref ref) async {
  final db = TransactionsDb();
  await db.open();
  ref.onDispose(db.close);
  return db;
}

/// Rows of one date range, read straight from the database.
///
/// The ledger only needs the selected month, so it queries the indexed range
/// instead of filtering the whole history in memory. Every write invalidates
/// this family, so it can never show stale rows.
final transactionsInRangeProvider = FutureProvider.family<
  List<DailyTransaction>,
  ({DateTime start, DateTime endExclusive})
>((ref, range) async {
  final db = await ref.watch(transactionsDbProvider.future);
  return db.getBetween(range.start, range.endExclusive);
});

@Riverpod(keepAlive: true)
class TransactionsController extends _$TransactionsController {
  @override
  FutureOr<List<DailyTransaction>> build() async {
    final db = await ref.watch(transactionsDbProvider.future);
    return db.getAll();
  }

  List<DailyTransaction> _sorted(List<DailyTransaction> list) =>
      [...list]..sort((a, b) => b.date.compareTo(a.date));

  /// How many main-currency units one unit of [currency] is worth right now,
  /// frozen on the row so past spending doesn't move with the live rate.
  /// Null for the main currency itself or when no rate is known. The rate is
  /// recorded together with the main currency it was expressed in, so a
  /// later main-currency switch can still convert it correctly.
  ({double? rate, Currency? base}) _rateAtCharge(Currency? currency) {
    final settings = ref.read(settingsControllerProvider).value;
    if (settings == null || currency == null || currency == settings.currency) {
      return (rate: null, base: null);
    }
    final rate = settings.rateFor(currency);
    return (rate: rate, base: rate == null ? null : settings.currency);
  }

  Future<void> addTransaction({
    required double amount,
    required TransactionType type,
    required String category,
    required DateTime date,
    String note = '',
    Currency? currency,
  }) async {
    // Awaiting the controller's own future first guarantees build() has
    // finished reading the database, so we never overwrite state with a
    // stale list while the initial load is still in flight.
    final current = await future;
    final db = await ref.read(transactionsDbProvider.future);
    final frozen = _rateAtCharge(currency);
    final tx = DailyTransaction(
      id: DailyTransaction.newId(),
      amount: amount,
      type: type,
      category: category,
      date: date,
      note: note.trim(),
      currency: currency,
      fxRateAtCharge: frozen.rate,
      fxBaseCurrency: frozen.base,
    );
    await db.insert(tx);
    ref.invalidate(transactionsInRangeProvider);
    state = AsyncData(_sorted([tx, ...current]));
  }

  Future<void> updateTransaction(DailyTransaction updated) async {
    final current = await future;
    final db = await ref.read(transactionsDbProvider.future);
    final previous = current.where((t) => t.id == updated.id).firstOrNull;
    // A changed currency needs a fresh rate; an unchanged one keeps the
    // frozen value so history doesn't drift.
    final frozen = _rateAtCharge(updated.currency);
    final tx = previous != null && previous.currency != updated.currency
        ? updated.withRateAtCharge(frozen.rate, baseCurrency: frozen.base)
        : updated;
    await db.update(tx);
    ref.invalidate(transactionsInRangeProvider);
    state = AsyncData(
      _sorted([
        for (final item in current)
          if (item.id == tx.id) tx else item,
      ]),
    );
  }

  Future<void> deleteTransaction(String id) async {
    final current = await future;
    final db = await ref.read(transactionsDbProvider.future);
    await db.delete(id);
    ref.invalidate(transactionsInRangeProvider);
    state = AsyncData([
      for (final item in current)
        if (item.id != id) item,
    ]);
  }
}
