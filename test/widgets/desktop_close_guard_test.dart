import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/providers/app_lock.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/services/desktop_tray_service.dart';
import 'package:cadenza/widgets/app_lock_gate.dart';
import 'package:cadenza/widgets/desktop_close_guard.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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

const MethodChannel _trayChannel = MethodChannel('app.cadenza/desktop_tray');

final List<MethodCall> _channelCalls = <MethodCall>[];

Iterable<MethodCall> _callsTo(String method) =>
    _channelCalls.where((call) => call.method == method);

void _installTrayChannelMock() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_trayChannel, (call) async {
    _channelCalls.add(call);
    return null;
  });
}

void _clearTrayChannelMock() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_trayChannel, null);
}

class _LockedDeviceAuth implements DeviceAuth {
  @override
  Future<bool> isSupported() async => true;

  @override
  Future<bool> authenticate(String reason) async => false;
}

class _LockedSettingsController extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() => const SettingsViewModel(
    theme: ThemeMode.light,
    currency: Currency.usd,
    appLock: true,
  );
}

/// Simulates the native window sending `onCloseRequested` over the tray
/// channel, matching how the real desktop host reports a close attempt.
Future<void> _requestCloseFromTray(WidgetTester tester) async {
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        _trayChannel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('onCloseRequested'),
        ),
        (_) {},
      );
  await tester.pumpAndSettle();
}

Future<GoRouter> _pumpCloseGuard(
  WidgetTester tester, {
  required GlobalKey<NavigatorState> navigatorKey,
  Map<String, Object> initialPrefs = const <String, Object>{},
}) async {
  SharedPreferences.setMockInitialValues(initialPrefs);
  await EasyLocalization.ensureInitialized();

  final router = GoRouter(
    navigatorKey: navigatorKey,
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('HOME_PAGE'))),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('SETTINGS_PAGE'))),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    EasyLocalization(
      supportedLocales: const [Locale('en'), Locale('zh')],
      path: 'assets/translations',
      assetLoader: _MemoryAssetLoader(_zhTranslations),
      fallbackLocale: const Locale('en'),
      startLocale: const Locale('zh'),
      child: ProviderScope(
        child: Builder(
          builder: (appContext) => MaterialApp.router(
            localizationsDelegates: appContext.localizationDelegates,
            supportedLocales: appContext.supportedLocales,
            locale: appContext.locale,
            routerConfig: router,
            builder: (context, child) => DesktopCloseGuard(
              navigatorKey: navigatorKey,
              enableInTests: true,
              child: child!,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

/// Pumps the guard above an [AppLockGate] whose lock is engaged, mirroring
/// the real app layout where the guard wraps the lock gate.
Future<void> _pumpLockedCloseGuard(
  WidgetTester tester, {
  required GlobalKey<NavigatorState> navigatorKey,
}) async {
  SharedPreferences.setMockInitialValues(const <String, Object>{});
  await EasyLocalization.ensureInitialized();

  final router = GoRouter(
    navigatorKey: navigatorKey,
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('HOME_PAGE'))),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsControllerProvider.overrideWith(_LockedSettingsController.new),
        deviceAuthProvider.overrideWithValue(_LockedDeviceAuth()),
      ],
      child: EasyLocalization(
        supportedLocales: const [Locale('en'), Locale('zh')],
        path: 'assets/translations',
        assetLoader: _MemoryAssetLoader(_zhTranslations),
        fallbackLocale: const Locale('en'),
        startLocale: const Locale('zh'),
        child: Builder(
          builder: (appContext) => MaterialApp.router(
            localizationsDelegates: appContext.localizationDelegates,
            supportedLocales: appContext.supportedLocales,
            locale: appContext.locale,
            routerConfig: router,
            builder: (context, child) => DesktopCloseGuard(
              navigatorKey: navigatorKey,
              enableInTests: true,
              child: AppLockGate(child: child!),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _channelCalls.clear();
    // The tray channel only exists on Windows; force it on so the flow runs
    // identically on Linux CI.
    DesktopTrayService.debugForceSupported = true;
    _installTrayChannelMock();
  });

  tearDown(() {
    DesktopTrayService.debugForceSupported = null;
    _clearTrayChannelMock();
  });

  testWidgets('close request after leaving home still shows the close dialog',
      (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final router = await _pumpCloseGuard(tester, navigatorKey: navigatorKey);

    expect(find.text('HOME_PAGE'), findsOneWidget);

    router.go('/settings');
    await tester.pumpAndSettle();
    expect(find.text('SETTINGS_PAGE'), findsOneWidget);
    expect(find.text('HOME_PAGE'), findsNothing);

    await _requestCloseFromTray(tester);

    expect(find.text('关闭窗口'), findsOneWidget);
    expect(find.text('隐藏到托盘'), findsOneWidget);
    expect(find.text('直接退出'), findsOneWidget);
  });

  testWidgets('remembering the tray choice persists it and closes the dialog',
      (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await _pumpCloseGuard(tester, navigatorKey: navigatorKey);

    await _requestCloseFromTray(tester);
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(find.text('记住我的选择（可在设置中修改）'));
    await tester.pump();
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isTrue,
    );

    await tester.tap(find.text('隐藏到托盘'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(desktopCloseBehaviorPrefsKey), 'tray');
    expect(find.text('关闭窗口'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      _callsTo('setCloseBehavior').any((call) => call.arguments == 'tray'),
      isTrue,
    );
    expect(_callsTo('hideToTray'), hasLength(1));
  });

  testWidgets('remembered tray behavior hides to tray without a dialog',
      (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await _pumpCloseGuard(
      tester,
      navigatorKey: navigatorKey,
      initialPrefs: const <String, Object>{
        desktopCloseBehaviorPrefsKey: 'tray',
      },
    );

    expect(
      _callsTo('setCloseBehavior').any((call) => call.arguments == 'tray'),
      isTrue,
    );

    await _requestCloseFromTray(tester);

    expect(find.text('关闭窗口'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(_callsTo('hideToTray'), hasLength(1));
  });

  testWidgets('close dialog renders above the lock screen and stays tappable',
      (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await _pumpLockedCloseGuard(tester, navigatorKey: navigatorKey);

    expect(find.byIcon(Icons.lock_open), findsOneWidget);

    await _requestCloseFromTray(tester);

    expect(find.text('关闭窗口'), findsOneWidget);
    expect(find.text('隐藏到托盘'), findsOneWidget);
    expect(find.byIcon(Icons.lock_open), findsOneWidget);

    await tester.tap(find.text('隐藏到托盘'));
    await tester.pumpAndSettle();

    expect(find.text('关闭窗口'), findsNothing);
    expect(_callsTo('hideToTray'), hasLength(1));
  });

  testWidgets('close requests keep working after a locked dialog is answered',
      (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await _pumpLockedCloseGuard(tester, navigatorKey: navigatorKey);

    await _requestCloseFromTray(tester);
    expect(find.text('关闭窗口'), findsOneWidget);

    await tester.tap(find.text('直接退出'));
    await tester.pumpAndSettle();
    expect(find.text('关闭窗口'), findsNothing);
    expect(_callsTo('exitApp'), hasLength(1));

    await _requestCloseFromTray(tester);
    expect(find.text('关闭窗口'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('关闭窗口'), findsNothing);
    expect(_callsTo('hideToTray'), isEmpty);
    expect(_callsTo('exitApp'), hasLength(1));
  });
}
