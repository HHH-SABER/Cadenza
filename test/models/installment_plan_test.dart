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
  int feeFreePeriods = 0,
  InstallmentFeeMode feeMode = InstallmentFeeMode.totalFee,
  double? monthlyRate,
  int totalPeriods = 3,
  DateTime? purchaseDate,
  DateTime? firstDueDate,
  int repaymentDay = 10,
  int? billingDay,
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
    feeFreePeriods: feeFreePeriods,
    feeMode: feeMode,
    monthlyRate: monthlyRate,
    totalPeriods: totalPeriods,
    purchaseDate: purchasedAt,
    firstDueDate: firstDueDate ?? purchasedAt,
    repaymentDay: repaymentDay,
    billingDay: billingDay,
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
        'fee_free_periods',
        'fee_mode',
        'monthly_rate',
        'total_periods',
        'purchase_date',
        'first_due_date',
        'repayment_day',
        'billing_day',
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
      expect(map['billing_day'], isNull);
      expect(map['fee_free_periods'], 0);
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
        paidAmount: 36.66,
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
        'paid_amount',
        'status',
        'paid_date',
        'transaction_id',
      ]);
      expect(map['due_date'], DateTime(2026, 2, 28).toIso8601String());
      expect(map['paid_date'], DateTime(2026, 2, 27).toIso8601String());
      expect(map['paid_amount'], 36.66);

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
      expect(overview.nextMonthDueAmount, closeTo(560.0, 1e-9));
      expect(overview.activePlanCount, 4);
      expect(overview.overdueCount, 2);
      expect(overview.dueSoonCount, 1);
      expect(overview.missingRateCount, 1);
    });

    test('分期购物（purchase）与账单分期一样计入总览与按月账单', () {
      final today = DateTime(2026, 2, 20);
      final billPlan = _buildPlan(
        id: 'plan-bill',
        totalPrincipal: 300,
        firstDueDate: DateTime(2026, 2, 10),
      );
      final purchasePlan = _buildPlan(
        id: 'plan-purchase',
        kind: InstallmentKind.purchase,
        providerType: InstallmentProviderType.baitiao,
        providerName: '京东白条',
        title: '分期购买手机',
        totalPrincipal: 600,
        totalFee: 30,
        purchaseDate: DateTime(2026, 1, 25),
        firstDueDate: DateTime(2026, 2, 25),
        repaymentDay: 25,
      );
      final plans = [
        InstallmentPlanWithSchedules(
          plan: billPlan,
          schedules: generateInstallmentSchedules(plan: billPlan),
        ),
        InstallmentPlanWithSchedules(
          plan: purchasePlan,
          schedules: generateInstallmentSchedules(plan: purchasePlan),
        ),
      ];

      final overview = summarizeInstallments(
        plans: plans,
        today: today,
        toMain: (amount, _) => amount,
      );
      expect(overview.totalRemainingAmount, closeTo(930.0, 1e-9));
      expect(overview.totalRemainingPrincipal, closeTo(900.0, 1e-9));
      expect(overview.totalRemainingFee, closeTo(30.0, 1e-9));
      expect(overview.thisMonthDueAmount, closeTo(310.0, 1e-9));
      expect(overview.activePlanCount, 2);

      final groups = groupInstallmentsByMonth(
        plans: plans,
        today: today,
        toMain: (amount, _) => amount,
      );
      final feb = groups.firstWhere((g) => g.year == 2026 && g.month == 2);
      expect(feb.entries.length, 2);
      expect(feb.remainingDue, closeTo(310.0, 1e-9));
      expect(
        feb.entries.any((e) => e.plan.kind == InstallmentKind.purchase),
        isTrue,
      );
    });

    test('InstallmentPlan 新增 billingDay 与 feeFreePeriods 的序列化及 copyWith', () {
      final plan = _buildPlan(
        billingDay: 11,
        feeFreePeriods: 2,
      );
      final map = plan.toMap();
      expect(map['billing_day'], 11);
      expect(map['fee_free_periods'], 2);

      final restored = InstallmentPlan.fromMap(map);
      expect(restored, plan);
      expect(restored.billingDay, 11);
      expect(restored.feeFreePeriods, 2);

      final changed = plan.copyWith(billingDay: 25, feeFreePeriods: 3);
      expect(changed.billingDay, 25);
      expect(changed.feeFreePeriods, 3);

      final cleared = changed.copyWith(clearBillingDay: true);
      expect(cleared.billingDay, isNull);
      expect(cleared.feeFreePeriods, 3);

      final kept = changed.copyWith(providerName: '新名称');
      expect(kept.billingDay, 25);
      expect(kept.feeFreePeriods, 3);

      final legacy = Map<String, Object?>.from(map)
        ..remove('billing_day')
        ..remove('fee_free_periods');
      final legacyRestored = InstallmentPlan.fromMap(legacy);
      expect(legacyRestored.billingDay, isNull);
      expect(legacyRestored.feeFreePeriods, 0);
    });

    test('InstallmentSchedule 新增 paidAmount 的序列化往返', () {
      final schedule = InstallmentSchedule(
        id: 'sch-paid',
        planId: 'plan-1',
        periodIndex: 1,
        dueDate: DateTime(2026, 2, 10),
        principalAmount: 100,
        feeAmount: 10,
        paidAmount: 30,
      );
      final map = schedule.toMap();
      expect(map['paid_amount'], 30);
      final restored = InstallmentSchedule.fromMap(map);
      expect(restored, schedule);
      expect(restored.paidAmount, 30);

      final legacy = Map<String, Object?>.from(map)..remove('paid_amount');
      final legacyRestored = InstallmentSchedule.fromMap(legacy);
      expect(legacyRestored.paidAmount, 0.0);
    });
  });

  group('免服务费与逐月不等额账单', () {
    test('feeFreePeriods 使前 N 期免手续费并按剩余收费期数计算总费率', () {
      expect(
        computeTotalFee(
          principal: 12000,
          periods: 12,
          feeMode: InstallmentFeeMode.monthlyRate,
          monthlyRatePercent: 0.6,
          feeFreePeriods: 8,
        ),
        288.0,
      );
      expect(
        computeTotalFee(
          principal: 12000,
          periods: 12,
          feeMode: InstallmentFeeMode.perPeriodFee,
          inputFee: 72,
          feeFreePeriods: 8,
        ),
        288.0,
      );
      expect(
        computeTotalFee(
          principal: 12000,
          periods: 12,
          feeMode: InstallmentFeeMode.totalFee,
          inputFee: 288,
          feeFreePeriods: 8,
        ),
        288.0,
      );
      expect(
        computeTotalFee(
          principal: 12000,
          periods: 12,
          feeMode: InstallmentFeeMode.interestFree,
          inputFee: 120,
          feeFreePeriods: 8,
        ),
        0.0,
      );
      expect(
        computeTotalFee(
          principal: 12000,
          periods: 12,
          feeMode: InstallmentFeeMode.monthlyRate,
          monthlyRatePercent: 0.6,
          feeFreePeriods: 20,
        ),
        0.0,
      );

      final plan = _buildPlan(
        totalPrincipal: 12000,
        totalFee: 288,
        totalPeriods: 12,
        feeFreePeriods: 8,
        firstDueDate: DateTime(2026, 1, 10),
      );
      final schedules = generateInstallmentSchedules(
        plan: plan,
        initialPaidCount: 2,
      );
      expect(schedules, hasLength(12));
      for (var i = 0; i < 8; i++) {
        expect(schedules[i].principalAmount, 1000.0);
        expect(schedules[i].feeAmount, 0.0);
      }
      for (var i = 8; i < 12; i++) {
        expect(schedules[i].feeAmount, 72.0);
      }
      expect(schedules[0].isPaid, isTrue);
      expect(schedules[0].paidAmount, 1000.0);
      expect(schedules[1].isPaid, isTrue);
      expect(schedules[1].paidAmount, 1000.0);
      expect(schedules[2].isPending, isTrue);
      expect(schedules[2].paidAmount, 0.0);
      final feeSum = schedules.fold<double>(
        0,
        (sum, schedule) => sum + schedule.feeAmount,
      );
      expect(feeSum, closeTo(288.0, 1e-9));

      final remainderPlan = _buildPlan(
        totalPrincipal: 100,
        totalFee: 10.01,
        feeFreePeriods: 1,
        firstDueDate: DateTime(2026, 1, 31),
        repaymentDay: 31,
      );
      final remainderSchedules = generateInstallmentSchedules(
        plan: remainderPlan,
      );
      expect(
        remainderSchedules.map((schedule) => schedule.feeAmount).toList(),
        [0.0, 5.01, 5.0],
      );
      final remainderSum = remainderSchedules.fold<double>(
        0,
        (sum, schedule) => sum + schedule.feeAmount,
      );
      expect(remainderSum, closeTo(10.01, 1e-9));
    });

    test('parseCustomPeriodAmounts 支持多分隔符、币种符号与过滤非法值', () {
      const raw = '''
50, 50，50; 50 50\t50
50 50
70，70,70;70 70 70
70 70
110;110,110，110 110
¥123.12元
''';
      final amounts = parseCustomPeriodAmounts(raw);
      expect(amounts, hasLength(22));
      expect(amounts.sublist(0, 8), everyElement(50.0));
      expect(amounts.sublist(8, 16), everyElement(70.0));
      expect(amounts.sublist(16, 21), everyElement(110.0));
      expect(amounts.last, 123.12);
      final sum = amounts.fold<double>(0, (total, value) => total + value);
      expect(sum, closeTo(1633.12, 1e-9));

      expect(parseCustomPeriodAmounts(''), isEmpty);
      expect(parseCustomPeriodAmounts('   \n\t '), isEmpty);
      expect(
        parseCustomPeriodAmounts(r'0, -12, abc, ¥100元, 12.345, NaN, $5'),
        [100.0, 12.35, 5.0],
      );
      expect(
        parseCustomPeriodAmounts('￥50；60，70'),
        [50.0, 60.0, 70.0],
      );
    });

    test('generateCustomSchedules 生成京东白条 22 期阶梯账单并合计 1633.12', () {
      const raw = '''
50, 50，50; 50 50\t50
50 50
70，70,70;70 70 70
70 70
110;110,110，110 110
¥123.12元
''';
      final amounts = parseCustomPeriodAmounts(raw);
      final plan = _buildPlan(
        id: 'baitiao-22',
        providerType: InstallmentProviderType.baitiao,
        providerName: '京东白条',
        totalPrincipal: 1633.12,
        totalFee: 0,
        totalPeriods: 22,
        firstDueDate: DateTime(2026, 1, 22),
        repaymentDay: 22,
      );
      final schedules = generateCustomSchedules(
        plan: plan,
        periodAmounts: amounts,
        initialPaidCount: 2,
      );

      expect(schedules, hasLength(22));
      expect(
        schedules.map((schedule) => schedule.periodIndex).toList(),
        List<int>.generate(22, (index) => index + 1),
      );
      expect(schedules.first.dueDate, DateTime(2026, 1, 22));
      expect(schedules.last.dueDate, DateTime(2027, 10, 22));
      final principalSum = schedules.fold<double>(
        0,
        (total, schedule) => total + schedule.principalAmount,
      );
      expect(principalSum, closeTo(1633.12, 1e-9));

      for (final schedule in schedules) {
        expect(schedule.planId, 'baitiao-22');
        expect(schedule.feeAmount, 0.0);
        expect(schedule.totalAmount, schedule.principalAmount);
      }
      for (var i = 0; i < 2; i++) {
        final schedule = schedules[i];
        expect(schedule.isPaid, isTrue);
        expect(schedule.paidDate, schedule.dueDate);
        expect(schedule.paidAmount, schedule.principalAmount);
        expect(schedule.remainingAmount, 0.0);
      }
      for (var i = 2; i < 22; i++) {
        final schedule = schedules[i];
        expect(schedule.isPending, isTrue);
        expect(schedule.paidDate, isNull);
        expect(schedule.paidAmount, 0.0);
        expect(schedule.remainingAmount, schedule.principalAmount);
      }
    });
  });

  group('部分还款、出账周期与按月分组', () {
    test('paidAmount 部分还款时剩余本息精确守恒', () {
      final base = InstallmentSchedule(
        id: 's1',
        planId: 'p1',
        periodIndex: 1,
        dueDate: DateTime(2026, 12, 10),
        principalAmount: 100,
        feeAmount: 10,
      );
      expect(base.totalAmount, 110.0);
      expect(base.effectivePaidAmount, 0.0);
      expect(base.remainingAmount, 110.0);
      expect(base.remainingPrincipal, 100.0);
      expect(base.remainingFee, 10.0);
      expect(base.isPartiallyPaid, isFalse);

      final partial = base.copyWith(paidAmount: 30);
      expect(partial.effectivePaidAmount, 30.0);
      expect(partial.remainingAmount, 80.0);
      expect(partial.remainingPrincipal, 80.0);
      expect(partial.remainingFee, 0.0);
      expect(partial.isPartiallyPaid, isTrue);
      expect(
        _round2Value(partial.remainingPrincipal + partial.remainingFee),
        partial.remainingAmount,
      );

      final feeOnly = base.copyWith(paidAmount: 6);
      expect(feeOnly.effectivePaidAmount, 6.0);
      expect(feeOnly.remainingAmount, 104.0);
      expect(feeOnly.remainingPrincipal, 100.0);
      expect(feeOnly.remainingFee, 4.0);
      expect(feeOnly.isPartiallyPaid, isTrue);
      expect(
        _round2Value(feeOnly.remainingPrincipal + feeOnly.remainingFee),
        feeOnly.remainingAmount,
      );

      final over = base.copyWith(paidAmount: 150);
      expect(over.effectivePaidAmount, 110.0);
      expect(over.remainingAmount, 0.0);
      expect(over.remainingPrincipal, 0.0);
      expect(over.remainingFee, 0.0);

      final negative = base.copyWith(paidAmount: -5);
      expect(negative.effectivePaidAmount, 0.0);
      expect(negative.remainingAmount, 110.0);
      expect(negative.isPartiallyPaid, isFalse);

      final paidFallback = base.copyWith(
        status: InstallmentScheduleStatus.paid,
        paidDate: base.dueDate,
      );
      expect(paidFallback.effectivePaidAmount, 110.0);
      expect(paidFallback.remainingAmount, 0.0);
      expect(paidFallback.remainingPrincipal, 0.0);
      expect(paidFallback.remainingFee, 0.0);
      expect(paidFallback.isPartiallyPaid, isFalse);

      final paidWithAmount = paidFallback.copyWith(paidAmount: 108);
      expect(paidWithAmount.effectivePaidAmount, 108.0);
      expect(paidWithAmount.remainingAmount, 0.0);

      final waived = base.copyWith(
        status: InstallmentScheduleStatus.waived,
        paidAmount: 30,
      );
      expect(waived.effectivePaidAmount, 0.0);
      expect(waived.remainingAmount, 0.0);
      expect(waived.remainingPrincipal, 0.0);
      expect(waived.remainingFee, 0.0);
      expect(waived.isPartiallyPaid, isFalse);
    });

    test('InstallmentPlanWithSchedules 与 summarizeInstallments 计入部分还款和次月应还', () {
      final today = DateTime(2026, 12, 15);

      final planA = _buildPlan(
        id: 'plan-a',
        currency: 'CNY',
        totalPrincipal: 300,
        totalFee: 30,
        firstDueDate: DateTime(2026, 12, 10),
      );
      final baseSchedulesA = generateInstallmentSchedules(plan: planA);
      final schedulesA = [
        baseSchedulesA[0].copyWith(paidAmount: 40),
        baseSchedulesA[1].copyWith(paidAmount: 4),
        baseSchedulesA[2],
      ];
      final wrapperA = InstallmentPlanWithSchedules(
        plan: planA,
        schedules: schedulesA,
      );
      expect(wrapperA.remainingPrincipal, 270.0);
      expect(wrapperA.remainingFee, 16.0);
      expect(wrapperA.remainingTotal, 286.0);
      expect(
        _round2Value(wrapperA.remainingPrincipal + wrapperA.remainingFee),
        wrapperA.remainingTotal,
      );

      final planB = _buildPlan(
        id: 'plan-b',
        currency: 'CNY',
        totalPrincipal: 200,
        totalFee: 0,
        totalPeriods: 1,
        firstDueDate: DateTime(2027, 1, 20),
        repaymentDay: 20,
      );
      final planC = _buildPlan(
        id: 'plan-c',
        currency: 'USD',
        totalPrincipal: 20,
        totalFee: 0,
        totalPeriods: 1,
        firstDueDate: DateTime(2027, 1, 5),
        repaymentDay: 5,
      );

      double? toMain(double amount, String? currency) {
        if (currency == null || currency == 'CNY') return amount;
        if (currency == 'USD') return amount * 7.0;
        return null;
      }

      final overview = summarizeInstallments(
        plans: [
          wrapperA,
          InstallmentPlanWithSchedules(
            plan: planB,
            schedules: generateInstallmentSchedules(plan: planB),
          ),
          InstallmentPlanWithSchedules(
            plan: planC,
            schedules: generateInstallmentSchedules(plan: planC),
          ),
        ],
        today: today,
        toMain: toMain,
      );

      expect(overview.totalRemainingPrincipal, closeTo(610.0, 1e-9));
      expect(overview.totalRemainingFee, closeTo(16.0, 1e-9));
      expect(overview.totalRemainingAmount, closeTo(626.0, 1e-9));
      expect(overview.thisMonthDueAmount, closeTo(70.0, 1e-9));
      expect(overview.nextMonthDueAmount, closeTo(446.0, 1e-9));
      expect(overview.activePlanCount, 3);
      expect(overview.overdueCount, 1);
      expect(overview.missingRateCount, 0);
    });

    test('billingCycleForSchedule 与三种出账状态判断', () {
      final plan = _buildPlan(
        firstDueDate: DateTime(2026, 12, 21),
        repaymentDay: 21,
        billingDay: 11,
      );
      final schedule = InstallmentSchedule(
        id: 'bill-1',
        planId: plan.id,
        periodIndex: 1,
        dueDate: DateTime(2026, 12, 21),
        principalAmount: 100,
        feeAmount: 0,
      );
      final cycle = billingCycleForSchedule(plan, schedule);
      expect(cycle, isNotNull);
      expect(cycle!.start, DateTime(2026, 11, 12));
      expect(cycle.end, DateTime(2026, 12, 11));

      expect(
        scheduleBillingStatus(plan, schedule, DateTime(2026, 11, 11)),
        ScheduleBillingStatus.unbilled,
      );
      expect(
        scheduleBillingStatus(plan, schedule, DateTime(2026, 11, 12)),
        ScheduleBillingStatus.accumulating,
      );
      expect(
        scheduleBillingStatus(plan, schedule, DateTime(2026, 12, 10, 23, 59)),
        ScheduleBillingStatus.accumulating,
      );
      expect(
        scheduleBillingStatus(plan, schedule, DateTime(2026, 12, 11)),
        ScheduleBillingStatus.billed,
      );
      expect(
        scheduleBillingStatus(plan, schedule, DateTime(2026, 12, 21)),
        ScheduleBillingStatus.billed,
      );

      final crossMonthPlan = _buildPlan(billingDay: 25);
      final crossCycle = billingCycleForSchedule(
        crossMonthPlan,
        schedule.copyWith(dueDate: DateTime(2026, 2, 10)),
      );
      expect(crossCycle!.start, DateTime(2025, 12, 26));
      expect(crossCycle.end, DateTime(2026, 1, 25));

      final monthEndPlan = _buildPlan(billingDay: 31);
      final febCycle = billingCycleForSchedule(
        monthEndPlan,
        schedule.copyWith(dueDate: DateTime(2026, 3, 10)),
      );
      expect(febCycle!.start, DateTime(2026, 2));
      expect(febCycle.end, DateTime(2026, 2, 28));

      final unbilledPlan = _buildPlan();
      expect(billingCycleForSchedule(unbilledPlan, schedule), isNull);
      expect(
        scheduleBillingStatus(unbilledPlan, schedule, DateTime(2026, 12)),
        isNull,
      );
    });

    test('groupInstallmentsByMonth 待还月升序与已结清月降序分组', () {
      final today = DateTime(2026, 12, 17);

      final planA = _buildPlan(
        id: 'plan-a',
        totalPrincipal: 300,
        totalFee: 30,
        firstDueDate: DateTime(2026, 11, 10),
      );
      final generatedA = generateInstallmentSchedules(
        plan: planA,
        initialPaidCount: 1,
      );
      final schedulesA = [
        generatedA[0],
        generatedA[1].copyWith(paidAmount: 30),
        generatedA[2],
      ];

      final planB = _buildPlan(
        id: 'plan-b',
        providerType: InstallmentProviderType.baitiao,
        providerName: '京东白条',
        totalPrincipal: 200,
        totalFee: 0,
        totalPeriods: 2,
        firstDueDate: DateTime(2026, 12, 10),
      );
      final planUsd = _buildPlan(
        id: 'plan-usd',
        currency: 'USD',
        totalPrincipal: 10,
        totalFee: 0,
        totalPeriods: 1,
        firstDueDate: DateTime(2027, 2, 15),
        repaymentDay: 15,
      );
      final planEur = _buildPlan(
        id: 'plan-eur',
        currency: 'EUR',
        totalPrincipal: 50,
        totalFee: 0,
        totalPeriods: 1,
        firstDueDate: DateTime(2027, 2, 5),
        repaymentDay: 5,
      );
      final planWaived = _buildPlan(
        id: 'plan-waived',
        totalPrincipal: 88,
        totalFee: 0,
        totalPeriods: 1,
        firstDueDate: DateTime(2026, 12, 15),
        repaymentDay: 15,
      );
      final planSettled = _buildPlan(
        id: 'plan-settled',
        totalPrincipal: 66,
        totalFee: 0,
        totalPeriods: 1,
        firstDueDate: DateTime(2026, 10, 5),
        repaymentDay: 5,
      );

      double? toMain(double amount, String? currency) {
        if (currency == null || currency == 'CNY') return amount;
        if (currency == 'USD') return amount * 7.0;
        return null;
      }

      final plans = [
        InstallmentPlanWithSchedules(plan: planA, schedules: schedulesA),
        InstallmentPlanWithSchedules(
          plan: planB,
          schedules: generateInstallmentSchedules(plan: planB),
        ),
        InstallmentPlanWithSchedules(
          plan: planUsd,
          schedules: generateInstallmentSchedules(plan: planUsd),
        ),
        InstallmentPlanWithSchedules(
          plan: planEur,
          schedules: generateInstallmentSchedules(plan: planEur),
        ),
        InstallmentPlanWithSchedules(
          plan: planWaived,
          schedules: generateInstallmentSchedules(plan: planWaived)
              .map(
                (schedule) => schedule.copyWith(
                  status: InstallmentScheduleStatus.waived,
                ),
              )
              .toList(),
        ),
        InstallmentPlanWithSchedules(
          plan: planSettled,
          schedules: generateInstallmentSchedules(
            plan: planSettled,
            initialPaidCount: 1,
          ),
        ),
      ];

      final pendingGroups = groupInstallmentsByMonth(
        plans: plans,
        today: today,
        toMain: toMain,
      );
      expect(
        pendingGroups
            .map(
              (group) =>
                  '${group.year}-${group.month.toString().padLeft(2, '0')}',
            )
            .toList(),
        ['2026-12', '2027-01', '2027-02'],
      );

      final december = pendingGroups[0];
      expect(
        december.entries.map((entry) => entry.plan.id).toList(),
        ['plan-b', 'plan-a'],
      );
      expect(december.totalDue, 210.0);
      expect(december.remainingDue, 180.0);
      expect(december.paidTotal, 30.0);
      expect(december.earliestDueDate, DateTime(2026, 12, 10));
      expect(december.hasOverdue, isTrue);
      expect(december.allSettled, isFalse);

      final january = pendingGroups[1];
      expect(
        january.entries.map((entry) => entry.plan.id).toList(),
        ['plan-b', 'plan-a'],
      );
      expect(january.totalDue, 210.0);
      expect(january.remainingDue, 210.0);
      expect(january.paidTotal, 0.0);
      expect(january.earliestDueDate, DateTime(2027, 1, 10));
      expect(january.hasOverdue, isFalse);
      expect(january.allSettled, isFalse);

      final february = pendingGroups[2];
      expect(
        february.entries.map((entry) => entry.plan.id).toList(),
        ['plan-eur', 'plan-usd'],
      );
      expect(february.totalDue, 120.0);
      expect(february.remainingDue, 120.0);
      expect(february.paidTotal, 0.0);
      expect(february.earliestDueDate, DateTime(2027, 2, 5));
      expect(february.hasOverdue, isFalse);
      expect(february.allSettled, isFalse);

      final settledGroups = groupInstallmentsByMonth(
        plans: plans,
        today: today,
        toMain: toMain,
        settledOnly: true,
      );
      expect(
        settledGroups
            .map((group) => '${group.year}-${group.month}')
            .toList(),
        ['2026-11', '2026-10'],
      );
      final november = settledGroups[0];
      expect(november.entries.single.plan.id, 'plan-a');
      expect(november.totalDue, 110.0);
      expect(november.remainingDue, 0.0);
      expect(november.paidTotal, 110.0);
      expect(november.earliestDueDate, DateTime(2026, 11, 10));
      expect(november.hasOverdue, isFalse);
      expect(november.allSettled, isTrue);

      final october = settledGroups[1];
      expect(october.entries.single.plan.id, 'plan-settled');
      expect(october.totalDue, 66.0);
      expect(october.remainingDue, 0.0);
      expect(october.paidTotal, 66.0);
      expect(october.earliestDueDate, DateTime(2026, 10, 5));
      expect(october.hasOverdue, isFalse);
      expect(october.allSettled, isTrue);
    });
  });
}

double _round2Value(double value) => (value * 100 + 1e-9).round() / 100;
