import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:subs_tracker/models/categories.dart';
import 'package:subs_tracker/models/money.dart';
import 'package:subs_tracker/models/settings_view_model.dart';
import 'package:subs_tracker/models/sub_slice.dart';

SubSlice _sub(
  String name,
  double amount, {
  Currency? currency,
  String? category,
}) => SubSlice(
  id: name,
  name: name,
  amount: amount,
  color: 0,
  startDate: DateTime(2026),
  currency: currency,
  category: category,
);

void main() {
  group('Extended currencies & disambiguation', () {
    test('includes HKD, TWD, SGD, KRW and parses codes case-insensitively', () {
      expect(Currency.hkd.code, 'HKD');
      expect(Currency.twd.code, 'TWD');
      expect(Currency.sgd.code, 'SGD');
      expect(Currency.krw.code, 'KRW');
      expect(Currency.fromCode('cny'), Currency.cny);
      expect(Currency.fromCode('TRY'), Currency.try_);
      expect(Currency.fromCode('unknown'), isNull);
    });

    test('disambiguates JPY displaySymbol from CNY', () {
      expect(Currency.cny.symbol, '¥');
      expect(Currency.cny.displaySymbol, '¥');
      expect(Currency.jpy.displaySymbol, 'JP¥');
    });
  });

  group('Cross-currency display switching', () {
    test('rateBetween and inDisplay convert across arbitrary display currency', () {
      // Main currency is USD; 1 CNY = 0.14 USD (~7.14 CNY/USD), 1 EUR = 1.1 USD.
      const settings = SettingsViewModel(
        theme: ThemeMode.light,
        currency: Currency.usd,
        displayCurrency: Currency.cny,
        exchangeRates: {
          Currency.cny: 0.14,
          Currency.eur: 1.1,
        },
      );

      expect(settings.effectiveDisplayCurrency, Currency.cny);
      expect(
        settings.convert(10, from: Currency.usd, to: Currency.cny),
        closeTo(10 / 0.14, 1e-9),
      );
      expect(
        settings.convert(10, from: Currency.eur, to: Currency.cny),
        closeTo(10 * (1.1 / 0.14), 1e-9),
      );

      final result = settings.inDisplay([
        _sub('ChatGPT', 20), // defaults to main USD
        _sub('Hetzner', 10, currency: Currency.eur),
        _sub('QQMusic', 15, currency: Currency.cny),
        _sub('Missing', 5, currency: Currency.gbp),
      ]);

      expect(result.missing, [Currency.gbp]);
      expect(result.subs.length, 3);
      expect(result.subs[0].amount, closeTo(20 / 0.14, 1e-9));
      expect(result.subs[1].amount, closeTo(10 * (1.1 / 0.14), 1e-9));
      expect(result.subs[2].amount, closeTo(15, 1e-9));
    });
  });

  group('Ecosystem classification', () {
    test('separates domestic, overseas AI/VPS, and other overseas services', () {
      expect(
        classifySubEcosystem(
          country: 'CN',
          category: 'Music',
          billingCurrency: Currency.cny,
        ),
        SubEcosystem.domestic,
      );
      expect(
        classifySubEcosystem(
          country: 'CN',
          category: 'Agent',
          billingCurrency: Currency.cny,
        ),
        SubEcosystem.domestic,
      );
      expect(
        classifySubEcosystem(
          country: 'US',
          category: 'AI',
          billingCurrency: Currency.usd,
        ),
        SubEcosystem.overseasAiVps,
      );
      expect(
        classifySubEcosystem(
          country: 'DE',
          category: 'VPS & Server',
          billingCurrency: Currency.eur,
        ),
        SubEcosystem.overseasAiVps,
      );
      expect(
        classifySubEcosystem(
          country: 'US',
          category: 'Streaming',
          billingCurrency: Currency.usd,
        ),
        SubEcosystem.overseasOther,
      );
    });
  });
}
