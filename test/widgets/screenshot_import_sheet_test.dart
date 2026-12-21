import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cadenza/models/installment_plan.dart';
import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/models/sub_slice.dart';
import 'package:cadenza/providers/installments_controller.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/providers/subs_controller.dart';
import 'package:cadenza/providers/transactions_controller.dart';
import 'package:cadenza/services/ocr_service.dart';
import 'package:cadenza/services/transactions_db.dart';
import 'package:cadenza/utils/notification_service.dart';
import 'package:cadenza/widgets/screenshot_import_sheet.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:file_selector/file_selector.dart';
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

class _FakeOcr implements OcrService {
  _FakeOcr(this.lines);

  final List<String> lines;

  @override
  bool get isSupported => true;

  @override
  Future<List<String>> recognizeLines(String imagePath) async => lines;
}

class _DelayedOcr implements OcrService {
  _DelayedOcr(this.completer);

  final Completer<List<String>> completer;

  @override
  bool get isSupported => true;

  @override
  Future<List<String>> recognizeLines(String imagePath) => completer.future;
}

class _UnsupportedOcr implements OcrService {
  const _UnsupportedOcr();

  @override
  bool get isSupported => false;

  @override
  Future<List<String>> recognizeLines(String imagePath) async =>
      const <String>[];
}

class _Harness {
  _Harness({required this.container, required this.db, required this.dir});

  final ProviderContainer container;
  final TransactionsDb db;
  final Directory dir;

  List<InstallmentPlanWithSchedules> get plans =>
      container.read(installmentsControllerProvider).value ??
      const <InstallmentPlanWithSchedules>[];

  Future<void> dispose() async {
    container.dispose();
    await db.close();
    await dir.delete(recursive: true);
  }
}

Future<_Harness> _loadHarness() async {
  final dir = await Directory.systemTemp.createTemp('screenshot-import');
  final db = TransactionsDb(
    dbPath: p.join(dir.path, 'transactions.db'),
    factory: databaseFactoryFfi,
  );
  await db.open();
  final container = ProviderContainer(
    overrides: [
      transactionsDbProvider.overrideWith((ref) => db),
      settingsControllerProvider.overrideWith(_FakeSettingsController.new),
      subsControllerProvider.overrideWith(_TestSubsController.new),
      subsStorageProvider.overrideWith(
        (ref) => Storage<String, String>.inMemory(),
      ),
      notificationServiceProvider.overrideWithValue(FakeNotificationService()),
    ],
  );
  await container.read(settingsControllerProvider.future);
  await container.read(transactionsControllerProvider.future);
  await container.read(subsControllerProvider.future);
  await container.read(installmentsControllerProvider.future);
  return _Harness(container: container, db: db, dir: dir);
}

Future<void> _pumpSheet(
  WidgetTester tester,
  ProviderContainer container, {
  required OcrService ocr,
  ScreenshotFilePicker? pickFiles,
}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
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
            home: Scaffold(
              body: ScreenshotImportSheet(ocr: ocr, pickFiles: pickFiles),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Pumps while letting real I/O (the SQLite isolate) make progress.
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    EasyLocalization.logger.enableBuildModes = [];
  });

  testWidgets('reads a screenshot and creates the installment bill', (
    tester,
  ) async {
    final h = (await tester.runAsync(_loadHarness))!;
    addTearDown(h.dispose);

    final lines = File('test/fixtures/ocr_baitiao_lines.txt').readAsLinesSync();
    await _pumpSheet(
      tester,
      h.container,
      ocr: _FakeOcr(lines),
      pickFiles: () async => [
        XFile('C:/tmp/Screenshot_20261217_155259_com_jd_jrapp_WebActiv.jpg'),
      ],
    );

    expect(find.text('选择截图'), findsOneWidget);
    await tester.tap(find.text('选择截图'));
    await _waitUntil(
      tester,
      () => find.text('创建分期账单').evaluate().isNotEmpty,
      reason: 'The review screen never appeared',
    );

    // The review screen shows the recognized total and the screenshot total.
    expect(find.textContaining('1633.12'), findsWidgets);

    await tester.tap(find.text('创建分期账单'));
    await _waitUntil(
      tester,
      () => h.plans.isNotEmpty,
      reason: 'The plan was never created',
    );

    final created = h.plans.single;
    expect(created.plan.providerType, InstallmentProviderType.baitiao);
    expect(created.plan.providerName, '京东白条');
    expect(created.plan.totalPeriods, 22);
    expect(created.schedules, hasLength(22));
    expect(created.schedules.first.dueDate, DateTime(2026, 12, 21));
    expect(created.schedules.first.principalAmount, 138.83);
    expect(created.schedules.last.dueDate, DateTime(2028, 9, 21));
    expect(created.remainingTotal, closeTo(1633.12, 0.01));
  });

  testWidgets('explains itself when the platform cannot read screenshots', (
    tester,
  ) async {
    final h = (await tester.runAsync(_loadHarness))!;
    addTearDown(h.dispose);

    await _pumpSheet(tester, h.container, ocr: const _UnsupportedOcr());

    expect(find.textContaining('暂不支持'), findsOneWidget);
    expect(find.text('选择截图'), findsNothing);
  });

  testWidgets('rejects invalid or empty amounts instead of keeping stale ones', (
    tester,
  ) async {
    final h = (await tester.runAsync(_loadHarness))!;
    addTearDown(h.dispose);

    final lines = File('test/fixtures/ocr_baitiao_lines.txt').readAsLinesSync();
    await _pumpSheet(
      tester,
      h.container,
      ocr: _FakeOcr(lines),
      pickFiles: () async => [
        XFile('C:/tmp/Screenshot_20261217_155259_com_jd_jrapp_WebActiv.jpg'),
      ],
    );

    await tester.tap(find.text('选择截图'));
    await _waitUntil(
      tester,
      () => find.text('创建分期账单').evaluate().isNotEmpty,
      reason: 'The review screen never appeared',
    );

    final amountField = find.widgetWithText(TextField, '138.83');
    expect(amountField, findsOneWidget);

    // Clearing the amount updates the running total immediately.
    await tester.enterText(amountField, '');
    await tester.pump();
    expect(find.widgetWithText(TextField, '138.83'), findsNothing);
    expect(find.textContaining('1494.29'), findsOneWidget);

    // A zero amount is equally invalid.
    await tester.enterText(
      find.widgetWithText(TextField, '138.74').first,
      '0',
    );
    await tester.pump();

    await tester.tap(find.text('创建分期账单'));
    await tester.pump();

    expect(find.textContaining('没有识别到任何一期'), findsOneWidget);
    expect(h.plans, isEmpty);
  });

  testWidgets('blocks back navigation while recognizing and survives unmount', (
    tester,
  ) async {
    final h = (await tester.runAsync(_loadHarness))!;
    addTearDown(h.dispose);

    final completer = Completer<List<String>>();
    final lines = File('test/fixtures/ocr_baitiao_lines.txt').readAsLinesSync();
    await _pumpSheet(
      tester,
      h.container,
      ocr: _DelayedOcr(completer),
      pickFiles: () async => [
        XFile('C:/tmp/Screenshot_20261217_155259_com_jd_jrapp_WebActiv.jpg'),
      ],
    );

    await tester.tap(find.text('选择截图'));
    await tester.pump();

    final popScopeFinder = find.byType(PopScope);
    expect(popScopeFinder, findsOneWidget);
    expect(tester.widget<PopScope>(popScopeFinder).canPop, isFalse);

    // Unmount the sheet while the OCR future is still pending.
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: h.container,
        child: const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
      ),
    );

    // Completing after unmount must not touch the disposed state.
    completer.complete(lines);
    await tester.pump();
  });
}
