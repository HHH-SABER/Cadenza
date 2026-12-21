import 'dart:io';

import 'package:cadenza/models/installment_plan.dart';
import 'package:cadenza/utils/screenshot_bill_parser.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> _fixture(String name) =>
    File('test/fixtures/$name').readAsLinesSync();

void main() {
  group('real OCR output', () {
    test('reads the JD Baitiao list screenshot', () {
      final draft = parseScreenshotBill(
        _fixture('ocr_baitiao_lines.txt'),
        now: DateTime(2026, 12, 19),
        fileName: 'Screenshot_20261217_155259_com_jd_jrapp_WebActiv.jpg',
      );

      expect(draft.providerType, InstallmentProviderType.baitiao);
      expect(draft.providerName, '京东白条');
      expect(draft.periods, hasLength(22));
      expect(draft.detectedTotal, 1633.12);
      expect(draft.computedTotal, closeTo(1633.12, 0.001));
      expect(draft.totalMatches, isTrue);
      expect(draft.repaymentDay, 21);
      expect(draft.firstDueDate, DateTime(2026, 12, 21));
      expect(draft.periods.last.dueDate, DateTime(2028, 9, 21));
      expect(draft.periods[1].amount, 138.74);
      expect(draft.periods[2].amount, 121.49);
    });

    test('reads the JD Baitiao screenshot recognized by Android ML Kit', () {
      final draft = parseScreenshotBill(
        _fixture('ocr_baitiao_android_lines.txt'),
        now: DateTime(2026, 12, 19),
        fileName: 'Screenshot_20261217_155259_com_jd_jrapp_WebActiv.jpg',
      );

      expect(draft.providerType, InstallmentProviderType.baitiao);
      expect(draft.periods, hasLength(22));
      expect(draft.detectedTotal, 1633.12);
      expect(draft.computedTotal, closeTo(1633.12, 0.001));
      expect(draft.totalMatches, isTrue);
      expect(draft.unparsedLines, isEmpty);
      expect(draft.firstDueDate, DateTime(2026, 12, 21));
      expect(draft.periods.last.dueDate, DateTime(2028, 9, 21));
      expect(draft.periods[12].dueDate, DateTime(2027, 12, 21));
      expect(draft.periods[12].amount, 55.4);
    });

    test('reads what it can from the Huabei list screenshot', () {
      final draft = parseScreenshotBill(
        _fixture('ocr_huabei_lines.txt'),
        now: DateTime(2026, 12, 19),
        fileName: 'Screenshot_20261217_155426_com_eg_android_Alipay.jpg',
      );

      expect(draft.providerType, InstallmentProviderType.huabei);
      expect(draft.detectedTotal, 2179.78);
      // Three rows are garbled by OCR, so the sum cannot match yet.
      expect(draft.totalMatches, isFalse);
      expect(draft.unparsedLines, isNotEmpty);
      expect(draft.repaymentDay, 20);
      expect(draft.firstDueDate, DateTime(2026, 12, 20));
      expect(draft.periods.first.amount, 317.58);
      // "11月待还" followed by "12月待还" must not create a ghost period.
      expect(
        draft.periods.any(
          (p) => p.dueDate == DateTime(2027, 11, 20) && p.amount == 12.0,
        ),
        isFalse,
      );
      // 2027 and 2028 headers are honoured.
      expect(
        draft.periods.any((p) => p.dueDate == DateTime(2028, 5, 20)),
        isTrue,
      );
    });
  });

  group('layouts', () {
    test('reads a label line with the amount on the next line', () {
      final draft = parseScreenshotBill(
        const [
          '总计账单',
          '12月20日前应还(元)',
          '317.58',
          '全部待还(元)',
          '2，179·78',
        ],
        now: DateTime(2026, 12, 19),
      );

      expect(draft.periods, hasLength(1));
      expect(draft.periods.single.dueDate, DateTime(2026, 12, 20));
      expect(draft.periods.single.amount, 317.58);
      expect(draft.detectedTotal, 2179.78);
    });

    test('fills in the day of a month-only row from the other rows', () {
      final draft = parseScreenshotBill(
        const [
          '12月20日前应还(元)',
          '317.58',
          '1月账单累计中(元)',
          '225.41',
        ],
        now: DateTime(2026, 12, 19),
      );

      expect(draft.periods, hasLength(2));
      expect(draft.periods.last.dueDate, DateTime(2027, 1, 20));
      expect(draft.periods.last.amount, 225.41);
    });

    test('a month going backwards moves to the next year', () {
      final draft = parseScreenshotBill(
        const [
          '剩余待还100元，还款日12月21日',
          '剩余待还90元，还款日1月21日',
        ],
        now: DateTime(2026, 12, 19),
      );

      expect(draft.periods.map((p) => p.dueDate), [
        DateTime(2026, 12, 21),
        DateTime(2027, 1, 21),
      ]);
    });

    test('a year header wins over the running year', () {
      final draft = parseScreenshotBill(
        const [
          '2027年',
          '1月待还',
          '剩余待还138.74元，还款日1月21日',
        ],
        now: DateTime(2026, 12, 19),
      );

      expect(draft.periods.single.dueDate, DateTime(2027, 1, 21));
    });

    test('unbilled money is not a period', () {
      final draft = parseScreenshotBill(
        const ['未入账(元)', '0.00', '12月待还', '剩余待还10元，还款日12月20日'],
        now: DateTime(2026, 12, 19),
      );

      expect(draft.periods, hasLength(1));
      expect(draft.periods.single.amount, 10);
    });

    test('a garbled row is reported instead of guessed', () {
      final draft = parseScreenshotBill(
        const ['剩余待还元，还款日月日', '棗蒋．目月目'],
        now: DateTime(2026, 12, 19),
      );

      expect(draft.periods, isEmpty);
      expect(draft.unparsedLines, isNotEmpty);
    });

    test('reads a repayment row whose 还款日 wording was garbled', () {
      final draft = parseScreenshotBill(
        const [
          '剩余待还55.40元，还教日12月21日',
          '剩余待还35.89元，还歉日1月21日',
        ],
        now: DateTime(2026, 12, 19),
      );

      expect(draft.periods.map((p) => p.amount), [55.4, 35.89]);
      expect(draft.periods.last.dueDate, DateTime(2027, 1, 21));
    });

    test('a bare year header is never taken as an amount', () {
      final draft = parseScreenshotBill(
        const ['12月账单累计中(元)', '2027年'],
        now: DateTime(2026, 12, 19),
      );

      expect(draft.periods, isEmpty);
      expect(draft.unparsedLines, isEmpty);
    });

    test('period-count lines are never taken as standalone amounts', () {
      final draft = parseScreenshotBill(
        const [
          '12月20日前应还(元)',
          '11月待还',
          '12月待还',
          '共12期',
          '已还3期',
        ],
        now: DateTime(2026, 12, 19),
      );

      expect(draft.periods, isEmpty);
      expect(
        draft.periods.where((p) => p.amount == 12.0 || p.amount == 3.0),
        isEmpty,
      );
    });

    test('currency-marked standalone amounts are still read', () {
      double? amountOf(String line) => parseScreenshotBill(
        ['12月20日前应还(元)', line],
        now: DateTime(2026, 12, 19),
      ).periods.singleOrNull?.amount;

      expect(amountOf('¥12.50'), 12.5);
      expect(amountOf('1,633·12元'), 1633.12);
      expect(amountOf('103.45'), 103.45);
    });
  });

  group('amounts', () {
    test('reads OCR separators and thousands marks', () {
      double? amountOf(String line) => parseScreenshotBill(
        ['剩余待还$line元，还款日12月20日'],
        now: DateTime(2026, 12, 19),
      ).periods.singleOrNull?.amount;

      expect(amountOf('103·45'), 103.45);
      expect(amountOf('317．58'), 317.58);
      expect(amountOf('1，633·12'), 1633.12);
      expect(amountOf('2,179.78'), 2179.78);
      expect(amountOf('55.40'), 55.4);
      // A decimal comma is still a decimal point.
      expect(amountOf('12,5'), 12.5);
      // Ambiguous tokens are dropped rather than guessed.
      expect(amountOf('1.2.3'), isNull);
      expect(amountOf('123.4567'), isNull);
    });
  });

  group('merging', () {
    test('unions periods by due date and keeps the first total', () {
      final first = parseScreenshotBill(
        const ['剩余待还100元，还款日12月20日'],
        now: DateTime(2026, 12, 19),
      );
      final second = parseScreenshotBill(
        const ['剩余待还200元，还款日1月20日', '全部待还(元)', '300.00'],
        now: DateTime(2026, 12, 19),
      );

      final merged = mergeScreenshotBillDrafts([first, second]);

      expect(merged.periods.map((p) => p.dueDate), [
        DateTime(2026, 12, 20),
        DateTime(2027, 1, 20),
      ]);
      expect(merged.detectedTotal, 300);
    });

    test('keeps both amounts when one date disagrees', () {
      final first = parseScreenshotBill(
        const ['剩余待还100元，还款日12月20日'],
        now: DateTime(2026, 12, 19),
      );
      final second = parseScreenshotBill(
        const ['剩余待还120元，还款日12月20日'],
        now: DateTime(2026, 12, 19),
      );

      final merged = mergeScreenshotBillDrafts([first, second]);

      expect(merged.periods, hasLength(2));
    });
  });

  group('regressions', () {
    test('an overdue bill imported a few days late stays in this year', () {
      final draft = parseScreenshotBill(
        const ['剩余待还138.83元，还款日12月21日'],
        now: DateTime(2026, 12, 22),
      );

      expect(draft.periods.single.dueDate, DateTime(2026, 12, 21));
    });

    test('a second screenshot continues the year of the first one', () {
      final first = parseScreenshotBill(
        const [
          '2028年',
          '1月待还',
          '剩余待还52.47元，还款日1月21日',
          '2月待还',
          '剩余待还52.47元，还款日2月21日',
        ],
        now: DateTime(2026, 12, 19),
      );

      expect(first.lastYear, 2028);

      final second = parseScreenshotBill(
        const ['剩余待还10.41元，还款日3月21日'],
        now: DateTime(2026, 12, 19),
        initialYear: first.lastYear,
      );

      expect(second.periods.single.dueDate, DateTime(2028, 3, 21));
    });

    test('an impossible due day is clamped to the end of the month', () {
      final direct = parseScreenshotBill(
        const ['2027年', '剩余待还10元，还款日2月30日'],
        now: DateTime(2026, 12, 19),
      );
      final leap = parseScreenshotBill(
        const ['2028年', '剩余待还10元，还款日2月31日'],
        now: DateTime(2026, 12, 19),
      );
      final fromMonthOnly = parseScreenshotBill(
        const [
          '2027年',
          '剩余待还10元，还款日1月31日',
          '2月账单累计中(元)',
          '20.00',
        ],
        now: DateTime(2026, 12, 19),
      );

      expect(direct.periods.single.dueDate, DateTime(2027, 2, 28));
      expect(leap.periods.single.dueDate, DateTime(2028, 2, 29));
      expect(fromMonthOnly.periods.last.dueDate, DateTime(2027, 2, 28));
    });

    test('a year header stops the search for the amount below a row', () {
      final draft = parseScreenshotBill(
        const ['12月20日前应还(元)', '2027年', '317.58'],
        now: DateTime(2026, 12, 19),
      );

      expect(draft.periods, isEmpty);
      expect(draft.unparsedLines, contains('12月20日前应还(元)'));
    });

    test('reads an amount written on the same line as the due date', () {
      final draft = parseScreenshotBill(
        const ['12月20日应还 317.58'],
        now: DateTime(2026, 12, 19),
      );

      expect(draft.periods.single.amount, 317.58);
      expect(draft.periods.single.dueDate, DateTime(2026, 12, 20));
    });
  });
}
