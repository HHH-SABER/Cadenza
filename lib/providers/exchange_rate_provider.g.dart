// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'exchange_rate_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(exchangeRateService)
final exchangeRateServiceProvider = ExchangeRateServiceProvider._();

final class ExchangeRateServiceProvider
    extends
        $FunctionalProvider<
          ExchangeRateService,
          ExchangeRateService,
          ExchangeRateService
        >
    with $Provider<ExchangeRateService> {
  ExchangeRateServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'exchangeRateServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$exchangeRateServiceHash();

  @$internal
  @override
  $ProviderElement<ExchangeRateService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ExchangeRateService create(Ref ref) {
    return exchangeRateService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ExchangeRateService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ExchangeRateService>(value),
    );
  }
}

String _$exchangeRateServiceHash() =>
    r'd48b520222053ebcfccb1446e031e9b5fadd0d32';

@ProviderFor(ExchangeRateSync)
final exchangeRateSyncProvider = ExchangeRateSyncProvider._();

final class ExchangeRateSyncProvider
    extends $NotifierProvider<ExchangeRateSync, ExchangeRateSyncState> {
  ExchangeRateSyncProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'exchangeRateSyncProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$exchangeRateSyncHash();

  @$internal
  @override
  ExchangeRateSync create() => ExchangeRateSync();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ExchangeRateSyncState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ExchangeRateSyncState>(value),
    );
  }
}

String _$exchangeRateSyncHash() => r'c6bea9b25e05f3935de56ba15529f1871f397cd2';

abstract class _$ExchangeRateSync extends $Notifier<ExchangeRateSyncState> {
  ExchangeRateSyncState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ExchangeRateSyncState, ExchangeRateSyncState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ExchangeRateSyncState, ExchangeRateSyncState>,
              ExchangeRateSyncState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
