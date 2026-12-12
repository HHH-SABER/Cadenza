import 'dart:convert';

import 'package:cadenza/models/currency.dart';
import 'package:cadenza/services/exchange_rate_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ExchangeRateService', () {
    test('parses primary source rates and inverts quote to main-unit rate', () async {
      final requested = <Uri>[];
      final service = ExchangeRateService(
        httpGet: (uri) async {
          requested.add(uri);
          return jsonEncode({
            'result': 'success',
            'rates': {
              'CNY': 1.0,
              'USD': 0.138, // 1 CNY = 0.138 USD -> 1 USD ≈ 7.246 CNY
              'EUR': 0.128,
              'JPY': 21.0,
              'BAD': 'not-a-number',
              'NEG': -5,
              'ZERO': 0,
            },
          });
        },
      );

      final result = await service.fetchLatestRates(Currency.cny);
      expect(requested.single.host, 'open.er-api.com');
      expect(result.base, Currency.cny);
      expect(result.source, 'ExchangeRate-API');
      expect(result.rates[Currency.usd], closeTo(1 / 0.138, 1e-9));
      expect(result.rates[Currency.eur], closeTo(1 / 0.128, 1e-9));
      expect(result.rates[Currency.jpy], closeTo(1 / 21.0, 1e-9));
      expect(result.rates.containsKey(Currency.cny), isFalse);
    });

    test('falls back to secondary provider when primary fails', () async {
      final requested = <String>[];
      final service = ExchangeRateService(
        httpGet: (uri) async {
          requested.add(uri.host);
          if (uri.host == 'open.er-api.com') {
            throw Exception('timeout');
          }
          if (uri.host == 'cdn.jsdelivr.net') {
            return jsonEncode({
              'usd': {
                'cny': 7.25,
                'hkd': 7.78,
              },
            });
          }
          throw Exception('unexpected host');
        },
      );

      final result = await service.fetchLatestRates(Currency.usd);
      expect(requested, ['open.er-api.com', 'cdn.jsdelivr.net']);
      expect(result.source, 'Fawaz Currency API');
      expect(result.rates[Currency.cny], closeTo(1 / 7.25, 1e-9));
      expect(result.rates[Currency.hkd], closeTo(1 / 7.78, 1e-9));
    });

    test('throws ExchangeRateException when all sources fail', () async {
      final service = ExchangeRateService(
        httpGet: (_) async => throw Exception('offline'),
      );

      await expectLater(
        () => service.fetchLatestRates(Currency.cny),
        throwsA(isA<ExchangeRateException>()),
      );
    });

    test('rateTo gives how many target units one base unit is worth', () async {
      final service = ExchangeRateService(
        httpGet: (_) async => jsonEncode({
          'rates': {'USD': 0.138, 'EUR': 0.128},
        }),
      );

      final result = await service.fetchLatestRates(Currency.cny);
      expect(result.rateTo(Currency.cny), 1);
      expect(result.rateTo(Currency.usd), closeTo(0.138, 1e-9));
      expect(result.rateTo(Currency.eur), closeTo(0.128, 1e-9));
      expect(result.rateTo(Currency.jpy), isNull);
    });
  });
}
