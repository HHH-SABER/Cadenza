import 'dart:async';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/desktop_tray_service.dart';

/// Initializes the desktop tray and handles close requests at the app root so
/// they keep working after the home route has been left.
class DesktopCloseGuard extends ConsumerStatefulWidget {
  const DesktopCloseGuard({
    super.key,
    required this.navigatorKey,
    required this.child,
    @visibleForTesting this.enableInTests = false,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  /// Allows exercising the tray and close flow in widget tests.
  @visibleForTesting
  final bool enableInTests;

  @override
  ConsumerState<DesktopCloseGuard> createState() => _DesktopCloseGuardState();
}

class _DesktopCloseGuardState extends ConsumerState<DesktopCloseGuard> {
  bool _trayInitialized = false;
  bool _closeDialogOpen = false;
  Locale? _trayLocale;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initDesktopTray();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_trayInitialized) return;
    final locale = _readLocale();
    if (locale == _trayLocale) return;
    _trayLocale = locale;
    _syncTrayLabels();
  }

  @override
  Widget build(BuildContext context) => widget.child;

  void _initDesktopTray() {
    if (_trayInitialized || !mounted) return;
    final tray = DesktopTrayService.instance;
    if (!tray.isSupported) return;
    if (!widget.enableInTests &&
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    _trayInitialized = true;
    _trayLocale = _readLocale();
    tray.init(onCloseRequested: _onCloseRequested);
    unawaited(ref.read(desktopCloseBehaviorProvider.future));
    _syncTrayLabels();
  }

  Locale? _readLocale() {
    final localization = EasyLocalization.of(context);
    if (localization != null) return localization.locale;
    return Localizations.maybeLocaleOf(context);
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

  void _onCloseRequested() {
    unawaited(handleCloseRequest());
  }

  /// Runs the close flow; a native close request calls into this method.
  ///
  /// Falls back to exiting when the navigator is unavailable so the close
  /// button never becomes unresponsive.
  @visibleForTesting
  Future<void> handleCloseRequest() async {
    if (_closeDialogOpen) return;
    _closeDialogOpen = true;
    try {
      final behavior =
          ref.read(desktopCloseBehaviorProvider).value ??
          DesktopCloseBehavior.ask;
      if (behavior == DesktopCloseBehavior.tray) {
        await DesktopTrayService.instance.hideToTray();
        return;
      }
      if (behavior == DesktopCloseBehavior.exit) {
        await DesktopTrayService.instance.exitApp();
        return;
      }
      final dialogContext = widget.navigatorKey.currentContext;
      if (dialogContext == null || !dialogContext.mounted) {
        await DesktopTrayService.instance.exitApp();
        return;
      }
      var remember = false;
      final choice = await showDialog<_CloseChoice>(
        context: dialogContext,
        builder: (routeContext) => StatefulBuilder(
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
                onPressed: () => Navigator.of(routeContext).pop(),
                child: Text('dialogs.cancel'.tr()),
              ),
              TextButton(
                onPressed: () =>
                    Navigator.of(routeContext).pop(_CloseChoice.exit),
                child: Text('desktop_tray.action_exit'.tr()),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.of(routeContext).pop(_CloseChoice.tray),
                child: Text('desktop_tray.action_tray'.tr()),
              ),
            ],
          ),
        ),
      );
      if (choice == null) return;
      final behaviorToSave = choice == _CloseChoice.tray
          ? DesktopCloseBehavior.tray
          : DesktopCloseBehavior.exit;
      if (remember) {
        await ref
            .read(desktopCloseBehaviorProvider.notifier)
            .setBehavior(behaviorToSave);
      }
      if (choice == _CloseChoice.tray) {
        await DesktopTrayService.instance.hideToTray();
      } else {
        await DesktopTrayService.instance.exitApp();
      }
    } finally {
      _closeDialogOpen = false;
    }
  }
}

enum _CloseChoice { exit, tray }
