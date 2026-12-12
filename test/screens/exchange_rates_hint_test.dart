import 'dart:async';

import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/screens/settings_screen.dart';
import 'package:cadenza/utils/notification_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_notification_service.dart';

class _Settings extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() =>
      const SettingsViewModel(theme: ThemeMode.light, currency: Currency.usd);
}

void main() {
  // One test: easy_localization only loads its assets once per test file.
  testWidgets('rate sheet explains auto-fetch when nothing was synced yet', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Cadenza',
      packageName: 'app.cadenza',
      version: '2.1.0',
      buildNumber: '79',
      buildSignature: '',
    );
    await EasyLocalization.ensureInitialized();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsControllerProvider.overrideWith(_Settings.new),
          notificationServiceProvider.overrideWithValue(
            FakeNotificationService(),
          ),
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('en'), Locale('tr'), Locale('zh')],
          path: 'assets/translations',
          fallbackLocale: const Locale('en'),
          startLocale: const Locale('zh'),
          child: Builder(
            builder: (context) => MaterialApp(
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              locale: context.locale,
              home: const SettingsScreen(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('汇率设置'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('汇率设置'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        '尚未同步过实时汇率。可开启下方自动拉取，或点右上角同步；也可以点任一币种手动录入。',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('不会联网'), findsNothing);
  });
}
