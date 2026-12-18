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

int? _parseBillingDay(Object? raw) {
  if (raw is! num) return null;
  return max(1, min(31, raw.toInt()));
}

double _round2(double value) {
  if (!value.isFinite) return value;
  final scaled = value * 100;
  final adjusted = scaled >= 0
      ? scaled + _roundingEpsilon
      : scaled - _roundingEpsilon;
  return adjusted.round() / 100;
}

double _round2MaxZero(double value) {
  if (value <= 0) return 0;
  return _round2(value);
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
    this.feeFreePeriods = 0,
    this.feeMode = InstallmentFeeMode.interestFree,
    this.monthlyRate,
    required this.totalPeriods,
    required this.purchaseDate,
    required this.firstDueDate,
    required this.repaymentDay,
    this.billingDay,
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
      feeFreePeriods: max(
        0,
        (map['fee_free_periods'] as num?)?.toInt() ?? 0,
      ),
      feeMode: InstallmentFeeMode.fromKey(map['fee_mode'] as String?),
      monthlyRate: (map['monthly_rate'] as num?)?.toDouble(),
      totalPeriods: (map['total_periods'] as num?)?.toInt() ?? 0,
      purchaseDate: _parseDateOnly(map['purchase_date'] as String?),
      firstDueDate: _parseDateOnly(map['first_due_date'] as String?),
      repaymentDay: (map['repayment_day'] as num?)?.toInt() ?? 1,
      billingDay: _parseBillingDay(map['billing_day']),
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
  final int feeFreePeriods;
  final InstallmentFeeMode feeMode;
  final double? monthlyRate;
  final int totalPeriods;
  final DateTime purchaseDate;
  final DateTime firstDueDate;
  final int repaymentDay;
  final int? billingDay;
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
    'fee_free_periods': feeFreePeriods,
    'fee_mode': feeMode.key,
    'monthly_rate': monthlyRate,
    'total_periods': totalPeriods,
    'purchase_date': _dateOnly(purchaseDate).toIso8601String(),
    'first_due_date': _dateOnly(firstDueDate).toIso8601String(),
    'repayment_day': repaymentDay,
    'billing_day': billingDay,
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
    int? feeFreePeriods,
    InstallmentFeeMode? feeMode,
    double? monthlyRate,
    int? totalPeriods,
    DateTime? purchaseDate,
    DateTime? firstDueDate,
    int? repaymentDay,
    int? billingDay,
    bool clearBillingDay = false,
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
    feeFreePeriods: feeFreePeriods ?? this.feeFreePeriods,
    feeMode: feeMode ?? this.feeMode,
    monthlyRate: monthlyRate ?? this.monthlyRate,
    totalPeriods: totalPeriods ?? this.totalPeriods,
    purchaseDate: purchaseDate ?? this.purchaseDate,
    firstDueDate: firstDueDate ?? this.firstDueDate,
    repaymentDay: repaymentDay ?? this.repaymentDay,
    billingDay: clearBillingDay ? null : (billingDay ?? this.billingDay),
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
          other.feeFreePeriods == feeFreePeriods &&
          other.feeMode == feeMode &&
          other.monthlyRate == monthlyRate &&
          other.totalPeriods == totalPeriods &&
          other.purchaseDate == purchaseDate &&
          other.firstDueDate == firstDueDate &&
          other.repaymentDay == repaymentDay &&
          other.billingDay == billingDay &&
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
    feeFreePeriods,
    feeMode,
    monthlyRate,
    totalPeriods,
    purchaseDate,
    firstDueDate,
    repaymentDay,
    billingDay,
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
    this.paidAmount = 0.0,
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
      paidAmount: (map['paid_amount'] as num?)?.toDouble() ?? 0.0,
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
  final double paidAmount;
  final InstallmentScheduleStatus status;
  final DateTime? paidDate;
  final String? transactionId;

  double get totalAmount => _round2(principalAmount + feeAmount);

  double get effectivePaidAmount {
    if (isPaid) {
      return paidAmount > 0 ? _round2(paidAmount) : totalAmount;
    }
    if (isWaived) return 0;
    return _round2(paidAmount.clamp(0, totalAmount));
  }

  double get remainingAmount {
    if (!isPending) return 0;
    return _round2MaxZero(totalAmount - effectivePaidAmount);
  }

  double get remainingFee {
    if (!isPending) return 0;
    final paid = effectivePaidAmount;
    final feePaid = min(feeAmount, paid);
    return _round2MaxZero(feeAmount - feePaid);
  }

  double get remainingPrincipal {
    if (!isPending) return 0;
    return _round2MaxZero(remainingAmount - remainingFee);
  }

  bool get isPaid => status == InstallmentScheduleStatus.paid;

  bool get isPending => status == InstallmentScheduleStatus.pending;

  bool get isWaived => status == InstallmentScheduleStatus.waived;

  bool get isPartiallyPaid => isPending && effectivePaidAmount > 0.0001;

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
      'paid_amount': paidAmount,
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
    double? paidAmount,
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
    paidAmount: paidAmount ?? this.paidAmount,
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
          other.paidAmount == paidAmount &&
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
    paidAmount,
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
        .fold<double>(0, (sum, schedule) => sum + schedule.remainingPrincipal),
  );

  double get remainingFee => _round2(
    schedules
        .where((schedule) => schedule.isPending)
        .fold<double>(0, (sum, schedule) => sum + schedule.remainingFee),
  );

  double get remainingTotal => _round2(
    schedules
        .where((schedule) => schedule.isPending)
        .fold<double>(0, (sum, schedule) => sum + schedule.remainingAmount),
  );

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
    this.nextMonthDueAmount = 0.0,
    this.activePlanCount = 0,
    this.overdueCount = 0,
    this.dueSoonCount = 0,
    this.missingRateCount = 0,
  });

  final double totalRemainingAmount;
  final double totalRemainingPrincipal;
  final double totalRemainingFee;
  final double thisMonthDueAmount;
  final double nextMonthDueAmount;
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
  int feeFreePeriods = 0,
}) {
  final billablePeriods = max(0, periods - feeFreePeriods);
  switch (feeMode) {
    case InstallmentFeeMode.interestFree:
      return 0;
    case InstallmentFeeMode.perPeriodFee:
      return _round2(inputFee * billablePeriods);
    case InstallmentFeeMode.totalFee:
      return _round2(inputFee);
    case InstallmentFeeMode.monthlyRate:
      return _round2(
        principal * (monthlyRatePercent / 100.0) * billablePeriods,
      );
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

  final freePeriods = max(0, min(plan.feeFreePeriods, periods));
  final billablePeriods = periods - freePeriods;
  final baseFeeCents = billablePeriods > 0 ? feeCents ~/ billablePeriods : 0;
  final feeRemainderCents = billablePeriods > 0
      ? feeCents - baseFeeCents * billablePeriods
      : 0;
  final firstChargeablePeriod = freePeriods + 1;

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
    final feeCentsForPeriod = periodIndex <= freePeriods
        ? 0
        : baseFeeCents +
              (periodIndex == firstChargeablePeriod
                  ? feeRemainderCents
                  : 0);
    final principalAmount = principalCentsForPeriod / 100;
    final feeAmount = feeCentsForPeriod / 100;
    schedules.add(
      InstallmentSchedule(
        id: InstallmentSchedule.newId(),
        planId: plan.id,
        periodIndex: periodIndex,
        dueDate: dueDate,
        principalAmount: principalAmount,
        feeAmount: feeAmount,
        paidAmount: isPaid ? _round2(principalAmount + feeAmount) : 0.0,
        status: isPaid
            ? InstallmentScheduleStatus.paid
            : InstallmentScheduleStatus.pending,
        paidDate: isPaid ? dueDate : null,
      ),
    );
  }
  return schedules;
}

List<double> parseCustomPeriodAmounts(String raw) {
  if (raw.trim().isEmpty) return const <double>[];
  final sanitized = raw.replaceAll(RegExp(r'[¥￥$€£元]'), ' ');
  final amounts = <double>[];
  for (final part in sanitized.split(RegExp(r'[\s,，;；]+'))) {
    final value = double.tryParse(part);
    if (value == null || !value.isFinite || value <= 0) continue;
    final rounded = _round2(value);
    if (rounded <= 0) continue;
    amounts.add(rounded);
  }
  return amounts;
}

List<InstallmentSchedule> generateCustomSchedules({
  required InstallmentPlan plan,
  required List<double> periodAmounts,
  int initialPaidCount = 0,
  List<DateTime>? dueDates,
}) {
  final schedules = <InstallmentSchedule>[];
  for (var index = 0; index < periodAmounts.length; index++) {
    final periodIndex = index + 1;
    // Screenshots of a bill can carry due dates that don't follow one
    // repayment day, so an explicit date wins when one is given.
    final dueDate = dueDates != null && index < dueDates.length
        ? _dateOnly(dueDates[index])
        : advanceMonthClamped(plan.firstDueDate, index, plan.repaymentDay);
    final principalAmount = _round2(periodAmounts[index]);
    final isPaid = periodIndex <= initialPaidCount;
    schedules.add(
      InstallmentSchedule(
        id: InstallmentSchedule.newId(),
        planId: plan.id,
        periodIndex: periodIndex,
        dueDate: dueDate,
        principalAmount: principalAmount,
        feeAmount: 0,
        paidAmount: isPaid ? principalAmount : 0.0,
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

enum ScheduleBillingStatus { billed, accumulating, unbilled }

({DateTime start, DateTime end})? billingCycleForSchedule(
  InstallmentPlan plan,
  InstallmentSchedule schedule,
) {
  final billingDay = plan.billingDay;
  if (billingDay == null) return null;
  final due = _dateOnly(schedule.dueDate);
  final daysInDueMonth = DateTime(due.year, due.month + 1, 0).day;
  final clampedInDueMonth = max(1, min(billingDay, daysInDueMonth));

  late final DateTime end;
  if (clampedInDueMonth < due.day) {
    end = DateTime(due.year, due.month, clampedInDueMonth);
  } else {
    final endMonth = DateTime(due.year, due.month - 1);
    final daysInEndMonth = DateTime(endMonth.year, endMonth.month + 1, 0).day;
    final endDay = max(1, min(billingDay, daysInEndMonth));
    end = DateTime(endMonth.year, endMonth.month, endDay);
  }

  final previousMonth = DateTime(end.year, end.month - 1);
  final daysInPreviousMonth = DateTime(
    previousMonth.year,
    previousMonth.month + 1,
    0,
  ).day;
  final previousDay = max(1, min(billingDay, daysInPreviousMonth));
  final start = DateTime(
    previousMonth.year,
    previousMonth.month,
    previousDay + 1,
  );
  return (start: start, end: end);
}

ScheduleBillingStatus? scheduleBillingStatus(
  InstallmentPlan plan,
  InstallmentSchedule schedule,
  DateTime today,
) {
  final cycle = billingCycleForSchedule(plan, schedule);
  if (cycle == null) return null;
  final todayOnly = _dateOnly(today);
  if (!todayOnly.isBefore(cycle.end)) return ScheduleBillingStatus.billed;
  if (!todayOnly.isBefore(cycle.start)) {
    return ScheduleBillingStatus.accumulating;
  }
  return ScheduleBillingStatus.unbilled;
}

@immutable
class MonthlyScheduleEntry {
  const MonthlyScheduleEntry({required this.plan, required this.schedule});

  final InstallmentPlan plan;
  final InstallmentSchedule schedule;
}

@immutable
class MonthlyInstallmentGroup {
  const MonthlyInstallmentGroup({
    required this.year,
    required this.month,
    required this.entries,
    this.totalDue = 0.0,
    this.remainingDue = 0.0,
    this.paidTotal = 0.0,
    required this.earliestDueDate,
    this.hasOverdue = false,
    this.allSettled = false,
  });

  final int year;
  final int month;
  final List<MonthlyScheduleEntry> entries;
  final double totalDue;
  final double remainingDue;
  final double paidTotal;
  final DateTime earliestDueDate;
  final bool hasOverdue;
  final bool allSettled;
}

class _MonthlyBucket {
  _MonthlyBucket(this.year, this.month);

  final int year;
  final int month;
  final List<MonthlyScheduleEntry> entries = <MonthlyScheduleEntry>[];
  double totalDue = 0;
  double remainingDue = 0;
  double paidTotal = 0;
}

List<MonthlyInstallmentGroup> groupInstallmentsByMonth({
  required List<InstallmentPlanWithSchedules> plans,
  required DateTime today,
  required double? Function(double amount, String? currency) toMain,
  bool settledOnly = false,
}) {
  final buckets = <String, _MonthlyBucket>{};
  for (final item in plans) {
    final plan = item.plan;
    for (final schedule in item.schedules) {
      if (schedule.isWaived) continue;
      final due = _dateOnly(schedule.dueDate);
      final key = '${due.year}-${due.month}';
      final bucket = buckets.putIfAbsent(
        key,
        () => _MonthlyBucket(due.year, due.month),
      );
      bucket.entries.add(
        MonthlyScheduleEntry(plan: plan, schedule: schedule),
      );
      bucket.totalDue +=
          toMain(schedule.totalAmount, plan.currency) ?? schedule.totalAmount;
      bucket.remainingDue +=
          toMain(schedule.remainingAmount, plan.currency) ??
          schedule.remainingAmount;
      bucket.paidTotal +=
          toMain(schedule.effectivePaidAmount, plan.currency) ??
          schedule.effectivePaidAmount;
    }
  }

  final todayOnly = _dateOnly(today);
  final groups = <MonthlyInstallmentGroup>[];
  for (final bucket in buckets.values) {
    bucket.entries.sort((a, b) {
      final dueCompare = a.schedule.dueDate.compareTo(b.schedule.dueDate);
      if (dueCompare != 0) return dueCompare;
      final providerCompare = a.plan.providerName.compareTo(
        b.plan.providerName,
      );
      if (providerCompare != 0) return providerCompare;
      return a.schedule.periodIndex.compareTo(b.schedule.periodIndex);
    });

    final totalDue = _round2(bucket.totalDue);
    final remainingDue = _round2(bucket.remainingDue);
    final paidTotal = _round2(bucket.paidTotal);
    var earliestDueDate = _dateOnly(bucket.entries.first.schedule.dueDate);
    var hasOverdue = false;
    var allSettled = remainingDue <= 0.0001;
    for (final entry in bucket.entries) {
      final due = _dateOnly(entry.schedule.dueDate);
      if (due.isBefore(earliestDueDate)) {
        earliestDueDate = due;
      }
      if (entry.schedule.isOverdue(todayOnly)) hasOverdue = true;
      if (entry.schedule.isPending &&
          entry.schedule.remainingAmount > 0.0001) {
        allSettled = false;
      }
    }

    final group = MonthlyInstallmentGroup(
      year: bucket.year,
      month: bucket.month,
      entries: List<MonthlyScheduleEntry>.unmodifiable(bucket.entries),
      totalDue: totalDue,
      remainingDue: remainingDue,
      paidTotal: paidTotal,
      earliestDueDate: earliestDueDate,
      hasOverdue: hasOverdue,
      allSettled: allSettled && remainingDue <= 0.0001,
    );
    if (settledOnly) {
      if (group.allSettled) groups.add(group);
    } else if (group.remainingDue > 0.0001) {
      groups.add(group);
    }
  }

  groups.sort((a, b) {
    final yearCompare = settledOnly
        ? b.year.compareTo(a.year)
        : a.year.compareTo(b.year);
    if (yearCompare != 0) return yearCompare;
    return settledOnly
        ? b.month.compareTo(a.month)
        : a.month.compareTo(b.month);
  });
  return groups;
}

InstallmentOverview summarizeInstallments({
  required List<InstallmentPlanWithSchedules> plans,
  required DateTime today,
  required double? Function(double amount, String? currency) toMain,
}) {
  final nextMonth = DateTime(today.year, today.month + 1);
  var totalRemainingAmount = 0.0;
  var totalRemainingPrincipal = 0.0;
  var totalRemainingFee = 0.0;
  var thisMonthDueAmount = 0.0;
  var nextMonthDueAmount = 0.0;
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
          .fold<double>(0, (sum, schedule) => sum + schedule.remainingAmount),
    );
    if (monthDue > 0) {
      final converted = toMain(monthDue, plan.currency);
      if (converted == null) {
        missingRate = true;
      } else {
        thisMonthDueAmount += converted;
      }
    }

    final nextMonthDue = _round2(
      item.schedules
          .where(
            (schedule) =>
                schedule.isPending &&
                schedule.dueDate.year == nextMonth.year &&
                schedule.dueDate.month == nextMonth.month,
          )
          .fold<double>(0, (sum, schedule) => sum + schedule.remainingAmount),
    );
    if (nextMonthDue > 0) {
      final converted = toMain(nextMonthDue, plan.currency);
      if (converted == null) {
        missingRate = true;
      } else {
        nextMonthDueAmount += converted;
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
    nextMonthDueAmount: _round2(nextMonthDueAmount),
    activePlanCount: activePlanCount,
    overdueCount: overdueCount,
    dueSoonCount: dueSoonCount,
    missingRateCount: missingRateCount,
  );
}
