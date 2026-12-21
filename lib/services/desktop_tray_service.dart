import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How the desktop window reacts when the user tries to close it.
enum DesktopCloseBehavior {
  ask('ask'),
  tray('tray'),
  exit('exit');

  const DesktopCloseBehavior(this.key);

  final String key;

  static DesktopCloseBehavior fromKey(String? key) {
    for (final behavior in values) {
      if (behavior.key == key) {
        return behavior;
      }
    }
    return DesktopCloseBehavior.ask;
  }
}

/// SharedPreferences key storing the selected [DesktopCloseBehavior].
const String desktopCloseBehaviorPrefsKey = 'desktop_close_behavior';

final desktopCloseBehaviorProvider = AsyncNotifierProvider<
  DesktopCloseBehaviorController,
  DesktopCloseBehavior
>(DesktopCloseBehaviorController.new);

/// Loads and persists the desktop close behavior, keeping the native tray
/// channel in sync.
class DesktopCloseBehaviorController
    extends AsyncNotifier<DesktopCloseBehavior> {
  @override
  Future<DesktopCloseBehavior> build() async {
    final prefs = await SharedPreferences.getInstance();
    final behavior = DesktopCloseBehavior.fromKey(
      prefs.getString(desktopCloseBehaviorPrefsKey),
    );
    await DesktopTrayService.instance.setCloseBehavior(behavior);
    return behavior;
  }

  Future<void> setBehavior(DesktopCloseBehavior behavior) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(desktopCloseBehaviorPrefsKey, behavior.key);
    state = AsyncData(behavior);
    await DesktopTrayService.instance.setCloseBehavior(behavior);
  }
}

/// Dart side of the native Windows system tray integration.
class DesktopTrayService {
  DesktopTrayService._();

  static final DesktopTrayService instance = DesktopTrayService._();

  static const MethodChannel _channel = MethodChannel(
    'app.cadenza/desktop_tray',
  );

  /// Test-only escape hatch: forces [isSupported] so the close/tray flow can be
  /// exercised on hosts that have no native Windows channel (e.g. Linux CI).
  /// Production code never sets it.
  @visibleForTesting
  static bool? debugForceSupported;

  bool get isSupported =>
      debugForceSupported ?? (!kIsWeb && Platform.isWindows);

  /// Registers the handler invoked when the native window intercepts a close
  /// request while the close behavior is [DesktopCloseBehavior.ask].
  void init({required VoidCallback onCloseRequested}) {
    if (!isSupported) {
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onCloseRequested') {
        onCloseRequested();
      }
    });
  }

  /// Unregisters the handler set by [init]; safe without the native channel.
  void clearCloseHandler() => _channel.setMethodCallHandler(null);

  Future<void> setCloseBehavior(DesktopCloseBehavior behavior) =>
      _invoke('setCloseBehavior', behavior.key);

  Future<void> syncLabels({
    required String tooltip,
    required String openLabel,
    required String exitLabel,
  }) => _invoke('setTrayLabels', {
    'tooltip': tooltip,
    'open': openLabel,
    'exit': exitLabel,
  });

  Future<void> hideToTray() => _invoke('hideToTray');

  Future<void> showWindow() => _invoke('showWindow');

  Future<void> exitApp() => _invoke('exitApp');

  Future<void> _invoke(String method, [Object? arguments]) async {
    if (!isSupported) {
      return;
    }
    try {
      if (arguments == null) {
        await _channel.invokeMethod<void>(method);
      } else {
        await _channel.invokeMethod<void>(method, arguments);
      }
    } on MissingPluginException {
      // No native tray channel in this environment (e.g. widget tests).
    } on PlatformException {
      // Native tray integration is unavailable; ignore.
    }
  }
}
