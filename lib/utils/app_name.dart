import 'dart:ffi';
import 'dart:io';

import 'package:flutter/widgets.dart';

/// The product name: 月序 on any Chinese system, Cadenza on every other one.
/// It follows the system language, not the language picked in the app.
String get appName => _systemLanguageIsChinese() ? '月序' : 'Cadenza';

bool _systemLanguageIsChinese() {
  if (Platform.isWindows) {
    // Windows only exposes its display language through Win32; the platform
    // locale Flutter reports is the regional format, which can differ.
    return (_userDefaultUiLanguage() & 0x3ff) == 0x04; // LANG_CHINESE
  }
  // Through the binding so tests can pin it with localeTestValue.
  return WidgetsBinding.instance.platformDispatcher.locale.languageCode ==
      'zh';
}

/// Only read on Windows (see above), so it never has to resolve elsewhere.
final _userDefaultUiLanguage = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<Uint16 Function(), int Function()>(
      'GetUserDefaultUILanguage',
    );
