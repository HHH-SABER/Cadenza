import 'package:flutter_riverpod/misc.dart';
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:riverpod_sqflite/riverpod_sqflite.dart';
import 'package:sqflite/sqflite.dart';

import '../services/webdav_sync_service.dart';
import 'settings_controller.dart';
import 'subs_controller.dart';
import 'transactions_controller.dart';

part 'webdav_sync_provider.g.dart';

@Riverpod(keepAlive: true)
WebDavConfigStore webDavConfigStore(Ref ref) => WebDavConfigStore();

@Riverpod(keepAlive: true)
class WebDavConfigController extends _$WebDavConfigController {
  @override
  FutureOr<WebDavConfig> build() =>
      ref.read(webDavConfigStoreProvider).load();

  Future<void> saveConfig(WebDavConfig config) async {
    await ref.read(webDavConfigStoreProvider).save(config);
    state = AsyncData(config);
  }

  Future<void> markSynced(DateTime at) async {
    await ref.read(webDavConfigStoreProvider).updateLastSync(at);
    final current = state.value ?? await future;
    state = AsyncData(current.copyWith(lastSyncAt: at));
  }
}

@Riverpod(keepAlive: true)
WebDavSyncService webDavSyncService(Ref ref) {
  return WebDavSyncService(
    getDbDir: getDatabasesPath,
    closeDatabases: () async {
      await _closeStorageIfLoaded(
        ref,
        subsStorageProvider,
        () => ref.read(subsStorageProvider.future),
      );
      await _closeStorageIfLoaded(
        ref,
        settingsStorageProvider,
        () => ref.read(settingsStorageProvider.future),
      );
      if (ref.exists(transactionsDbProvider)) {
        try {
          final db = await ref.read(transactionsDbProvider.future);
          await db.close();
        } catch (_) {}
        ref.invalidate(transactionsDbProvider);
      }
    },
    reopenDatabases: () async {
      ref
        ..invalidate(subsControllerProvider)
        ..invalidate(settingsControllerProvider)
        ..invalidate(transactionsControllerProvider);
      try {
        await ref.read(settingsControllerProvider.future);
      } catch (_) {}
      try {
        await ref.read(subsControllerProvider.future);
      } catch (_) {}
      try {
        await ref.read(transactionsControllerProvider.future);
      } catch (_) {}
    },
  );
}

Future<void> _closeStorageIfLoaded(
  Ref ref,
  ProviderBase<Object?> provider,
  Future<Storage<String, String>> Function() readFuture,
) async {
  if (!ref.exists(provider)) return;
  try {
    final storage = await readFuture();
    if (storage is JsonSqFliteStorage) {
      await storage.close();
    }
  } catch (_) {}
  ref.invalidate(provider);
}
