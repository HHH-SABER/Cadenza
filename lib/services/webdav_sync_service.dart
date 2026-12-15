import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webdav_client/webdav_client.dart' as webdav;

const defaultNutstoreWebDavUrl = 'https://dav.jianguoyun.com/dav/';

class WebDavConfig {
  const WebDavConfig({
    this.url = defaultNutstoreWebDavUrl,
    this.username = '',
    this.password = '',
    this.lastSyncAt,
  });

  final String url;
  final String username;
  final String password;
  final DateTime? lastSyncAt;

  bool get isConfigured =>
      url.trim().isNotEmpty &&
      username.trim().isNotEmpty &&
      password.isNotEmpty;

  WebDavConfig copyWith({
    String? url,
    String? username,
    String? password,
    DateTime? lastSyncAt,
    bool clearLastSync = false,
  }) => WebDavConfig(
    url: url ?? this.url,
    username: username ?? this.username,
    password: password ?? this.password,
    lastSyncAt: clearLastSync ? null : (lastSyncAt ?? this.lastSyncAt),
  );
}

class SyncMetadata {
  const SyncMetadata({
    required this.schemaVersion,
    required this.updatedAtMs,
    required this.files,
  });

  factory SyncMetadata.fromJson(Map<String, dynamic> json) {
    final rawFiles = json['files'];
    final files = <String>[
      if (rawFiles is List)
        for (final item in rawFiles)
          if (item is String && item.isNotEmpty) item,
    ];
    return SyncMetadata(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      files: files,
    );
  }

  final int schemaVersion;
  final int updatedAtMs;
  final List<String> files;

  DateTime get updatedAt =>
      DateTime.fromMillisecondsSinceEpoch(updatedAtMs, isUtc: true).toLocal();

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'updatedAtMs': updatedAtMs,
    'files': files,
  };
}

enum SyncDirection { upload, pull }

sealed class SyncOutcome {
  const SyncOutcome();
}

final class SyncSuccess extends SyncOutcome {
  const SyncSuccess({required this.syncedAt, required this.syncedFiles});

  final DateTime syncedAt;
  final List<String> syncedFiles;
}

final class SyncConflict extends SyncOutcome {
  const SyncConflict({
    required this.remoteUpdatedAt,
    required this.localTimestamp,
    required this.direction,
  });

  final DateTime remoteUpdatedAt;
  final DateTime? localTimestamp;
  final SyncDirection direction;
}

final class SyncFailure extends SyncOutcome {
  const SyncFailure({required this.message});

  final String message;
}

abstract class WebDavTransport {
  Future<void> testConnection();
  Future<void> ensureDirectory(String remoteDir);
  Future<List<String>> listFiles(String remoteDir);
  Future<Uint8List?> readBytes(String remotePath);
  Future<void> writeBytes(String remotePath, Uint8List bytes);
}

class PackageWebDavTransport implements WebDavTransport {
  PackageWebDavTransport(WebDavConfig config)
    : _client = webdav.newClient(
        config.url.trim(),
        user: config.username.trim(),
        password: config.password,
      ) {
    _client.setConnectTimeout(15000);
    _client.setReceiveTimeout(30000);
  }

  final webdav.Client _client;

  @override
  Future<void> testConnection() => _client.ping();

  @override
  Future<void> ensureDirectory(String remoteDir) => _client.mkdir(remoteDir);

  @override
  Future<List<String>> listFiles(String remoteDir) async {
    try {
      final items = await _client.readDir(remoteDir);
      return [
        for (final item in items)
          if (!(item.isDir ?? false) && (item.name?.isNotEmpty ?? false))
            item.name!,
      ];
    } catch (e) {
      if (_isNotFound(e)) return const [];
      rethrow;
    }
  }

  @override
  Future<Uint8List?> readBytes(String remotePath) async {
    try {
      final bytes = await _client.read(remotePath);
      return Uint8List.fromList(bytes);
    } catch (e) {
      if (_isNotFound(e)) return null;
      rethrow;
    }
  }

  @override
  Future<void> writeBytes(String remotePath, Uint8List bytes) =>
      _client.write(remotePath, bytes);

  bool _isNotFound(Object error) {
    final text = error.toString();
    return text.contains('404') || text.toLowerCase().contains('not found');
  }
}

class WebDavConfigStore {
  static const _keyUrl = 'webdav_url';
  static const _keyUser = 'webdav_user';
  static const _keyPassword = 'webdav_password';
  static const _keyLastSyncMs = 'webdav_last_sync_ms';

  Future<WebDavConfig> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ms = prefs.getInt(_keyLastSyncMs);
      return WebDavConfig(
        url: prefs.getString(_keyUrl) ?? defaultNutstoreWebDavUrl,
        username: prefs.getString(_keyUser) ?? '',
        password: prefs.getString(_keyPassword) ?? '',
        lastSyncAt: ms == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal(),
      );
    } catch (_) {
      return const WebDavConfig();
    }
  }

  Future<void> save(WebDavConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUrl, config.url.trim());
    await prefs.setString(_keyUser, config.username.trim());
    await prefs.setString(_keyPassword, config.password);
    if (config.lastSyncAt != null) {
      await prefs.setInt(
        _keyLastSyncMs,
        config.lastSyncAt!.toUtc().millisecondsSinceEpoch,
      );
    } else {
      await prefs.remove(_keyLastSyncMs);
    }
  }

  Future<void> updateLastSync(DateTime at) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyLastSyncMs, at.toUtc().millisecondsSinceEpoch);
  }
}

class WebDavSyncService {
  WebDavSyncService({
    required Future<String> Function() getDbDir,
    required Future<void> Function() closeDatabases,
    required Future<void> Function() reopenDatabases,
    WebDavTransport Function(WebDavConfig config)? transportFactory,
    this.dbFileNames = defaultDbFileNames,
    this.isLocalDataEmpty,
  }) : _getDbDir = getDbDir,
       _closeDatabases = closeDatabases,
       _reopenDatabases = reopenDatabases,
       _transportFactory = transportFactory ?? PackageWebDavTransport.new;

  static const remoteDir = '/Cadenza';
  static const metaFileName = 'sync_meta.json';
  static const metaPath = '$remoteDir/$metaFileName';
  static const defaultDbFileNames = [
    'subs.db',
    'settings.db',
    'transactions.db',
    'brands.db',
  ];
  static const _sqliteHeader = <int>[
    0x53, 0x51, 0x4C, 0x69, 0x74, 0x65, 0x20, 0x66,
    0x6F, 0x72, 0x6D, 0x61, 0x74, 0x20, 0x33, 0x00,
  ];
  static const _conflictToleranceMs = 2000;

  final Future<String> Function() _getDbDir;
  final Future<void> Function() _closeDatabases;
  final Future<void> Function() _reopenDatabases;
  final WebDavTransport Function(WebDavConfig config) _transportFactory;
  final List<String> dbFileNames;
  final Future<bool> Function()? isLocalDataEmpty;

  static bool isValidSqliteBytes(Uint8List bytes) {
    if (bytes.length < _sqliteHeader.length) return false;
    for (var i = 0; i < _sqliteHeader.length; i++) {
      if (bytes[i] != _sqliteHeader[i]) return false;
    }
    return true;
  }

  /// Takes a consistent on-disk snapshot of every database listed in
  /// [dbFileNames]. The databases are closed first so SQLite flushes WAL
  /// content into the main file, the bytes are read and validated, and the
  /// databases are always reopened in a `finally` block. Reusable directly
  /// by LAN QR-code sync.
  static Future<Map<String, Uint8List>> snapshotLocalDatabases({
    required String dbDir,
    required List<String> dbFileNames,
    required Future<void> Function() closeDatabases,
    required Future<void> Function() reopenDatabases,
  }) async {
    final snapshots = <String, Uint8List>{};
    try {
      await closeDatabases();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      for (final name in dbFileNames) {
        final file = File(p.join(dbDir, name));
        if (!file.existsSync()) continue;
        final bytes = await file.readAsBytes();
        if (!isValidSqliteBytes(bytes)) continue;
        snapshots[name] = bytes;
      }
    } finally {
      await reopenDatabases();
    }
    return snapshots;
  }

  /// Atomically replaces the local database files with [files].
  ///
  /// Every entry is validated in memory first so corrupt bytes never touch
  /// disk. The new content is staged as `<name>.synctmp` files and flushed,
  /// the databases are closed, then the swap happens under closed handles:
  /// existing targets and their `-wal`/`-shm`/`-journal` sidecars are renamed
  /// to `<file>.syncbak` before the staged files take their place. Any
  /// failure rolls everything back to the `.syncbak` copies; databases are
  /// always reopened in a `finally` block. Reusable directly by LAN QR sync.
  static Future<void> atomicReplaceLocalDatabases({
    required String dbDir,
    required Map<String, Uint8List> files,
    required Future<void> Function() closeDatabases,
    required Future<void> Function() reopenDatabases,
  }) async {
    // 1) Validate everything in memory before touching the filesystem.
    for (final MapEntry(:key, :value) in files.entries) {
      if (!isValidSqliteBytes(value)) {
        throw FormatException(
          'Database file $key is not a valid SQLite database.',
        );
      }
    }

    final dir = Directory(dbDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    // 2) Stage every file as <name>.synctmp and flush it to disk.
    for (final MapEntry(:key, :value) in files.entries) {
      final staged = File(p.join(dbDir, '$key.synctmp'));
      if (staged.existsSync()) staged.deleteSync();
      await staged.writeAsBytes(value, flush: true);
    }

    // 3) Close databases so no handle keeps the old inodes alive.
    await closeDatabases();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final backups = <(File target, File backup)>[];
    try {
      // 4) Back up targets and sidecars, then swap the staged files in.
      for (final name in files.keys) {
        for (final suffix in const ['', '-wal', '-shm', '-journal']) {
          final target = File(p.join(dbDir, '$name$suffix'));
          final backup = File(p.join(dbDir, '$name$suffix.syncbak'));
          if (backup.existsSync()) backup.deleteSync();
          if (target.existsSync()) {
            target.renameSync(backup.path);
            backups.add((target, backup));
          }
        }
        File(p.join(dbDir, '$name.synctmp')).renameSync(
          p.join(dbDir, name),
        );
      }
      // Swap fully succeeded: the backups are no longer needed.
      for (final (_, backup) in backups) {
        if (backup.existsSync()) backup.deleteSync();
      }
    } catch (_) {
      // 5) Roll back: drop partial targets and staged files, restore every
      // .syncbak (databases and sidecars alike) to its original name.
      for (final name in files.keys) {
        final target = File(p.join(dbDir, name));
        if (target.existsSync()) target.deleteSync();
        final staged = File(p.join(dbDir, '$name.synctmp'));
        if (staged.existsSync()) staged.deleteSync();
      }
      for (final (target, backup) in backups.reversed) {
        if (backup.existsSync()) {
          if (target.existsSync()) target.deleteSync();
          backup.renameSync(target.path);
        }
      }
      rethrow;
    } finally {
      // 6) Clean up any leftover staged files and always reopen databases.
      for (final name in files.keys) {
        final staged = File(p.join(dbDir, '$name.synctmp'));
        if (staged.existsSync()) staged.deleteSync();
      }
      await reopenDatabases();
    }
  }

  Future<SyncOutcome> testConnection(WebDavConfig config) async {
    if (!config.isConfigured) {
      return const SyncFailure(message: 'WebDAV credentials are incomplete.');
    }
    try {
      await _transportFactory(config).testConnection();
      return SyncSuccess(syncedAt: DateTime.now(), syncedFiles: const []);
    } catch (e) {
      return SyncFailure(message: e.toString());
    }
  }

  Future<SyncOutcome> upload(WebDavConfig config, {bool force = false}) async {
    if (!config.isConfigured) {
      return const SyncFailure(message: 'WebDAV credentials are incomplete.');
    }
    try {
      final transport = _transportFactory(config);
      await transport.ensureDirectory(remoteDir);

      final remoteFiles = await transport.listFiles(remoteDir);
      final remoteMeta = remoteFiles.contains(metaFileName)
          ? await _readRemoteMeta(transport)
          : null;

      if (!force && remoteMeta != null) {
        final localSyncMs = config.lastSyncAt?.toUtc().millisecondsSinceEpoch;
        if (localSyncMs == null ||
            remoteMeta.updatedAtMs > localSyncMs + _conflictToleranceMs) {
          return SyncConflict(
            remoteUpdatedAt: remoteMeta.updatedAt,
            localTimestamp: config.lastSyncAt,
            direction: SyncDirection.upload,
          );
        }
      }

      final dbDir = await _getDbDir();
      // Snapshot while databases are closed briefly, then reopen before the
      // network transfer so uploads do not keep local DBs locked.
      final stagedUploads = await snapshotLocalDatabases(
        dbDir: dbDir,
        dbFileNames: dbFileNames,
        closeDatabases: _closeDatabases,
        reopenDatabases: _reopenDatabases,
      );

      if (stagedUploads.isEmpty) {
        return const SyncFailure(message: 'No local database files to upload.');
      }

      for (final MapEntry(:key, :value) in stagedUploads.entries) {
        await transport.writeBytes('$remoteDir/$key', value);
      }

      final now = DateTime.now();
      final meta = SyncMetadata(
        schemaVersion: 1,
        updatedAtMs: now.toUtc().millisecondsSinceEpoch,
        files: stagedUploads.keys.toList(),
      );
      final metaBytes = Uint8List.fromList(utf8.encode(jsonEncode(meta.toJson())));
      await transport.writeBytes(metaPath, metaBytes);

      return SyncSuccess(
        syncedAt: now,
        syncedFiles: stagedUploads.keys.toList(),
      );
    } catch (e) {
      return SyncFailure(message: e.toString());
    }
  }

  Future<SyncOutcome> pull(WebDavConfig config, {bool force = false}) async {
    if (!config.isConfigured) {
      return const SyncFailure(message: 'WebDAV credentials are incomplete.');
    }
    try {
      final transport = _transportFactory(config);
      final remoteFiles = await transport.listFiles(remoteDir);
      if (remoteFiles.isEmpty) {
        return const SyncFailure(message: 'No backup found in /Cadenza.');
      }

      final remoteMeta = remoteFiles.contains(metaFileName)
          ? await _readRemoteMeta(transport)
          : null;

      final dbDir = await _getDbDir();
      if (!force && remoteMeta != null) {
        final localLatestMod = _latestLocalModTime(dbDir);
        final localSyncMs = config.lastSyncAt?.toUtc().millisecondsSinceEpoch;
        final remoteMs = remoteMeta.updatedAtMs + _conflictToleranceMs;
        final localModMs = localLatestMod
            ?.toUtc()
            .millisecondsSinceEpoch;

        if (localSyncMs == null &&
            isLocalDataEmpty != null &&
            await isLocalDataEmpty!()) {
          // Fresh install with empty local databases: pulling is always safe,
          // never report a conflict even if the local files look "newer".
        } else if (localSyncMs == null) {
          // No lastSyncAt and emptiness unknown: fall back to the plain
          // local-mtime vs remote-updatedAt comparison.
          if (localModMs != null && localModMs > remoteMs) {
            return SyncConflict(
              remoteUpdatedAt: remoteMeta.updatedAt,
              localTimestamp: localLatestMod,
              direction: SyncDirection.pull,
            );
          }
        } else {
          // With a known lastSyncAt, only flag a conflict when local changes
          // postdate BOTH the last sync and the remote snapshot.
          if (localModMs != null &&
              localModMs > localSyncMs + _conflictToleranceMs &&
              localModMs > remoteMs) {
            return SyncConflict(
              remoteUpdatedAt: remoteMeta.updatedAt,
              localTimestamp: localLatestMod,
              direction: SyncDirection.pull,
            );
          }
        }
      }

      final candidates = remoteMeta != null && remoteMeta.files.isNotEmpty
          ? remoteMeta.files
          : [
              for (final name in dbFileNames)
                if (remoteFiles.contains(name)) name,
            ];

      final downloaded = <String, Uint8List>{};
      for (final name in candidates) {
        if (!dbFileNames.contains(name)) continue;
        final bytes = await transport.readBytes('$remoteDir/$name');
        if (bytes == null) continue;
        if (!isValidSqliteBytes(bytes)) {
          return SyncFailure(
            message: 'Remote file $name is not a valid SQLite database.',
          );
        }
        downloaded[name] = bytes;
      }

      if (downloaded.isEmpty) {
        return const SyncFailure(
          message: 'No valid database files found on WebDAV.',
        );
      }

      await atomicReplaceLocalDatabases(
        dbDir: dbDir,
        files: downloaded,
        closeDatabases: _closeDatabases,
        reopenDatabases: _reopenDatabases,
      );

      return SyncSuccess(
        syncedAt: remoteMeta?.updatedAt ?? DateTime.now(),
        syncedFiles: downloaded.keys.toList(),
      );
    } catch (e) {
      return SyncFailure(message: e.toString());
    }
  }

  Future<SyncMetadata?> _readRemoteMeta(WebDavTransport transport) async {
    final bytes = await transport.readBytes(metaPath);
    if (bytes == null) return null;
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map<String, dynamic>) {
        return SyncMetadata.fromJson(decoded);
      }
    } catch (_) {
      // Ignore malformed metadata and treat as absent.
    }
    return null;
  }

  /// Latest modification time across each database file and its `-wal`
  /// sidecar. In WAL mode the main `.db` mtime may lag behind actual writes,
  /// so the `-wal` timestamp must be considered as well.
  DateTime? _latestLocalModTime(String dbDir) {
    DateTime? latest;
    for (final name in dbFileNames) {
      for (final suffix in const ['', '-wal']) {
        final file = File(p.join(dbDir, '$name$suffix'));
        if (!file.existsSync()) continue;
        final mod = file.lastModifiedSync();
        if (latest == null || mod.isAfter(latest)) {
          latest = mod;
        }
      }
    }
    return latest;
  }
}
