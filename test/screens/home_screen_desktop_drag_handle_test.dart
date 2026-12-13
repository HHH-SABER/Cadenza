import 'dart:async';

import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/models/sub_slice.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/providers/subs_controller.dart';
import 'package:cadenza/providers/wrapped_provider.dart';
import 'package:cadenza/screens/home_screen.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Subs extends SubsController {
  @override
  Future<List<SubSlice>> build() async => [
    SubSlice(
      id: 'jpy-sub',
      name: 'Sakura',
      amount: 720,
      currency: Currency.jpy,
      color: 0xFF000000,
      startDate: DateTime(2026),
    ),
  ];
}

class _Settings extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() => const SettingsViewModel(
    theme: ThemeMode.dark,
    currency: Currency.cny,
    exchangeRates: {Currency.jpy: 0.0416},
  );
}

void main() {
  // One test: easy_localization only loads its assets once per test file.
  testWidgets(
    'desktop drag handle stays inline without overlapping dual-currency prices',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      await tester.binding.setSurfaceSize(const Size(420, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues({});
      await EasyLocalization.ensureInitialized();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subsControllerProvider.overrideWith(_Subs.new),
            settingsControllerProvider.overrideWith(_Settings.new),
            wrappedStatsProvider.overrideWithValue(null),
          ],
          child: EasyLocalization(
            supportedLocales: const [Locale('en'), Locale('zh')],
            path: 'assets/translations',
            fallbackLocale: const Locale('en'),
            startLocale: const Locale('zh'),
            child: Builder(
              builder: (context) => MaterialApp(
                localizationsDelegates: context.localizationDelegates,
                supportedLocales: context.supportedLocales,
                locale: context.locale,
                home: const HomeScreen(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final handleFinder = find.byIcon(Icons.drag_handle);
      final primaryFinder = find.text('¥29.95/月');
      final secondaryFinder = find.text('JP¥720.00/月');

      expect(handleFinder, findsOneWidget);
      expect(primaryFinder, findsOneWidget);
      expect(secondaryFinder, findsOneWidget);

      final handleRect = tester.getRect(handleFinder);
      final primaryRect = tester.getRect(primaryFinder);
      final secondaryRect = tester.getRect(secondaryFinder);

      expect(handleRect.overlaps(primaryRect), isFalse);
      expect(handleRect.overlaps(secondaryRect), isFalse);
      expect(handleRect.left, greaterThanOrEqualTo(primaryRect.right));
      expect(handleRect.left, greaterThanOrEqualTo(secondaryRect.right));
    },
  );
}
