import 'package:flutter/widgets.dart';

import '../models/currency.dart';

/// Chinese UIs show the Chinese name next to every currency; every other
/// language shows the symbol and the code only.
bool showsChineseCurrencyNames(Locale locale) => locale.languageCode == 'zh';

/// Symbol + code, plus the Chinese name on a Chinese UI.
String currencyTitle(Currency currency, Locale locale) {
  final title = '${currency.displaySymbol} ${currency.code}';
  return showsChineseCurrencyNames(locale) ? '$title ${currency.zhName}' : title;
}

/// Code (plus the Chinese name on a Chinese UI) for rows that already show
/// the symbol somewhere else.
String currencyName(Currency currency, Locale locale) {
  final name = currency.code;
  return showsChineseCurrencyNames(locale) ? '$name ${currency.zhName}' : name;
}
