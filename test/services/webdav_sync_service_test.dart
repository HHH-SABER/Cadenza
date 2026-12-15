import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cadenza/services/webdav_sync_service.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _FakeWebDavTransport implements WebDavTransport {
  final Map<String, Uint8List> files = {};
  final Set<String> dirs = {};
  bool shouldFailPing = false;

  /// Optional observer invoked right before each remote write, used to
  /// assert on the ordering between local lifecycle hooks and network IO.
  void Function(String remotePath)? onWrite;

  @override
  Future<void> testConnection() async {
    if (shouldFailPing) {
      throw Exception('Unauthorized');
    }
  }

  @override
  Future<void> ensureDirectory(String remoteDir) async {
    dirs.add(remoteDir);
  }

  @override
  Future<List<String>> listFiles(String remoteDir) async {
    final prefix = '$remoteDir/';
    return [
      for (final path in files.keys)
        if (path.startsWith(prefix)) path.substring(prefix.length),
    ];
  }

  @override
  Future<Uint8List?> readBytes(String remotePath) async => files[remotePath];

  @override
  Future<void> writeBytes(String remotePath, Uint8List bytes) async {
    onWrite?.call(remotePath);
    files[remotePath] = bytes;
  }
}

Uint8List _fakeSqliteBytes(String tag) {
  final header = utf8.encode('SQLite format 3\x00');
  final body = utf8.encode(tag);
  return Uint8List.fromList([...header, ...body]);
}

void main() {
  late Directory tempDir;
  late _FakeWebDavTransport transport;
  late List<String> lifecycleEvents;
  late WebDavSyncService service;

  const validConfig = WebDavConfig(
    username: 'user@example.com',
    password: 'app-password',
  );

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('cadenza_webdav_test_');
    transport = _FakeWebDavTransport();
    lifecycleEvents = [];
    service = WebDavSyncService(
      getDbDir: () async => tempDir.path,
      closeDatabases: () async => lifecycleEvents.add('close'),
      reopenDatabases: () async => lifecycleEvents.add('reopen'),
      transportFactory: (_) => transport,
      dbFileNames: const ['subs.db', 'settings.db'],
    );
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('returns SyncFailure when config is incomplete', () async {
    const empty = WebDavConfig();
    final outcome = await service.upload(empty);
    expect(outcome, isA<SyncFailure>());
  });

  test('testConnection reflects transport result', () async {
    expect(await service.testConnection(validConfig), isA<SyncSuccess>());
    transport.shouldFailPing = true;
    expect(await service.testConnection(validConfig), isA<SyncFailure>());
  });

  test('upload writes valid local DBs and sync_meta.json', () async {
    File(p.join(tempDir.path, 'subs.db')).writeAsBytesSync(
      _fakeSqliteBytes('subs-v1'),
    );
    File(p.join(tempDir.path, 'settings.db')).writeAsBytesSync(
      _fakeSqliteBytes('settings-v1'),
    );

    final outcome = await service.upload(validConfig);
    expect(outcome, isA<SyncSuccess>());
    final success = outcome as SyncSuccess;
    expect(success.syncedFiles, ['subs.db', 'settings.db']);
    expect(transport.dirs.contains('/Cadenza'), isTrue);
    expect(transport.files.containsKey('/Cadenza/subs.db'), isTrue);
    expect(transport.files.containsKey('/Cadenza/settings.db'), isTrue);
    expect(transport.files.containsKey('/Cadenza/sync_meta.json'), isTrue);
  });

  test('upload returns SyncConflict when remote is newer and overwrites on force', () async {
    File(p.join(tempDir.path, 'subs.db')).writeAsBytesSync(
      _fakeSqliteBytes('local'),
    );
    final oldSync = DateTime.now().subtract(const Duration(hours: 2));
    final newerRemoteMs = DateTime.now()
        .subtract(const Duration(minutes: 5))
        .toUtc()
        .millisecondsSinceEpoch;
    transport.files['/Cadenza/sync_meta.json'] = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'schemaVersion': 1,
          'updatedAtMs': newerRemoteMs,
          'files': ['subs.db'],
        }),
      ),
    );

    final conflict = await service.upload(
      validConfig.copyWith(lastSyncAt: oldSync),
    );
    expect(conflict, isA<SyncConflict>());
    expect((conflict as SyncConflict).direction, SyncDirection.upload);

    final forced = await service.upload(
      validConfig.copyWith(lastSyncAt: oldSync),
      force: true,
    );
    expect(forced, isA<SyncSuccess>());
    expect(
      transport.files['/Cadenza/subs.db'],
      _fakeSqliteBytes('local'),
    );
  });

  test('pull returns SyncConflict when local DB is newer and force replaces safely', () async {
    final subsFile = File(p.join(tempDir.path, 'subs.db'))
      ..writeAsBytesSync(_fakeSqliteBytes('local-newer'));
    File(p.join(tempDir.path, 'subs.db-wal')).writeAsStringSync('stale-wal');
    File(p.join(tempDir.path, 'subs.db-shm')).writeAsStringSync('stale-shm');

    final olderRemoteMs = DateTime.now()
        .subtract(const Duration(hours: 3))
        .toUtc()
        .millisecondsSinceEpoch;
    transport.files['/Cadenza/subs.db'] = _fakeSqliteBytes('remote-older');
    transport.files['/Cadenza/sync_meta.json'] = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'schemaVersion': 1,
          'updatedAtMs': olderRemoteMs,
          'files': ['subs.db'],
        }),
      ),
    );

    final conflict = await service.pull(validConfig);
    expect(conflict, isA<SyncConflict>());
    expect((conflict as SyncConflict).direction, SyncDirection.pull);
    expect(lifecycleEvents, isEmpty);

    final forced = await service.pull(validConfig, force: true);
    expect(forced, isA<SyncSuccess>());
    expect(lifecycleEvents, ['close', 'reopen']);
    expect(subsFile.readAsBytesSync(), _fakeSqliteBytes('remote-older'));
    expect(File(p.join(tempDir.path, 'subs.db-wal')).existsSync(), isFalse);
    expect(File(p.join(tempDir.path, 'subs.db-shm')).existsSync(), isFalse);
  });

  test('pull rejects non-SQLite remote bytes before closing local DBs', () async {
    final subsFile = File(p.join(tempDir.path, 'subs.db'))
      ..writeAsBytesSync(_fakeSqliteBytes('untouched-local'));
    transport.files['/Cadenza/subs.db'] = Uint8List.fromList(
      utf8.encode('<html>not a sqlite file</html>'),
    );

    final outcome = await service.pull(validConfig, force: true);
    expect(outcome, isA<SyncFailure>());
    expect(lifecycleEvents, isEmpty);
    expect(subsFile.readAsBytesSync(), _fakeSqliteBytes('untouched-local'));
  });

  test('pull closes databases before the swap and reopens after all writes', () async {
    File(p.join(tempDir.path, 'subs.db')).writeAsBytesSync(
      _fakeSqliteBytes('local-old'),
    );
    // Remote must be newer than the local file mtime, otherwise the conflict
    // check (no lastSyncAt, no emptiness hook on this service) would fire.
    final remoteMs =
        DateTime.now().toUtc().millisecondsSinceEpoch + 60000;
    transport.files['/Cadenza/subs.db'] = _fakeSqliteBytes('remote-new');
    transport.files['/Cadenza/sync_meta.json'] = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'schemaVersion': 1,
          'updatedAtMs': remoteMs,
          'files': ['subs.db'],
        }),
      ),
    );

    final observed = <String>[];
    final ordering = WebDavSyncService(
      getDbDir: () async => tempDir.path,
      closeDatabases: () async {
        final target = File(p.join(tempDir.path, 'subs.db'));
        final staged = File(p.join(tempDir.path, 'subs.db.synctmp'));
        // While databases are closed the staged bytes are already flushed to
        // disk, but the real target file must still hold the old content.
        observed.add(
          'close:targetOld='
          '${listEquals(target.readAsBytesSync(), _fakeSqliteBytes('local-old'))}',
        );
        observed.add(
          'close:stagedReady='
          '${listEquals(staged.readAsBytesSync(), _fakeSqliteBytes('remote-new'))}',
        );
      },
      reopenDatabases: () async {
        final target = File(p.join(tempDir.path, 'subs.db'));
        // Reopen must happen strictly after the swap fully completed.
        observed.add(
          'reopen:targetNew='
          '${listEquals(target.readAsBytesSync(), _fakeSqliteBytes('remote-new'))}',
        );
      },
      transportFactory: (_) => transport,
      dbFileNames: const ['subs.db', 'settings.db'],
    );

    final outcome = await ordering.pull(validConfig);
    expect(outcome, isA<SyncSuccess>());
    expect(observed, [
      'close:targetOld=true',
      'close:stagedReady=true',
      'reopen:targetNew=true',
    ]);
  });

  test('upload snapshots around close/reopen before any network write', () async {
    File(p.join(tempDir.path, 'subs.db')).writeAsBytesSync(
      _fakeSqliteBytes('subs-v1'),
    );
    transport.onWrite = (remotePath) => lifecycleEvents.add('write:$remotePath');

    final outcome = await service.upload(validConfig);
    expect(outcome, isA<SyncSuccess>());
    expect(lifecycleEvents, [
      'close',
      'reopen',
      'write:/Cadenza/subs.db',
      'write:/Cadenza/sync_meta.json',
    ]);
  });

  test('pull succeeds on a fresh empty install even when local mtime is newer', () async {
    final subsFile = File(p.join(tempDir.path, 'subs.db'))
      ..writeAsBytesSync(_fakeSqliteBytes('local-empty-newer'));
    final olderRemoteMs = DateTime.now()
        .subtract(const Duration(hours: 3))
        .toUtc()
        .millisecondsSinceEpoch;
    transport.files['/Cadenza/subs.db'] = _fakeSqliteBytes('remote-older');
    transport.files['/Cadenza/sync_meta.json'] = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'schemaVersion': 1,
          'updatedAtMs': olderRemoteMs,
          'files': ['subs.db'],
        }),
      ),
    );

    final emptyInstall = WebDavSyncService(
      getDbDir: () async => tempDir.path,
      closeDatabases: () async => lifecycleEvents.add('close'),
      reopenDatabases: () async => lifecycleEvents.add('reopen'),
      transportFactory: (_) => transport,
      dbFileNames: const ['subs.db', 'settings.db'],
      isLocalDataEmpty: () async => true,
    );

    final outcome = await emptyInstall.pull(validConfig);
    expect(outcome, isA<SyncSuccess>());
    expect(subsFile.readAsBytesSync(), _fakeSqliteBytes('remote-older'));
    expect(lifecycleEvents, ['close', 'reopen']);
  });

  test('atomicReplaceLocalDatabases restores original db and wal sidecar on failure', () async {
    final subsFile = File(p.join(tempDir.path, 'subs.db'))
      ..writeAsBytesSync(_fakeSqliteBytes('subs-old'));
    final walFile = File(p.join(tempDir.path, 'subs.db-wal'))
      ..writeAsStringSync('wal-old');

    await expectLater(
      WebDavSyncService.atomicReplaceLocalDatabases(
        dbDir: tempDir.path,
        files: {
          'subs.db': _fakeSqliteBytes('subs-new'),
          'settings.db': _fakeSqliteBytes('settings-new'),
        },
        closeDatabases: () async {
          // Sabotage the staged settings file so the swap fails midway, after
          // subs.db was already replaced and its backups recorded.
          File(p.join(tempDir.path, 'settings.db.synctmp')).deleteSync();
        },
        reopenDatabases: () async => lifecycleEvents.add('reopen'),
      ),
      throwsA(isA<FileSystemException>()),
    );

    // Original database and -wal sidecar must be fully restored.
    expect(subsFile.readAsBytesSync(), _fakeSqliteBytes('subs-old'));
    expect(walFile.readAsStringSync(), 'wal-old');
    expect(lifecycleEvents, ['reopen']);
    final leftovers = tempDir
        .listSync()
        .whereType<File>()
        .where(
          (f) =>
              f.path.endsWith('.syncbak') || f.path.endsWith('.synctmp'),
        );
    expect(leftovers, isEmpty);
  });
}
