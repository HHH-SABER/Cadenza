import 'dart:convert';
import 'dart:io';

import 'package:cadenza/widgets/cadenza_date_picker.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

const ValueKey<String> _yearPillKey =
    ValueKey<String>('cadenza_date_picker_year_pill');
const ValueKey<String> _monthPillKey =
    ValueKey<String>('cadenza_date_picker_month_pill');

/// Keeps the future returned by [showCadenzaDatePicker] so a test can await the
/// dialog result once the route has been popped.
class _PickerProbe {
  Future<DateTime?>? pending;
}

class _PickerHarness extends StatelessWidget {
  const _PickerHarness({required this.probe, required this.initialDate});

  final _PickerProbe probe;
  final DateTime initialDate;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Builder(
          builder: (dialogContext) => FilledButton(
            onPressed: () {
              probe.pending = showCadenzaDatePicker(
                context: dialogContext,
                initialDate: initialDate,
              );
            },
            child: const Text('OPEN_PICKER'),
          ),
        ),
      ),
    );
  }
}

Future<void> _pumpPicker(
  WidgetTester tester, {
  required _PickerProbe probe,
  required DateTime initialDate,
  TextScaler? textScaler,
}) async {
  await tester.pumpWidget(
    EasyLocalization(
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
              data: MediaQuery.of(builderContext).copyWith(textScaler: scaler),
              child: child!,
            );
          },
          home: _PickerHarness(probe: probe, initialDate: initialDate),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('OPEN_PICKER'));
  await tester.pumpAndSettle();
}

Future<void> _tapPill(WidgetTester tester, ValueKey<String> key) async {
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

void _useDesktopViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    EasyLocalization.logger.enableBuildModes = [];
  });

  testWidgets('day view exposes year and month pills and returns the tapped day',
      (tester) async {
    _useDesktopViewport(tester);

    final probe = _PickerProbe();
    await _pumpPicker(tester, probe: probe, initialDate: DateTime(2026, 12, 10));

    expect(find.byKey(_yearPillKey), findsOneWidget);
    expect(find.byKey(_monthPillKey), findsOneWidget);
    expect(find.text('2026年'), findsOneWidget);
    expect(find.text('12月'), findsOneWidget);

    await tester.tap(find.text('20'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    expect(await probe.pending, DateTime(2026, 12, 20));

    await tester.tap(find.text('OPEN_PICKER'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(await probe.pending, isNull);
  });

  testWidgets('month grid shows all twelve months and clamps the day',
      (tester) async {
    _useDesktopViewport(tester);

    final probe = _PickerProbe();
    await _pumpPicker(tester, probe: probe, initialDate: DateTime(2026, 1, 31));

    await _tapPill(tester, _monthPillKey);

    for (var month = 1; month <= 12; month++) {
      expect(find.text('$month月'), findsWidgets);
    }

    await tester.tap(find.text('2月'));
    await tester.pumpAndSettle();

    expect(find.byKey(_yearPillKey), findsOneWidget);
    expect(find.textContaining('2026年2月28日'), findsOneWidget);

    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    expect(await probe.pending, DateTime(2026, 2, 28));
  });

  testWidgets('year grid scrolls to 2025 and clamps the leap day to months',
      (tester) async {
    _useDesktopViewport(tester);

    final probe = _PickerProbe();
    await _pumpPicker(tester, probe: probe, initialDate: DateTime(2024, 2, 29));

    await _tapPill(tester, _yearPillKey);

    // Year cells render the bare year; only the pill carries the 年 suffix.
    final yearCell = find.text('2025');
    await tester.scrollUntilVisible(
      yearCell,
      120,
      scrollable: find.descendant(
        of: find.byType(GridView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(yearCell);
    await tester.pumpAndSettle();

    // Selecting a year moves on to the month grid.
    expect(find.byKey(_yearPillKey), findsOneWidget);
    expect(find.text('1月'), findsOneWidget);

    await tester.tap(find.text('3月'));
    await tester.pumpAndSettle();

    expect(find.textContaining('2025年3月28日'), findsOneWidget);

    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    expect(await probe.pending, DateTime(2025, 3, 28));
  });

  testWidgets('today button selects the current date', (tester) async {
    _useDesktopViewport(tester);

    final probe = _PickerProbe();
    await _pumpPicker(tester, probe: probe, initialDate: DateTime(2022, 5, 10));

    await tester.tap(find.text('今天'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    expect(await probe.pending, DateTime(now.year, now.month, now.day));
  });

  testWidgets('narrow screen with enlarged text switches views without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final probe = _PickerProbe();
    await _pumpPicker(
      tester,
      probe: probe,
      initialDate: DateTime(2026, 12, 20),
      textScaler: const TextScaler.linear(1.3),
    );

    // Day view, then the month grid, then the year grid.
    expect(tester.takeException(), isNull);
    await _tapPill(tester, _monthPillKey);
    expect(tester.takeException(), isNull);
    await _tapPill(tester, _yearPillKey);
    expect(tester.takeException(), isNull);
  });
}
