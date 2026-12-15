import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier, immutable;

import 'qr_sync_protocol.dart';

enum QrSyncServerPhase {
  idle,
  starting,
  waitingForScan,
  peerConnected,
  transferring,
  completed,
  expired,
  error,
}

@immutable
class QrSyncServerState {
  const QrSyncServerState({
    this.phase = QrSyncServerPhase.idle,
    this.payload,
    this.availableIps = const [],
    this.selectedIp,
    this.peerDeviceName,
    this.appliedFiles = const [],
    this.message,
    this.expiresAt,
  });

  final QrSyncServerPhase phase;
  final QrSyncPayload? payload;
  final List<String> availableIps;
  final String? selectedIp;
  final String? peerDeviceName;
  final List<String> appliedFiles;
  final String? message;
  final DateTime? expiresAt;

  QrSyncServerState copyWith({
    QrSyncServerPhase? phase,
    QrSyncPayload? payload,
    List<String>? availableIps,
    String? selectedIp,
    String? peerDeviceName,
    List<String>? appliedFiles,
    String? message,
    DateTime? expiresAt,
  }) => QrSyncServerState(
    phase: phase ?? this.phase,
    payload: payload ?? this.payload,
    availableIps: availableIps ?? this.availableIps,
    selectedIp: selectedIp ?? this.selectedIp,
    peerDeviceName: peerDeviceName ?? this.peerDeviceName,
    appliedFiles: appliedFiles ?? this.appliedFiles,
    message: message ?? this.message,
    expiresAt: expiresAt ?? this.expiresAt,
  );
}

/// LAN QR-code sync server (desktop side).
///
/// All side effects are injected as function references so the class never
/// touches Riverpod or disk directly and is fully unit-testable with
/// `InternetAddress.loopbackIPv4`.
class QrSyncServer extends ChangeNotifier {
  QrSyncServer({
    required this.snapshotLocalDatabases,
    required this.applyIncomingDatabases,
    required this.getDataSummary,
    required this.readPreferences,
    required this.applyPreferences,
    required this.deviceName,
    required this.appVersion,
    this.bindAddress,
    this.listLocalIps = discoverLanIpv4Addresses,
  });

  static const _maxBodyBytes = 100 * 1024 * 1024; // 100 MB, OOM guard.
  static const _pathHandshake = '/api/v1/handshake';
  static const _pathBundle = '/api/v1/bundle';
  static const _pathAck = '/api/v1/ack';

  final Future<Map<String, Uint8List>> Function() snapshotLocalDatabases;
  final Future<void> Function(Map<String, Uint8List> files)
  applyIncomingDatabases;
  final Future<({int subsCount, int transactionsCount, int fileCount, int totalBytes})>
  Function() getDataSummary;
  final Future<Map<String, dynamic>> Function({required bool includeWebDavConfig})
  readPreferences;
  final Future<void> Function(Map<String, dynamic> prefs) applyPreferences;
  final String deviceName;
  final String appVersion;

  /// Defaults to [InternetAddress.anyIPv4]; unit tests pass
  /// [InternetAddress.loopbackIPv4].
  final InternetAddress? bindAddress;
  final Future<List<String>> Function() listLocalIps;

  QrSyncServerState _state = const QrSyncServerState();
  HttpServer? _server;
  Timer? _expiryTimer;
  String? _token;
  DateTime? _expiresAtUtc;
  bool _disposed = false;

  QrSyncServerState get state => _state;

  /// Enumerates non-loopback IPv4 interfaces, filtered and sorted by
  /// preference: `192.168.x.x` > `10.x.x.x` > `172.16-31.x.x` > others.
  /// Returns an empty list when no non-loopback address exists.
  static Future<List<String>> discoverLanIpv4Addresses() async {
    final addresses = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          final host = address.address;
          if (!_isRoutableIpv4(host)) continue;
          if (!addresses.contains(host)) addresses.add(host);
        }
      }
    } on SocketException {
      return const [];
    }

    int rank(String host) {
      if (host.startsWith('192.168.')) return 0;
      if (host.startsWith('10.')) return 1;
      if (_isPrivate172(host)) return 2;
      return 3;
    }

    addresses.sort((a, b) => rank(a).compareTo(rank(b)));
    return addresses;
  }

  static bool _isRoutableIpv4(String host) {
    final octets = host.split('.');
    if (octets.length != 4) return false;
    for (final octet in octets) {
      final value = int.tryParse(octet);
      if (value == null || value < 0 || value > 255) return false;
    }
    return true;
  }

  static bool _isPrivate172(String host) {
    final octets = host.split('.');
    if (octets.length != 4) return false;
    final second = int.tryParse(octets[1]);
    return octets[0] == '172' && second != null && second >= 16 && second <= 31;
  }

  Future<void> start({
    required QrSyncDirection direction,
    bool includeWebDavConfig = true,
    String? preferredIp,
    Duration ttl = kQrSyncDefaultTtl,
  }) async {
    if (_disposed) {
      throw StateError('QrSyncServer has been disposed.');
    }
    await stop();

    _emit(_state.copyWith(phase: QrSyncServerPhase.starting));

    final token = _generateToken();
    HttpServer server;
    try {
      server = await HttpServer.bind(
        bindAddress ?? InternetAddress.anyIPv4,
        0,
      );
    } on SocketException catch (error) {
      _emit(
        _state.copyWith(
          phase: QrSyncServerPhase.error,
          message: error.message,
        ),
      );
      rethrow;
    }

    _server = server;
    _token = token;
    _expiresAtUtc = DateTime.now().toUtc().add(ttl);
    server.listen(_handleRequest, cancelOnError: true);

    _expiryTimer = Timer(ttl, _handleExpired);

    final effectiveBind = bindAddress ?? InternetAddress.anyIPv4;
    var ips = const ['127.0.0.1'];
    if (!effectiveBind.isLoopback) {
      List<String> discovered;
      try {
        discovered = await listLocalIps();
      } catch (_) {
        discovered = const [];
      }
      if (discovered.isNotEmpty) ips = List<String>.from(discovered);
    }

    final selected =
        (preferredIp != null && ips.contains(preferredIp))
        ? preferredIp
        : (ips.isNotEmpty ? ips.first : null);
    final altHosts = [
      for (final ip in ips)
        if (ip != selected) ip,
    ];

    final payload = QrSyncPayload(
      host: selected ?? '127.0.0.1',
      altHosts: altHosts,
      port: server.port,
      token: token,
      direction: direction,
      deviceName: deviceName,
      expiresAt: _expiresAtUtc!,
      includeWebDavConfig: includeWebDavConfig,
    );

    _emit(
      _state.copyWith(
        phase: QrSyncServerPhase.waitingForScan,
        payload: payload,
        availableIps: ips,
        selectedIp: selected,
        expiresAt: _expiresAtUtc,
      ),
    );
  }

  /// Re-points the QR payload at [ip] without restarting the HTTP server.
  void switchIp(String ip) {
    final payload = _state.payload;
    if (payload == null || ip == _state.selectedIp) return;
    final hosts = payload.candidateHosts;
    if (!hosts.contains(ip)) return;
    final updated = QrSyncPayload(
      host: ip,
      altHosts: [
        for (final host in hosts)
          if (host != ip) host,
      ],
      port: payload.port,
      token: payload.token,
      direction: payload.direction,
      deviceName: payload.deviceName,
      expiresAt: payload.expiresAt,
      includeWebDavConfig: payload.includeWebDavConfig,
    );
    _emit(
      _state.copyWith(
        payload: updated,
        selectedIp: ip,
      ),
    );
  }

  /// Closes the timer and the HTTP server. Safe to call repeatedly.
  Future<void> stop() async {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    final server = _server;
    _server = null;
    _token = null;
    if (server != null) {
      try {
        await server.close(force: true);
      } catch (_) {
        // Already closed or listener errors; stopping is best-effort.
      }
    }
    if (!_disposed && _state.phase != QrSyncServerPhase.idle) {
      _emit(const QrSyncServerState());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _expiryTimer?.cancel();
    _expiryTimer = null;
    final server = _server;
    _server = null;
    if (server != null) {
      unawaited(
        server.close(force: true).catchError((Object _) {
          // Best-effort shutdown during disposal.
        }),
      );
    }
    super.dispose();
  }

  // ---------------------------------------------------------------- state

  void _emit(QrSyncServerState next) {
    _state = next;
    if (!_disposed) notifyListeners();
  }

  // ------------------------------------------------------------- lifecycle

  String _generateToken() {
    final random = Random.secure();
    final bytes = Uint8List(16); // 128-bit -> 32 hex chars.
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = random.nextInt(256);
    }
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  void _handleExpired() {
    unawaited(_closeServerQuietly());
    _emit(_state.copyWith(phase: QrSyncServerPhase.expired));
  }

  Future<void> _closeServerQuietly() async {
    final server = _server;
    _server = null;
    if (server != null) {
      try {
        await server.close(force: true);
      } catch (_) {
        // Ignore shutdown races.
      }
    }
  }

  bool get _isExpired {
    final expiresAt = _expiresAtUtc;
    return expiresAt != null && DateTime.now().toUtc().isAfter(expiresAt);
  }

  // ----------------------------------------------------------- HTTP layer

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      await _route(request);
    } on FormatException catch (error) {
      await _sendJson(request, HttpStatus.badRequest, {'error': error.message});
    } catch (error) {
      _emit(
        _state.copyWith(
          phase: QrSyncServerPhase.error,
          message: error.toString(),
        ),
      );
      try {
        await _sendJson(request, HttpStatus.internalServerError, {
          'error': error.toString(),
        });
      } catch (_) {
        // Response may already be in flight; nothing more to do.
      }
    }
  }

  Future<void> _route(HttpRequest request) async {
    final path = request.uri.path;

    final authorized =
        _token != null &&
        request.headers.value(HttpHeaders.authorizationHeader) ==
            'Bearer $_token';
    if (!authorized) {
      await _sendJson(request, HttpStatus.unauthorized, {'error': 'unauthorized'});
      return;
    }
    if (_isExpired) {
      await _sendJson(request, HttpStatus.gone, {'error': 'expired'});
      return;
    }

    final payload = _state.payload;
    if (payload == null) {
      await _sendJson(request, HttpStatus.conflict, {'error': 'not started'});
      return;
    }

    if (path == _pathHandshake && request.method == 'POST') {
      await _handleHandshake(request, payload);
      return;
    }
    if (path == _pathBundle && request.method == 'GET') {
      await _handleGetBundle(request, payload);
      return;
    }
    if (path == _pathBundle && request.method == 'POST') {
      await _handlePostBundle(request, payload);
      return;
    }
    if (path == _pathAck && request.method == 'POST') {
      await _handleAck(request);
      return;
    }

    await _sendJson(request, HttpStatus.notFound, {'error': 'not found'});
  }

  Future<void> _handleHandshake(
    HttpRequest request,
    QrSyncPayload payload,
  ) async {
    final body = await _readBody(request);
    if (body == null) {
      await _sendJson(request, HttpStatus.requestEntityTooLarge, {
        'error': 'body too large',
      });
      return;
    }
    final json = _decodeJson(body);
    final requestedVersion = json['protocolVersion'];
    if (requestedVersion != null &&
        (requestedVersion is! num ||
            requestedVersion.toInt() != kQrSyncProtocolVersion)) {
      await _sendJson(request, HttpStatus.badRequest, {
        'error': 'protocol version $requestedVersion is not supported',
      });
      return;
    }
    final handshake = QrSyncHandshakeRequest.fromJson(json);

    _emit(
      _state.copyWith(
        phase: QrSyncServerPhase.peerConnected,
        peerDeviceName: handshake.clientDevice,
      ),
    );

    final summary = await getDataSummary();
    final response = QrSyncHandshakeResponse(
      protocolVersion: kQrSyncProtocolVersion,
      direction: payload.direction,
      serverDevice: deviceName,
      subsCount: summary.subsCount,
      transactionsCount: summary.transactionsCount,
      fileCount: summary.fileCount,
      totalBytes: summary.totalBytes,
      includeWebDavConfig: payload.includeWebDavConfig,
    );
    await _sendJson(request, HttpStatus.ok, response.toJson());
  }

  Future<void> _handleGetBundle(
    HttpRequest request,
    QrSyncPayload payload,
  ) async {
    if (payload.direction != QrSyncDirection.desktopToMobile) {
      await _sendJson(request, HttpStatus.conflict, {
        'error': 'bundle download is only allowed for d2m sessions',
      });
      return;
    }

    _emit(_state.copyWith(phase: QrSyncServerPhase.transferring));

    final files = await snapshotLocalDatabases();
    final preferences = await readPreferences(
      includeWebDavConfig: payload.includeWebDavConfig,
    );
    final bundle = QrSyncBundle.fromRawFiles(
      deviceName: deviceName,
      appVersion: appVersion,
      rawFiles: files,
      preferences: preferences,
    );
    await _sendJson(request, HttpStatus.ok, bundle.toJson());
  }

  Future<void> _handlePostBundle(
    HttpRequest request,
    QrSyncPayload payload,
  ) async {
    if (payload.direction != QrSyncDirection.mobileToDesktop) {
      await _sendJson(request, HttpStatus.conflict, {
        'error': 'bundle upload is only allowed for m2d sessions',
      });
      return;
    }

    _emit(_state.copyWith(phase: QrSyncServerPhase.transferring));

    final body = await _readBody(request);
    if (body == null) {
      _emit(
        _state.copyWith(
          phase: QrSyncServerPhase.error,
          message: 'Incoming bundle exceeds 100 MB limit.',
        ),
      );
      await _sendJson(request, HttpStatus.requestEntityTooLarge, {
        'error': 'bundle too large',
      });
      return;
    }

    final json = _decodeJson(body);
    final bundle = QrSyncBundle.fromJson(json);
    final Map<String, Uint8List> decoded;
    try {
      decoded = bundle.decodeAndVerify();
    } on FormatException catch (error) {
      _emit(
        _state.copyWith(
          phase: QrSyncServerPhase.error,
          message: error.message,
        ),
      );
      await _sendJson(request, HttpStatus.badRequest, {'error': error.message});
      return;
    }

    await applyIncomingDatabases(decoded);
    await applyPreferences(bundle.preferences);

    final appliedFiles = decoded.keys.toList(growable: false);
    final ack = QrSyncAck(
      status: QrSyncAck.okStatus,
      appliedFiles: appliedFiles,
      completedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    _emit(
      _state.copyWith(
        phase: QrSyncServerPhase.completed,
        appliedFiles: appliedFiles,
      ),
    );
    await _sendJson(request, HttpStatus.ok, ack.toJson());
  }

  Future<void> _handleAck(HttpRequest request) async {
    final body = await _readBody(request);
    if (body == null) {
      await _sendJson(request, HttpStatus.requestEntityTooLarge, {
        'error': 'body too large',
      });
      return;
    }
    final ack = QrSyncAck.fromJson(_decodeJson(body));
    if (ack.isOk) {
      _emit(
        _state.copyWith(
          phase: QrSyncServerPhase.completed,
          appliedFiles: ack.appliedFiles,
        ),
      );
    } else {
      _emit(
        _state.copyWith(
          phase: QrSyncServerPhase.error,
          message: ack.message,
        ),
      );
    }
    await _sendJson(request, HttpStatus.ok, {'received': true});
  }

  // -------------------------------------------------------------- helpers

  Map<String, dynamic> _decodeJson(List<int> body) {
    final decoded = jsonDecode(utf8.decode(body));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object.');
    }
    return decoded;
  }

  /// Reads the request body up to [_maxBodyBytes]; returns null when the
  /// declared or actual size exceeds the cap.
  Future<List<int>?> _readBody(HttpRequest request) async {
    if (request.contentLength > _maxBodyBytes) return null;
    final builder = BytesBuilder(copy: false);
    var received = 0;
    await for (final chunk in request) {
      received += chunk.length;
      if (received > _maxBodyBytes) return null;
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  Future<void> _sendJson(HttpRequest request, int status, Object? json) async {
    request.response.statusCode = status;
    request.response.headers.contentType = ContentType.json;
    if (json != null) {
      request.response.add(utf8.encode(jsonEncode(json)));
    }
    await request.response.close();
  }
}
