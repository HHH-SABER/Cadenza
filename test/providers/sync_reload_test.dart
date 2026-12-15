import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cadenza/models/settings_view_model.dart';
import 'package:cadenza/providers/settings_controller.dart';
import 'package:cadenza/providers/subs_controller.dart';
import 'package:cadenza/providers/webdav_sync_provider.dart';
import 'package:cadenza/services/webdav_sync_service.dart';
import 'package:cadenza/utils/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:riverpod_sqflite/riverpod_sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/fake_notification_service.dart';

const _subsPayload =
    '[{"brand":{"text":"Netflix","logo":null,"icon":"netflix","category":"Streaming","name":null,"country":"US","desc":null,"isNative":null},"name":"Netflix","amount":12.99,"color":4293200148,"startDate":"2026-11-16T20:37:57.882085","frequency":"monthly","category":null,"reminderMode":"both","cardLastFour":null,"status":"active","note":null,"trialEndDate":null},'
    '{"brand":{"text":"Spotify","logo":null,"icon":"spotify","category":"Music","name":null,"country":"SE","desc":null,"isNative":null},"name":"Spotify","amount":9.99,"color":4280211296,"startDate":"2026-11-16T20:37:59.953401","frequency":"monthly","category":null,"reminderMode":"both","cardLastFour":null,"status":"active","note":null,"trialEndDate":null}]';

class _InMemoryWebDavTransport implements WebDavTransport {
  _InMemoryWebDavTransport(this.files);

  final Map<String, Uint8List> files;

  @override
  Future<void> ensureDirectory(String remoteDir) async {}

  @override
  Future<List<String>> listFiles(String remoteDir) async => files.keys.toList();

  @override
  Future<Uint8List?> readBytes(String remotePath) async {
    final name = p.posix.basename(remotePath);
    return files[name];
  }

  @override
  Future<void> testConnection() async {}

  @override
  Future<void> writeBytes(String remotePath, Uint8List bytes) async {
    final name = p.posix.basename(remotePath);
    files[name] = bytes;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'pull on fresh empty install reloads SubsController & SettingsController '
    'live without overwriting restored SQLite data',
    () async {
      final root = await Directory.systemTemp.createTemp('cadenza_reload_');
      addTearDown(() async {
        if (root.existsSync()) {
          await root.delete(recursive: true);
        }
      });
      final localDbDir = Directory(p.join(root.path, 'local'))..createSync();
      final remoteDbDir = Directory(p.join(root.path, 'remote'))..createSync();

      // Prepare populated remote subs.db & settings.db.
      final remoteSubs = await JsonSqFliteStorage.open(
        p.join(remoteDbDir.path, 'subs.db'),
      );
      await remoteSubs.write(
        'SubsController',
        _subsPayload,
        const StorageOptions(
          cacheTime: StorageCacheTime.unsafe_forever,
          destroyKey: 'v2',
        ),
      );
      await remoteSubs.close();

      final remoteSettings = await JsonSqFliteStorage.open(
        p.join(remoteDbDir.path, 'settings.db'),
      );
      await remoteSettings.write(
        'SettingsController',
        jsonEncode(
          const SettingsViewModel(
            theme: ThemeMode.dark,
            currency: Currency.cny,
            isFirstTime: false,
          ).toJson(),
        ),
        const StorageOptions(
          cacheTime: StorageCacheTime.unsafe_forever,
          destroyKey: 'v1',
        ),
      );
      await remoteSettings.close();

      final meta = SyncMetadata(
        schemaVersion: 1,
        // Deliberately older than the local empty DB created below.
        updatedAtMs: DateTime.now()
            .subtract(const Duration(minutes: 10))
            .toUtc()
            .millisecondsSinceEpoch,
        files: const <String>['subs.db', 'settings.db'],
      );
      final transport = _InMemoryWebDavTransport(<String, Uint8List>{
        'subs.db': File(p.join(remoteDbDir.path, 'subs.db')).readAsBytesSync(),
        'settings.db': File(
          p.join(remoteDbDir.path, 'settings.db'),
        ).readAsBytesSync(),
        'sync_meta.json': Uint8List.fromList(
          utf8.encode(jsonEncode(meta.toJson())),
        ),
      });

      await databaseFactory.setDatabasesPath(localDbDir.path);
      final container = ProviderContainer(
        overrides: [
          notificationServiceProvider.overrideWithValue(
            FakeNotificationService(),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Keep active listeners just like HomeScreen and RootLayout.
      final subsSub = container.listen(subsControllerProvider, (_, _) {});
      final settingsSub = container.listen(
        settingsControllerProvider,
        (_, _) {},
      );
      addTearDown(() {
        subsSub.close();
        settingsSub.close();
      });

      // Initial empty mount consumes ref.isFirstBuild == true.
      final initialSubs = await container.read(subsControllerProvider.future);
      final initialSettings = await container.read(
        settingsControllerProvider.future,
      );
      expect(initialSubs, isEmpty);
      expect(initialSettings.currency, Currency.try_);
      expect(initialSettings.isFirstTime, isTrue);

      final hooks = container.read(localDbSyncHooksProvider);
      final syncService = WebDavSyncService(
        getDbDir: hooks.getDbDir,
        closeDatabases: hooks.closeDatabases,
        reopenDatabases: hooks.reopenDatabases,
        isLocalDataEmpty: hooks.isLocalDataEmpty,
        transportFactory: (_) => transport,
      );

      final outcome = await syncService.pull(
        const WebDavConfig(username: 'user@example.com', password: 'secret'),
      );
      expect(outcome, isA<SyncSuccess>());

      // Same running container must immediately reflect restored disk data.
      final reloadedSubs = await container.read(subsControllerProvider.future);
      final reloadedSettings = await container.read(
        settingsControllerProvider.future,
      );
      expect(reloadedSubs.map((s) => s.name), <String>['Netflix', 'Spotify']);
      expect(reloadedSettings.currency, Currency.cny);
      expect(reloadedSettings.theme, ThemeMode.dark);
      expect(reloadedSettings.isFirstTime, isFalse);

      // Allow any persist() listenSelf microtasks/writes to settle, then
      // verify disk was NOT overwritten back to [].
      await pumpEventQueue();
      await hooks.closeDatabases();
      final diskSubs = await JsonSqFliteStorage.open(
        p.join(localDbDir.path, 'subs.db'),
      );
      addTearDown(diskSubs.close);
      final persisted = await diskSubs.read('SubsController');
      expect(persisted, isNotNull);
      final decodedDisk = jsonDecode(persisted!.data) as List<dynamic>;
      expect(decodedDisk, hasLength(2));
    },
  );
}
