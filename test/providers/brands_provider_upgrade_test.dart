import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:subs_tracker/models/brand.dart';
import 'package:subs_tracker/models/currency.dart';
import 'package:subs_tracker/providers/brands_provider.dart';

void main() {
  group('Expanded brand catalog & upgrade merge', () {
    test('assets/brands.json includes AI/Agent, China domestic, and VPS services', () {
      final raw = File('assets/brands.json').readAsStringSync();
      final decoded = jsonDecode(raw) as List<dynamic>;
      final brands = decoded
          .map((e) => Brand.fromJson(e as Map<String, dynamic>))
          .toList();

      final names = brands.map((b) => b.text).toSet();
      for (final requiredName in [
        'WorkBuddy',
        'ChatGPT Plus',
        'Claude Pro',
        'Google Gemini',
        'Cursor Pro',
        'DeepSeek',
        'QQ音乐',
        '网易云音乐',
        '百度云盘 (百度网盘)',
        '每月运营商话费',
        '个人 VPS 服务器',
        '搬瓦工 (BandwagonHost)',
        'Vultr',
        'DigitalOcean',
      ]) {
        expect(
          names.contains(requiredName),
          isTrue,
          reason: 'Missing bundled brand: $requiredName',
        );
      }

      final qqMusic = brands.firstWhere((b) => b.text == 'QQ音乐');
      expect(qqMusic.isDomestic, isTrue);
      expect(qqMusic.defaultCurrency, 'CNY');
      expect(qqMusic.matchesQuery('绿钻'), isTrue);

      final bwh = brands.firstWhere((b) => b.text == '搬瓦工 (BandwagonHost)');
      expect(bwh.matchesQuery('BWH'), isTrue);
      expect(bwh.defaultFrequency, 'yearly');
    });

    test('mergeBrands refreshes bundled items while keeping custom extras', () {
      const legacy = [
        Brand(text: 'Netflix', category: 'Streaming'),
        Brand(text: 'My Custom Tool', category: 'Other'),
      ];
      const bundled = [
        Brand(
          text: 'Netflix',
          category: 'Streaming',
          defaultCurrency: 'USD',
          aliases: ['奈飞'],
        ),
        Brand(text: 'WorkBuddy', category: 'Agent', country: 'CN'),
      ];

      final merged = mergeBrands(legacy, bundled);
      expect(merged.map((b) => b.text), [
        'Netflix',
        'WorkBuddy',
        'My Custom Tool',
      ]);
      expect(merged.first.defaultCurrency, 'USD');
    });

    test('bundled brands carry reference price tiers', () {
      final raw = File('assets/brands.json').readAsStringSync();
      final brands = (jsonDecode(raw) as List<dynamic>)
          .map((e) => Brand.fromJson(e as Map<String, dynamic>))
          .toList();

      final chatgpt = brands.firstWhere((b) => b.text == 'ChatGPT Plus');
      expect(
        chatgpt.tiers!.map((t) => (t.label, t.amount)),
        containsAll([('Plus', 20.0), ('Pro', 200.0)]),
      );

      final qqMusic = brands.firstWhere((b) => b.text == 'QQ音乐');
      expect(qqMusic.tiers!.single.amount, 15);
      expect(qqMusic.tiers!.single.currency, 'CNY');

      for (final brand in brands) {
        for (final tier in brand.tiers ?? const <BrandTier>[]) {
          expect(tier.amount > 0, isTrue, reason: '${brand.text} ${tier.label}');
          expect(
            Currency.fromCode(tier.currency),
            isNotNull,
            reason: '${brand.text} ${tier.label}',
          );
          expect(
            tier.frequency == null ||
                const ['daily', 'weekly', 'monthly', 'yearly'].contains(
                  tier.frequency,
                ),
            isTrue,
            reason: '${brand.text} ${tier.label}',
          );
        }
      }
    });

    test('appearsIn finds a brand inside pasted bill text', () {
      const brand = Brand(text: 'ChatGPT Plus', aliases: ['OpenAI', 'ChatGPT']);

      expect(brand.appearsIn('【招商银行】向ChatGPT Plus扣款20.00美元'), isTrue);
      expect(brand.appearsIn('Your receipt from OpenAI'), isTrue);
      expect(brand.appearsIn('Netflix 15.99 USD'), isFalse);
      expect(brand.appearsIn(''), isFalse);
    });
  });
}
