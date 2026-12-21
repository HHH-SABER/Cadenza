import 'dart:async';
import 'dart:io';

import 'package:cadenza/models/daily_transaction.dart';
import 'package:cadenza/models/money.dart';
import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/providers/subs_controller.dart';
import 'package:cadenza/providers/transactions_controller.dart';
import 'package:cadenza/services/transactions_db.dart';
import 'package:cadenza/utils/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/fake_notification_service.dart';

class FakeSettingsController extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() => const SettingsViewModel(
    theme: ThemeMode.light,
    currency: Currency.cny,
    exchangeRates: {Currency.usd: 7.1},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  Future<ProviderContainer> loaded({bool waitForBuild = true}) async {
    final dir = await Directory.systemTemp.createTemp('tx-controller');
    final db = TransactionsDb(
      dbPath: p.join(dir.path, 'transactions.db'),
      factory: databaseFactoryFfi,
    );
    await db.open();
    final container = ProviderContainer(
      overrides: [
        transactionsDbProvider.overrideWith((ref) => db),
        settingsControllerProvider.overrideWith(FakeSettingsController.new),
        subsStorageProvider.overrideWith(
          (ref) => Storage<String, String>.inMemory(),
        ),
        notificationServiceProvider.overrideWithValue(
          FakeNotificationService(),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
      await dir.delete(recursive: true);
    });
    await container.read(settingsControllerProvider.future);
    if (waitForBuild) {
      await container.read(transactionsControllerProvider.future);
    }
    return container;
  }

  List<DailyTransaction> rows(ProviderContainer container) =>
      container.read(transactionsControllerProvider).value!;

  PeriodTransactionSummary december(ProviderContainer container) =>
      summarizeTransactions(
        rows(container),
        start: DateTime(2026, 12),
        endExclusive: DateTime(2027),
        amountOf: (tx) => tx.amountInMain(Currency.cny),
      );

  test('a foreign charge freezes the rate of its charge date', () async {
    final container = await loaded();
    await container
        .read(transactionsControllerProvider.notifier)
        .addTransaction(
          amount: 20,
          type: TransactionType.expense,
          category: 'other',
          date: DateTime(2026, 12, 10),
          currency: Currency.usd,
        );

    final tx = rows(container).single;
    expect(tx.currency, Currency.usd);
    expect(tx.fxRateAtCharge, 7.1);
    expect(tx.amountInMain(Currency.cny), closeTo(142, 0.001));

    // A later rate change must not move what was already charged.
    container
        .read(settingsControllerProvider.notifier)
        .setExchangeRate(Currency.usd, 8);

    expect(december(container).totalExpense, closeTo(142, 0.001));
    expect(december(container).missingRateCount, 0);
  });

  test('a charge in the main currency needs no rate', () async {
    final container = await loaded();
    await container
        .read(transactionsControllerProvider.notifier)
        .addTransaction(
          amount: 50,
          type: TransactionType.expense,
          category: 'food',
          date: DateTime(2026, 12, 10),
        );

    final tx = rows(container).single;
    expect(tx.currency, isNull);
    expect(tx.fxRateAtCharge, isNull);
    expect(december(container).totalExpense, 50);
  });

  test('a charge without a known rate is left out and counted', () async {
    final container = await loaded();
    await container
        .read(transactionsControllerProvider.notifier)
        .addTransaction(
          amount: 20,
          type: TransactionType.expense,
          category: 'other',
          date: DateTime(2026, 12, 10),
          currency: Currency.eur,
        );

    final summary = december(container);
    expect(summary.totalExpense, 0);
    expect(summary.expenseCount, 0);
    expect(summary.missingRateCount, 1);
  });

  test('mutations wait for build before writing', () async {
    final container = await loaded(waitForBuild: false);
    final db = await container.read(transactionsDbProvider.future);
    final cnyTx = DailyTransaction(
      id: DailyTransaction.newId(),
      amount: 100,
      type: TransactionType.expense,
      category: 'food',
      date: DateTime(2026, 12, 10),
      currency: Currency.cny,
    );
    final otherTx = DailyTransaction(
      id: DailyTransaction.newId(),
      amount: 30,
      type: TransactionType.expense,
      category: 'other',
      date: DateTime(2026, 12, 11),
    );
    await db.insert(cnyTx);
    await db.insert(otherTx);

    // Call the notifier without awaiting the controller's future first: the
    // mutation must wait for build() instead of writing against an empty
    // in-memory list.
    await container
        .read(transactionsControllerProvider.notifier)
        .updateTransaction(
          DailyTransaction(
            id: cnyTx.id,
            amount: 100,
            type: TransactionType.expense,
            category: 'food',
            date: cnyTx.date,
            currency: Currency.usd,
          ),
        );

    // The changed currency froze the current USD rate onto the stored row.
    final stored = (await db.getAll()).where((t) => t.id == cnyTx.id).single;
    expect(stored.currency, Currency.usd);
    expect(stored.fxRateAtCharge, 7.1);
    expect(stored.fxBaseCurrency, Currency.cny);

    // build() finished after the insert, so the state keeps both rows and
    // reflects the update instead of being overwritten by a stale load.
    final rowsNow = await container
        .read(transactionsControllerProvider.future);
    expect(rowsNow, hasLength(2));
    final updated = rowsNow.where((t) => t.id == cnyTx.id).single;
    expect(updated.currency, Currency.usd);
    expect(updated.fxRateAtCharge, 7.1);
    expect(rowsNow.where((t) => t.id == otherTx.id).single.amount, 30);
  });

  test('changing the currency of a row re-freezes the rate', () async {
    final container = await loaded();
    final notifier = container.read(transactionsControllerProvider.notifier);
    await notifier.addTransaction(
      amount: 20,
      type: TransactionType.expense,
      category: 'other',
      date: DateTime(2026, 12, 10),
      currency: Currency.usd,
    );
    final added = rows(container).single;

    final settings = container.read(settingsControllerProvider.notifier);
    settings
      ..setExchangeRate(Currency.usd, 8)
      ..setExchangeRate(Currency.eur, 7.8);

    // Same currency: the original charge-date rate stays.
    await notifier.updateTransaction(added.copyWith(amount: 25));
    expect(rows(container).single.fxRateAtCharge, 7.1);
    expect(rows(container).single.amount, 25);

    // Another currency: the row means something else now, so it gets the
    // current rate of that currency.
    await notifier.updateTransaction(
      DailyTransaction(
        id: added.id,
        amount: 25,
        type: added.type,
        category: added.category,
        date: added.date,
        currency: Currency.eur,
        fxRateAtCharge: added.fxRateAtCharge,
      ),
    );
    expect(rows(container).single.currency, Currency.eur);
    expect(rows(container).single.fxRateAtCharge, 7.8);

    // And back to the main currency, which needs no rate.
    await notifier.updateTransaction(
      DailyTransaction(
        id: added.id,
        amount: 25,
        type: added.type,
        category: added.category,
        date: added.date,
        fxRateAtCharge: added.fxRateAtCharge,
      ),
    );
    expect(rows(container).single.currency, isNull);
    expect(rows(container).single.fxRateAtCharge, isNull);
    expect(december(container).totalExpense, 25);
  });

  test('rows keep their frozen base and cross into a new main currency', () async {
    final container = await loaded();
    await container
        .read(transactionsControllerProvider.notifier)
        .addTransaction(
          amount: 20,
          type: TransactionType.expense,
          category: 'other',
          date: DateTime(2026, 12, 10),
          currency: Currency.usd,
        );

    final frozen = rows(container).single;
    expect(frozen.fxRateAtCharge, 7.1);
    expect(frozen.fxBaseCurrency, Currency.cny);

    final settings = container.read(settingsControllerProvider.notifier);
    settings
      ..setExchangeRate(Currency.eur, 7.8)
      ..updateCurrency(Currency.eur);
    final model = container.read(settingsControllerProvider).value!;

    // 20 USD -> 142 CNY at the frozen rate, then CNY -> EUR at 1/7.8.
    final summary = summarizeTransactions(
      rows(container),
      start: DateTime(2026, 12),
      endExclusive: DateTime(2027),
      amountOf: (tx) => tx.amountInMain(
        Currency.eur,
        convertBase: model.rateBetween,
      ),
    );
    expect(summary.totalExpense, closeTo(20 * 7.1 / 7.8, 0.001));
    expect(summary.missingRateCount, 0);
  });

  test('rows with a foreign frozen base drop out when the cross rate is missing', () async {
    final container = await loaded();
    await container
        .read(transactionsControllerProvider.notifier)
        .addTransaction(
          amount: 20,
          type: TransactionType.expense,
          category: 'other',
          date: DateTime(2026, 12, 10),
          currency: Currency.usd,
        );
    expect(rows(container).single.fxBaseCurrency, Currency.cny);

    // Switch the main currency without a rate for it: every stored rate is
    // dropped, so the frozen base can't be crossed into the new main.
    container
        .read(settingsControllerProvider.notifier)
        .updateCurrency(Currency.eur);
    final model = container.read(settingsControllerProvider).value!;

    final summary = summarizeTransactions(
      rows(container),
      start: DateTime(2026, 12),
      endExclusive: DateTime(2027),
      amountOf: (tx) => tx.amountInMain(
        Currency.eur,
        convertBase: model.rateBetween,
      ),
    );
    expect(summary.totalExpense, 0);
    expect(summary.expenseCount, 0);
    expect(summary.missingRateCount, 1);
  });
}
