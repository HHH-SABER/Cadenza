import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:riverpod_sqflite/riverpod_sqflite.dart';
import 'package:sqflite/sqflite.dart';

import '../services/webdav_sync_service.dart';
import 'brands_provider.dart';
import 'installments_controller.dart';
import 'settings_controller.dart';
import 'subs_controller.dart';
import 'transactions_controller.dart';

part 'webdav_sync_provider.g.dart';

/// Database lifecycle hooks shared by WebDAV sync and LAN QR-code sync.
///
/// Closing and reopening are deliberately separated: closing must never
/// invalidate providers, otherwise listening UI rebuilds immediately and
/// reopens the old (soon-to-be-replaced) database files, locking the old
/// inodes before the swap happens on disk.
class LocalDbSyncHooks {
  const LocalDbSyncHooks({
    required this.getDbDir,
    required this.closeDatabases,
    required this.reopenDatabases,
    required this.isLocalDataEmpty,
  });

  final Future<String> Function() getDbDir;
  final Future<void> Function() closeDatabases;
  final Future<void> Function() reopenDatabases;
  final Future<bool> Function() isLocalDataEmpty;
}

// Plain Provider on purpose: no @riverpod annotation, so the generated
// .g.dart file does not need to change.
final Provider<LocalDbSyncHooks> localDbSyncHooksProvider =
    Provider<LocalDbSyncHooks>((ref) {
      return LocalDbSyncHooks(
        getDbDir: getDatabasesPath,
        closeDatabases: () async {
          // Close-only phase. NEVER call ref.invalidate(...) here: listeners
          // would rebuild on the spot and reopen the old empty databases,
          // and 50ms later the atomic swap would hit locked old inodes.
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
          await _closeStorageIfLoaded(
            ref,
            brandsStorageProvider,
            () => ref.read(brandsStorageProvider.future),
          );
          if (ref.exists(transactionsDbProvider)) {
            try {
              final db = await ref.read(transactionsDbProvider.future);
              await db.close();
            } catch (_) {}
          }
        },
        reopenDatabases: () async {
          // Call only after disk files have been fully read or atomically
          // replaced. Invalidate the low-level storages first, then the
          // business controllers, then await each rebuild independently.
          ref
            ..invalidate(subsStorageProvider)
            ..invalidate(settingsStorageProvider)
            ..invalidate(brandsStorageProvider)
            ..invalidate(transactionsDbProvider)
            ..invalidate(subsControllerProvider)
            ..invalidate(settingsControllerProvider)
            ..invalidate(brandsProvider)
            ..invalidate(transactionsControllerProvider)
            ..invalidate(transactionsInRangeProvider)
            ..invalidate(installmentsControllerProvider);
          try {
            await ref.read(settingsControllerProvider.future);
          } catch (_) {}
          try {
            await ref.read(subsControllerProvider.future);
            unawaited(
              ref
                  .read(subsControllerProvider.notifier)
                  .forceRescheduleNotifications(),
            );
          } catch (_) {}
          try {
            await ref.read(transactionsControllerProvider.future);
          } catch (_) {}
          try {
            await ref.read(installmentsControllerProvider.future);
            unawaited(
              ref
                  .read(installmentsControllerProvider.notifier)
                  .forceRescheduleNotifications(),
            );
          } catch (_) {}
          try {
            await ref.read(brandsProvider.future);
          } catch (_) {}
        },
        isLocalDataEmpty: () async {
          // True only when subscriptions, transactions and installment plans
          // are all empty.
          try {
            final subs = await ref.read(subsControllerProvider.future);
            if (subs.isNotEmpty) return false;
          } catch (_) {
            return false;
          }
          try {
            final transactions = await ref.read(
              transactionsControllerProvider.future,
            );
            if (transactions.isNotEmpty) return false;
          } catch (_) {
            return false;
          }
          try {
            final plans = await ref.read(
              installmentsControllerProvider.future,
            );
            if (plans.isNotEmpty) return false;
          } catch (_) {
            return false;
          }
          return true;
        },
      );
    });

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
  final hooks = ref.watch(localDbSyncHooksProvider);
  return WebDavSyncService(
    getDbDir: hooks.getDbDir,
    closeDatabases: hooks.closeDatabases,
    reopenDatabases: hooks.reopenDatabases,
    isLocalDataEmpty: hooks.isLocalDataEmpty,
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
}
