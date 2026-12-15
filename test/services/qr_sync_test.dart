import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cadenza/services/qr_sync_client.dart';
import 'package:cadenza/services/qr_sync_protocol.dart';
import 'package:cadenza/services/qr_sync_server.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds bytes that start with the real SQLite magic header
/// (`SQLite format 3\x00`) so they pass `isValidSqliteBytes`.
Uint8List _sqliteBytes(int seed, [int length = 256]) {
  final header = utf8.encode('SQLite format 3\x00');
  final bytes = Uint8List(length);
  bytes.setRange(0, header.length, header);
  for (var i = header.length; i < length; i++) {
    bytes[i] = (seed * 31 + i) & 0xff;
  }
  return bytes;
}

/// Mutable capture for the server-side / client-side apply callbacks.
class _CapturedApply {
  final Map<String, Uint8List> files = <String, Uint8List>{};
  final List<Map<String, dynamic>> preferences = <Map<String, dynamic>>[];
}

QrSyncServer _createServer({
  Map<String, Uint8List> dbFiles = const <String, Uint8List>{},
  Map<String, dynamic> preferences = const <String, dynamic>{},
  _CapturedApply? applyCapture,
}) {
  return QrSyncServer(
    snapshotLocalDatabases: () async => dbFiles,
    applyIncomingDatabases: (files) async {
      applyCapture?.files.addAll(files);
    },
    getDataSummary: () async => (
      subsCount: 7,
      transactionsCount: 42,
      fileCount: dbFiles.length,
      totalBytes: dbFiles.values.fold(0, (sum, bytes) => sum + bytes.length),
    ),
    readPreferences: ({required includeWebDavConfig}) async => preferences,
    applyPreferences: (prefs) async {
      applyCapture?.preferences.add(prefs);
    },
    deviceName: 'Desktop-PC',
    appVersion: '2.2.0+82',
    bindAddress: InternetAddress.loopbackIPv4,
  );
}

/// Polls [condition] for up to 3 seconds; the ack round-trip crosses sockets
/// so the final server phase is observed asynchronously.
Future<void> _waitUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  group('QrSyncPayload', () {
    test('toQrUri and tryParse round-trip every field', () {
      final expiresAt = DateTime.utc(2026, 12, 31, 8, 30);
      final payload = QrSyncPayload(
        host: '192.168.1.10',
        altHosts: const <String>['192.168.1.11', '10.0.0.5'],
        port: 41234,
        token: 'abc123token',
        direction: QrSyncDirection.mobileToDesktop,
        deviceName: '我的电脑',
        expiresAt: expiresAt,
        includeWebDavConfig: true,
      );

      final parsed = QrSyncPayload.tryParse(payload.toQrUri());
      expect(parsed, isNotNull);
      expect(parsed!.host, '192.168.1.10');
      expect(parsed.altHosts, const <String>['192.168.1.11', '10.0.0.5']);
      expect(parsed.port, 41234);
      expect(parsed.token, 'abc123token');
      expect(parsed.direction, QrSyncDirection.mobileToDesktop);
      expect(parsed.deviceName, '我的电脑');
      expect(parsed.expiresAt, expiresAt);
      expect(parsed.includeWebDavConfig, isTrue);
    });

    test('round trip without altHosts and with WebDAV excluded', () {
      final payload = QrSyncPayload(
        host: '10.0.0.2',
        port: 8080,
        token: 'tok',
        direction: QrSyncDirection.desktopToMobile,
        deviceName: 'PC',
        expiresAt: DateTime.utc(2030),
        includeWebDavConfig: false,
      );

      final parsed = QrSyncPayload.tryParse(payload.toQrUri());
      expect(parsed, isNotNull);
      expect(parsed!.altHosts, isEmpty);
      expect(parsed.includeWebDavConfig, isFalse);
      expect(parsed.direction, QrSyncDirection.desktopToMobile);
    });

    test('candidateHosts is deduplicated, trimmed and order preserving', () {
      final payload = QrSyncPayload(
        host: '192.168.1.10',
        altHosts: const <String>[' 192.168.1.10 ', '10.0.0.5', ''],
        port: 1,
        token: 't',
        direction: QrSyncDirection.desktopToMobile,
        deviceName: 'PC',
        expiresAt: DateTime.utc(2030),
        includeWebDavConfig: true,
      );
      expect(payload.candidateHosts, const <String>['192.168.1.10', '10.0.0.5']);
    });

    test('malformed URIs are rejected with null', () {
      // Wrong scheme.
      expect(
        QrSyncPayload.tryParse(
          'https://v1?h=1.2.3.4&p=40510&t=tok&d=d2m&e=1&w=1',
        ),
        isNull,
      );
      // Missing host.
      expect(
        QrSyncPayload.tryParse(
          'cadenza-sync://v1?p=40510&t=tok&d=d2m&e=1&w=1',
        ),
        isNull,
      );
      // Non-numeric port.
      expect(
        QrSyncPayload.tryParse(
          'cadenza-sync://v1?h=1.2.3.4&p=abc&t=tok&d=d2m&e=1&w=1',
        ),
        isNull,
      );
      // Missing token.
      expect(
        QrSyncPayload.tryParse(
          'cadenza-sync://v1?h=1.2.3.4&p=40510&d=d2m&e=1&w=1',
        ),
        isNull,
      );
      // Unknown direction wire code.
      expect(
        QrSyncPayload.tryParse(
          'cadenza-sync://v1?h=1.2.3.4&p=40510&t=tok&d=xx&e=1&w=1',
        ),
        isNull,
      );
      // Missing expiry timestamp.
      expect(
        QrSyncPayload.tryParse(
          'cadenza-sync://v1?h=1.2.3.4&p=40510&t=tok&d=d2m&w=1',
        ),
        isNull,
      );
    });

    test('isExpiredAt treats the exact deadline as expired', () {
      final payload = QrSyncPayload(
        host: '192.168.1.10',
        port: 40000,
        token: 'tok',
        direction: QrSyncDirection.desktopToMobile,
        deviceName: 'PC',
        expiresAt: DateTime.utc(2026, 6, 1, 12),
        includeWebDavConfig: true,
      );
      expect(payload.isExpiredAt(DateTime.utc(2026, 5, 31)), isFalse);
      expect(payload.isExpiredAt(DateTime.utc(2026, 6, 1, 12)), isTrue);
      expect(payload.isExpiredAt(DateTime.utc(2026, 6, 2)), isTrue);
    });
  });

  group('QrSyncBundle', () {
    test('fromRawFiles + decodeAndVerify restores the exact bytes', () {
      final raw = <String, Uint8List>{
        'subs.db': _sqliteBytes(1),
        'settings.db': _sqliteBytes(2),
      };
      final bundle = QrSyncBundle.fromRawFiles(
        deviceName: 'Desktop-PC',
        appVersion: '2.2.0+82',
        rawFiles: raw,
        preferences: const <String, dynamic>{'locale': 'zh'},
      );

      final decoded = bundle.decodeAndVerify();
      expect(decoded.keys.toSet(), raw.keys.toSet());
      for (final entry in raw.entries) {
        expect(decoded[entry.key], entry.value);
      }
      expect(bundle.preferences, const <String, dynamic>{'locale': 'zh'});
    });

    test('tampered Base64 content throws FormatException', () {
      final bundle = QrSyncBundle.fromRawFiles(
        deviceName: 'Desktop-PC',
        appVersion: '2.2.0+82',
        rawFiles: <String, Uint8List>{'subs.db': _sqliteBytes(3)},
      );
      final base64 = bundle.files['subs.db']!;
      final replacement = base64.startsWith('A') ? 'B' : 'A';
      final json = bundle.toJson()
        ..['files'] = <String, String>{
          'subs.db': replacement + base64.substring(1),
        };

      final broken = QrSyncBundle.fromJson(json);
      expect(broken.decodeAndVerify, throwsA(isA<FormatException>()));
    });

    test('tampered checksum throws FormatException', () {
      final bundle = QrSyncBundle.fromRawFiles(
        deviceName: 'Desktop-PC',
        appVersion: '2.2.0+82',
        rawFiles: <String, Uint8List>{'subs.db': _sqliteBytes(4)},
      );
      final json = bundle.toJson()
        ..['fileChecksums'] = <String, String>{'subs.db': '0' * 64};

      final broken = QrSyncBundle.fromJson(json);
      expect(broken.decodeAndVerify, throwsA(isA<FormatException>()));
    });

    test('valid checksum but non-SQLite bytes throws FormatException', () {
      final bytes = Uint8List(128)..fillRange(0, 128, 0x61);
      final bundle = QrSyncBundle(
        protocolVersion: 1,
        deviceName: 'Desktop-PC',
        appVersion: '2.2.0+82',
        createdAtMs: 0,
        files: <String, String>{'subs.db': base64Encode(bytes)},
        fileChecksums: <String, String>{
          'subs.db': sha256.convert(bytes).toString(),
        },
      );

      expect(bundle.decodeAndVerify, throwsA(isA<FormatException>()));
    });
  });

  group('QrSyncServer + QrSyncClient over loopback', () {
    test('desktop -> mobile transfer completes with ack', () async {
      final dbFiles = <String, Uint8List>{
        'subs.db': _sqliteBytes(11),
        'transactions.db': _sqliteBytes(12),
      };
      final preferences = <String, dynamic>{'locale': 'zh', 'theme': 'dark'};
      final clientAppliedFiles = <String, Uint8List>{};
      final clientAppliedPreferences = <Map<String, dynamic>>[];

      final server = _createServer(dbFiles: dbFiles, preferences: preferences);
      addTearDown(server.dispose);
      await server.start(direction: QrSyncDirection.desktopToMobile);
      expect(server.state.phase, QrSyncServerPhase.waitingForScan);
      final payload = server.state.payload!;

      final client = QrSyncClient();
      final session = await client.connectAndHandshake(
        payload,
        clientDevice: 'Test-Phone',
        clientPlatform: 'android',
        appVersion: '2.2.0+82',
      );
      expect(session.handshakeResponse.serverDevice, 'Desktop-PC');
      expect(session.handshakeResponse.subsCount, 7);
      expect(session.handshakeResponse.transactionsCount, 42);
      expect(session.handshakeResponse.fileCount, 2);
      expect(
        session.handshakeResponse.direction,
        QrSyncDirection.desktopToMobile,
      );
      expect(server.state.phase, QrSyncServerPhase.peerConnected);
      expect(server.state.peerDeviceName, 'Test-Phone');

      final result = await client.executeSync(
        session,
        snapshotLocalDatabases: () async => const <String, Uint8List>{},
        applyIncomingDatabases: (files) async {
          clientAppliedFiles.addAll(files);
        },
        readPreferences: ({required includeWebDavConfig}) async =>
            const <String, dynamic>{},
        applyPreferences: (prefs) async {
          clientAppliedPreferences.add(prefs);
        },
        deviceName: 'Test-Phone',
        appVersion: '2.2.0+82',
      );

      expect(result.direction, QrSyncDirection.desktopToMobile);
      expect(result.peerDeviceName, 'Desktop-PC');
      expect(result.appliedFiles, unorderedEquals(dbFiles.keys.toList()));
      expect(result.appliedPreferences, preferences);
      expect(clientAppliedFiles.keys.toSet(), dbFiles.keys.toSet());
      for (final entry in dbFiles.entries) {
        expect(clientAppliedFiles[entry.key], entry.value);
      }
      expect(clientAppliedPreferences, <Map<String, dynamic>>[preferences]);

      await _waitUntil(
        () => server.state.phase == QrSyncServerPhase.completed,
      );
      expect(server.state.phase, QrSyncServerPhase.completed);
      expect(server.state.appliedFiles, unorderedEquals(result.appliedFiles));
    });

    test('mobile -> desktop upload applies the snapshot and acks ok', () async {
      final phoneFiles = <String, Uint8List>{
        'subs.db': _sqliteBytes(21),
        'settings.db': _sqliteBytes(22),
      };
      final phonePreferences = <String, dynamic>{'locale': 'en'};
      final desktopApply = _CapturedApply();

      final server = _createServer(applyCapture: desktopApply);
      addTearDown(server.dispose);
      await server.start(direction: QrSyncDirection.mobileToDesktop);

      final client = QrSyncClient();
      final session = await client.connectAndHandshake(
        server.state.payload!,
        clientDevice: 'Test-Phone',
        clientPlatform: 'android',
        appVersion: '2.2.0+82',
      );
      expect(
        session.handshakeResponse.direction,
        QrSyncDirection.mobileToDesktop,
      );

      final result = await client.executeSync(
        session,
        snapshotLocalDatabases: () async => phoneFiles,
        applyIncomingDatabases: (files) async {},
        readPreferences: ({required includeWebDavConfig}) async =>
            phonePreferences,
        applyPreferences: (prefs) async {},
        deviceName: 'Test-Phone',
        appVersion: '2.2.0+82',
      );

      expect(result.direction, QrSyncDirection.mobileToDesktop);
      expect(result.peerDeviceName, 'Desktop-PC');
      expect(result.appliedFiles, unorderedEquals(phoneFiles.keys.toList()));
      expect(result.appliedPreferences, phonePreferences);
      expect(desktopApply.files.keys.toSet(), phoneFiles.keys.toSet());
      for (final entry in phoneFiles.entries) {
        expect(desktopApply.files[entry.key], entry.value);
      }
      expect(desktopApply.preferences, <Map<String, dynamic>>[phonePreferences]);

      await _waitUntil(
        () => server.state.phase == QrSyncServerPhase.completed,
      );
      expect(server.state.phase, QrSyncServerPhase.completed);
      expect(server.state.appliedFiles, unorderedEquals(result.appliedFiles));
    });
  });

  group('QrSync security and lifecycle', () {
    test('wrong bearer token is rejected with 401', () async {
      final server = _createServer();
      addTearDown(server.dispose);
      await server.start(direction: QrSyncDirection.desktopToMobile);
      final real = server.state.payload!;

      final forged = QrSyncPayload(
        host: real.host,
        port: real.port,
        token: 'deadbeefdeadbeefdeadbeefdeadbeef',
        direction: real.direction,
        deviceName: real.deviceName,
        expiresAt: real.expiresAt,
        includeWebDavConfig: real.includeWebDavConfig,
      );

      final client = QrSyncClient();
      await expectLater(
        client.connectAndHandshake(
          forged,
          clientDevice: 'Test-Phone',
          clientPlatform: 'android',
          appVersion: '2.2.0+82',
        ),
        throwsA(
          isA<QrSyncException>().having(
            (error) => error.statusCode,
            'statusCode',
            401,
          ),
        ),
      );
      expect(server.state.phase, QrSyncServerPhase.waitingForScan);
    });

    test('expired session answers 410 and the client surfaces it', () async {
      // Deterministic stand-in that mirrors QrSyncServer's expired-session
      // response (`_route` -> `_isExpired` -> 410 Gone), so the client
      // contract can be asserted without racing the server's TTL timer.
      final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => http.close(force: true));
      http.listen((request) async {
        request.response.statusCode = HttpStatus.gone;
        request.response.headers.contentType = ContentType.json;
        request.response.add(
          utf8.encode(jsonEncode(<String, String>{'error': 'expired'})),
        );
        await request.response.close();
      });

      final payload = QrSyncPayload(
        host: '127.0.0.1',
        port: http.port,
        token: 'a' * 32,
        direction: QrSyncDirection.desktopToMobile,
        deviceName: 'Desktop-PC',
        expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
        includeWebDavConfig: false,
      );

      final client = QrSyncClient();
      await expectLater(
        client.connectAndHandshake(
          payload,
          clientDevice: 'Test-Phone',
          clientPlatform: 'android',
          appVersion: '2.2.0+82',
        ),
        throwsA(
          isA<QrSyncException>().having(
            (error) => error.statusCode,
            'statusCode',
            410,
          ),
        ),
      );
    });

    test('wrong-direction bundle download is rejected with 409', () async {
      final server = _createServer();
      addTearDown(server.dispose);
      await server.start(direction: QrSyncDirection.mobileToDesktop);
      final payload = server.state.payload!;

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.getUrl(
        Uri.parse('http://${payload.host}:${payload.port}/api/v1/bundle'),
      );
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${payload.token}',
      );
      final response = await request.close();
      expect(response.statusCode, HttpStatus.conflict);
      await response.drain<void>();
    });

    test('server transitions to the expired phase once the ttl elapses',
        () async {
      final server = _createServer();
      addTearDown(server.dispose);
      await server.start(
        direction: QrSyncDirection.desktopToMobile,
        ttl: const Duration(milliseconds: 120),
      );
      expect(server.state.phase, QrSyncServerPhase.waitingForScan);

      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(server.state.phase, QrSyncServerPhase.expired);
    });
  });
}
