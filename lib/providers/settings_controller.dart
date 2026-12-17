import 'dart:async';
import 'dart:convert';

import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart';
import 'package:riverpod_annotation/experimental/json_persist.dart';
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:riverpod_sqflite/riverpod_sqflite.dart';
import 'package:sqflite/sqflite.dart';
import '../models/categories.dart';
import '../models/money.dart';
import '../models/settings_view_model.dart';
import '../services/widget_update_service.dart';
import '../utils/notification_service.dart';
import 'installments_controller.dart';
import 'subs_controller.dart';

part 'settings_controller.g.dart';

const _settingsStorageOptions = StorageOptions(
  cacheTime: StorageCacheTime.unsafe_forever,
  destroyKey: 'v1',
);

@Riverpod(keepAlive: true)
Future<Storage<String, String>> settingsStorage(Ref ref) async {
  final storage = await JsonSqFliteStorage.open(
    join(await getDatabasesPath(), 'settings.db'),
  );
  ref.onDispose(storage.close);
  return storage;
}

@Riverpod(keepAlive: true)
@JsonPersist()
class SettingsController extends _$SettingsController {
  @override
  FutureOr<SettingsViewModel> build() async {
    final storage = await ref.watch(settingsStorageProvider.future);
    SettingsViewModel? decodedFromDisk;
    final stored = await storage.read(key);
    if (stored != null &&
        stored.destroyKey == _settingsStorageOptions.destroyKey) {
      try {
        decodedFromDisk = SettingsViewModel.fromJson(
          jsonDecode(stored.data) as Map<String, dynamic>,
        );
      } catch (_) {
        // Ignore corrupt persisted settings and fall back to defaults.
      }
    }

    await persist(storage, options: _settingsStorageOptions).future;
    final settings =
        decodedFromDisk ??
        (ref.isFirstBuild ? state.value : null) ??
        const SettingsViewModel(
          theme: ThemeMode.system,
          currency: Currency.try_,
          isFirstTime: true,
        );
    // Onboarding already done (or restored from a backup): make sure we have
    // permission. The OS doesn't prompt again once the user has decided.
    if (settings.isFirstTime == false) {
      unawaited(ref.read(notificationServiceProvider).requestPermission());
    }
    return settings;
  }

  void updateTheme(ThemeMode mode) {
    state = AsyncData(state.value!.copyWith(theme: mode));
  }

  void updateColorScheme(FlexScheme scheme) {
    state = AsyncData(state.value!.copyWith(colorScheme: scheme));
  }

  void updateCurrency(Currency currency) {
    final old = state.value!;
    final updated = old.copyWith(
      currency: currency,
      exchangeRates: rebaseRates(
        old.exchangeRates,
        from: old.currency,
        to: currency,
      ),
    );
    state = AsyncData(updated);
    _refreshWidget(updated);
  }

  /// Sets the preferred display/settlement currency; null follows `currency`.
  void updateDisplayCurrency(Currency? displayCurrency) {
    final old = state.value!;
    final normalized = displayCurrency == old.currency ? null : displayCurrency;
    final updated = old.copyWith(displayCurrency: normalized);
    state = AsyncData(updated);
    _refreshWidget(updated);
  }

  /// Toggles whether list items prioritize the original billing currency.
  void setShowOriginalCurrency({required bool enabled}) {
    final old = state.value;
    if (old == null || old.showOriginalCurrency == enabled) return;
    state = AsyncData(old.copyWith(showOriginalCurrency: enabled));
  }

  /// Toggles automatic live exchange-rate fetching.
  void setAutoFetchExchangeRates({required bool enabled}) {
    final old = state.value;
    if (old == null || old.autoFetchExchangeRates == enabled) return;
    state = AsyncData(old.copyWith(autoFetchExchangeRates: enabled));
  }

  /// Merges live-fetched rates expressed relative to [base] into settings,
  /// rebasing them to the user's main currency when [base] differs.
  void applyFetchedExchangeRates({
    required Currency base,
    required Map<Currency, double> rates,
    required DateTime fetchedAt,
    required String source,
  }) {
    final old = state.value;
    if (old == null || rates.isEmpty) return;

    final rebased = base == old.currency
        ? rates
        : rebaseRates(rates, from: base, to: old.currency);
    if (rebased.isEmpty && base != old.currency) return;

    final merged = {...old.exchangeRates};
    for (final entry in rebased.entries) {
      if (entry.key == old.currency) continue;
      if (entry.value.isFinite && entry.value > 0) {
        merged[entry.key] = entry.value;
      }
    }
    merged.remove(old.currency);

    final updated = old.copyWith(
      exchangeRates: merged,
      exchangeRatesUpdatedAt: fetchedAt,
      exchangeRatesSource: source,
    );
    state = AsyncData(updated);
    _refreshWidget(updated);
  }

  /// Sets how many main-currency units one unit of [currency] is worth;
  /// null removes the rate.
  void setExchangeRate(Currency currency, double? rate) {
    final rates = {...state.value!.exchangeRates};
    if (rate == null || !rate.isFinite || rate <= 0) {
      rates.remove(currency);
    } else {
      rates[currency] = rate;
    }
    final updated = state.value!.copyWith(exchangeRates: rates);
    state = AsyncData(updated);
    _refreshWidget(updated);
  }

  /// Sets the monthly budget (main currency); null or non-positive clears it.
  void setMonthlyBudget(double? budget) {
    final valid = budget != null && budget.isFinite && budget > 0;
    state = AsyncData(
      state.value!.copyWith(monthlyBudget: valid ? budget : null),
    );
  }

  /// Adds a category; false if empty or it already exists (ignoring case),
  /// built-in ones included.
  bool addCategory(String name) {
    final trimmed = name.trim();
    final lower = trimmed.toLowerCase();
    final current = state.value!.customCategories;
    if (trimmed.isEmpty ||
        [
          ...builtInCategories,
          ...current,
        ].any((c) => c.toLowerCase() == lower)) {
      return false;
    }
    state = AsyncData(
      state.value!.copyWith(customCategories: [...current, trimmed]),
    );
    return true;
  }

  void removeCategory(String name) {
    state = AsyncData(
      state.value!.copyWith(
        customCategories: [
          ...state.value!.customCategories.where((c) => c != name),
        ],
      ),
    );
  }

  void setAppLock({required bool enabled}) {
    state = AsyncData(state.value!.copyWith(appLock: enabled));
  }

  void markWrappedSeen(int year) {
    state = AsyncData(state.value!.copyWith(wrappedSeenYear: year));
  }

  void _refreshWidget(SettingsViewModel settings) {
    final subs = ref.read(subsControllerProvider).value ?? [];
    final display = settings.effectiveDisplayCurrency;
    unawaited(
      WidgetUpdateService.instance.update(
        settings.inDisplay(subs).subs,
        display.symbol,
      ),
    );
  }

  void updateReminderMinutes(int minutes) {
    state = AsyncData(state.value!.copyWith(reminderMinutes: minutes));
    unawaited(
      ref.read(subsControllerProvider.notifier).scheduleNotifications(),
    );
    unawaited(
      ref.read(installmentsControllerProvider.notifier).scheduleNotifications(),
    );
  }

  void updateUserName(String? userName) {
    state = AsyncData(state.value!.copyWith(userName: userName));
  }

  void updateUserEmail(String? userEmail) {
    state = AsyncData(state.value!.copyWith(email: userEmail));
  }

  void updateIsFirstTime({required bool isFirstTime}) {
    state = AsyncData(state.value!.copyWith(isFirstTime: isFirstTime));
    // Ask once onboarding is done, so the prompt has context.
    if (!isFirstTime) {
      unawaited(ref.read(notificationServiceProvider).requestPermission());
    }
  }
}
