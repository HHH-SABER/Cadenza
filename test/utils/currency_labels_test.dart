import 'package:cadenza/models/currency.dart';
import 'package:cadenza/utils/currency_labels.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Chinese UI shows symbol, code and Chinese name', () {
    expect(currencyTitle(Currency.try_, const Locale('zh')), '₺ TRY 土耳其里拉');
    expect(currencyTitle(Currency.cny, const Locale('zh')), '¥ CNY 人民币');
    expect(currencyName(Currency.cny, const Locale('zh')), 'CNY 人民币');
  });

  test('other languages show symbol and code only', () {
    expect(currencyTitle(Currency.try_, const Locale('en')), '₺ TRY');
    expect(currencyTitle(Currency.jpy, const Locale('en')), 'JP¥ JPY');
    expect(currencyTitle(Currency.cny, const Locale('tr')), '¥ CNY');
    expect(currencyName(Currency.cny, const Locale('tr')), 'CNY');
  });

  test('every currency has a Chinese name and a code', () {
    for (final currency in Currency.values) {
      expect(currency.zhName.trim(), isNotEmpty, reason: currency.name);
      expect(currency.code, matches(RegExp(r'^[A-Z]{3}$')), reason: currency.name);
    }
  });
}
