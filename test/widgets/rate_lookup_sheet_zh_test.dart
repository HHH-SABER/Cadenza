import 'dart:async';
import 'dart:convert';

import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/providers/exchange_rate_provider.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/services/exchange_rate_service.dart';
import 'package:cadenza/widgets/rate_lookup_sheet.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Settings extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() =>
      const SettingsViewModel(theme: ThemeMode.light, currency: Currency.cny);
}

void main() {
  // One test: easy_localization only loads its assets once per test file.
  testWidgets('Chinese UI shows symbol, code and Chinese name', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsControllerProvider.overrideWith(_Settings.new),
          exchangeRateServiceProvider.overrideWithValue(
            ExchangeRateService(
              httpGet: (_) async => jsonEncode({
                'rates': {'USD': 0.138},
              }),
            ),
          ),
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
              home: const Scaffold(body: RateLookupSheet()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('汇率查询'), findsOneWidget);
    expect(find.text('¥ CNY 人民币'), findsOneWidget);
    expect(find.text(r'$ USD 美元'), findsOneWidget);
    expect(find.text('1 CNY = 0.138 USD'), findsOneWidget);
  });
}
