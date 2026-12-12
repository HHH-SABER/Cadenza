import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:subs_tracker/models/currency.dart';

Map<String, String> _flattenLeaves(Map<String, dynamic> map, [String prefix = '']) {
  final out = <String, String>{};
  for (final MapEntry(:key, :value) in map.entries) {
    final path = prefix.isEmpty ? key : '$prefix.$key';
    if (value is Map<String, dynamic>) {
      out.addAll(_flattenLeaves(value, path));
    } else {
      out[path] = value.toString();
    }
  }
  return out;
}

int _placeholderCount(String value) => RegExp(r'\{\}').allMatches(value).length;

void main() {
  test('zh.json has all en.json keys and preserves placeholders', () {
    final enRaw = File('assets/translations/en.json').readAsStringSync();
    final zhRaw = File('assets/translations/zh.json').readAsStringSync();

    final enMap = jsonDecode(enRaw) as Map<String, dynamic>;
    final zhMap = jsonDecode(zhRaw) as Map<String, dynamic>;

    final enLeaves = _flattenLeaves(enMap);
    final zhLeaves = _flattenLeaves(zhMap);

    for (final MapEntry(:key, :value) in enLeaves.entries) {
      expect(zhLeaves.containsKey(key), isTrue, reason: 'Missing key: $key');
      final zhValue = zhLeaves[key]!;
      expect(zhValue.trim().isNotEmpty, isTrue, reason: 'Empty key: $key');
      expect(
        _placeholderCount(zhValue),
        _placeholderCount(value),
        reason: 'Placeholder mismatch at $key',
      );
    }
  });

  test('Currency includes CNY with yuan symbol', () {
    expect(Currency.cny.code, 'CNY');
    expect(Currency.cny.symbol, '¥');
  });
}
