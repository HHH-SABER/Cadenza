import 'dart:async';

import 'package:cadenza/models/brand.dart';
import 'package:cadenza/models/daily_transaction.dart';
import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/models/sub_slice.dart';
import 'package:cadenza/providers/brands_provider.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/providers/subs_controller.dart';
import 'package:cadenza/providers/transactions_controller.dart';
import 'package:cadenza/providers/webdav_sync_provider.dart';
import 'package:cadenza/providers/wrapped_provider.dart';
import 'package:cadenza/screens/analytics_screen.dart';
import 'package:cadenza/screens/calendar_screen.dart';
import 'package:cadenza/screens/home_screen.dart';
import 'package:cadenza/screens/settings_screen.dart';
import 'package:cadenza/screens/transactions_screen.dart';
import 'package:cadenza/services/webdav_sync_service.dart';
import 'package:cadenza/utils/app_theme.dart';
import 'package:cadenza/utils/notification_service.dart';
import 'package:cadenza/widgets/add_subs_dialog.dart';
import 'package:cadenza/widgets/transaction_form_sheet.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_notification_service.dart';

class _FakeSubs extends SubsController {
  @override
  Future<List<SubSlice>> build() async => [
    SubSlice(
      id: 's1',
      name: 'Google Gemini',
      amount: 29.96,
      currency: Currency.cny,
      color: 0xFF1E88E5,
      startDate: DateTime(2026, 12, 13),
    ),
    SubSlice(
      id: 's2',
      name: '百度云盘（年度大会员超长名称测试溢出保护）',
      amount: 19.9,
      currency: Currency.usd,
      color: 0xFFD83434,
      startDate: DateTime(2026, 12, 10),
      status: SubStatus.freeTrial,
      trialEndDate: DateTime(2026, 12, 20),
    ),
  ];
}

class _FakeSettings extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() => const SettingsViewModel(
    theme: ThemeMode.dark,
    currency: Currency.cny,
    exchangeRates: {Currency.usd: 7.25, Currency.try_: 0.21},
    monthlyBudget: 200,
  );
}

class _FakeTransactions extends TransactionsController {
  @override
  FutureOr<List<DailyTransaction>> build() => [
    DailyTransaction(
      id: 't1',
      amount: 38.5,
      type: TransactionType.expense,
      category: 'Food',
      date: DateTime(2026, 12, 13),
      note: '午餐',
      currency: Currency.cny,
    ),
    DailyTransaction(
      id: 't2',
      amount: 100,
      type: TransactionType.income,
      category: 'Salary',
      date: DateTime(2026, 12, 12),
      note: '兼职收入',
      currency: Currency.cny,
    ),
  ];
}

class _FakeBrands extends Brands {
  @override
  Future<List<Brand>> build() async => const [
    Brand(text: 'ChatGPT Plus', defaultCurrency: 'USD', category: 'AI'),
    Brand(text: 'DigitalOcean', defaultCurrency: 'USD', category: 'Cloud'),
    Brand(text: '阿里云 ECS', defaultCurrency: 'CNY', category: 'Cloud'),
  ];
}

class _FakeWebDav extends WebDavConfigController {
  @override
  FutureOr<WebDavConfig> build() => const WebDavConfig();
}

void main() {
  // EasyLocalization only loads asset JSON once per test file.
  testWidgets(
    'core screens and sheets render in zh without overflow across viewports',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'Cadenza',
        packageName: 'app.cadenza',
        version: '2.1.2',
        buildNumber: '81',
        buildSignature: '',
      );
      await EasyLocalization.ensureInitialized();

      final targets = <({String name, Widget widget, bool openMenuCheck})>[
        (name: 'HomeScreen', widget: const HomeScreen(), openMenuCheck: false),
        (
          name: 'TransactionsScreen',
          widget: const TransactionsScreen(),
          openMenuCheck: false,
        ),
        (
          name: 'CalendarScreen',
          widget: const CalendarScreen(),
          openMenuCheck: false,
        ),
        (
          name: 'AnalyticsScreen',
          widget: const AnalyticsScreen(),
          openMenuCheck: false,
        ),
        (
          name: 'SettingsScreen',
          widget: const SettingsScreen(),
          openMenuCheck: false,
        ),
        (
          name: 'AddSubsSheet',
          widget: const Scaffold(body: AddSubsSheet()),
          openMenuCheck: true,
        ),
        (
          name: 'TransactionFormSheet',
          widget: const Scaffold(body: TransactionFormSheet()),
          openMenuCheck: true,
        ),
      ];

      final viewports = <({
        String label,
        Size physical,
        double dpr,
        double textScale,
        ThemeData theme,
      })>[
        (
          label: 'narrow-phone-1.3x-light',
          physical: const Size(1080, 2340),
          dpr: 3,
          textScale: 1.3,
          theme: AppTheme.light,
        ),
        (
          label: 'desktop-1.0x-dark',
          physical: const Size(1280, 800),
          dpr: 1,
          textScale: 1,
          theme: AppTheme.dark,
        ),
      ];

      addTearDown(tester.view.reset);

      final semanticsHandle = tester.ensureSemantics();
      try {
        final captured = <FlutterErrorDetails>[];
        final origOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          captured.add(details);
          origOnError?.call(details);
        };
        addTearDown(() => FlutterError.onError = origOnError);

        for (final vp in viewports) {
          tester.view.physicalSize = vp.physical;
          tester.view.devicePixelRatio = vp.dpr;

          for (final target in targets) {
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  subsControllerProvider.overrideWith(_FakeSubs.new),
                  settingsControllerProvider.overrideWith(_FakeSettings.new),
                  transactionsControllerProvider.overrideWith(
                    _FakeTransactions.new,
                  ),
                  brandsProvider.overrideWith(_FakeBrands.new),
                  webDavConfigControllerProvider.overrideWith(_FakeWebDav.new),
                  notificationServiceProvider.overrideWithValue(
                    FakeNotificationService(),
                  ),
                  wrappedStatsProvider.overrideWithValue(null),
                ],
                child: EasyLocalization(
                  supportedLocales: const [Locale('en'), Locale('zh')],
                  path: 'assets/translations',
                  fallbackLocale: const Locale('en'),
                  startLocale: const Locale('zh'),
                  child: Builder(
                    builder: (appContext) => MediaQuery(
                      data: MediaQuery.of(
                        appContext,
                      ).copyWith(textScaler: TextScaler.linear(vp.textScale)),
                      child: MaterialApp(
                        theme: vp.theme,
                        localizationsDelegates: appContext.localizationDelegates,
                        supportedLocales: appContext.supportedLocales,
                        locale: appContext.locale,
                        home: target.widget,
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final err = tester.takeException();
            if (err != null && captured.isNotEmpty) {
              debugPrint(captured.last.toString());
            }
            expect(
              err,
              isNull,
              reason:
                  '${vp.label} / ${target.name} threw layout exception:\n'
                  '${err is FlutterError ? err.toStringDeep() : err}',
            );

            if (target.openMenuCheck) {
              final currencyBtn = find.text('CNY').first;
              await tester.ensureVisible(currencyBtn);
              await tester.pumpAndSettle();
              await tester.tap(currencyBtn);
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: '${vp.label} / ${target.name} MenuAnchor failed',
              );
              expect(find.text('土耳其里拉'), findsOneWidget);
              // Dismiss the MenuAnchor cleanly.
              await tester.tapAt(const Offset(10, 10));
              await tester.pumpAndSettle();
            }
          }
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );
}
