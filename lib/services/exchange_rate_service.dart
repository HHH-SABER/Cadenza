import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/currency.dart';

/// Result returned by [ExchangeRateService.fetchLatestRates].
///
/// Each entry in [rates] expresses how many units of [base] equal 1 unit of
/// the map key currency (matching `SettingsViewModel.exchangeRates`).
class ExchangeRateFetchResult {
  const ExchangeRateFetchResult({
    required this.base,
    required this.rates,
    required this.fetchedAt,
    required this.source,
  });

  final Currency base;
  final Map<Currency, double> rates;
  final DateTime fetchedAt;
  final String source;

  /// How many [to] one [base] is worth, or null when the source had no quote.
  double? rateTo(Currency to) {
    if (to == base) return 1;
    final quote = rates[to];
    if (quote == null || quote <= 0) return null;
    return 1 / quote;
  }
}

typedef RateHttpGet = Future<String> Function(Uri uri);

/// Fetches live exchange rates from key-free public endpoints with automatic
/// multi-source fallback.
class ExchangeRateService {
  ExchangeRateService({
    RateHttpGet? httpGet,
    this.timeout = const Duration(seconds: 8),
  }) : _httpGet = httpGet;

  final RateHttpGet? _httpGet;
  final Duration timeout;

  Future<ExchangeRateFetchResult> fetchLatestRates(Currency base) async {
    final baseCode = base.code;
    final baseLower = baseCode.toLowerCase();

    final sources =
        <({String name, Uri uri, Map<Currency, double> Function(String) parse})>[
      (
        name: 'ExchangeRate-API',
        uri: Uri.parse('https://open.er-api.com/v6/latest/$baseCode'),
        parse: (body) => _parseRatesMap(
          base: base,
          rawRates: (jsonDecode(body) as Map<String, dynamic>)['rates'],
        ),
      ),
      (
        name: 'Fawaz Currency API',
        uri: Uri.parse(
          'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/$baseLower.json',
        ),
        parse: (body) => _parseRatesMap(
          base: base,
          rawRates: (jsonDecode(body) as Map<String, dynamic>)[baseLower],
        ),
      ),
      (
        name: 'Frankfurter (ECB)',
        uri: Uri.parse('https://api.frankfurter.app/latest?from=$baseCode'),
        parse: (body) => _parseRatesMap(
          base: base,
          rawRates: (jsonDecode(body) as Map<String, dynamic>)['rates'],
        ),
      ),
    ];

    Object? lastError;
    for (final source in sources) {
      try {
        final body = await _get(source.uri);
        final parsed = source.parse(body);
        if (parsed.isNotEmpty) {
          return ExchangeRateFetchResult(
            base: base,
            rates: parsed,
            fetchedAt: DateTime.now(),
            source: source.name,
          );
        }
      } catch (e) {
        lastError = e;
      }
    }

    throw ExchangeRateException(
      'Unable to fetch exchange rates from any source',
      cause: lastError,
    );
  }

  Future<String> _get(Uri uri) async {
    if (_httpGet != null) {
      return _httpGet(uri).timeout(timeout);
    }
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'HTTP ${response.statusCode} when fetching exchange rates',
          uri: uri,
        );
      }
      return await utf8.decodeStream(response).timeout(timeout);
    } finally {
      client.close(force: true);
    }
  }

  /// Converts API quote map (`1 base = quote other`) into internal rate map
  /// (`1 other = (1 / quote) base`).
  static Map<Currency, double> _parseRatesMap({
    required Currency base,
    required Object? rawRates,
  }) {
    if (rawRates is! Map) return const {};
    final out = <Currency, double>{};
    for (final entry in rawRates.entries) {
      final currency = Currency.fromCode(entry.key?.toString());
      if (currency == null || currency == base) continue;
      final quote = entry.value;
      if (quote is! num) continue;
      final q = quote.toDouble();
      if (!q.isFinite || q <= 0) continue;
      final rate = 1.0 / q;
      if (rate.isFinite && rate > 0) {
        out[currency] = rate;
      }
    }
    return out;
  }
}

class ExchangeRateException implements Exception {
  const ExchangeRateException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() =>
      cause == null ? message : '$message ($cause)';
}
