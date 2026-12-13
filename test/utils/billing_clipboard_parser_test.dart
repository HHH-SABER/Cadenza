import 'package:cadenza/models/currency.dart';
import 'package:cadenza/utils/billing_clipboard_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 12);

  group('parseBillText', () {
    test('reads a Chinese bank card SMS', () {
      final bill = parseBillText(
        '【招商银行】您尾号1234的信用卡于12月10日21:33向ChatGPT Plus扣款20.00美元',
        now: now,
      );

      expect(bill.merchant, 'ChatGPT Plus');
      expect(bill.amount, 20);
      expect(bill.currency, Currency.usd);
      expect(bill.date, DateTime(2026, 12, 10));
    });

    test('reads a payment app notification', () {
      final bill = parseBillText('支付宝：您已成功付款 ¥15.00 给 QQ音乐', now: now);

      expect(bill.amount, 15);
      expect(bill.currency, Currency.cny);
      expect(bill.merchant, 'QQ音乐');
    });

    test('reads an English receipt e-mail', () {
      final bill = parseBillText(
        'Your receipt from OpenAI\nAmount: \$20.00 USD\nDate: 2026-12-02',
        now: now,
      );

      expect(bill.merchant, 'OpenAI');
      expect(bill.amount, 20);
      expect(bill.currency, Currency.usd);
      expect(bill.date, DateTime(2026, 12, 2));
    });

    test('keeps Hong Kong dollars apart from US dollars', () {
      expect(parseBillText(r'HK$38.00', now: now).currency, Currency.hkd);
      expect(parseBillText(r'NT$90.00', now: now).currency, Currency.twd);
      expect(parseBillText('JP¥1,200', now: now).currency, Currency.jpy);
      expect(parseBillText('38.00 HKD', now: now).currency, Currency.hkd);
    });

    test('handles thousands separators and decimal commas', () {
      expect(parseBillText(r'$1,234.56', now: now).amount, 1234.56);
      expect(parseBillText('12,50 EUR', now: now).amount, 12.5);
    });

    test('accepts a slash date', () {
      final bill = parseBillText('Netflix 15.99 USD 12/02/2026', now: now);

      expect(bill.amount, 15.99);
      expect(bill.date, DateTime(2026, 12, 2));
      // No "from"/"merchant" marker: the brand is matched against the whole
      // text by the caller, not guessed here.
      expect(bill.merchant, isNull);
    });

    test('rejects an impossible date', () {
      expect(parseBillText('2月30日 ¥10', now: now).date, isNull);
    });

    test('returns nothing usable without an amount', () {
      final bill = parseBillText('您的账单已生成，请登录查看', now: now);

      expect(bill.hasAmount, isFalse);
      expect(bill.amount, isNull);
      expect(bill.currency, isNull);
    });

    test('returns nothing for empty text', () {
      expect(parseBillText('   ', now: now).hasAmount, isFalse);
    });

    test('ignores a card number that has no currency next to it', () {
      final bill = parseBillText('尾号1234的信用卡消费 88.00 元', now: now);

      expect(bill.amount, 88);
      expect(bill.currency, Currency.cny);
    });

    test('reads a currency code or name written before the amount', () {
      expect(parseBillText('USD 20.00', now: now).amount, 20);
      expect(parseBillText('USD 20.00', now: now).currency, Currency.usd);
      expect(parseBillText('HKD 68.50', now: now).amount, 68.5);
      expect(parseBillText('HKD 68.50', now: now).currency, Currency.hkd);
      expect(parseBillText('人民币 30.00', now: now).amount, 30);
      expect(parseBillText('人民币 30.00', now: now).currency, Currency.cny);
      expect(parseBillText('CNY 15.00', now: now).amount, 15);
      expect(parseBillText('美元 20', now: now).currency, Currency.usd);
    });

    test('does not read a year or a date as the amount', () {
      expect(parseBillText('人民币 2026年12月10日', now: now).hasAmount, isFalse);
      expect(parseBillText('CNY 2026-12-02', now: now).hasAmount, isFalse);
      expect(parseBillText('CNY 12月10日', now: now).hasAmount, isFalse);
    });

    test('does not read the reader as the merchant', () {
      final bill = parseBillText('给您发送本期账单，金额 30.00 元', now: now);

      expect(bill.merchant, isNull);
      expect(bill.amount, 30);
      expect(bill.currency, Currency.cny);
    });
  });
}
