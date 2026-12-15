import 'dart:async';

import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/providers/theme_provider.dart';
import 'package:cadenza/utils/app_theme.dart';
import 'package:cadenza/widgets/currency_dropdown.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeSettingsController extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() =>
      const SettingsViewModel(theme: ThemeMode.light, currency: Currency.usd);
}

void main() {
  testWidgets(
    'MenuAnchor three-column currency panel aligns to trailing edge and selects',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({});
      await EasyLocalization.ensureInitialized();

      Currency? picked;
      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('en'), Locale('zh')],
          path: 'assets/translations',
          fallbackLocale: const Locale('en'),
          startLocale: const Locale('zh'),
          child: Builder(
            builder: (appContext) => MediaQuery(
              data: MediaQuery.of(
                appContext,
              ).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: MaterialApp(
                theme: AppTheme.dark,
                localizationsDelegates: appContext.localizationDelegates,
                supportedLocales: appContext.supportedLocales,
                locale: appContext.locale,
                home: Scaffold(
                  body: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: TextFormField(
                        decoration: InputDecoration(
                          labelText: '价格',
                          suffixIcon: CurrencyDropdown(
                            value: Currency.usd,
                            onChanged: (c) => picked = c,
                          ),
                          suffixIconConstraints: const BoxConstraints(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('USD'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Three-column labels render cleanly on a single line without wrapping.
      for (final label in ['₺', 'TRY', '土耳其里拉', '澳大利亚元']) {
        final finder = find.text(label);
        expect(finder, findsWidgets, reason: label);
        expect(tester.getSize(finder.last).height, lessThan(36), reason: label);
      }

      // Panel stays within viewport bounds and has comfortable width.
      final itemFinder = find
          .ancestor(
            of: find.text('土耳其里拉'),
            matching: find.byType(MenuItemButton),
          )
          .first;
      final itemRect = tester.getRect(itemFinder);
      expect(itemRect.width, greaterThanOrEqualTo(200));
      expect(itemRect.right, lessThanOrEqualTo(360));

      // Current selection displays the check icon.
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      await tester.ensureVisible(find.text('人民币'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('人民币'));
      await tester.pumpAndSettle();
      expect(picked, Currency.cny);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Windows themes disable alignedDropdown and use unified font', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    expect(appFontFamily, 'Microsoft YaHei UI');
    expect(appFontFamilyFallback, const ['Segoe UI', 'Microsoft YaHei']);

    final container = ProviderContainer(
      overrides: [settingsControllerProvider.overrideWith(FakeSettingsController.new)],
    );
    addTearDown(container.dispose);

    final light = container.read(lightThemeProvider);
    final dark = container.read(darkThemeProvider);

    for (final theme in [light, dark]) {
      expect(theme.buttonTheme.alignedDropdown, isFalse);
      expect(theme.textTheme.bodyMedium?.fontFamily, 'Microsoft YaHei UI');
      expect(theme.textTheme.labelLarge?.fontFamily, 'Microsoft YaHei UI');
      expect(
        theme.textTheme.bodyMedium?.fontFamilyFallback,
        contains('Segoe UI'),
      );
      expect(
        theme.textTheme.labelLarge?.fontFamilyFallback,
        contains('Segoe UI'),
      );
    }
  });
}
