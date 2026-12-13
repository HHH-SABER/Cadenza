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
  testWidgets('a slow earlier lookup never overwrites a later one', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    await tester.binding.setSurfaceSize(const Size(1024, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final slow = Completer<String>();
    var calls = 0;
    final service = ExchangeRateService(
      httpGet: (_) {
        calls++;
        // The first lookup (CNY → USD) hangs until the test releases it.
        if (calls == 1) return slow.future;
        return Future.value(jsonEncode({'rates': {'EUR': 0.128}}));
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsControllerProvider.overrideWith(_Settings.new),
          exchangeRateServiceProvider.overrideWithValue(service),
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('en'), Locale('zh')],
          path: 'assets/translations',
          fallbackLocale: const Locale('en'),
          startLocale: const Locale('en'),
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
    await tester.pump();

    // Switch the target currency: this second lookup answers first.
    await tester.tap(find.byType(DropdownButton<Currency>).last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('€ EUR').last);
    await tester.pump();
    await tester.pump();

    expect(find.text('1 CNY = 0.128 EUR'), findsOneWidget);

    // The stale answer arrives last and must not touch the newer result.
    slow.complete(jsonEncode({'rates': {'USD': 0.138, 'EUR': 0.2}}));
    await tester.pump();
    await tester.pump();

    expect(find.text('1 CNY = 0.128 EUR'), findsOneWidget);
    expect(find.textContaining('0.2 EUR'), findsNothing);
  });
}
