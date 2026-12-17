import 'dart:async';

import 'package:cadenza/models/installment_plan.dart';
import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/models/sub_slice.dart';
import 'package:cadenza/providers/installments_controller.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/providers/subs_controller.dart';
import 'package:cadenza/screens/calendar_screen.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';

// Mock SubsController
class MockSubsController extends SubsController {
  @override
  Future<List<SubSlice>> build() async {
    return [
      SubSlice(
        name: 'Netflix',
        amount: 15,
        color: 0xFF000000,
        startDate: DateTime.now(),
      ),
      SubSlice(
        name: 'Paused',
        amount: 5,
        color: 0xFF000000,
        startDate: DateTime.now(),
        status: SubStatus.paused,
      ),
      SubSlice(
        name: 'Cancelled',
        amount: 5,
        color: 0xFF000000,
        startDate: DateTime.now(),
        status: SubStatus.cancelled,
      ),
    ];
  }
}

class FakeSettingsController extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() =>
      const SettingsViewModel(theme: ThemeMode.light, currency: Currency.try_);
}

class FakeInstallmentsController extends InstallmentsController {
  @override
  Future<List<InstallmentPlanWithSchedules>> build() async => const [];
}

void main() {
  testWidgets('CalendarScreen renders and shows events', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subsControllerProvider.overrideWith(MockSubsController.new),
          settingsControllerProvider.overrideWith(FakeSettingsController.new),
          installmentsControllerProvider.overrideWith(
            FakeInstallmentsController.new,
          ),
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('en'), Locale('tr')],
          path: 'assets/translations',
          fallbackLocale: const Locale('en'),
          startLocale: const Locale('tr'),
          child: Builder(
            builder: (context) => MaterialApp(
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              locale: context.locale,
              home: const CalendarScreen(),
            ),
          ),
        ),
      ),
    );

    // Wait for async data
    await tester.pumpAndSettle();

    // Verify Calendar is present
    expect(find.byWidgetPredicate((w) => w is TableCalendar), findsOneWidget);

    // Verify Subscription List shows the item (since it's today)
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('Aylık'), findsOneWidget);

    // Calendar follows the app language.
    final month = DateFormat.yMMMM('tr').format(DateTime.now());
    expect(find.text(month), findsOneWidget);

    // Amount uses the user's currency, not the device default ($).
    expect(find.text('₺15.00'), findsOneWidget);

    // Paused/cancelled subscriptions are not charged, so not on the calendar.
    expect(find.text('Paused'), findsNothing);
    expect(find.text('Cancelled'), findsNothing);
  });
}
