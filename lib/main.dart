import 'dart:io';
import 'dart:ui';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'config/router_config.dart';
import 'providers/settings_controller.dart';
import 'providers/theme_provider.dart';
import 'utils/app_name.dart';
import 'utils/notification_service.dart';
import 'utils/support_data_recovery.dart';
import 'widgets/app_lock_gate.dart';
import 'widgets/desktop_close_guard.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final supportDir = await getApplicationSupportDirectory();
    if (Platform.isWindows) {
      try {
        await recoverSupportFiles(currentRoot: supportDir);
      } catch (e) {
        debugPrint('Support data recovery skipped: $e');
      }
    }
    final dbDir = Directory(p.join(supportDir.path, databaseFolder));
    if (!dbDir.existsSync()) {
      dbDir.createSync(recursive: true);
    }
    await databaseFactory.setDatabasesPath(dbDir.path);
  }
  await EasyLocalization.ensureInitialized();
  await LocalNotificationService.instance.init();
  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
    await HomeWidget.setAppGroupId('group.app.cadenza');
  }

  runApp(
    ProviderScope(
      child: EasyLocalization(
        supportedLocales: const [Locale('en'), Locale('tr'), Locale('zh')],
        path: 'assets/translations',
        fallbackLocale: const Locale('en'),
        child: const MyApp(),
      ),
    ),
  );
}

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode =
        ref.watch(
          settingsControllerProvider.select((value) => value.value?.theme),
        ) ??
        ThemeMode.system;
    //TODO: Merge light and dark theme providers into a single provider that returns both themes as a tuple or a class
    final light = ref.watch(lightThemeProvider);
    final dark = ref.watch(darkThemeProvider);
    final router = ref.watch(goRouterProvider);

    return MaterialApp.router(
      routerConfig: router,
      title: appName,
      scrollBehavior: const _AppScrollBehavior(),
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
      locale: context.locale,
      theme: light,
      darkTheme: dark,
      themeMode: themeMode,
      builder: (context, child) => DesktopCloseGuard(
        navigatorKey: rootNavigatorKey,
        child: AppLockGate(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}
