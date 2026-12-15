import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable;

import 'qr_sync_protocol.dart';

enum QrSyncClientStep {
  connecting,
  handshaking,
  transferring,
  applying,
  confirming,
  completed,
  failed,
}

@immutable
class QrSyncConnectedSession {
  const QrSyncConnectedSession({
    required this.host,
    required this.port,
    required this.token,
    required this.payload,
    required this.handshakeResponse,
  });

  final String host;
  final int port;
  final String token;
  final QrSyncPayload payload;
  final QrSyncHandshakeResponse handshakeResponse;
}

@immutable
class QrSyncClientResult {
  const QrSyncClientResult({
    required this.direction,
    required this.appliedFiles,
    required this.appliedPreferences,
    required this.peerDeviceName,
  });

  final QrSyncDirection direction;
  final List<String> appliedFiles;
  final Map<String, dynamic> appliedPreferences;
  final String peerDeviceName;
}

/// LAN QR-code sync client (mobile side).
///
/// The default [HttpClient] factory forces `DIRECT` proxy resolution so that
/// a VPN/system proxy on the phone cannot intercept traffic to the desktop's
/// LAN IPv4 address, and applies a 15s connection timeout.
class QrSyncClient {
  QrSyncClient({HttpClient Function()? httpClientFactory})
    : _httpClientFactory = httpClientFactory ?? _defaultHttpClientFactory;

  static const _handshakeTimeout = Duration(seconds: 15);
  static const _transferTimeout = Duration(seconds: 60);
  static const _ackTimeout = Duration(seconds: 15);

  final HttpClient Function() _httpClientFactory;

  static HttpClient _defaultHttpClientFactory() {
    final client = HttpClient();
    // Key: bypass any system/VPN proxy and connect straight to the LAN IP.
    client.findProxy = (_) => 'DIRECT';
    client.connectionTimeout = const Duration(seconds: 15);
    return client;
  }

  /// Tries every host in [QrSyncPayload.candidateHosts] in order.
  ///
  /// `401`/`410` are terminal (bad token / expired QR) and thrown without
  /// retrying other candidates; only connection-level failures fall through
  /// to the next candidate host.
  Future<QrSyncConnectedSession> connectAndHandshake(
    QrSyncPayload payload, {
    required String clientDevice,
    required String clientPlatform,
    required String appVersion,
  }) async {
    if (payload.isExpired) {
      throw const QrSyncException('QR code expired');
    }
    final handshake = QrSyncHandshakeRequest(
      clientDevice: clientDevice,
      clientPlatform: clientPlatform,
      appVersion: appVersion,
    );
    final handshakeBody = utf8.encode(jsonEncode(handshake.toJson()));

    Object? lastError;
    for (final host in payload.candidateHosts) {
      final uri = Uri.parse(
        'http://$host:${payload.port}/api/v1/handshake',
      );
      try {
        final result = await _send(
          'POST',
          uri,
          token: payload.token,
          body: handshakeBody,
          timeout: _handshakeTimeout,
        );
        if (result.statusCode == HttpStatus.unauthorized) {
          throw const QrSyncException('Invalid sync token', statusCode: 401);
        }
        if (result.statusCode == HttpStatus.gone) {
          throw const QrSyncException('QR code expired', statusCode: 410);
        }
        if (result.statusCode != HttpStatus.ok) {
          lastError = QrSyncException(
            'Handshake failed with HTTP ${result.statusCode}',
            statusCode: result.statusCode,
          );
          continue;
        }
        final decoded = jsonDecode(result.body);
        if (decoded is! Map<String, dynamic>) {
          lastError = const QrSyncException('Malformed handshake response.');
          continue;
        }
        return QrSyncConnectedSession(
          host: host,
          port: payload.port,
          token: payload.token,
          payload: payload,
          handshakeResponse: QrSyncHandshakeResponse.fromJson(decoded),
        );
      } on QrSyncException {
        rethrow;
      } catch (error) {
        lastError = error;
        continue;
      }
    }
    throw QrSyncException('Unable to reach the desktop device: $lastError');
  }

  /// Runs the data transfer for an established [session].
  Future<QrSyncClientResult> executeSync(
    QrSyncConnectedSession session, {
    required Future<Map<String, Uint8List>> Function() snapshotLocalDatabases,
    required Future<void> Function(Map<String, Uint8List> files)
    applyIncomingDatabases,
    required Future<Map<String, dynamic>> Function({
      required bool includeWebDavConfig,
    })
    readPreferences,
    required Future<void> Function(Map<String, dynamic> prefs) applyPreferences,
    required String deviceName,
    required String appVersion,
    void Function(QrSyncClientStep step)? onStep,
  }) {
    final direction = session.payload.direction;
    if (direction == QrSyncDirection.desktopToMobile) {
      return _executeDesktopToMobile(
        session,
        applyIncomingDatabases: applyIncomingDatabases,
        applyPreferences: applyPreferences,
        onStep: onStep,
      );
    }
    return _executeMobileToDesktop(
      session,
      snapshotLocalDatabases: snapshotLocalDatabases,
      readPreferences: readPreferences,
      deviceName: deviceName,
      appVersion: appVersion,
      onStep: onStep,
    );
  }

  // ------------------------------------------------------- desktop -> mobile

  Future<QrSyncClientResult> _executeDesktopToMobile(
    QrSyncConnectedSession session, {
    required Future<void> Function(Map<String, Uint8List> files)
    applyIncomingDatabases,
    required Future<void> Function(Map<String, dynamic> prefs) applyPreferences,
    void Function(QrSyncClientStep step)? onStep,
  }) async {
    onStep?.call(QrSyncClientStep.transferring);

    final Map<String, Uint8List> decoded;
    final Map<String, dynamic> preferences;
    try {
      final result = await _send(
        'GET',
        Uri.parse('http://${session.host}:${session.port}/api/v1/bundle'),
        token: session.token,
        timeout: _transferTimeout,
      );
      if (result.statusCode != HttpStatus.ok) {
        throw QrSyncException(
          'Bundle download failed with HTTP ${result.statusCode}',
          statusCode: result.statusCode,
        );
      }
      final json = jsonDecode(result.body);
      if (json is! Map<String, dynamic>) {
        throw const QrSyncException('Malformed bundle response.');
      }
      final bundle = QrSyncBundle.fromJson(json);
      decoded = bundle.decodeAndVerify();
      preferences = bundle.preferences;
    } on Object catch (error) {
      await _sendErrorAckBestEffort(session, error);
      onStep?.call(QrSyncClientStep.failed);
      rethrow;
    }

    onStep?.call(QrSyncClientStep.applying);
    try {
      await applyIncomingDatabases(decoded);
      await applyPreferences(preferences);
    } on Object catch (error) {
      await _sendErrorAckBestEffort(session, error);
      onStep?.call(QrSyncClientStep.failed);
      rethrow;
    }

    onStep?.call(QrSyncClientStep.confirming);
    final appliedFiles = decoded.keys.toList(growable: false);
    await _sendAck(
      session,
      QrSyncAck(
        status: QrSyncAck.okStatus,
        appliedFiles: appliedFiles,
        completedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
      ),
    );

    onStep?.call(QrSyncClientStep.completed);
    return QrSyncClientResult(
      direction: QrSyncDirection.desktopToMobile,
      appliedFiles: appliedFiles,
      appliedPreferences: preferences,
      peerDeviceName: session.handshakeResponse.serverDevice,
    );
  }

  // ------------------------------------------------------- mobile -> desktop

  Future<QrSyncClientResult> _executeMobileToDesktop(
    QrSyncConnectedSession session, {
    required Future<Map<String, Uint8List>> Function() snapshotLocalDatabases,
    required Future<Map<String, dynamic>> Function({
      required bool includeWebDavConfig,
    })
    readPreferences,
    required String deviceName,
    required String appVersion,
    void Function(QrSyncClientStep step)? onStep,
  }) async {
    onStep?.call(QrSyncClientStep.transferring);

    final files = await snapshotLocalDatabases();
    final preferences = await readPreferences(
      includeWebDavConfig: session.payload.includeWebDavConfig,
    );
    final bundle = QrSyncBundle.fromRawFiles(
      deviceName: deviceName,
      appVersion: appVersion,
      rawFiles: files,
      preferences: preferences,
    );
    final result = await _send(
      'POST',
      Uri.parse('http://${session.host}:${session.port}/api/v1/bundle'),
      token: session.token,
      body: utf8.encode(jsonEncode(bundle.toJson())),
      timeout: _transferTimeout,
    );

    onStep?.call(QrSyncClientStep.confirming);
    if (result.statusCode != HttpStatus.ok) {
      onStep?.call(QrSyncClientStep.failed);
      throw QrSyncException(
        'Bundle upload failed with HTTP ${result.statusCode}',
        statusCode: result.statusCode,
      );
    }
    final json = jsonDecode(result.body);
    if (json is! Map<String, dynamic>) {
      onStep?.call(QrSyncClientStep.failed);
      throw const QrSyncException('Malformed ack response.');
    }
    final ack = QrSyncAck.fromJson(json);
    if (!ack.isOk) {
      onStep?.call(QrSyncClientStep.failed);
      throw QrSyncException(ack.message ?? 'Sync rejected by desktop.');
    }

    onStep?.call(QrSyncClientStep.completed);
    return QrSyncClientResult(
      direction: QrSyncDirection.mobileToDesktop,
      appliedFiles: ack.appliedFiles,
      appliedPreferences: preferences,
      peerDeviceName: session.handshakeResponse.serverDevice,
    );
  }

  // -------------------------------------------------------------- helpers

  Future<({int statusCode, String body})> _send(
    String method,
    Uri uri, {
    required String token,
    required Duration timeout,
    List<int>? body,
  }) async {
    final client = _httpClientFactory();
    try {
      final request = await client.openUrl(method, uri);
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $token',
      );
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(body);
      }
      final response = await request.close().timeout(timeout);
      final text = await utf8.decoder.bind(response).join();
      return (statusCode: response.statusCode, body: text);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _sendAck(
    QrSyncConnectedSession session,
    QrSyncAck ack,
  ) async {
    final result = await _send(
      'POST',
      Uri.parse('http://${session.host}:${session.port}/api/v1/ack'),
      token: session.token,
      body: utf8.encode(jsonEncode(ack.toJson())),
      timeout: _ackTimeout,
    );
    if (result.statusCode != HttpStatus.ok) {
      throw QrSyncException(
        'Ack was rejected with HTTP ${result.statusCode}',
        statusCode: result.statusCode,
      );
    }
  }

  Future<void> _sendErrorAckBestEffort(
    QrSyncConnectedSession session,
    Object error,
  ) async {
    try {
      await _sendAck(
        session,
        QrSyncAck(
          status: QrSyncAck.errorStatus,
          appliedFiles: const [],
          completedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
          message: error.toString(),
        ),
      );
    } on Object {
      // Best-effort only; the original error is rethrown by the caller.
    }
  }
}
