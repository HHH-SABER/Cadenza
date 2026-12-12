import 'dart:async';
import 'dart:io';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../models/currency.dart';
import '../services/exchange_rate_service.dart';
import 'settings_controller.dart';

part 'exchange_rate_provider.g.dart';

class ExchangeRateSyncState {
  const ExchangeRateSyncState({
    this.isRefreshing = false,
    this.lastError,
  });

  final bool isRefreshing;
  final String? lastError;

  ExchangeRateSyncState copyWith({
    bool? isRefreshing,
    String? lastError,
    bool clearError = false,
  }) => ExchangeRateSyncState(
    isRefreshing: isRefreshing ?? this.isRefreshing,
    lastError: clearError ? null : (lastError ?? this.lastError),
  );
}

@Riverpod(keepAlive: true)
ExchangeRateService exchangeRateService(Ref ref) => ExchangeRateService();

@Riverpod(keepAlive: true)
class ExchangeRateSync extends _$ExchangeRateSync {
  static const refreshInterval = Duration(hours: 6);

  Future<bool>? _inflight;

  @override
  ExchangeRateSyncState build() => const ExchangeRateSyncState();

  /// Refreshes rates when [force] is true or when existing rates are missing / stale.
  Future<bool> refresh({
    bool force = false,
    Currency? requiredCurrency,
  }) {
    if (_inflight != null) return _inflight!;
    final task = _doRefresh(force: force, requiredCurrency: requiredCurrency);
    _inflight = task;
    return task.whenComplete(() {
      _inflight = null;
    });
  }

  Future<bool> _doRefresh({
    required bool force,
    Currency? requiredCurrency,
  }) async {
    if (!force && Platform.environment.containsKey('FLUTTER_TEST')) {
      return false;
    }
    final settings = await ref.read(settingsControllerProvider.future);
    if (!force && !settings.autoFetchExchangeRates) return false;

    final updatedAt = settings.exchangeRatesUpdatedAt;
    final missingRequired =
        requiredCurrency != null &&
        requiredCurrency != settings.currency &&
        !settings.exchangeRates.containsKey(requiredCurrency);
    final isFresh =
        updatedAt != null &&
        DateTime.now().difference(updatedAt) < refreshInterval &&
        settings.exchangeRates.length >= Currency.values.length - 1;

    if (!force && !missingRequired && isFresh) {
      return true;
    }

    state = state.copyWith(isRefreshing: true, clearError: true);
    try {
      final result = await ref
          .read(exchangeRateServiceProvider)
          .fetchLatestRates(settings.currency);
      ref
          .read(settingsControllerProvider.notifier)
          .applyFetchedExchangeRates(
            base: result.base,
            rates: result.rates,
            fetchedAt: result.fetchedAt,
            source: result.source,
          );
      state = state.copyWith(isRefreshing: false, clearError: true);
      return true;
    } catch (e) {
      state = state.copyWith(isRefreshing: false, lastError: e.toString());
      return false;
    }
  }
}
