// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'transactions_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(transactionsDb)
final transactionsDbProvider = TransactionsDbProvider._();

final class TransactionsDbProvider
    extends
        $FunctionalProvider<
          AsyncValue<TransactionsDb>,
          TransactionsDb,
          FutureOr<TransactionsDb>
        >
    with $FutureModifier<TransactionsDb>, $FutureProvider<TransactionsDb> {
  TransactionsDbProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'transactionsDbProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$transactionsDbHash();

  @$internal
  @override
  $FutureProviderElement<TransactionsDb> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<TransactionsDb> create(Ref ref) {
    return transactionsDb(ref);
  }
}

String _$transactionsDbHash() => r'fb72193fcd08f4cd7ee910dbe22425faaf8318a9';

@ProviderFor(TransactionsController)
final transactionsControllerProvider = TransactionsControllerProvider._();

final class TransactionsControllerProvider
    extends
        $AsyncNotifierProvider<TransactionsController, List<DailyTransaction>> {
  TransactionsControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'transactionsControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$transactionsControllerHash();

  @$internal
  @override
  TransactionsController create() => TransactionsController();
}

String _$transactionsControllerHash() =>
    r'72faf0d25c8ce6e5e08370678e3abea3da6cceb9';

abstract class _$TransactionsController
    extends $AsyncNotifier<List<DailyTransaction>> {
  FutureOr<List<DailyTransaction>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<List<DailyTransaction>>, List<DailyTransaction>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<List<DailyTransaction>>,
                List<DailyTransaction>
              >,
              AsyncValue<List<DailyTransaction>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
