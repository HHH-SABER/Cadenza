import 'package:cadenza/models/installment_plan.dart';
import 'package:flutter_test/flutter_test.dart';

InstallmentPlan _buildPlan({
  String id = 'plan-1',
  InstallmentKind kind = InstallmentKind.bill,
  InstallmentProviderType providerType = InstallmentProviderType.huabei,
  String providerName = '花呗',
  String title = '测试分期',
  String category = 'shopping',
  String? currency,
  double totalPrincipal = 300.0,
  double downPayment = 0.0,
  double totalFee = 0.0,
  InstallmentFeeMode feeMode = InstallmentFeeMode.totalFee,
  double? monthlyRate,
  int totalPeriods = 3,
  DateTime? purchaseDate,
  DateTime? firstDueDate,
  int repaymentDay = 10,
  InstallmentAccountingMode accountingMode =
      InstallmentAccountingMode.perPeriodFull,
  List<int> reminderLeadDays = const <int>[],
  InstallmentPlanStatus status = InstallmentPlanStatus.active,
  String note = '',
  DateTime? createdAt,
}) {
  final purchasedAt = purchaseDate ?? DateTime(2026, 1, 10);
  return InstallmentPlan(
    id: id,
    kind: kind,
    providerType: providerType,
    providerName: providerName,
    title: title,
    category: category,
    currency: currency,
    totalPrincipal: totalPrincipal,
    downPayment: downPayment,
    totalFee: totalFee,
    feeMode: feeMode,
    monthlyRate: monthlyRate,
    totalPeriods: totalPeriods,
    purchaseDate: purchasedAt,
    firstDueDate: firstDueDate ?? purchasedAt,
    repaymentDay: repaymentDay,
    accountingMode: accountingMode,
    reminderLeadDays: reminderLeadDays,
    status: status,
    note: note,
    createdAt: createdAt ?? DateTime(2026, 1, 10, 9),
  );
}

void main() {
  group('枚举与提醒序列化', () {
    test('枚举 key 往返与默认回退', () {
      for (final value in InstallmentKind.values) {
        expect(InstallmentKind.fromKey(value.key), value);
      }
      for (final value in InstallmentProviderType.values) {
        expect(InstallmentProviderType.fromKey(value.key), value);
      }
      for (final value in InstallmentFeeMode.values) {
        expect(InstallmentFeeMode.fromKey(value.key), value);
      }
      for (final value in InstallmentAccountingMode.values) {
        expect(InstallmentAccountingMode.fromKey(value.key), value);
      }
      for (final value in InstallmentPlanStatus.values) {
        expect(InstallmentPlanStatus.fromKey(value.key), value);
      }
      for (final value in InstallmentScheduleStatus.values) {
        expect(InstallmentScheduleStatus.fromKey(value.key), value);
      }

      expect(InstallmentKind.fromKey(null), InstallmentKind.bill);
      expect(InstallmentKind.fromKey('unknown'), InstallmentKind.bill);
      expect(
        InstallmentProviderType.fromKey(null),
        InstallmentProviderType.custom,
      );
      expect(InstallmentFeeMode.fromKey(null), InstallmentFeeMode.interestFree);
      expect(
        InstallmentAccountingMode.fromKey(null),
        InstallmentAccountingMode.perPeriodFull,
      );
      expect(InstallmentPlanStatus.fromKey(null), InstallmentPlanStatus.active);
      expect(
        InstallmentScheduleStatus.fromKey(null),
        InstallmentScheduleStatus.pending,
      );

      expect(InstallmentProviderType.huabei.colorValue, 0xFF1677FF);
      expect(InstallmentProviderType.huabei.defaultRepaymentDay, 9);
      expect(InstallmentProviderType.baitiao.colorValue, 0xFFE1251B);
      expect(InstallmentProviderType.baitiao.defaultRepaymentDay, 10);
      expect(InstallmentProviderType.creditCard.colorValue, 0xFF7C3AED);
      expect(InstallmentProviderType.creditCard.defaultRepaymentDay, 15);
      expect(InstallmentProviderType.custom.colorValue, 0xFF0D9488);
      expect(InstallmentProviderType.custom.defaultRepaymentDay, 10);
    });

    test('parseReminderLeadDays 过滤非法值、去重并升序', () {
      expect(parseReminderLeadDays(null), isEmpty);
      expect(parseReminderLeadDays(''), isEmpty);
      expect(parseReminderLeadDays('   '), isEmpty);
      expect(parseReminderLeadDays('-1,abc'), isEmpty);
      expect(parseReminderLeadDays('3, 1, 0, 1, -2, abc, 3, , 5'), [
        0,
        1,
        3,
        5,
      ]);
    });

    test('encodeReminderLeadDays 过滤负数、去重并升序', () {
      expect(encodeReminderLeadDays(const <int>[3, -1, 0, 3, 1]), '0,1,3');
      expect(encodeReminderLeadDays(const <int>[]), '');
      expect(encodeReminderLeadDays(const <int>[-3, -1]), '');
    });
  });

  group('advanceMonthClamped', () {
    test('1 月 31 日跨月时按目标月份天数钳制日号', () {
      final jan31 = DateTime(2026, 1, 31);
      expect(advanceMonthClamped(jan31, 0, 15), DateTime(2026, 1, 31));
      expect(advanceMonthClamped(jan31, 1, 31), DateTime(2026, 2, 28));
      expect(advanceMonthClamped(jan31, 2, 31), DateTime(2026, 3, 31));
      expect(advanceMonthClamped(jan31, 3, 31), DateTime(2026, 4, 30));
      expect(advanceMonthClamped(jan31, 1, 0), DateTime(2026, 2));
    });

    test('闰年 2 月落 29 日且跨年计算正确', () {
      expect(
        advanceMonthClamped(DateTime(2024, 1, 31), 1, 31),
        DateTime(2024, 2, 29),
      );
      expect(
        advanceMonthClamped(DateTime(2026, 12, 31), 2, 31),
        DateTime(2027, 2, 28),
      );
    });
  });

  group('费用与年化利率', () {
    test('computeTotalFee 支持四种计费模式', () {
      expect(
        computeTotalFee(
          principal: 12000,
          periods: 12,
          feeMode: InstallmentFeeMode.interestFree,
          inputFee: 120,
        ),
        0.0,
      );
      expect(
        computeTotalFee(
          principal: 12000,
          periods: 12,
          feeMode: InstallmentFeeMode.perPeriodFee,
          inputFee: 72,
        ),
        864.0,
      );
      expect(
        computeTotalFee(
          principal: 12000,
          periods: 12,
          feeMode: InstallmentFeeMode.totalFee,
          inputFee: 863.996,
        ),
        864.0,
      );
      expect(
        computeTotalFee(
          principal: 12000,
          periods: 12,
          feeMode: InstallmentFeeMode.monthlyRate,
          monthlyRatePercent: 0.6,
        ),
        864.0,
      );
    });

    test('estimateEffectiveApr 处理免息、无效输入与等额本息年化', () {
      expect(
        estimateEffectiveApr(principal: 12000, totalFee: 0, periods: 12),
        0.0,
      );
      expect(
        estimateEffectiveApr(principal: 0, totalFee: 864, periods: 12),
        0.0,
      );
      expect(
        estimateEffectiveApr(principal: 12000, totalFee: 864, periods: 0),
        0.0,
      );

      final apr = estimateEffectiveApr(
        principal: 12000,
        totalFee: 864,
        periods: 12,
      );
      expect(apr, inInclusiveRange(13.0, 13.1));
    });
  });

  group('generateInstallmentSchedules', () {
    test('本金与手续费按分拆分，余数进首期且总和精确相等', () {
      final plan = _buildPlan(
        totalPrincipal: 100,
        totalFee: 10,
        purchaseDate: DateTime(2026, 1, 31),
        firstDueDate: DateTime(2026, 1, 31),
        repaymentDay: 31,
      );
      final schedules = generateInstallmentSchedules(plan: plan);

      expect(schedules, hasLength(3));
      expect(schedules.map((s) => s.periodIndex).toList(), [1, 2, 3]);
      expect(schedules[0].principalAmount, 33.34);
      expect(schedules[0].feeAmount, 3.34);
      expect(schedules[0].totalAmount, 36.68);
      for (final schedule in schedules.skip(1)) {
        expect(schedule.principalAmount, 33.33);
        expect(schedule.feeAmount, 3.33);
        expect(schedule.totalAmount, 36.66);
      }

      final principalSum = schedules.fold<double>(
        0,
        (sum, schedule) => sum + schedule.principalAmount,
      );
      final feeSum = schedules.fold<double>(
        0,
        (sum, schedule) => sum + schedule.feeAmount,
      );
      final totalSum = schedules.fold<double>(
        0,
        (sum, schedule) => sum + schedule.totalAmount,
      );
      expect(principalSum, closeTo(100.0, 1e-9));
      expect(feeSum, closeTo(10.0, 1e-9));
      expect(totalSum, closeTo(110.0, 1e-9));

      expect(schedules.map((s) => s.dueDate).toList(), [
        DateTime(2026, 1, 31),
        DateTime(2026, 2, 28),
        DateTime(2026, 3, 31),
      ]);
      for (final schedule in schedules) {
        expect(schedule.planId, plan.id);
        expect(schedule.isPending, isTrue);
        expect(schedule.paidDate, isNull);
        expect(schedule.transactionId, isNull);
      }
    });

    test('initialPaidCount = 3 的存量分期迁移', () {
      final plan = _buildPlan(
        totalPrincipal: 1200,
        totalFee: 72,
        totalPeriods: 12,
        firstDueDate: DateTime(2026, 1, 10),
      );
      final schedules = generateInstallmentSchedules(
        plan: plan,
        initialPaidCount: 3,
      );

      expect(schedules, hasLength(12));
      for (var i = 0; i < 3; i++) {
        final schedule = schedules[i];
        expect(schedule.periodIndex, i + 1);
        expect(schedule.status, InstallmentScheduleStatus.paid);
        expect(schedule.isPaid, isTrue);
        expect(schedule.paidDate, schedule.dueDate);
        expect(schedule.transactionId, isNull);
      }
      for (var i = 3; i < 12; i++) {
        final schedule = schedules[i];
        expect(schedule.periodIndex, i + 1);
        expect(schedule.status, InstallmentScheduleStatus.pending);
        expect(schedule.isPending, isTrue);
        expect(schedule.paidDate, isNull);
        expect(schedule.transactionId, isNull);
      }
    });

    test('deriveInstallmentPlanStatus 推导待还、提前结清与完成状态', () {
      final plan = _buildPlan();
      final allPaid = generateInstallmentSchedules(
        plan: plan,
        initialPaidCount: 3,
      );
      expect(
        deriveInstallmentPlanStatus(allPaid),
        InstallmentPlanStatus.completed,
      );

      final settledEarly = [
        allPaid[0],
        allPaid[1].copyWith(status: InstallmentScheduleStatus.waived),
        allPaid[2],
      ];
      expect(
        deriveInstallmentPlanStatus(settledEarly),
        InstallmentPlanStatus.settledEarly,
      );

      final active = [
        allPaid[0],
        allPaid[1].copyWith(status: InstallmentScheduleStatus.waived),
        allPaid[2].copyWith(status: InstallmentScheduleStatus.pending),
      ];
      expect(deriveInstallmentPlanStatus(active), InstallmentPlanStatus.active);
      expect(
        deriveInstallmentPlanStatus(const <InstallmentSchedule>[]),
        InstallmentPlanStatus.completed,
      );
    });
  });

  group('模型与汇总', () {
    test('InstallmentSchedule 金额、逾期与状态判断', () {
      final due = DateTime(2026, 2, 28);
      final pending = InstallmentSchedule(
        id: 's1',
        planId: 'p1',
        periodIndex: 1,
        dueDate: due,
        principalAmount: 100,
        feeAmount: 5.555,
      );

      expect(pending.totalAmount, 105.56);
      expect(pending.isPending, isTrue);
      expect(pending.isOverdue(DateTime(2026, 2, 28)), isFalse);
      expect(pending.isOverdue(DateTime(2026, 3)), isTrue);

      final paid = pending.copyWith(
        status: InstallmentScheduleStatus.paid,
        paidDate: due,
      );
      expect(paid.isPaid, isTrue);
      expect(paid.isOverdue(DateTime(2026, 3)), isFalse);

      final waived = pending.copyWith(status: InstallmentScheduleStatus.waived);
      expect(waived.isWaived, isTrue);
      expect(waived.isOverdue(DateTime(2026, 3)), isFalse);
    });

    test('InstallmentPlanWithSchedules 排序、待还汇总与临期判断', () {
      final plan = _buildPlan(
        totalPrincipal: 100,
        totalFee: 10,
        purchaseDate: DateTime(2026, 1, 31),
        firstDueDate: DateTime(2026, 1, 31),
        repaymentDay: 31,
      );
      final generated = generateInstallmentSchedules(
        plan: plan,
        initialPaidCount: 1,
      );
      final wrapper = InstallmentPlanWithSchedules(
        plan: plan,
        schedules: generated.reversed.toList(),
      );

      expect(wrapper.schedules.map((s) => s.periodIndex).toList(), [1, 2, 3]);
      expect(wrapper.paidCount, 1);
      expect(wrapper.remainingCount, 2);
      expect(wrapper.remainingPrincipal, 66.66);
      expect(wrapper.remainingFee, 6.66);
      expect(wrapper.remainingTotal, 73.32);
      expect(wrapper.nextPendingSchedule?.periodIndex, 2);
      expect(wrapper.progress, closeTo(1 / 3, 1e-9));
      expect(wrapper.hasOverdue(DateTime(2026, 2, 28)), isFalse);
      expect(wrapper.hasOverdue(DateTime(2026, 3)), isTrue);
      expect(wrapper.isDueSoon(DateTime(2026, 2, 21)), isTrue);
      expect(wrapper.isDueSoon(DateTime(2026, 2, 20)), isFalse);
      expect(wrapper.isDueSoon(DateTime(2026, 2, 25), withinDays: 3), isTrue);
      expect(wrapper.isDueSoon(DateTime(2026, 2, 24), withinDays: 3), isFalse);

      final finished = InstallmentPlanWithSchedules(
        plan: plan,
        schedules: generateInstallmentSchedules(
          plan: plan,
          initialPaidCount: 3,
        ),
      );
      expect(finished.nextPendingSchedule, isNull);
      expect(finished.progress, 1.0);
      expect(finished.isDueSoon(DateTime(2026, 2, 21)), isFalse);
    });

    test('InstallmentPlan fromMap/toMap 往返，含多选提醒与日期归一化', () {
      final original = _buildPlan(
        id: 'plan-42',
        kind: InstallmentKind.purchase,
        providerType: InstallmentProviderType.creditCard,
        providerName: '招商银行',
        title: '手机分期',
        category: 'digital',
        currency: 'CNY',
        totalPrincipal: 5999.99,
        downPayment: 500,
        totalFee: 359.99,
        feeMode: InstallmentFeeMode.perPeriodFee,
        monthlyRate: 0.55,
        totalPeriods: 12,
        purchaseDate: DateTime(2026, 1, 10),
        firstDueDate: DateTime(2026, 2, 10),
        accountingMode: InstallmentAccountingMode.purchaseUpfront,
        reminderLeadDays: const <int>[0, 1, 3],
        status: InstallmentPlanStatus.settledEarly,
        note: '提前结清',
        createdAt: DateTime(2026, 1, 10, 9, 30, 15),
      );
      final map = original.toMap();

      expect(map.keys.toList(), [
        'id',
        'kind',
        'provider_type',
        'provider_name',
        'title',
        'category',
        'currency',
        'total_principal',
        'down_payment',
        'total_fee',
        'fee_mode',
        'monthly_rate',
        'total_periods',
        'purchase_date',
        'first_due_date',
        'repayment_day',
        'accounting_mode',
        'reminder_lead_days',
        'status',
        'note',
        'created_at',
      ]);
      expect(map['reminder_lead_days'], '0,1,3');
      expect(map['purchase_date'], DateTime(2026, 1, 10).toIso8601String());
      expect(map['first_due_date'], DateTime(2026, 2, 10).toIso8601String());
      expect(map['repayment_day'], 10);
      expect(map['created_at'], original.createdAt.toIso8601String());

      final restored = InstallmentPlan.fromMap(map);
      expect(restored, original);
      expect(restored.reminderLeadDays, [0, 1, 3]);
      expect(restored.toMap(), map);

      final emptyReminderPlan = _buildPlan(
        id: 'plan-no-reminder',
        totalPrincipal: 1200,
        totalPeriods: 12,
      );
      final emptyMap = emptyReminderPlan.toMap();
      expect(emptyMap['reminder_lead_days'], '');
      final restoredEmpty = InstallmentPlan.fromMap(emptyMap);
      expect(restoredEmpty, emptyReminderPlan);
      expect(restoredEmpty.reminderLeadDays, isEmpty);

      final timedPlan = _buildPlan(
        purchaseDate: DateTime(2026, 1, 31, 18, 45),
        firstDueDate: DateTime(2026, 2, 10, 8, 30),
        createdAt: DateTime(2026, 1, 31, 18, 45, 12, 345),
      );
      final timedMap = timedPlan.toMap();
      expect(
        timedMap['purchase_date'],
        DateTime(2026, 1, 31).toIso8601String(),
      );
      expect(
        timedMap['first_due_date'],
        DateTime(2026, 2, 10).toIso8601String(),
      );
      expect(timedMap['created_at'], timedPlan.createdAt.toIso8601String());
      final restoredTimed = InstallmentPlan.fromMap(timedMap);
      expect(restoredTimed.purchaseDate, DateTime(2026, 1, 31));
      expect(restoredTimed.firstDueDate, DateTime(2026, 2, 10));
      expect(restoredTimed.createdAt, timedPlan.createdAt);
    });

    test('InstallmentSchedule fromMap/toMap 往返序列化', () {
      final original = InstallmentSchedule(
        id: 'sch-1',
        planId: 'plan-1',
        periodIndex: 2,
        dueDate: DateTime(2026, 2, 28),
        principalAmount: 33.33,
        feeAmount: 3.33,
        status: InstallmentScheduleStatus.paid,
        paidDate: DateTime(2026, 2, 27),
        transactionId: 'tx-1',
      );
      final map = original.toMap();

      expect(map.keys.toList(), [
        'id',
        'plan_id',
        'period_index',
        'due_date',
        'principal_amount',
        'fee_amount',
        'status',
        'paid_date',
        'transaction_id',
      ]);
      expect(map['due_date'], DateTime(2026, 2, 28).toIso8601String());
      expect(map['paid_date'], DateTime(2026, 2, 27).toIso8601String());

      final restored = InstallmentSchedule.fromMap(map);
      expect(restored, original);
      expect(restored.toMap(), map);
    });

    test('summarizeInstallments 汇总本月应还、逾期、临期与缺失汇率', () {
      final today = DateTime(2026, 2, 20);

      final planA = _buildPlan(
        id: 'plan-a',
        currency: 'CNY',
        totalFee: 30,
        firstDueDate: DateTime(2026, 1, 10),
      );
      final planB = _buildPlan(
        id: 'plan-b',
        currency: 'CNY',
        totalPrincipal: 200,
        totalPeriods: 2,
        firstDueDate: DateTime(2026, 2, 25),
        repaymentDay: 25,
      );
      final planC = _buildPlan(
        id: 'plan-c',
        currency: 'USD',
        totalPrincipal: 100,
        totalPeriods: 2,
        firstDueDate: DateTime(2026, 2, 15),
        repaymentDay: 15,
      );
      final planD = _buildPlan(
        id: 'plan-d',
        currency: 'EUR',
        totalPrincipal: 100,
        totalPeriods: 1,
        firstDueDate: DateTime(2026, 4),
        repaymentDay: 1,
      );

      final plans = [
        InstallmentPlanWithSchedules(
          plan: planA,
          schedules: generateInstallmentSchedules(
            plan: planA,
            initialPaidCount: 1,
          ),
        ),
        InstallmentPlanWithSchedules(
          plan: planB,
          schedules: generateInstallmentSchedules(plan: planB),
        ),
        InstallmentPlanWithSchedules(
          plan: planC,
          schedules: generateInstallmentSchedules(plan: planC),
        ),
        InstallmentPlanWithSchedules(
          plan: planD,
          schedules: generateInstallmentSchedules(plan: planD),
        ),
      ];

      double? toMain(double amount, String? currency) {
        if (currency == null || currency == 'CNY') return amount;
        if (currency == 'USD') return amount * 7.0;
        return null;
      }

      final overview = summarizeInstallments(
        plans: plans,
        today: today,
        toMain: toMain,
      );

      expect(overview.totalRemainingPrincipal, closeTo(1100.0, 1e-9));
      expect(overview.totalRemainingFee, closeTo(20.0, 1e-9));
      expect(overview.totalRemainingAmount, closeTo(1120.0, 1e-9));
      expect(overview.thisMonthDueAmount, closeTo(560.0, 1e-9));
      expect(overview.activePlanCount, 4);
      expect(overview.overdueCount, 2);
      expect(overview.dueSoonCount, 1);
      expect(overview.missingRateCount, 1);
    });
  });
}
