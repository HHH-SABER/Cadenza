import 'dart:async';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/money.dart';
import '../providers/exchange_rate_provider.dart';
import '../providers/installments_controller.dart';
import '../providers/settings_controller.dart';
import '../providers/subs_controller.dart';
import '../providers/wrapped_provider.dart';
import '../services/live_activity_service.dart';
import '../services/update_service.dart';
import '../widgets/update_dialog.dart';

class AppStartup extends ConsumerStatefulWidget {
  const AppStartup({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends ConsumerState<AppStartup>
    with WidgetsBindingObserver {
  bool _liveActivityStarted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The Wrapped season/year depends on the date; refresh it after a long pause.
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(clockNowProvider);
      unawaited(
        ref.read(subsControllerProvider.notifier).sweepDesktopReminders(),
      );
      unawaited(_syncInstallmentReminders());
    }
  }

  /// Refreshes installment reminders alongside the subscription hooks: loads
  /// the plans first so scheduling and the desktop sweep see current data.
  Future<void> _syncInstallmentReminders() async {
    final notifier = ref.read(installmentsControllerProvider.notifier);
    try {
      await ref.read(installmentsControllerProvider.future);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    unawaited(notifier.scheduleNotifications());
    unawaited(notifier.sweepDesktopReminders());
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(settingsControllerProvider);
    // Imported or restored subscriptions can use currencies that have no rate
    // yet; fetch them so those subscriptions convert without any manual step.
    ref.listen(subsControllerProvider, (previous, next) {
      final settings = ref.read(settingsControllerProvider).value;
      if (settings == null || !settings.autoFetchExchangeRates) return;
      next.whenData((subs) {
        if (subs.any((s) => !settings.hasRate(settings.currencyOf(s)))) {
          unawaited(ref.read(exchangeRateSyncProvider.notifier).refresh());
        }
      });
    });
    return settingsAsync.when(
      data: (settings) {
        if (!_liveActivityStarted) {
          _liveActivityStarted = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (settings.autoFetchExchangeRates) {
              unawaited(ref.read(exchangeRateSyncProvider.notifier).refresh());
            }
            final subsAsync = ref.read(subsControllerProvider);
            subsAsync.whenData((subs) {
              unawaited(
                LiveActivityService.instance.startIfDueToday(
                  subs,
                  (s) => settings.currencyOf(s).symbol,
                ),
              );
              unawaited(
                ref
                    .read(subsControllerProvider.notifier)
                    .sweepDesktopReminders(),
              );
            });
            unawaited(_syncInstallmentReminders());
            // Silent update check on first frame; skipped on web and in
            // tests so existing tests never hit the network.
            if (!kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST')) {
              unawaited(_checkUpdateSilently());
            }
          });
        }
        return widget.child;
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stackTrace) =>
          Center(child: Text('common.error_generic'.tr())),
    );
  }

  /// One-shot silent check at startup; shows the dialog only when a newer
  /// release exists and the user hasn't skipped that tag. Best-effort: any
  /// failure (e.g. no network) is swallowed.
  Future<void> _checkUpdateSilently() async {
    try {
      final service = ref.read(updateServiceProvider);
      final result = await service.checkForUpdate();
      if (!mounted || !result.hasUpdate) return;
      if (await service.isTagSkipped(result.latestRelease.tagName)) return;
      if (!mounted) return;
      await showUpdateCheckDialog(
        context,
        initialResult: result,
        allowSkipVersion: true,
      );
    } catch (_) {
      // Silent check must never surface errors during startup.
    }
  }
}
