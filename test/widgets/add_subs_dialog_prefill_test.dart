import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:subs_tracker/models/brand.dart';
import 'package:subs_tracker/models/settings_view_model.dart';
import 'package:subs_tracker/models/sub_slice.dart';
import 'package:subs_tracker/providers/brands_provider.dart';
import 'package:subs_tracker/providers/settings_controller.dart';
import 'package:subs_tracker/providers/subs_controller.dart';
import 'package:subs_tracker/widgets/add_subs_dialog.dart';

/// Reads the translation files without `rootBundle`: its real I/O never
/// completes in the fake-async zone of every test after the first one.
class SyncAssetLoader extends AssetLoader {
  const SyncAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      jsonDecode(File('$path/${locale.languageCode}.json').readAsStringSync())
          as Map<String, dynamic>;
}

class FakeBrands extends Brands {
  @override
  Future<List<Brand>> build() async => [
    const Brand(
      text: 'ChatGPT Plus',
      defaultCurrency: 'CNY',
      aliases: ['OpenAI'],
      tiers: [
        BrandTier(
          label: 'Plus',
          amount: 20,
          currency: 'USD',
          frequency: 'monthly',
        ),
        BrandTier(
          label: 'Pro',
          amount: 200,
          currency: 'USD',
          frequency: 'yearly',
        ),
      ],
    ),
  ];
}

class FakeSettingsController extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() => const SettingsViewModel(
    theme: ThemeMode.light,
    currency: Currency.cny,
    exchangeRates: {Currency.usd: 7.1},
  );
}

class MockSubsController extends SubsController {
  @override
  Future<List<SubSlice>> build() async => [];

  @override
  void addSlice(SubSlice slice) {
    state = AsyncData([...(state.value ?? []), slice]);
  }
}

void main() {
  Future<MockSubsController> openSheet(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    final mockSubsController = MockSubsController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          brandsProvider.overrideWith(FakeBrands.new),
          settingsControllerProvider.overrideWith(FakeSettingsController.new),
          subsControllerProvider.overrideWith(() => mockSubsController),
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('en'), Locale('tr')],
          path: 'assets/translations',
          fallbackLocale: const Locale('en'),
          startLocale: const Locale('en'),
          assetLoader: const SyncAssetLoader(),
          child: Builder(
            builder: (appContext) => MaterialApp(
              localizationsDelegates: appContext.localizationDelegates,
              supportedLocales: appContext.supportedLocales,
              locale: appContext.locale,
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => const AddSubsDialog(),
                      ),
                      child: const Text('open'),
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
    // In the app the subs list is already loaded before the sheet opens.
    await ProviderScope.containerOf(
      tester.element(find.text('open')),
    ).read(subsControllerProvider.future);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return mockSubsController;
  }

  testWidgets('a reference price chip fills price, currency and cycle', (
    tester,
  ) async {
    final subs = await openSheet(tester);

    await tester.tap(find.text('ChatGPT Plus'));
    await tester.pumpAndSettle();

    final proChip = find.text(r'Pro $200');
    await tester.ensureVisible(proChip);
    await tester.tap(proChip);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final added = subs.state.value!.single;
    expect(added.name, 'ChatGPT Plus');
    expect(added.amount, 200);
    expect(added.currency, Currency.usd);
    expect(added.frequency, Frequency.yearly);
  });

  testWidgets('pasting a bill fills the form', (tester) async {
    final subs = await openSheet(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': '支付宝：您已成功付款 ¥15.00 给 QQ音乐'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final paste = find.text('Paste bill');
    await tester.ensureVisible(paste);
    await tester.tap(paste);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final added = subs.state.value!.single;
    expect(added.name, 'QQ音乐');
    expect(added.amount, 15);
    // CNY is the main currency, so the draft follows it.
    expect(added.currency, isNull);
  });

  testWidgets('a clipboard without an amount leaves the form alone', (
    tester,
  ) async {
    final subs = await openSheet(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': '您的账单已生成，请登录查看'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final paste = find.text('Paste bill');
    await tester.ensureVisible(paste);
    await tester.tap(paste);
    await tester.pumpAndSettle();

    expect(find.text('No amount found in the clipboard text.'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    // The name is still empty, so nothing was added.
    expect(subs.state.value, isEmpty);
  });
}
