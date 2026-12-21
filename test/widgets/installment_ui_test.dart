import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cadenza/models/daily_transaction.dart';
import 'package:cadenza/models/installment_plan.dart';
import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/models/sub_slice.dart';
import 'package:cadenza/providers/installments_controller.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/providers/subs_controller.dart';
import 'package:cadenza/providers/transactions_controller.dart';
import 'package:cadenza/services/desktop_tray_service.dart';
import 'package:cadenza/services/transactions_db.dart';
import 'package:cadenza/utils/notification_service.dart';
import 'package:cadenza/widgets/installment_detail_sheet.dart';
import 'package:cadenza/widgets/installment_form_sheet.dart';
import 'package:cadenza/widgets/installment_ledger_view.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/fake_notification_service.dart';

class _MemoryAssetLoader extends AssetLoader {
  const _MemoryAssetLoader(this.translations);

  final Map<String, dynamic> translations;

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) =>
      Future<Map<String, dynamic>?>.value(translations);
}

final Map<String, dynamic> _zhTranslations =
    jsonDecode(File('assets/translations/zh.json').readAsStringSync())
        as Map<String, dynamic>;

class _FakeSettingsController extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() => const SettingsViewModel(
    theme: ThemeMode.light,
    currency: Currency.cny,
  );
}

class _TestSubsController extends SubsController {
  @override
  Future<List<SubSlice>> build() async => <SubSlice>[];
}

class _Harness {
  _Harness({
    required this.container,
    required this.db,
    required this.dir,
  });

  final ProviderContainer container;
  final TransactionsDb db;
  final Directory dir;

  InstallmentsController get installmentsController =>
      container.read(installmentsControllerProvider.notifier);

  List<InstallmentPlanWithSchedules> get plans =>
      container.read(installmentsControllerProvider).value ??
      const <InstallmentPlanWithSchedules>[];

  List<DailyTransaction> get transactions =>
      container.read(transactionsControllerProvider).value ??
      const <DailyTransaction>[];

  Future<void> dispose() async {
    container.dispose();
    await db.close();
    await dir.delete(recursive: true);
  }
}

Future<_Harness> _loadHarness() async {
  final dir = await Directory.systemTemp.createTemp('installment-ui');
  final db = TransactionsDb(
    dbPath: p.join(dir.path, 'transactions.db'),
    factory: databaseFactoryFfi,
  );
  await db.open();
  final notifications = FakeNotificationService();
  final container = ProviderContainer(
    overrides: [
      transactionsDbProvider.overrideWith((ref) => db),
      settingsControllerProvider.overrideWith(_FakeSettingsController.new),
      subsControllerProvider.overrideWith(_TestSubsController.new),
      subsStorageProvider.overrideWith(
        (ref) => Storage<String, String>.inMemory(),
      ),
      notificationServiceProvider.overrideWithValue(notifications),
    ],
  );
  await container.read(settingsControllerProvider.future);
  await container.read(transactionsControllerProvider.future);
  await container.read(subsControllerProvider.future);
  await container.read(installmentsControllerProvider.future);
  return _Harness(container: container, db: db, dir: dir);
}

class _FormLauncher extends StatelessWidget {
  const _FormLauncher({required this.initialKind});

  final InstallmentKind initialKind;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Builder(
          builder: (sheetContext) => FilledButton(
            onPressed: () {
              unawaited(
                showInstallmentFormSheet(sheetContext, initialKind: initialKind),
              );
            },
            child: const Text('打开分期表单'),
          ),
        ),
      ),
    );
  }
}

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

Finder _fieldByLabel(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Finder _inDetail(String text) => find.descendant(
  of: find.byType(InstallmentDetailSheet),
  matching: find.text(text),
);

Future<void> _pumpApp(
  WidgetTester tester,
  _Harness h, {
  required Widget home,
  TextScaler? textScaler,
}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.container,
      child: EasyLocalization(
        supportedLocales: const [Locale('en'), Locale('zh')],
        path: 'assets/translations',
        assetLoader: _MemoryAssetLoader(_zhTranslations),
        fallbackLocale: const Locale('en'),
        startLocale: const Locale('zh'),
        child: Builder(
          builder: (appContext) => MaterialApp(
            localizationsDelegates: appContext.localizationDelegates,
            supportedLocales: appContext.supportedLocales,
            locale: appContext.locale,
            builder: (builderContext, child) {
              final scaler = textScaler;
              if (scaler == null) {
                return child!;
              }
              return MediaQuery(
                data: MediaQuery.of(
                  builderContext,
                ).copyWith(textScaler: scaler),
                child: child!,
              );
            },
            home: home,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _confirmDialog(WidgetTester tester) => _tapVisible(
  tester,
  find.descendant(
    of: find.byType(AlertDialog),
    matching: find.text('确定'),
  ),
);

Future<void> _enterField(
  WidgetTester tester,
  String label,
  String text,
) async {
  final field = _fieldByLabel(label);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.enterText(field, text);
  await tester.pump();
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() condition, {
  String? reason,
}) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
    if (condition()) {
      await tester.pumpAndSettle();
      return;
    }
  }
  fail(reason ?? 'Timed out waiting for condition');
}

Future<void> _dismissSnackBars(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    EasyLocalization.logger.enableBuildModes = [];
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'bill installment form saves paid periods, reminders and live preview',
    (tester) async {
      final h = (await tester.runAsync(_loadHarness))!;
      addTearDown(h.dispose);

      await _pumpApp(
        tester,
        h,
        home: const _FormLauncher(initialKind: InstallmentKind.bill),
      );
      await _tapVisible(tester, find.text('打开分期表单'));
      expect(find.byType(InstallmentFormSheet), findsOneWidget);

      await _tapVisible(tester, find.text('花呗'));
      await _enterField(tester, '账单名称', '12月花呗账单');
      await _enterField(tester, '分期本金', '1200');
      await _tapVisible(tester, find.text('6'));
      await _tapVisible(tester, find.byTooltip('+'));
      await _tapVisible(tester, find.byTooltip('+'));
      await _tapVisible(tester, find.text('提前 3 天'));

      expect(find.text('还款计划预览'), findsOneWidget);
      expect(find.text('¥1200.00'), findsOneWidget);
      expect(find.text('¥200.00'), findsOneWidget);
      expect(find.text('免息分期'), findsOneWidget);

      await _tapVisible(tester, find.text('保存'));
      await _waitUntil(
        tester,
        () => h.plans.isNotEmpty,
        reason: 'bill installment plan was not saved',
      );

      final created = h.plans.single;
      expect(created.plan.kind, InstallmentKind.bill);
      expect(created.plan.providerType, InstallmentProviderType.huabei);
      expect(created.plan.providerName, '花呗');
      expect(created.plan.title, '12月花呗账单');
      expect(created.plan.totalPrincipal, 1200);
      expect(created.plan.totalPeriods, 6);
      expect(created.paidCount, 2);
      expect(created.plan.reminderLeadDays, <int>[0, 1, 3]);

      final storedPlan =
          (await tester.runAsync(h.db.getAllInstallmentPlans))!.single;
      expect(storedPlan.id, created.plan.id);
      expect(storedPlan.reminderLeadDays, <int>[0, 1, 3]);
      final storedSchedules =
          (await tester.runAsync(h.db.getAllInstallmentSchedules))!;
      expect(
        storedSchedules.where((schedule) => schedule.isPaid),
        hasLength(2),
      );
    },
  );

  testWidgets(
    'purchase installment form previews apr and records down payment',
    (tester) async {
      final h = (await tester.runAsync(_loadHarness))!;
      addTearDown(h.dispose);

      await _pumpApp(
        tester,
        h,
        home: const _FormLauncher(initialKind: InstallmentKind.purchase),
      );
      await _tapVisible(tester, find.text('打开分期表单'));
      expect(find.byType(InstallmentFormSheet), findsOneWidget);

      await _tapVisible(tester, find.text('京东白条'));
      await _enterField(tester, '商品 / 物品名称', '耳机');
      await _enterField(tester, '商品总价', '3600');
      await _enterField(tester, '首付 / 定金（选填）', '600');

      final downPaymentSwitch = find.widgetWithText(
        SwitchListTile,
        '立即将首付记入购买日日常支出',
      );
      await tester.ensureVisible(downPaymentSwitch);
      await tester.pumpAndSettle();
      if (!tester.widget<SwitchListTile>(downPaymentSwitch).value) {
        await tester.tap(downPaymentSwitch);
        await tester.pumpAndSettle();
      }
      expect(tester.widget<SwitchListTile>(downPaymentSwitch).value, isTrue);

      await _tapVisible(tester, find.widgetWithText(ChoiceChip, '12'));
      await _tapVisible(tester, find.text('每期费率 (%)'));
      await _enterField(tester, '每期费率 (%)', '0.6');

      expect(find.textContaining('折算年化约'), findsOneWidget);
      expect(find.text('免息分期'), findsNothing);
      expect(find.text('¥3000.00'), findsOneWidget);
      expect(find.text('¥216.00'), findsOneWidget);
      expect(find.text('¥268.00'), findsOneWidget);

      await _tapVisible(tester, find.text('保存'));
      await _waitUntil(
        tester,
        () => h.plans.isNotEmpty,
        reason: 'purchase installment plan was not saved',
      );

      final created = h.plans.single;
      expect(created.plan.kind, InstallmentKind.purchase);
      expect(created.plan.providerType, InstallmentProviderType.baitiao);
      expect(created.plan.providerName, '京东白条');
      expect(created.plan.title, '耳机');
      expect(created.plan.totalPrincipal, 3000);
      expect(created.plan.downPayment, 600);
      expect(created.plan.totalPeriods, 12);
      expect(created.plan.feeMode, InstallmentFeeMode.monthlyRate);
      expect(created.plan.monthlyRate, 0.6);
      expect(created.plan.totalFee, closeTo(216, 0.001));

      final linked = h.transactions
          .where((tx) => tx.installmentPlanId == created.plan.id)
          .toList();
      expect(linked, hasLength(1));
      expect(linked.single.amount, 600);
      expect(linked.single.type, TransactionType.expense);
      expect(linked.single.category, 'shopping');

      final storedPlan =
          (await tester.runAsync(h.db.getAllInstallmentPlans))!.single;
      expect(storedPlan.totalPrincipal, 3000);
      expect(storedPlan.downPayment, 600);
      final storedTransactions = (await tester.runAsync(h.db.getAll))!;
      expect(
        storedTransactions
            .where((tx) => tx.installmentPlanId == created.plan.id)
            .single
            .amount,
        600,
      );
    },
  );

  testWidgets(
    'detail sheet marks paid, undoes paid and settles early',
    (tester) async {
      final h = (await tester.runAsync(_loadHarness))!;
      addTearDown(h.dispose);

      final today = _dateOnly(DateTime.now());
      final firstDue = today.add(const Duration(days: 30));
      const planId = 'plan-detail';
      await tester.runAsync(
        () => h.installmentsController.createPlan(
          plan: InstallmentPlan(
            id: planId,
            providerType: InstallmentProviderType.huabei,
            providerName: '花呗',
            title: '手机分期',
            currency: 'cny',
            totalPrincipal: 100,
            totalPeriods: 3,
            purchaseDate: today,
            firstDueDate: firstDue,
            repaymentDay: firstDue.day,
            createdAt: DateTime(2026),
          ),
        ),
      );

      await _pumpApp(
        tester,
        h,
        home: const Scaffold(body: InstallmentLedgerView()),
      );
      await _tapVisible(tester, find.text('手机分期'));
      expect(find.byType(InstallmentDetailSheet), findsOneWidget);
      expect(_inDetail('待还'), findsNWidgets(3));
      expect(h.transactions, isEmpty);

      await _tapVisible(tester, _inDetail('标记已还').first);
      await _waitUntil(
        tester,
        () {
          final plans = h.plans;
          if (plans.isEmpty) return false;
          final item = plans.single;
          return item.schedules.first.status ==
                  InstallmentScheduleStatus.paid &&
              h.transactions.any((tx) => tx.installmentPlanId == planId);
        },
        reason: 'mark paid did not persist schedule and transaction',
      );

      expect(_inDetail('已还'), findsOneWidget);
      expect(_inDetail('待还'), findsNWidgets(2));
      expect(_inDetail('撤销已还'), findsOneWidget);
      final paidTx = h.transactions
          .where((tx) => tx.installmentPlanId == planId)
          .single;
      expect(paidTx.amount, closeTo(33.34, 0.001));
      expect(paidTx.type, TransactionType.expense);

      await _dismissSnackBars(tester);

      await _tapVisible(tester, _inDetail('撤销已还'));
      await _waitUntil(
        tester,
        () {
          final plans = h.plans;
          if (plans.isEmpty) return false;
          final item = plans.single;
          return item.schedules.first.status ==
                  InstallmentScheduleStatus.pending &&
              h.transactions.every((tx) => tx.installmentPlanId != planId);
        },
        reason: 'undo paid did not restore schedule and remove transaction',
      );

      expect(_inDetail('待还'), findsNWidgets(3));
      expect(_inDetail('已还'), findsNothing);
      expect(_inDetail('撤销已还'), findsNothing);
      expect(
        h.transactions.where((tx) => tx.installmentPlanId == planId),
        isEmpty,
      );

      await _dismissSnackBars(tester);

      await _tapVisible(tester, _inDetail('提前结清'));
      expect(find.text('提前结清该分期？'), findsOneWidget);
      await _tapVisible(tester, find.text('确认结清'));
      await _waitUntil(
        tester,
        () {
          final plans = h.plans;
          if (plans.isEmpty) return false;
          return plans.single.plan.status == InstallmentPlanStatus.settledEarly;
        },
        reason: 'early settlement did not update plan status',
      );

      final settled = h.plans.single;
      expect(settled.plan.status, InstallmentPlanStatus.settledEarly);
      expect(
        settled.schedules.where((schedule) => schedule.isWaived),
        hasLength(3),
      );
      expect(settled.remainingCount, 0);
      expect(_inDetail('已提前结清'), findsOneWidget);
      expect(_inDetail('已减免'), findsNWidgets(3));
      expect(_inDetail('提前结清'), findsNothing);
      expect(
        h.transactions
            .where((tx) => tx.installmentPlanId == planId)
            .single
            .amount,
        100,
      );

      await _dismissSnackBars(tester);
    },
  );

  testWidgets(
    'installment widgets have no overflow on 360x640 with 1.3 text scale',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final h = (await tester.runAsync(_loadHarness))!;
      addTearDown(h.dispose);

      final today = _dateOnly(DateTime.now());
      final firstDue = today.add(const Duration(days: 30));
      await tester.runAsync(
        () => h.installmentsController.createPlan(
          plan: InstallmentPlan(
            id: 'plan-narrow',
            providerType: InstallmentProviderType.huabei,
            providerName: '花呗',
            title: '手机分期',
            currency: 'cny',
            totalPrincipal: 300,
            totalPeriods: 3,
            purchaseDate: today,
            firstDueDate: firstDue,
            repaymentDay: firstDue.day,
            reminderLeadDays: const <int>[0, 1, 3],
            createdAt: DateTime(2026),
          ),
        ),
      );

      await _pumpApp(
        tester,
        h,
        home: const Scaffold(body: InstallmentLedgerView()),
        textScaler: const TextScaler.linear(1.3),
      );
      expect(
        tester.takeException(),
        isNull,
        reason: 'InstallmentLedgerView overflowed at 360x640 and 1.3x',
      );
      expect(find.text('手机分期'), findsOneWidget);

      await _pumpApp(
        tester,
        h,
        home: const Scaffold(body: InstallmentFormSheet()),
        textScaler: const TextScaler.linear(1.3),
      );
      expect(
        tester.takeException(),
        isNull,
        reason: 'InstallmentFormSheet overflowed at 360x640 and 1.3x',
      );
      expect(find.byType(InstallmentFormSheet), findsOneWidget);

      await _pumpApp(
        tester,
        h,
        home: const Scaffold(
          body: InstallmentDetailSheet(planId: 'plan-narrow'),
        ),
        textScaler: const TextScaler.linear(1.3),
      );
      expect(
        tester.takeException(),
        isNull,
        reason: 'InstallmentDetailSheet overflowed at 360x640 and 1.3x',
      );
      expect(find.byType(InstallmentDetailSheet), findsOneWidget);
      expect(_inDetail('手机分期'), findsOneWidget);
    },
  );

  testWidgets(
    'custom monthly bill supports batch paste and saves uneven periods',
    (tester) async {
      final h = (await tester.runAsync(_loadHarness))!;
      addTearDown(h.dispose);

      await _pumpApp(
        tester,
        h,
        home: const _FormLauncher(initialKind: InstallmentKind.bill),
      );
      await _tapVisible(tester, find.text('打开分期表单'));
      expect(find.byType(InstallmentFormSheet), findsOneWidget);

      await _tapVisible(tester, find.text('京东白条'));
      await _enterField(tester, '账单名称', '白条总账单');
      await _tapVisible(tester, find.text('逐月自定义（总账单）'));
      await _tapVisible(tester, find.text('批量粘贴'));

      final batchField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(batchField, findsOneWidget);
      await tester.enterText(batchField, '138.83, 138.74, 121.49');
      await tester.pump();
      await _confirmDialog(tester);

      expect(find.textContaining('共 3 期 · 合计'), findsOneWidget);
      expect(find.textContaining('399.06'), findsOneWidget);

      await _tapVisible(tester, find.text('保存'));
      await _waitUntil(
        tester,
        () => h.plans.isNotEmpty,
        reason: 'custom bill installment plan was not saved',
      );

      final created = h.plans.single;
      expect(created.plan.kind, InstallmentKind.bill);
      expect(created.plan.providerType, InstallmentProviderType.baitiao);
      expect(created.plan.providerName, '京东白条');
      expect(created.plan.title, '白条总账单');
      expect(created.plan.totalPrincipal, 399.06);
      expect(created.plan.totalPeriods, 3);
      expect(created.schedules, hasLength(3));
      expect(
        created.schedules
            .map((schedule) => schedule.principalAmount)
            .toList(),
        <double>[138.83, 138.74, 121.49],
      );
    },
  );

  testWidgets(
    'partial payment updates detail sheet and undo clears both payments',
    (tester) async {
      final h = (await tester.runAsync(_loadHarness))!;
      addTearDown(h.dispose);

      final today = _dateOnly(DateTime.now());
      final firstDue = today.add(const Duration(days: 30));
      const planId = 'plan-partial';
      await tester.runAsync(
        () => h.installmentsController.createPlan(
          plan: InstallmentPlan(
            id: planId,
            providerType: InstallmentProviderType.huabei,
            providerName: '花呗',
            title: '两期账单分期',
            currency: 'cny',
            totalPrincipal: 200,
            totalPeriods: 2,
            purchaseDate: today,
            firstDueDate: firstDue,
            repaymentDay: firstDue.day,
            createdAt: DateTime(2026),
          ),
        ),
      );

      await _pumpApp(
        tester,
        h,
        home: const Scaffold(
          body: InstallmentDetailSheet(planId: planId),
        ),
      );
      expect(_inDetail('待还'), findsNWidgets(2));
      expect(h.transactions, isEmpty);

      await _tapVisible(tester, _inDetail('部分还款').first);
      expect(find.byType(AlertDialog), findsOneWidget);
      await _enterField(tester, '部分还款', '40');
      await _confirmDialog(tester);
      await _waitUntil(
        tester,
        () {
          final plans = h.plans;
          if (plans.isEmpty) return false;
          final schedule = plans.single.schedules.first;
          return schedule.isPartiallyPaid &&
              (schedule.effectivePaidAmount - 40).abs() < 0.001 &&
              h.transactions
                      .where((tx) => tx.installmentPlanId == planId)
                      .length ==
                  1;
        },
        reason: 'partial payment did not persist',
      );

      expect(_inDetail('已还 ¥40.00 · 剩余 ¥60.00'), findsOneWidget);
      expect(_inDetail('还清剩余'), findsOneWidget);
      expect(_inDetail('撤销已还'), findsOneWidget);
      expect(
        h.transactions.where((tx) => tx.installmentPlanId == planId),
        hasLength(1),
      );
      await _dismissSnackBars(tester);

      await _tapVisible(tester, _inDetail('还清剩余'));
      await _waitUntil(
        tester,
        () {
          final plans = h.plans;
          if (plans.isEmpty) return false;
          final schedule = plans.single.schedules.first;
          return schedule.isPaid &&
              h.transactions
                      .where((tx) => tx.installmentPlanId == planId)
                      .length ==
                  2;
        },
        reason: 'paying remaining amount did not complete the period',
      );

      expect(
        h.transactions.where((tx) => tx.installmentPlanId == planId),
        hasLength(2),
      );
      expect(_inDetail('已还'), findsOneWidget);
      expect(_inDetail('待还'), findsOneWidget);
      expect(_inDetail('还清剩余'), findsNothing);
      await _dismissSnackBars(tester);

      await _tapVisible(tester, _inDetail('撤销已还'));
      await _waitUntil(
        tester,
        () {
          final plans = h.plans;
          if (plans.isEmpty) return false;
          final schedule = plans.single.schedules.first;
          return schedule.isPending &&
              schedule.paidAmount == 0 &&
              schedule.transactionId == null &&
              h.transactions
                  .where((tx) => tx.installmentPlanId == planId)
                  .isEmpty;
        },
        reason: 'undo did not clear partial payments and linked records',
      );

      expect(_inDetail('待还'), findsNWidgets(2));
      expect(_inDetail('已还'), findsNothing);
      expect(_inDetail('还清剩余'), findsNothing);
      expect(_inDetail('撤销已还'), findsNothing);
      expect(_inDetail('标记已还'), findsNWidgets(2));
      expect(h.transactions, isEmpty);
      await _dismissSnackBars(tester);
    },
  );

  testWidgets(
    'monthly bill view groups cross-year plans without overflow at 360x640',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final h = (await tester.runAsync(_loadHarness))!;
      addTearDown(h.dispose);

      await tester.runAsync(
        () => h.installmentsController.createPlan(
          plan: InstallmentPlan(
            id: 'plan-cross-year',
            providerType: InstallmentProviderType.baitiao,
            providerName: '京东白条',
            title: '白条跨年账单',
            currency: 'cny',
            totalPrincipal: 300,
            totalPeriods: 3,
            purchaseDate: DateTime(2026, 12, 21),
            firstDueDate: DateTime(2026, 12, 21),
            repaymentDay: 21,
            createdAt: DateTime(2026, 12, 21),
          ),
        ),
      );

      await _pumpApp(
        tester,
        h,
        home: const Scaffold(body: InstallmentLedgerView()),
        textScaler: const TextScaler.linear(1.3),
      );
      expect(
        tester.takeException(),
        isNull,
        reason: 'InstallmentLedgerView overflowed at 360x640 and 1.3x',
      );

      await _tapVisible(tester, find.text('按月账单'));
      expect(tester.takeException(), isNull);
      expect(find.text('2026年'), findsOneWidget);
      // DateFormat.MMMM('zh') 渲染为中文月份名：「十二月」「一月」。
      expect(find.text('十二月'), findsOneWidget);

      await _tapVisible(tester, find.text('十二月'));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('第 1/3 期'), findsOneWidget);

      final verticalScrollable = find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );
      await tester.scrollUntilVisible(
        find.text('一月'),
        200,
        scrollable: verticalScrollable,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await _tapVisible(tester, find.text('一月'));
      expect(tester.takeException(), isNull);
      expect(find.text('2027年'), findsOneWidget);
      expect(find.text('一月'), findsOneWidget);
      expect(find.textContaining('第 2/3 期'), findsOneWidget);
    },
  );

  test(
    'desktop close behavior persists and restores across containers',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final initial = await container.read(desktopCloseBehaviorProvider.future);
      expect(initial, DesktopCloseBehavior.ask);

      final controller = container.read(desktopCloseBehaviorProvider.notifier);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(desktopCloseBehaviorPrefsKey), isNull);

      await controller.setBehavior(DesktopCloseBehavior.tray);
      expect(
        container.read(desktopCloseBehaviorProvider).value,
        DesktopCloseBehavior.tray,
      );
      expect(
        prefs.getString(desktopCloseBehaviorPrefsKey),
        DesktopCloseBehavior.tray.key,
      );

      final trayReloaded = ProviderContainer();
      addTearDown(trayReloaded.dispose);
      final trayRestored = await trayReloaded.read(
        desktopCloseBehaviorProvider.future,
      );
      expect(trayRestored, DesktopCloseBehavior.tray);

      await controller.setBehavior(DesktopCloseBehavior.exit);
      expect(
        container.read(desktopCloseBehaviorProvider).value,
        DesktopCloseBehavior.exit,
      );
      expect(
        prefs.getString(desktopCloseBehaviorPrefsKey),
        DesktopCloseBehavior.exit.key,
      );

      final exitReloaded = ProviderContainer();
      addTearDown(exitReloaded.dispose);
      final exitRestored = await exitReloaded.read(
        desktopCloseBehaviorProvider.future,
      );
      expect(exitRestored, DesktopCloseBehavior.exit);
    },
  );
}
