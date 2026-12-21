import 'package:flutter/foundation.dart';

import '../models/installment_plan.dart';

/// One period recognized from a bill screenshot.
@immutable
class BillPeriodDraft {
  const BillPeriodDraft({required this.dueDate, required this.amount});

  final DateTime dueDate;
  final double amount;

  BillPeriodDraft copyWith({DateTime? dueDate, double? amount}) =>
      BillPeriodDraft(
        dueDate: dueDate ?? this.dueDate,
        amount: amount ?? this.amount,
      );

  @override
  bool operator ==(Object other) =>
      other is BillPeriodDraft &&
      other.dueDate == dueDate &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(dueDate, amount);

  @override
  String toString() =>
      'BillPeriodDraft(${dueDate.year}-${dueDate.month}-${dueDate.day}, $amount)';
}

/// What one or more bill screenshots say about a bill.
///
/// OCR is noisy, so this is a draft the user reviews and edits before it
/// becomes an installment plan; [totalMatches] and [unparsedLines] tell the UI
/// what still needs a look.
@immutable
class ScreenshotBillDraft {
  const ScreenshotBillDraft({
    required this.providerType,
    required this.providerName,
    required this.periods,
    this.detectedTotal,
    this.unparsedLines = const <String>[],
    this.lastYear,
  });

  final InstallmentProviderType providerType;
  final String providerName;
  final List<BillPeriodDraft> periods;

  /// The "全部待还" figure read from the screenshot, when it was recognized.
  final double? detectedTotal;

  /// Lines that looked like a bill row but could not be read.
  final List<String> unparsedLines;

  /// The year the last recognized row fell in, so the next screenshot of the
  /// same bill can continue from it.
  final int? lastYear;

  double get computedTotal =>
      periods.fold<double>(0, (sum, period) => sum + period.amount);

  /// Whether the recognized periods add up to the total in the screenshot.
  bool get totalMatches {
    final total = detectedTotal;
    if (total == null) return true;
    return (computedTotal - total).abs() < 0.01;
  }

  DateTime? get firstDueDate =>
      periods.isEmpty ? null : periods.first.dueDate;

  /// The day of month most periods fall on, or null when they disagree.
  int? get repaymentDay {
    if (periods.isEmpty) return null;
    final counts = <int, int>{};
    for (final period in periods) {
      counts.update(period.dueDate.day, (value) => value + 1, ifAbsent: () => 1);
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (sorted.length > 1 && sorted[0].value == sorted[1].value) return null;
    return sorted.first.key;
  }

  ScreenshotBillDraft copyWith({
    InstallmentProviderType? providerType,
    String? providerName,
    List<BillPeriodDraft>? periods,
    double? detectedTotal,
    bool clearDetectedTotal = false,
    List<String>? unparsedLines,
  }) => ScreenshotBillDraft(
    providerType: providerType ?? this.providerType,
    providerName: providerName ?? this.providerName,
    periods: periods ?? this.periods,
    detectedTotal: clearDetectedTotal
        ? null
        : (detectedTotal ?? this.detectedTotal),
    unparsedLines: unparsedLines ?? this.unparsedLines,
  );
}

/// Merges the drafts of several screenshots of the same bill.
///
/// Periods are unioned by due date; two different amounts for one date are
/// both kept so the user can decide which one is right.
ScreenshotBillDraft mergeScreenshotBillDrafts(List<ScreenshotBillDraft> drafts) {
  if (drafts.isEmpty) {
    return const ScreenshotBillDraft(
      providerType: InstallmentProviderType.custom,
      providerName: '',
      periods: <BillPeriodDraft>[],
    );
  }
  final providerType = drafts
      .map((draft) => draft.providerType)
      .firstWhere(
        (type) => type != InstallmentProviderType.custom,
        orElse: () => InstallmentProviderType.custom,
      );
  final providerName = drafts
      .map((draft) => draft.providerName)
      .firstWhere((name) => name.isNotEmpty, orElse: () => '');
  final byDate = <DateTime, List<BillPeriodDraft>>{};
  for (final draft in drafts) {
    for (final period in draft.periods) {
      byDate.putIfAbsent(period.dueDate, () => <BillPeriodDraft>[]).add(period);
    }
  }
  final periods = <BillPeriodDraft>[];
  for (final entry in byDate.entries) {
    final seen = <double>{};
    for (final period in entry.value) {
      if (seen.add(period.amount)) periods.add(period);
    }
  }
  periods.sort((a, b) => a.dueDate.compareTo(b.dueDate));

  double? detectedTotal;
  for (final draft in drafts) {
    final total = draft.detectedTotal;
    if (total != null) {
      detectedTotal = total;
      break;
    }
  }
  return ScreenshotBillDraft(
    providerType: providerType,
    providerName: providerName,
    periods: periods,
    detectedTotal: detectedTotal,
    unparsedLines: [
      for (final draft in drafts) ...draft.unparsedLines,
    ],
  );
}

/// Reads the text lines of a bill screenshot into a [ScreenshotBillDraft].
///
/// Understands the two layouts the Chinese credit apps use:
///
/// * a list row carrying both the amount and the due date, e.g.
///   `剩余待还 103.45 元，还款日 11 月 20 日`;
/// * a label line followed by a standalone amount, e.g.
///   `12 月 20 日前应还（元）` then `317.58`.
///
/// Year headers (`2026`, `2027 年`) set the year of the rows below them, and a
/// month that goes backwards moves to the next year. Anything that cannot be
/// read is returned in [ScreenshotBillDraft.unparsedLines] instead of being
/// guessed.
ScreenshotBillDraft parseScreenshotBill(
  List<String> lines, {
  DateTime? now,
  String? fileName,
  int? initialYear,
}) {
  final today = now ?? DateTime.now();
  final compact = [
    for (final line in lines)
      if (_compact(line).isNotEmpty) _compact(line),
  ];

  var year = initialYear ?? today.year;
  var headerSeen = initialYear != null;
  int? lastMonth;
  final periods = <BillPeriodDraft>[];
  final monthOnly = <({int year, int month, double amount})>[];
  final unparsed = <String>[];
  double? detectedTotal;
  final todayOnly = DateTime(today.year, today.month, today.day);

  /// Year for a row that carries a day: the running year, bumped when the
  /// month goes backwards or when the first row of a header-less screenshot
  /// is more than 45 days in the past, so a bill imported a few days late
  /// still lands in the year it was due.
  int resolveYear(int month, int day) {
    final previous = lastMonth;
    if (previous != null) {
      if (month < previous) year++;
    } else if (!headerSeen &&
        _safeDate(year, month, day).isBefore(
          todayOnly.subtract(const Duration(days: 14)),
        )) {
      year++;
    }
    lastMonth = month;
    return year;
  }

  /// Year for a row that only carries a month.
  int resolveYearForMonth(int month) {
    final previous = lastMonth;
    if (previous != null) {
      if (month < previous) year++;
    } else if (!headerSeen &&
        DateTime(year, month + 1, 0).isBefore(
          todayOnly.subtract(const Duration(days: 14)),
        )) {
      year++;
    }
    lastMonth = month;
    return year;
  }

  for (var index = 0; index < compact.length; index++) {
    final line = compact[index];

    final yearHeader = _yearHeaderPattern.firstMatch(line);
    if (yearHeader != null) {
      year = int.parse(yearHeader.group(1)!);
      headerSeen = true;
      lastMonth = null;
      continue;
    }

    if (line.contains('全部待还')) {
      final amount =
          _firstAmount(line) ?? _standaloneAmount(_nextLine(compact, index));
      if (amount != null && amount > 0) detectedTotal = amount;
      continue;
    }

    // Not a period: money that has not been billed yet.
    if (line.contains('未入账')) continue;

    final dueIndex = line.indexOf('还款日');
    if (dueIndex >= 0) {
      final amountToken = _lastNumber(line.substring(0, dueIndex));
      final date = _monthDay(line.substring(dueIndex + 3));
      final amount = amountToken == null ? null : _parseAmount(amountToken);
      if (date != null && amount != null && amount > 0) {
        periods.add(
          BillPeriodDraft(
            dueDate: _safeDate(
              resolveYear(date.month, date.day),
              date.month,
              date.day,
            ),
            amount: amount,
          ),
        );
      } else {
        unparsed.add(line);
      }
      continue;
    }

    // Android's ML Kit sometimes misreads 还款日 (e.g. 还教日 / 还軟日 /
    // 还歉日). The row still carries the amount before 元 and the due date
    // after it, so accept that shape instead of dropping a real period.
    final amountAndDate = _amountBeforeDate(line);
    if (amountAndDate != null) {
      periods.add(
        BillPeriodDraft(
          dueDate: _safeDate(
            resolveYear(amountAndDate.month, amountAndDate.day),
            amountAndDate.month,
            amountAndDate.day,
          ),
          amount: amountAndDate.amount,
        ),
      );
      continue;
    }

    final mentionsBill =
        line.contains('应还') || line.contains('待还') || line.contains('账单');
    if (!mentionsBill) {
      // A line that mentions money but could not be placed is worth showing
      // to the user instead of dropping it silently.
      if (line.contains('还') && _looksLikeMoney(line)) unparsed.add(line);
      continue;
    }

    final dateMatch = _monthDayPattern.firstMatch(line);
    final date = _monthDay(line);
    if (dateMatch != null && date != null) {
      final amount =
          _firstAmount(line.substring(dateMatch.end)) ??
          _standaloneAmount(_nextLine(compact, index));
      if (amount != null && amount > 0) {
        periods.add(
          BillPeriodDraft(
            dueDate: _safeDate(
              resolveYear(date.month, date.day),
              date.month,
              date.day,
            ),
            amount: amount,
          ),
        );
      } else {
        unparsed.add(line);
      }
      continue;
    }

    // "1 月账单累计中（元）": the day is only known once the other rows are.
    final monthOnlyMatch = RegExp('^([0-9]{1,2})月').firstMatch(line);
    if (monthOnlyMatch != null) {
      final month = int.parse(monthOnlyMatch.group(1)!);
      final amount = _standaloneAmount(_nextLine(compact, index));
      if (month >= 1 && month <= 12 && amount != null && amount > 0) {
        monthOnly.add(
          (year: resolveYearForMonth(month), month: month, amount: amount),
        );
        continue;
      }
    }
    // A line that mentions money but could not be placed is worth showing to
    // the user instead of dropping it silently.
    if (line.contains('还') && _looksLikeMoney(line)) {
      unparsed.add(line);
    }
  }

  periods.sort((a, b) => a.dueDate.compareTo(b.dueDate));

  if (monthOnly.isNotEmpty) {
    final day = _mostCommonDay(periods);
    if (day != null) {
      for (final entry in monthOnly) {
        periods.add(
          BillPeriodDraft(
            dueDate: _safeDate(entry.year, entry.month, day),
            amount: entry.amount,
          ),
        );
      }
      periods.sort((a, b) => a.dueDate.compareTo(b.dueDate));
    } else {
      unparsed.addAll([
        for (final entry in monthOnly) '${entry.month}月 ${entry.amount}',
      ]);
    }
  }

  return ScreenshotBillDraft(
    providerType: _providerTypeOf(compact, fileName),
    providerName: _providerNameOf(compact, fileName),
    periods: periods,
    detectedTotal: detectedTotal,
    unparsedLines: unparsed,
    lastYear: (headerSeen || periods.isNotEmpty || monthOnly.isNotEmpty)
        ? year
        : null,
  );
}

/// A due date that never silently overflows into the next month: `2月30日`
/// and a repayment day of 31 in February clamp to the last day of the month.
DateTime _safeDate(int year, int month, int day) {
  final maxDay = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, day.clamp(1, maxDay));
}

String _compact(String raw) => raw.replaceAll(RegExp(r'\s+'), '');

/// Whether the line carries something that reads like money: a number with a
/// decimal separator that parses cleanly.
bool _looksLikeMoney(String line) {
  for (final match in _numberPattern.allMatches(line)) {
    final token = match.group(0)!;
    if (RegExp('[.,，．·•]').hasMatch(token) && _parseAmount(token) != null) {
      return true;
    }
  }
  return false;
}

final _numberPattern = RegExp('[0-9][0-9.,，．·•]*[0-9]|[0-9]');

String? _lastNumber(String source) {
  final matches = _numberPattern.allMatches(source).toList();
  return matches.isEmpty ? null : matches.last.group(0);
}

double? _firstAmount(String source) {
  final matches = _numberPattern.allMatches(source).toList();
  for (final match in matches) {
    final value = _parseAmount(match.group(0)!);
    if (value != null) return value;
  }
  return null;
}

/// A line that holds nothing but one amount, e.g. `1，633·12`.
double? _standaloneAmount(String? line) {
  if (line == null || line.isEmpty) return null;
  // A line carrying a date or period wording ("12月待还", "共12期",
  // "已还3期") describes the bill, it never is the amount itself.
  if (RegExp('[年月日期]').hasMatch(line)) return null;
  final match = RegExp(
    r'^[¥￥$€£₺(（【\[/+~·•\-]{0,3}([0-9][0-9.,，．·•]*[0-9]|[0-9])(?:元|[¥￥$€£₺)）】\]>›»])?$',
  ).firstMatch(line);
  if (match == null) return null;
  final token = match.group(1)!;
  final value = _parseAmount(token);
  if (value == null) return null;
  // A bare year ("2027" / "2027年") is a section header, not an amount.
  final hasDecimal = RegExp('[.,，．·•]').hasMatch(token);
  if (!hasDecimal && value >= 1990 && value <= 2100) return null;
  return value;
}

final _yearHeaderPattern = RegExp(r'^(20\d{2})年?$');

/// A repayment row whose 还款日 wording was garbled: an amount in front of a
/// full month/day date. Null unless both are present, so ordinary label rows
/// keep using their own handling.
({int month, int day, double amount})? _amountBeforeDate(String line) {
  if (!line.contains('还') || !line.contains('元')) return null;
  final match = _monthDayPattern.firstMatch(line);
  if (match == null || match.start == 0) return null;
  final amountToken = _lastNumber(line.substring(0, match.start));
  final amount = amountToken == null ? null : _parseAmount(amountToken);
  final month = int.parse(match.group(1)!);
  final day = int.parse(match.group(2)!);
  if (amount == null || amount <= 0) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  return (month: month, day: day, amount: amount);
}

String? _nextLine(List<String> lines, int index) {
  for (var i = index + 1; i < lines.length && i <= index + 2; i++) {
    // A year header belongs to the next section, so the amount of that
    // section must never be read as this row's amount.
    if (_yearHeaderPattern.hasMatch(lines[i])) return null;
    if (lines[i].isNotEmpty) {
      return lines[i];
    }
  }
  return null;
}

/// Reads an OCR amount, where the decimal point can come back as `·`, `．` or
/// `,` and thousands separators as `,` or `，`. Returns null when the token is
/// ambiguous (more than one decimal point, or a suspicious precision).
double? _parseAmount(String raw) {
  var token = raw
      .replaceAll('，', ',')
      .replaceAll('．', '.')
      .replaceAll('·', '.')
      .replaceAll('•', '.');
  if (token.contains(',') && token.contains('.')) {
    token = token.replaceAll(',', '');
  } else if (token.contains(',')) {
    final tail = token.substring(token.lastIndexOf(',') + 1);
    token = tail.length == 3 ? token.replaceAll(',', '') : token.replaceAll(',', '.');
  }
  final parts = token.split('.');
  if (parts.length > 2) return null;
  if (parts.first.isEmpty || parts.first.length > 9) return null;
  if (parts.length == 2 && (parts.last.isEmpty || parts.last.length > 2)) {
    return null;
  }
  return double.tryParse(token);
}

final _monthDayPattern = RegExp('([0-9]{1,2})月([0-9]{1,2})日?');

({int month, int day})? _monthDay(String source) {
  final match = _monthDayPattern.firstMatch(source);
  if (match == null) return null;
  final month = int.parse(match.group(1)!);
  final day = int.parse(match.group(2)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  return (month: month, day: day);
}

int? _mostCommonDay(List<BillPeriodDraft> periods) {
  if (periods.isEmpty) return null;
  final counts = <int, int>{};
  for (final period in periods) {
    counts.update(period.dueDate.day, (value) => value + 1, ifAbsent: () => 1);
  }
  final sorted = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  if (sorted.length > 1 && sorted[0].value == sorted[1].value) return null;
  return sorted.first.key;
}

/// The provider the screenshot belongs to: the wording on the page when it
/// names it, otherwise the app package in the file name (Alipay / JD), which
/// is all a "全部待还" list page gives away.
InstallmentProviderType _providerTypeOf(List<String> lines, String? fileName) {
  final text = lines.join('\n');
  final hint = (fileName ?? '').toLowerCase();
  if (text.contains('花呗') || hint.contains('alipay')) {
    return InstallmentProviderType.huabei;
  }
  if (text.contains('白条') || RegExp(r'(^|[_\-.])jd([_\-.]|$)').hasMatch(hint)) {
    return InstallmentProviderType.baitiao;
  }
  if (text.contains('信用卡')) return InstallmentProviderType.creditCard;
  return InstallmentProviderType.custom;
}

String _providerNameOf(List<String> lines, String? fileName) {
  final text = lines.join('\n');
  final hint = (fileName ?? '').toLowerCase();
  if (text.contains('花呗') || hint.contains('alipay')) return '花呗';
  if (text.contains('白条') || RegExp(r'(^|[_\-.])jd([_\-.]|$)').hasMatch(hint)) {
    return '京东白条';
  }
  if (text.contains('信用卡')) return '信用卡';
  return '';
}
