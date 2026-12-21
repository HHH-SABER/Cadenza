import 'dart:async';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_lock.dart';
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
  Completer<_CloseChoice?>? _lockedDialogCompleter;
  bool _lockedRemember = false;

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
  void dispose() {
    if (_trayInitialized) {
      DesktopTrayService.instance.clearCloseHandler();
    }
    final completer = _lockedDialogCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete(null);
    }
    _lockedDialogCompleter = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_lockedDialogCompleter == null) return widget.child;
    return Stack(
      children: [
        widget.child,
        const Positioned.fill(
          child: ModalBarrier(color: Colors.black54, dismissible: false),
        ),
        Positioned.fill(
          child: Center(
            child: _buildCloseDialog(
              remember: _lockedRemember,
              onRememberChanged: (value) =>
                  setState(() => _lockedRemember = value),
              onCancel: () => _completeLockedDialog(null),
              onExit: () => _completeLockedDialog(_CloseChoice.exit),
              onTray: () => _completeLockedDialog(_CloseChoice.tray),
            ),
          ),
        ),
      ],
    );
  }

  void _completeLockedDialog(_CloseChoice? choice) {
    final completer = _lockedDialogCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete(choice);
    }
  }

  /// The close confirmation dialog shared by the normal (root navigator)
  /// flow and the lock-screen overlay so both stay in sync.
  Widget _buildCloseDialog({
    required bool remember,
    required ValueChanged<bool> onRememberChanged,
    required VoidCallback onCancel,
    required VoidCallback onExit,
    required VoidCallback onTray,
  }) {
    return AlertDialog(
      title: Text('desktop_tray.close_dialog_title'.tr()),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('desktop_tray.close_dialog_body'.tr()),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: remember,
            onChanged: (value) => onRememberChanged(value ?? false),
            title: Text('desktop_tray.remember_choice'.tr()),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: onCancel, child: Text('dialogs.cancel'.tr())),
        TextButton(
          onPressed: onExit,
          child: Text('desktop_tray.action_exit'.tr()),
        ),
        FilledButton(
          onPressed: onTray,
          child: Text('desktop_tray.action_tray'.tr()),
        ),
      ],
    );
  }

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
      final loadedBehavior = ref.read(desktopCloseBehaviorProvider).value;
      final behavior = loadedBehavior ??
          await ref
              .read(desktopCloseBehaviorProvider.future)
              .catchError((Object _) => DesktopCloseBehavior.ask);
      if (behavior == DesktopCloseBehavior.tray) {
        await DesktopTrayService.instance.hideToTray();
        return;
      }
      if (behavior == DesktopCloseBehavior.exit) {
        await DesktopTrayService.instance.exitApp();
        return;
      }
      if (!mounted) return;
      var remember = false;
      _CloseChoice? choice;
      final locked = ref.read(appLockProvider);
      if (locked) {
        // A root-navigator dialog would sit behind AppLockGate's lock screen,
        // so show the dialog on top of this widget's own subtree instead.
        if (!mounted) return;
        final completer = Completer<_CloseChoice?>();
        setState(() {
          _lockedRemember = false;
          _lockedDialogCompleter = completer;
        });
        choice = await completer.future;
        remember = _lockedRemember;
        if (mounted) {
          setState(() => _lockedDialogCompleter = null);
        }
      } else {
        final dialogContext = widget.navigatorKey.currentContext;
        if (dialogContext == null || !dialogContext.mounted) {
          await DesktopTrayService.instance.exitApp();
          return;
        }
        var dialogRemember = false;
        choice = await showDialog<_CloseChoice>(
          context: dialogContext,
          builder: (routeContext) => StatefulBuilder(
            builder: (context, setDialogState) => _buildCloseDialog(
              remember: dialogRemember,
              onRememberChanged: (value) =>
                  setDialogState(() => dialogRemember = value),
              onCancel: () => Navigator.of(routeContext).pop(),
              onExit: () => Navigator.of(routeContext).pop(_CloseChoice.exit),
              onTray: () => Navigator.of(routeContext).pop(_CloseChoice.tray),
            ),
          ),
        );
        remember = dialogRemember;
      }
      if (choice == null) return;
      if (!mounted) return;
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
