// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'webdav_sync_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(webDavConfigStore)
final webDavConfigStoreProvider = WebDavConfigStoreProvider._();

final class WebDavConfigStoreProvider
    extends
        $FunctionalProvider<
          WebDavConfigStore,
          WebDavConfigStore,
          WebDavConfigStore
        >
    with $Provider<WebDavConfigStore> {
  WebDavConfigStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'webDavConfigStoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$webDavConfigStoreHash();

  @$internal
  @override
  $ProviderElement<WebDavConfigStore> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  WebDavConfigStore create(Ref ref) {
    return webDavConfigStore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WebDavConfigStore value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WebDavConfigStore>(value),
    );
  }
}

String _$webDavConfigStoreHash() => r'8de76fb71ddfc422d5ed77d697150d5b7ac60e43';

@ProviderFor(WebDavConfigController)
final webDavConfigControllerProvider = WebDavConfigControllerProvider._();

final class WebDavConfigControllerProvider
    extends $AsyncNotifierProvider<WebDavConfigController, WebDavConfig> {
  WebDavConfigControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'webDavConfigControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$webDavConfigControllerHash();

  @$internal
  @override
  WebDavConfigController create() => WebDavConfigController();
}

String _$webDavConfigControllerHash() =>
    r'6def160ac7a4bc99c82ceb7027fbfb2af1ad55a0';

abstract class _$WebDavConfigController extends $AsyncNotifier<WebDavConfig> {
  FutureOr<WebDavConfig> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<WebDavConfig>, WebDavConfig>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<WebDavConfig>, WebDavConfig>,
              AsyncValue<WebDavConfig>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(webDavSyncService)
final webDavSyncServiceProvider = WebDavSyncServiceProvider._();

final class WebDavSyncServiceProvider
    extends
        $FunctionalProvider<
          WebDavSyncService,
          WebDavSyncService,
          WebDavSyncService
        >
    with $Provider<WebDavSyncService> {
  WebDavSyncServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'webDavSyncServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$webDavSyncServiceHash();

  @$internal
  @override
  $ProviderElement<WebDavSyncService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  WebDavSyncService create(Ref ref) {
    return webDavSyncService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WebDavSyncService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WebDavSyncService>(value),
    );
  }
}

String _$webDavSyncServiceHash() => r'4fe90aa9ae8ff73a5d2188cd8a0dfc92b9158c9f';
