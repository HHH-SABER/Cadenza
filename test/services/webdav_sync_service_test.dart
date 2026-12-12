import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cadenza/services/webdav_sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _FakeWebDavTransport implements WebDavTransport {
  final Map<String, Uint8List> files = {};
  final Set<String> dirs = {};
  bool shouldFailPing = false;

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
}
