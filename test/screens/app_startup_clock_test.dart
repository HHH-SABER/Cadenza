import 'dart:async';

import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/models/sub_slice.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/providers/subs_controller.dart';
import 'package:cadenza/providers/wrapped_provider.dart';
import 'package:cadenza/screens/app_startup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Subs extends SubsController {
  @override
  Future<List<SubSlice>> build() async => [];
}

class _Settings extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() =>
      const SettingsViewModel(theme: ThemeMode.light, currency: Currency.usd);
}

void main() {
  testWidgets('resume refreshes clockNow', (tester) async {
    var clock = DateTime(2026, 11, 30);
    final container = ProviderContainer(
      overrides: [
        subsControllerProvider.overrideWith(_Subs.new),
        settingsControllerProvider.overrideWith(_Settings.new),
        clockNowProvider.overrideWith((ref) => clock),
      ],
    );
    addTearDown(container.dispose);

    // Keep the auto-dispose provider alive, like a watching screen would.
    container.listen(clockNowProvider, (_, _) {});

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: AppStartup(child: SizedBox())),
      ),
    );
    await tester.pump();
    expect(container.read(clockNowProvider), DateTime(2026, 11, 30));

    clock = DateTime(2026, 12);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(container.read(clockNowProvider), DateTime(2026, 12));
  });
}
