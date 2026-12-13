import 'dart:async';

import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/models/sub_slice.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/providers/subs_controller.dart';
import 'package:cadenza/utils/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_notification_service.dart';

// Create a testable subclass that bypasses persistence
class TestSubsController extends SubsController {
  @override
  Future<List<SubSlice>> build() async {
    // Skip persistence and just return empty list initially
    // We still want to trigger scheduleNotification if needed, but for unit test we might want to verify it's called.
    return [];
  }
}

class FakeSettingsController extends SettingsController {
  @override
  FutureOr<SettingsViewModel> build() =>
      const SettingsViewModel(theme: ThemeMode.light, currency: Currency.usd);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Mock Notification Channel to prevent crash
    const notificationChannel = MethodChannel(
      'dexterous.com/flutter/local_notifications',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(notificationChannel, (methodCall) async {
          return null;
        });
  });

  test('SubsController adds a slice and updates state', () async {
    final container = ProviderContainer(
      overrides: [
        subsControllerProvider.overrideWith(TestSubsController.new),
        settingsControllerProvider.overrideWith(FakeSettingsController.new),
        notificationServiceProvider.overrideWithValue(
          FakeNotificationService(),
        ),
      ],
    );

    // Read initial state
    final initial = await container.read(subsControllerProvider.future);
    expect(initial, isEmpty);

    // Add a slice
    final slice = SubSlice(
      name: 'Netflix',
      amount: 15,
      color: 0xFF000000,
      startDate: DateTime.now(),
    );

    container.read(subsControllerProvider.notifier).addSlice(slice);

    // Verify state updated
    final updated = await container.read(subsControllerProvider.future);
    expect(updated, hasLength(1));
    expect(updated.first.name, 'Netflix');
    expect(updated.first.frequency, Frequency.monthly);
  });

  test('SubsController removes a slice', () async {
    final container = ProviderContainer(
      overrides: [
        subsControllerProvider.overrideWith(TestSubsController.new),
        settingsControllerProvider.overrideWith(FakeSettingsController.new),
        notificationServiceProvider.overrideWithValue(
          FakeNotificationService(),
        ),
      ],
    );

    final slice = SubSlice(
      name: 'Spotify',
      amount: 10,
      color: 0xFF000000,
      startDate: DateTime.now(),
    );

    // Wait for initialization
    await container.read(subsControllerProvider.future);

    // Add then remove
    container.read(subsControllerProvider.notifier).addSlice(slice);

    // Verify add worked
    final added = await container.read(subsControllerProvider.future);
    expect(added, hasLength(1));

    container
        .read(subsControllerProvider.notifier)
        .removeSlice(added.single.id);

    final updated = await container.read(subsControllerProvider.future);
    expect(updated, isEmpty);
  });

  test('high-value renewals are judged in their own currency', () {
    const settings = SettingsViewModel(
      theme: ThemeMode.light,
      currency: Currency.usd,
    );

    for (final s in <SettingsViewModel?>[null, settings]) {
      expect(isHighValueForDecision(500, Currency.jpy, s), isFalse);
      expect(isHighValueForDecision(5000, Currency.jpy, s), isTrue);
      expect(isHighValueForDecision(35, Currency.usd, s), isTrue);
      expect(isHighValueForDecision(200, Currency.cny, s), isTrue);
    }
  });

  test('desktop sweep toasts never reuse a reminder id', () async {
    expect(SubsController.desktopSweepIdOffset, 10000);

    final notifications = FakeNotificationService();
    final container = ProviderContainer(
      overrides: [
        subsControllerProvider.overrideWith(TestSubsController.new),
        settingsControllerProvider.overrideWith(FakeSettingsController.new),
        notificationServiceProvider.overrideWithValue(notifications),
      ],
    );
    addTearDown(container.dispose);

    await container.read(subsControllerProvider.future);
    container
        .read(subsControllerProvider.notifier)
        .addSlice(
          SubSlice(
            name: 'Netflix',
            amount: 15,
            color: 0xFF000000,
            startDate: DateTime.now(),
          ),
        );

    await container
        .read(subsControllerProvider.notifier)
        .sweepDesktopReminders();

    expect(notifications.shown, isNotEmpty);
    expect(notifications.shown.every((n) => n.id >= 10000), isTrue);
  });
}
