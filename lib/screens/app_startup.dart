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
import '../services/desktop_tray_service.dart';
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
  bool _trayInitialized = false;
  bool _closeDialogOpen = false;
  Locale? _trayLocale;

  bool get _desktopTrayEnabled =>
      DesktopTrayService.instance.isSupported &&
      !kIsWeb &&
      !Platform.environment.containsKey('FLUTTER_TEST');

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

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (_trayInitialized && mounted) {
      _syncTrayLabels();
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
    if (_desktopTrayEnabled) {
      ref.watch(desktopCloseBehaviorProvider);
      final locale = context.locale;
      if (!_trayInitialized) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _initDesktopTray(locale);
        });
      } else if (locale != _trayLocale) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _syncTrayLabelsIfLocaleChanged(locale);
        });
      }
    }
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

  void _initDesktopTray(Locale locale) {
    if (_trayInitialized || !mounted) return;
    _trayInitialized = true;
    _trayLocale = locale;
    DesktopTrayService.instance.init(onCloseRequested: _onCloseRequested);
    unawaited(ref.read(desktopCloseBehaviorProvider.future));
    _syncTrayLabels();
  }

  void _syncTrayLabelsIfLocaleChanged(Locale locale) {
    if (!mounted || !_trayInitialized || locale == _trayLocale) return;
    _trayLocale = locale;
    _syncTrayLabels();
  }

  void _syncTrayLabels() {
    unawaited(
      DesktopTrayService.instance.syncLabels(
        tooltip: 'app.name'.tr(),
        openLabel: 'desktop_tray.menu_open'.tr(),
        exitLabel: 'desktop_tray.menu_exit'.tr(),
      ),
    );
  }

  Future<void> _onCloseRequested() async {
    if (_closeDialogOpen || !mounted) return;
    _closeDialogOpen = true;
    try {
      final behavior =
          ref.read(desktopCloseBehaviorProvider).value ??
          DesktopCloseBehavior.ask;
      if (behavior == DesktopCloseBehavior.tray) {
        unawaited(DesktopTrayService.instance.hideToTray());
        return;
      }
      if (behavior == DesktopCloseBehavior.exit) {
        unawaited(DesktopTrayService.instance.exitApp());
        return;
      }
      var remember = false;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text('desktop_tray.close_dialog_title'.tr()),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('desktop_tray.close_dialog_body'.tr()),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: remember,
                  onChanged: (value) =>
                      setState(() => remember = value ?? false),
                  title: Text('desktop_tray.remember_choice'.tr()),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text('dialogs.cancel'.tr()),
              ),
              TextButton(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  if (remember) {
                    await ref
                        .read(desktopCloseBehaviorProvider.notifier)
                        .setBehavior(DesktopCloseBehavior.exit);
                  }
                  await DesktopTrayService.instance.exitApp();
                },
                child: Text('desktop_tray.action_exit'.tr()),
              ),
              FilledButton(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  if (remember) {
                    await ref
                        .read(desktopCloseBehaviorProvider.notifier)
                        .setBehavior(DesktopCloseBehavior.tray);
                  }
                  await DesktopTrayService.instance.hideToTray();
                },
                child: Text('desktop_tray.action_tray'.tr()),
              ),
            ],
          ),
        ),
      );
    } finally {
      _closeDialogOpen = false;
    }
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
