import 'dart:math';

import 'package:flutter/foundation.dart';

const double _roundingEpsilon = 1e-9;

final Random _idRandom = Random.secure();

String _newId() {
  final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final rand = _idRandom.nextInt(1 << 20).toRadixString(36);
  return '$ts-$rand';
}

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime _parseDateOnly(String? raw, {DateTime? fallback}) {
  final parsed = raw == null ? null : DateTime.tryParse(raw);
  return _dateOnly(parsed ?? fallback ?? DateTime.now());
}

DateTime? _parseNullableDateOnly(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final parsed = DateTime.tryParse(raw);
  return parsed == null ? null : _dateOnly(parsed);
}

DateTime _parseDateTime(String? raw) {
  final parsed = raw == null ? null : DateTime.tryParse(raw);
  return parsed ?? DateTime.now();
}

double _round2(double value) {
  if (!value.isFinite) return value;
  final scaled = value * 100;
  final adjusted = scaled >= 0
      ? scaled + _roundingEpsilon
      : scaled - _roundingEpsilon;
  return adjusted.round() / 100;
}

enum InstallmentKind {
  bill('bill'),
  purchase('purchase');

  const InstallmentKind(this.key);

  final String key;

  static InstallmentKind fromKey(String? raw) => values.firstWhere(
    (value) => value.key == raw,
    orElse: () => InstallmentKind.bill,
  );
}

enum InstallmentProviderType {
  huabei('huabei', 0xFF1677FF, 9),
  baitiao('baitiao', 0xFFE1251B, 10),
  creditCard('credit_card', 0xFF7C3AED, 15),
  custom('custom', 0xFF0D9488, 10);

  const InstallmentProviderType(
    this.key,
    this.colorValue,
    this.defaultRepaymentDay,
  );

  final String key;
  final int colorValue;
  final int defaultRepaymentDay;

  static InstallmentProviderType fromKey(String? raw) => values.firstWhere(
    (value) => value.key == raw,
    orElse: () => InstallmentProviderType.custom,
  );
}

enum InstallmentFeeMode {
  interestFree('interest_free'),
  perPeriodFee('per_period_fee'),
  totalFee('total_fee'),
  monthlyRate('monthly_rate');

  const InstallmentFeeMode(this.key);

  final String key;

  static InstallmentFeeMode fromKey(String? raw) => values.firstWhere(
    (value) => value.key == raw,
    orElse: () => InstallmentFeeMode.interestFree,
  );
}

enum InstallmentAccountingMode {
  perPeriodFull('per_period_full'),
  feeOnly('fee_only'),
  purchaseUpfront('purchase_upfront');

  const InstallmentAccountingMode(this.key);

  final String key;

  static InstallmentAccountingMode fromKey(String? raw) => values.firstWhere(
    (value) => value.key == raw,
    orElse: () => InstallmentAccountingMode.perPeriodFull,
  );
}

enum InstallmentPlanStatus {
  active('active'),
  completed('completed'),
  settledEarly('settled_early');

  const InstallmentPlanStatus(this.key);

  final String key;

  static InstallmentPlanStatus fromKey(String? raw) => values.firstWhere(
    (value) => value.key == raw,
    orElse: () => InstallmentPlanStatus.active,
  );
}

enum InstallmentScheduleStatus {
  pending('pending'),
  paid('paid'),
  waived('waived');

  const InstallmentScheduleStatus(this.key);

  final String key;

  static InstallmentScheduleStatus fromKey(String? raw) => values.firstWhere(
    (value) => value.key == raw,
    orElse: () => InstallmentScheduleStatus.pending,
  );
}

List<int> parseReminderLeadDays(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const <int>[];
  final days = <int>{};
  for (final part in raw.split(',')) {
    final value = int.tryParse(part.trim());
    if (value == null || value < 0) continue;
    days.add(value);
  }
  if (days.isEmpty) return const <int>[];
  final sorted = days.toList()..sort();
  return sorted;
}

String encodeReminderLeadDays(Iterable<int> days) {
  final sorted = days.where((day) => day >= 0).toSet().toList()..sort();
  return sorted.join(',');
}

@immutable
class InstallmentPlan {
  const InstallmentPlan({
    required this.id,
    this.kind = InstallmentKind.bill,
    this.providerType = InstallmentProviderType.custom,
    this.providerName = '',
    required this.title,
    this.category = '',
    this.currency,
    required this.totalPrincipal,
    this.downPayment = 0.0,
    this.totalFee = 0.0,
    this.feeMode = InstallmentFeeMode.interestFree,
    this.monthlyRate,
    required this.totalPeriods,
    required this.purchaseDate,
    required this.firstDueDate,
    required this.repaymentDay,
    this.accountingMode = InstallmentAccountingMode.perPeriodFull,
    this.reminderLeadDays = const <int>[],
    this.status = InstallmentPlanStatus.active,
    this.note = '',
    required this.createdAt,
  });

  factory InstallmentPlan.fromMap(Map<String, Object?> map) {
    return InstallmentPlan(
      id: map['id'] as String? ?? '',
      kind: InstallmentKind.fromKey(map['kind'] as String?),
      providerType: InstallmentProviderType.fromKey(
        map['provider_type'] as String?,
      ),
      providerName: map['provider_name'] as String? ?? '',
      title: map['title'] as String? ?? '',
      category: map['category'] as String? ?? '',
      currency: map['currency'] as String?,
      totalPrincipal: (map['total_principal'] as num?)?.toDouble() ?? 0.0,
      downPayment: (map['down_payment'] as num?)?.toDouble() ?? 0.0,
      totalFee: (map['total_fee'] as num?)?.toDouble() ?? 0.0,
      feeMode: InstallmentFeeMode.fromKey(map['fee_mode'] as String?),
      monthlyRate: (map['monthly_rate'] as num?)?.toDouble(),
      totalPeriods: (map['total_periods'] as num?)?.toInt() ?? 0,
      purchaseDate: _parseDateOnly(map['purchase_date'] as String?),
      firstDueDate: _parseDateOnly(map['first_due_date'] as String?),
      repaymentDay: (map['repayment_day'] as num?)?.toInt() ?? 1,
      accountingMode: InstallmentAccountingMode.fromKey(
        map['accounting_mode'] as String?,
      ),
      reminderLeadDays: parseReminderLeadDays(
        map['reminder_lead_days'] as String?,
      ),
      status: InstallmentPlanStatus.fromKey(map['status'] as String?),
      note: map['note'] as String? ?? '',
      createdAt: _parseDateTime(map['created_at'] as String?),
    );
  }

  static String newId() => _newId();

  final String id;
  final InstallmentKind kind;
  final InstallmentProviderType providerType;
  final String providerName;
  final String title;
  final String category;
  final String? currency;
  final double totalPrincipal;
  final double downPayment;
  final double totalFee;
  final InstallmentFeeMode feeMode;
  final double? monthlyRate;
  final int totalPeriods;
  final DateTime purchaseDate;
  final DateTime firstDueDate;
  final int repaymentDay;
  final InstallmentAccountingMode accountingMode;
  final List<int> reminderLeadDays;
  final InstallmentPlanStatus status;
  final String note;
  final DateTime createdAt;

  Map<String, Object?> toMap() => {
    'id': id,
    'kind': kind.key,
    'provider_type': providerType.key,
    'provider_name': providerName,
    'title': title,
    'category': category,
    'currency': currency,
    'total_principal': totalPrincipal,
    'down_payment': downPayment,
    'total_fee': totalFee,
    'fee_mode': feeMode.key,
    'monthly_rate': monthlyRate,
    'total_periods': totalPeriods,
    'purchase_date': _dateOnly(purchaseDate).toIso8601String(),
    'first_due_date': _dateOnly(firstDueDate).toIso8601String(),
    'repayment_day': repaymentDay,
    'accounting_mode': accountingMode.key,
    'reminder_lead_days': encodeReminderLeadDays(reminderLeadDays),
    'status': status.key,
    'note': note,
    'created_at': createdAt.toIso8601String(),
  };

  InstallmentPlan copyWith({
    String? id,
    InstallmentKind? kind,
    InstallmentProviderType? providerType,
    String? providerName,
    String? title,
    String? category,
    String? currency,
    double? totalPrincipal,
    double? downPayment,
    double? totalFee,
    InstallmentFeeMode? feeMode,
    double? monthlyRate,
    int? totalPeriods,
    DateTime? purchaseDate,
    DateTime? firstDueDate,
    int? repaymentDay,
    InstallmentAccountingMode? accountingMode,
    List<int>? reminderLeadDays,
    InstallmentPlanStatus? status,
    String? note,
    DateTime? createdAt,
  }) => InstallmentPlan(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    providerType: providerType ?? this.providerType,
    providerName: providerName ?? this.providerName,
    title: title ?? this.title,
    category: category ?? this.category,
    currency: currency ?? this.currency,
    totalPrincipal: totalPrincipal ?? this.totalPrincipal,
    downPayment: downPayment ?? this.downPayment,
    totalFee: totalFee ?? this.totalFee,
    feeMode: feeMode ?? this.feeMode,
    monthlyRate: monthlyRate ?? this.monthlyRate,
    totalPeriods: totalPeriods ?? this.totalPeriods,
    purchaseDate: purchaseDate ?? this.purchaseDate,
    firstDueDate: firstDueDate ?? this.firstDueDate,
    repaymentDay: repaymentDay ?? this.repaymentDay,
    accountingMode: accountingMode ?? this.accountingMode,
    reminderLeadDays: reminderLeadDays ?? this.reminderLeadDays,
    status: status ?? this.status,
    note: note ?? this.note,
    createdAt: createdAt ?? this.createdAt,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InstallmentPlan &&
          other.id == id &&
          other.kind == kind &&
          other.providerType == providerType &&
          other.providerName == providerName &&
          other.title == title &&
          other.category == category &&
          other.currency == currency &&
          other.totalPrincipal == totalPrincipal &&
          other.downPayment == downPayment &&
          other.totalFee == totalFee &&
          other.feeMode == feeMode &&
          other.monthlyRate == monthlyRate &&
          other.totalPeriods == totalPeriods &&
          other.purchaseDate == purchaseDate &&
          other.firstDueDate == firstDueDate &&
          other.repaymentDay == repaymentDay &&
          other.accountingMode == accountingMode &&
          listEquals(other.reminderLeadDays, reminderLeadDays) &&
          other.status == status &&
          other.note == note &&
          other.createdAt == createdAt;

  @override
  int get hashCode => Object.hashAll([
    id,
    kind,
    providerType,
    providerName,
    title,
    category,
    currency,
    totalPrincipal,
    downPayment,
    totalFee,
    feeMode,
    monthlyRate,
    totalPeriods,
    purchaseDate,
    firstDueDate,
    repaymentDay,
    accountingMode,
    Object.hashAll(reminderLeadDays),
    status,
    note,
    createdAt,
  ]);
}

@immutable
class InstallmentSchedule {
  const InstallmentSchedule({
    required this.id,
    required this.planId,
    required this.periodIndex,
    required this.dueDate,
    required this.principalAmount,
    required this.feeAmount,
    this.status = InstallmentScheduleStatus.pending,
    this.paidDate,
    this.transactionId,
  });

  factory InstallmentSchedule.fromMap(Map<String, Object?> map) {
    return InstallmentSchedule(
      id: map['id'] as String? ?? '',
      planId: map['plan_id'] as String? ?? '',
      periodIndex: (map['period_index'] as num?)?.toInt() ?? 1,
      dueDate: _parseDateOnly(map['due_date'] as String?),
      principalAmount: (map['principal_amount'] as num?)?.toDouble() ?? 0.0,
      feeAmount: (map['fee_amount'] as num?)?.toDouble() ?? 0.0,
      status: InstallmentScheduleStatus.fromKey(map['status'] as String?),
      paidDate: _parseNullableDateOnly(map['paid_date'] as String?),
      transactionId: map['transaction_id'] as String?,
    );
  }

  static String newId() => _newId();

  final String id;
  final String planId;
  final int periodIndex;
  final DateTime dueDate;
  final double principalAmount;
  final double feeAmount;
  final InstallmentScheduleStatus status;
  final DateTime? paidDate;
  final String? transactionId;

  double get totalAmount => _round2(principalAmount + feeAmount);

  bool get isPaid => status == InstallmentScheduleStatus.paid;

  bool get isPending => status == InstallmentScheduleStatus.pending;

  bool get isWaived => status == InstallmentScheduleStatus.waived;

  bool isOverdue(DateTime today) =>
      isPending && _dateOnly(dueDate).isBefore(_dateOnly(today));

  Map<String, Object?> toMap() {
    final paid = paidDate;
    return {
      'id': id,
      'plan_id': planId,
      'period_index': periodIndex,
      'due_date': _dateOnly(dueDate).toIso8601String(),
      'principal_amount': principalAmount,
      'fee_amount': feeAmount,
      'status': status.key,
      'paid_date': paid == null ? null : _dateOnly(paid).toIso8601String(),
      'transaction_id': transactionId,
    };
  }

  InstallmentSchedule copyWith({
    String? id,
    String? planId,
    int? periodIndex,
    DateTime? dueDate,
    double? principalAmount,
    double? feeAmount,
    InstallmentScheduleStatus? status,
    DateTime? paidDate,
    String? transactionId,
  }) => InstallmentSchedule(
    id: id ?? this.id,
    planId: planId ?? this.planId,
    periodIndex: periodIndex ?? this.periodIndex,
    dueDate: dueDate ?? this.dueDate,
    principalAmount: principalAmount ?? this.principalAmount,
    feeAmount: feeAmount ?? this.feeAmount,
    status: status ?? this.status,
    paidDate: paidDate ?? this.paidDate,
    transactionId: transactionId ?? this.transactionId,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InstallmentSchedule &&
          other.id == id &&
          other.planId == planId &&
          other.periodIndex == periodIndex &&
          other.dueDate == dueDate &&
          other.principalAmount == principalAmount &&
          other.feeAmount == feeAmount &&
          other.status == status &&
          other.paidDate == paidDate &&
          other.transactionId == transactionId;

  @override
  int get hashCode => Object.hash(
    id,
    planId,
    periodIndex,
    dueDate,
    principalAmount,
    feeAmount,
    status,
    paidDate,
    transactionId,
  );
}

@immutable
class InstallmentPlanWithSchedules {
  InstallmentPlanWithSchedules({
    required this.plan,
    required List<InstallmentSchedule> schedules,
  }) : schedules = List<InstallmentSchedule>.unmodifiable(
         <InstallmentSchedule>[...schedules]
           ..sort((a, b) => a.periodIndex.compareTo(b.periodIndex)),
       );

  final InstallmentPlan plan;
  final List<InstallmentSchedule> schedules;

  int get paidCount => schedules.where((schedule) => schedule.isPaid).length;

  int get remainingCount =>
      schedules.where((schedule) => schedule.isPending).length;

  double get remainingPrincipal => _round2(
    schedules
        .where((schedule) => schedule.isPending)
        .fold<double>(0, (sum, schedule) => sum + schedule.principalAmount),
  );

  double get remainingFee => _round2(
    schedules
        .where((schedule) => schedule.isPending)
        .fold<double>(0, (sum, schedule) => sum + schedule.feeAmount),
  );

  double get remainingTotal => _round2(remainingPrincipal + remainingFee);

  InstallmentSchedule? get nextPendingSchedule {
    for (final schedule in schedules) {
      if (schedule.isPending) return schedule;
    }
    return null;
  }

  double get progress {
    if (schedules.isEmpty) return 0;
    final completed = schedules.where((schedule) => !schedule.isPending).length;
    return (completed / schedules.length).clamp(0.0, 1.0);
  }

  bool hasOverdue(DateTime today) =>
      schedules.any((schedule) => schedule.isOverdue(today));

  bool isDueSoon(DateTime today, {int withinDays = 7}) {
    if (withinDays < 0) return false;
    final next = nextPendingSchedule;
    if (next == null) return false;
    final start = _dateOnly(today);
    final end = DateTime(start.year, start.month, start.day + withinDays);
    final due = _dateOnly(next.dueDate);
    return !due.isBefore(start) && !due.isAfter(end);
  }
}

@immutable
class InstallmentOverview {
  const InstallmentOverview({
    this.totalRemainingAmount = 0.0,
    this.totalRemainingPrincipal = 0.0,
    this.totalRemainingFee = 0.0,
    this.thisMonthDueAmount = 0.0,
    this.activePlanCount = 0,
    this.overdueCount = 0,
    this.dueSoonCount = 0,
    this.missingRateCount = 0,
  });

  final double totalRemainingAmount;
  final double totalRemainingPrincipal;
  final double totalRemainingFee;
  final double thisMonthDueAmount;
  final int activePlanCount;
  final int overdueCount;
  final int dueSoonCount;
  final int missingRateCount;
}

DateTime advanceMonthClamped(
  DateTime firstDue,
  int monthOffset,
  int repaymentDay,
) {
  if (monthOffset == 0) {
    return DateTime(firstDue.year, firstDue.month, firstDue.day);
  }
  final targetMonth = DateTime(firstDue.year, firstDue.month + monthOffset);
  final daysInMonth = DateTime(targetMonth.year, targetMonth.month + 1, 0).day;
  final day = repaymentDay.clamp(1, daysInMonth);
  return DateTime(targetMonth.year, targetMonth.month, day);
}

double computeTotalFee({
  required double principal,
  required int periods,
  required InstallmentFeeMode feeMode,
  double inputFee = 0.0,
  double monthlyRatePercent = 0.0,
}) {
  switch (feeMode) {
    case InstallmentFeeMode.interestFree:
      return 0;
    case InstallmentFeeMode.perPeriodFee:
      return _round2(inputFee * periods);
    case InstallmentFeeMode.totalFee:
      return _round2(inputFee);
    case InstallmentFeeMode.monthlyRate:
      return _round2(principal * (monthlyRatePercent / 100.0) * periods);
  }
}

double estimateEffectiveApr({
  required double principal,
  required double totalFee,
  required int periods,
}) {
  if (principal <= 0 || totalFee <= 0 || periods <= 0) return 0;
  final payment = (principal + totalFee) / periods;
  var low = 0.0;
  var high = 2.0;
  for (var i = 0; i < 60; i++) {
    final mid = (low + high) / 2;
    var presentValue = 0.0;
    var discount = 1.0;
    for (var k = 1; k <= periods; k++) {
      discount *= 1 + mid;
      presentValue += payment / discount;
    }
    if (presentValue > principal) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return _round2(((low + high) / 2) * 12 * 100);
}

List<InstallmentSchedule> generateInstallmentSchedules({
  required InstallmentPlan plan,
  int initialPaidCount = 0,
}) {
  final periods = plan.totalPeriods;
  if (periods <= 0) return const <InstallmentSchedule>[];

  final principalCents = (plan.totalPrincipal * 100).round();
  final feeCents = (plan.totalFee * 100).round();
  final basePrincipalCents = principalCents ~/ periods;
  final principalRemainderCents = principalCents - basePrincipalCents * periods;
  final baseFeeCents = feeCents ~/ periods;
  final feeRemainderCents = feeCents - baseFeeCents * periods;

  final schedules = <InstallmentSchedule>[];
  for (var periodIndex = 1; periodIndex <= periods; periodIndex++) {
    final dueDate = advanceMonthClamped(
      plan.firstDueDate,
      periodIndex - 1,
      plan.repaymentDay,
    );
    final isPaid = periodIndex <= initialPaidCount;
    final principalCentsForPeriod =
        basePrincipalCents + (periodIndex == 1 ? principalRemainderCents : 0);
    final feeCentsForPeriod =
        baseFeeCents + (periodIndex == 1 ? feeRemainderCents : 0);
    schedules.add(
      InstallmentSchedule(
        id: InstallmentSchedule.newId(),
        planId: plan.id,
        periodIndex: periodIndex,
        dueDate: dueDate,
        principalAmount: principalCentsForPeriod / 100,
        feeAmount: feeCentsForPeriod / 100,
        status: isPaid
            ? InstallmentScheduleStatus.paid
            : InstallmentScheduleStatus.pending,
        paidDate: isPaid ? dueDate : null,
      ),
    );
  }
  return schedules;
}

InstallmentPlanStatus deriveInstallmentPlanStatus(
  List<InstallmentSchedule> schedules,
) {
  if (schedules.any((schedule) => schedule.isPending)) {
    return InstallmentPlanStatus.active;
  }
  if (schedules.any((schedule) => schedule.isWaived)) {
    return InstallmentPlanStatus.settledEarly;
  }
  return InstallmentPlanStatus.completed;
}

InstallmentOverview summarizeInstallments({
  required List<InstallmentPlanWithSchedules> plans,
  required DateTime today,
  required double? Function(double amount, String? currency) toMain,
}) {
  var totalRemainingAmount = 0.0;
  var totalRemainingPrincipal = 0.0;
  var totalRemainingFee = 0.0;
  var thisMonthDueAmount = 0.0;
  var activePlanCount = 0;
  var overdueCount = 0;
  var dueSoonCount = 0;
  var missingRateCount = 0;

  for (final item in plans) {
    final plan = item.plan;
    var missingRate = false;

    if (item.remainingCount > 0) {
      final principal = toMain(item.remainingPrincipal, plan.currency);
      final fee = toMain(item.remainingFee, plan.currency);
      final total = toMain(item.remainingTotal, plan.currency);
      if (principal == null || fee == null || total == null) {
        missingRate = true;
      } else {
        totalRemainingPrincipal += principal;
        totalRemainingFee += fee;
        totalRemainingAmount += total;
      }
    }

    final monthDue = _round2(
      item.schedules
          .where(
            (schedule) =>
                schedule.isPending &&
                schedule.dueDate.year == today.year &&
                schedule.dueDate.month == today.month,
          )
          .fold<double>(0, (sum, schedule) => sum + schedule.totalAmount),
    );
    if (monthDue > 0) {
      final converted = toMain(monthDue, plan.currency);
      if (converted == null) {
        missingRate = true;
      } else {
        thisMonthDueAmount += converted;
      }
    }

    if (missingRate) missingRateCount++;
    if (plan.status == InstallmentPlanStatus.active) activePlanCount++;
    if (item.hasOverdue(today)) overdueCount++;
    if (item.isDueSoon(today)) dueSoonCount++;
  }

  return InstallmentOverview(
    totalRemainingAmount: _round2(totalRemainingAmount),
    totalRemainingPrincipal: _round2(totalRemainingPrincipal),
    totalRemainingFee: _round2(totalRemainingFee),
    thisMonthDueAmount: _round2(thisMonthDueAmount),
    activePlanCount: activePlanCount,
    overdueCount: overdueCount,
    dueSoonCount: dueSoonCount,
    missingRateCount: missingRateCount,
  );
}
