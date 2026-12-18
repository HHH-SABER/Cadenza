import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../layout/root_layout.dart';
import '../providers/settings_controller.dart';
import '../screens/analytics_screen.dart';
import '../screens/app_startup.dart';
import '../screens/calendar_screen.dart';
import '../screens/home_screen.dart';
import '../screens/onboarding_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/sub_detail_screen.dart';
import '../screens/transactions_screen.dart';
import '../screens/wrapped_screen.dart';

part 'router_config.g.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

enum Routes {
  home,
  transactions,
  analytics,
  intro,
  settings,
  calendar,
  subscription,
  wrapped;

  String get name => toString().replaceAll('Routes.', '');
  String get route => '/$name';
}

@riverpod
GoRouter goRouter(Ref ref) {
  // final settingsAsync = ref.watch(settingsControllerProvider);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Routes.home.route,
    routes: [
      ShellRoute(
        builder: (context, state, child) {
          if (state.uri.toString() == Routes.intro.route) {
            return child;
          }
          return RootLayout(child: child);
        },
        routes: [
          GoRoute(
            path: Routes.home.route,
            builder: (context, state) {
              return const AppStartup(child: HomeScreen());
            },
            redirect: (context, state) async {
              final settingsAsync = await ref.read(
                settingsControllerProvider.future,
              );
              if (settingsAsync.isFirstTime ?? false) {
                return Routes.intro.route;
              }
              return null;
            },
          ),
          GoRoute(
            path: Routes.intro.route,
            builder: (context, state) {
              return const OnboardingScreen();
            },
          ),
          GoRoute(
            path: Routes.transactions.route,
            builder: (context, state) {
              return const TransactionsScreen();
            },
          ),
          GoRoute(
            path: Routes.calendar.route,
            builder: (context, state) {
              return const CalendarScreen();
            },
          ),
          GoRoute(
            path: Routes.analytics.route,
            builder: (context, state) {
              return const AnalyticsScreen();
            },
          ),
          GoRoute(
            path: Routes.settings.route,
            builder: (context, state) => const SettingsScreen(),
          ),
        ],
      ),
      GoRoute(
        path: Routes.subscription.route,
        redirect: (context, state) {
          final extra = state.extra;
          if (extra is! String || extra.isEmpty) {
            return Routes.home.route;
          }
          return null;
        },
        builder: (context, state) =>
            SubDetailScreen(id: state.extra! as String),
      ),
      GoRoute(
        path: Routes.wrapped.route,
        builder: (context, state) => const WrappedScreen(),
      ),
    ],
  );
}
