import '../models/currency.dart';

/// A subscription draft recognized in pasted bill text (bank SMS, payment app
/// notification, receipt e-mail).
class ParsedBill {
  const ParsedBill({this.merchant, this.amount, this.currency, this.date});

  final String? merchant;
  final double? amount;
  final Currency? currency;
  final DateTime? date;

  bool get hasAmount => amount != null && amount! > 0;

  @override
  String toString() =>
      'ParsedBill(merchant: $merchant, amount: $amount, '
      'currency: $currency, date: $date)';
}

/// Currency markers, most specific first so `HK$` wins over `$`.
const _currencyMarkers = <(String, Currency)>[
  (r'HK$', Currency.hkd),
  ('HKD', Currency.hkd),
  ('港币', Currency.hkd),
  (r'NT$', Currency.twd),
  ('TWD', Currency.twd),
  ('新台币', Currency.twd),
  (r'S$', Currency.sgd),
  ('SGD', Currency.sgd),
  ('新加坡元', Currency.sgd),
  ('JP¥', Currency.jpy),
  ('JPY', Currency.jpy),
  ('日元', Currency.jpy),
  ('KRW', Currency.krw),
  ('韩元', Currency.krw),
  ('₩', Currency.krw),
  (r'C$', Currency.cad),
  ('CAD', Currency.cad),
  ('加元', Currency.cad),
  (r'A$', Currency.aud),
  ('AUD', Currency.aud),
  ('澳元', Currency.aud),
  ('USD', Currency.usd),
  ('美元', Currency.usd),
  ('美金', Currency.usd),
  (r'$', Currency.usd),
  ('EUR', Currency.eur),
  ('欧元', Currency.eur),
  ('€', Currency.eur),
  ('GBP', Currency.gbp),
  ('英镑', Currency.gbp),
  ('£', Currency.gbp),
  ('CNY', Currency.cny),
  ('RMB', Currency.cny),
  ('人民币', Currency.cny),
  ('元', Currency.cny),
  ('¥', Currency.cny),
  ('￥', Currency.cny),
  ('TRY', Currency.try_),
  ('₺', Currency.try_),
];

/// Amounts written after the currency marker: "20.00 USD", "15元".
final _amountAfterCurrency = RegExp(
  r'(\d[\d,]*(?:[.,]\d{1,2})?)\s*'
  '(HKD|TWD|SGD|JPY|KRW|CAD|AUD|USD|EUR|GBP|CNY|RMB|TRY|'
  '美元|美金|人民币|港币|新台币|新加坡元|日元|韩元|加元|澳元|欧元|英镑|元)',
  caseSensitive: false,
);

/// Amounts written before the currency marker: "$20.00", "¥15".
final _amountBeforeCurrency = RegExp(
  r'(HK\$|NT\$|S\$|JP¥|C\$|A\$|[$¥￥€£₩₺])\s*(\d[\d,]*(?:[.,]\d{1,2})?)',
);

/// Amounts written with the currency code or name first: "USD 20.00",
/// "人民币 30.00". Checked after [_amountAfterCurrency] so a trailing date
/// ("15.99 USD 12/02/2026") keeps matching the amount-first form. The
/// lookaheads keep a code glued to a longer word ("COUNTRY 15") and a plain
/// date ("人民币 2026年", "CNY 2026-12-02", "CNY 12月10日") out.
final _codeBeforeAmount = RegExp(
  '(?<![A-Za-z])(HKD|TWD|SGD|JPY|KRW|CAD|AUD|USD|EUR|GBP|CNY|RMB|TRY|'
  '美元|美金|人民币|港币|新台币|新加坡元|日元|韩元|加元|澳元|欧元|英镑)'
  r'\s*(?!\d{4}\s*年)(?!\d{4}\s*[-/]\s*\d{1,2})(?!\d{1,2}\s*月\s*\d{1,2}\s*日)'
  r'(\d[\d,]*(?:[.,]\d{1,2})?)(?!\d)',
  caseSensitive: false,
);

final _isoDate = RegExp(r'(20\d{2})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})');
final _cnDate = RegExp(r'(\d{1,2})\s*月\s*(\d{1,2})\s*日');
final _slashDate = RegExp(r'(\d{1,2})/(\d{1,2})/(20\d{2})');

final _merchantPatterns = <RegExp>[
  RegExp(r'向\s*([^，,。；;\n]{2,40}?)\s*(?:扣款|支付|付款|消费|转账)'),
  RegExp(r'(?:商户|商家|收款方)\s*[:：]\s*([^，,。；;\n]{2,40})'),
  RegExp(r'(?:付款|支付|转账)[^，,。；;\n]{0,20}?\s*给\s*([^，,。；;\n]{2,40})'),
  RegExp(
    r"(?:payment to|charged by|receipt from|from)\s+([A-Za-z0-9][\w .&'-]{1,40})",
    caseSensitive: false,
  ),
  RegExp(
    r'(?:merchant|description)\s*[:：]\s*([^\n,;]{2,40})',
    caseSensitive: false,
  ),
];

/// Extracts a subscription draft from [raw]. Everything is optional: a text
/// without a recognizable amount yields a [ParsedBill] with `hasAmount` false.
/// Runs locally on the pasted text only; nothing is sent anywhere.
ParsedBill parseBillText(String raw, {DateTime? now}) {
  final text = raw.replaceAll('\u00a0', ' ').trim();
  if (text.isEmpty) return const ParsedBill();

  final (amount, currency) = _parseAmount(text);
  return ParsedBill(
    merchant: _parseMerchant(text),
    amount: amount,
    currency: currency,
    date: _parseDate(text, now ?? DateTime.now()),
  );
}

(double?, Currency?) _parseAmount(String text) {
  final before = _amountBeforeCurrency.firstMatch(text);
  if (before != null) {
    final currency = _currencyOf(before.group(1)!);
    final amount = _toDouble(before.group(2)!);
    if (currency != null && amount != null) return (amount, currency);
  }

  final after = _amountAfterCurrency.firstMatch(text);
  if (after != null) {
    final currency = _currencyOf(after.group(2)!);
    final amount = _toDouble(after.group(1)!);
    if (currency != null && amount != null) return (amount, currency);
  }

  final codeFirst = _codeBeforeAmount.firstMatch(text);
  if (codeFirst != null) {
    final currency = _currencyOf(codeFirst.group(1)!);
    final amount = _toDouble(codeFirst.group(2)!);
    if (currency != null && amount != null) return (amount, currency);
  }

  return (null, null);
}

Currency? _currencyOf(String marker) {
  final normalized = marker.toUpperCase();
  for (final (pattern, currency) in _currencyMarkers) {
    if (normalized == pattern.toUpperCase()) return currency;
  }
  return null;
}

double? _toDouble(String raw) {
  var value = raw.trim();
  // "1,234.56" -> thousands separators; "12,50" -> decimal comma.
  if (value.contains(',')) {
    value = RegExp(r',\d{3}(?!\d)').hasMatch(value)
        ? value.replaceAll(',', '')
        : value.replaceAll(',', '.');
  }
  final parsed = double.tryParse(value);
  if (parsed == null || !parsed.isFinite || parsed <= 0) return null;
  return parsed;
}

DateTime? _parseDate(String text, DateTime now) {
  final iso = _isoDate.firstMatch(text);
  if (iso != null) {
    return _date(
      int.parse(iso.group(1)!),
      int.parse(iso.group(2)!),
      int.parse(iso.group(3)!),
    );
  }
  final slash = _slashDate.firstMatch(text);
  if (slash != null) {
    return _date(
      int.parse(slash.group(3)!),
      int.parse(slash.group(1)!),
      int.parse(slash.group(2)!),
    );
  }
  final cn = _cnDate.firstMatch(text);
  if (cn != null) {
    return _date(now.year, int.parse(cn.group(1)!), int.parse(cn.group(2)!));
  }
  return null;
}

DateTime? _date(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final built = DateTime(year, month, day);
  // Reject dates that rolled over (e.g. 2月30日).
  if (built.month != month || built.day != day) return null;
  return built;
}

String? _parseMerchant(String text) {
  for (final pattern in _merchantPatterns) {
    final match = pattern.firstMatch(text);
    final candidate = match?.group(1)?.trim();
    if (candidate != null && candidate.length >= 2) return candidate;
  }
  return null;
}
