import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:subs_tracker/models/daily_transaction.dart';
import 'package:subs_tracker/models/settings_view_model.dart';
import 'package:subs_tracker/providers/settings_controller.dart';
import 'package:subs_tracker/providers/subs_controller.dart';
import 'package:subs_tracker/providers/transactions_controller.dart';
import 'package:subs_tracker/services/transactions_db.dart';
import 'package:subs_tracker/utils/notification_service.dart';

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

  Future<ProviderContainer> loaded() async {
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
    await container.read(transactionsControllerProvider.future);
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
}
