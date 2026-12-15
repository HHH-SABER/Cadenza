import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show immutable;

import 'webdav_sync_service.dart';

const kQrSyncScheme = 'cadenza-sync';
const kQrSyncProtocolVersion = 1;
const kQrSyncDefaultTtl = Duration(minutes: 5);

enum QrSyncDirection {
  desktopToMobile('d2m'),
  mobileToDesktop('m2d');

  const QrSyncDirection(this.wireCode);

  final String wireCode;

  static QrSyncDirection? fromWire(String? code) {
    for (final value in values) {
      if (value.wireCode == code) return value;
    }
    return null;
  }
}

@immutable
class QrSyncPayload {
  const QrSyncPayload({
    required this.host,
    this.altHosts = const [],
    required this.port,
    required this.token,
    required this.direction,
    required this.deviceName,
    required this.expiresAt,
    required this.includeWebDavConfig,
  });

  final String host;
  final List<String> altHosts;
  final int port;
  final String token;
  final QrSyncDirection direction;
  final String deviceName;

  /// Always stored as UTC; compare with [isExpiredAt] which normalizes both
  /// sides.
  final DateTime expiresAt;
  final bool includeWebDavConfig;

  /// Builds `cadenza-sync://v1?h=...&p=...&t=...&d=...&n=...&e=...&w=1|0`
  /// with an optional `a=` param (comma-separated [altHosts], only when
  /// non-empty). All query values are percent-encoded by [Uri].
  String toQrUri() {
    final params = <String, String>{
      'h': host,
      'p': port.toString(),
      't': token,
      'd': direction.wireCode,
      'n': deviceName,
      'e': expiresAt.toUtc().millisecondsSinceEpoch.toString(),
      'w': includeWebDavConfig ? '1' : '0',
    };
    final alts = altHosts
        .map((h) => h.trim())
        .where((h) => h.isNotEmpty)
        .toList(growable: false);
    if (alts.isNotEmpty) {
      params['a'] = alts.join(',');
    }
    return Uri(
      scheme: kQrSyncScheme,
      host: 'v1',
      queryParameters: params,
    ).toString();
  }

  static QrSyncPayload? tryParse(String raw) {
    final Uri uri;
    try {
      uri = Uri.parse(raw.trim());
    } on FormatException {
      return null;
    }
    if (uri.scheme != kQrSyncScheme || uri.host != 'v1') return null;

    final q = uri.queryParameters;
    final host = q['h']?.trim() ?? '';
    if (host.isEmpty) return null;

    final port = int.tryParse(q['p'] ?? '');
    if (port == null || port <= 0 || port > 65535) return null;

    final token = q['t']?.trim() ?? '';
    if (token.isEmpty) return null;

    final direction = QrSyncDirection.fromWire(q['d']);
    if (direction == null) return null;

    final deviceName = q['n'] ?? '';
    final expiresMs = int.tryParse(q['e'] ?? '');
    if (expiresMs == null) return null;
    final expiresAt = DateTime.fromMillisecondsSinceEpoch(
      expiresMs,
      isUtc: true,
    );

    final altHosts = (q['a'] ?? '')
        .split(',')
        .map((h) => h.trim())
        .where((h) => h.isNotEmpty)
        .toList(growable: false);

    return QrSyncPayload(
      host: host,
      altHosts: altHosts,
      port: port,
      token: token,
      direction: direction,
      deviceName: deviceName,
      expiresAt: expiresAt,
      includeWebDavConfig: q['w'] != '0',
    );
  }

  bool isExpiredAt([DateTime? now]) {
    final at = (now ?? DateTime.now()).toUtc();
    return !at.isBefore(expiresAt.toUtc());
  }

  bool get isExpired => isExpiredAt();

  /// Deduplicated, order-preserving `[host, ...altHosts]`.
  List<String> get candidateHosts {
    final result = <String>[];
    void add(String candidate) {
      final trimmed = candidate.trim();
      if (trimmed.isNotEmpty && !result.contains(trimmed)) {
        result.add(trimmed);
      }
    }

    add(host);
    altHosts.forEach(add);
    return result;
  }
}

@immutable
class QrSyncDataSummary {
  const QrSyncDataSummary({
    required this.subsCount,
    required this.transactionsCount,
    required this.fileCount,
    required this.totalBytes,
  });

  factory QrSyncDataSummary.fromJson(Map<String, dynamic> json) {
    return QrSyncDataSummary(
      subsCount: (json['subsCount'] as num?)?.toInt() ?? 0,
      transactionsCount: (json['transactionsCount'] as num?)?.toInt() ?? 0,
      fileCount: (json['fileCount'] as num?)?.toInt() ?? 0,
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
    );
  }

  final int subsCount;
  final int transactionsCount;
  final int fileCount;
  final int totalBytes;

  Map<String, dynamic> toJson() => {
    'subsCount': subsCount,
    'transactionsCount': transactionsCount,
    'fileCount': fileCount,
    'totalBytes': totalBytes,
  };
}

@immutable
class QrSyncHandshakeRequest {
  const QrSyncHandshakeRequest({
    required this.clientDevice,
    required this.clientPlatform,
    required this.appVersion,
  });

  factory QrSyncHandshakeRequest.fromJson(Map<String, dynamic> json) {
    return QrSyncHandshakeRequest(
      clientDevice: json['clientDevice'] as String? ?? '',
      clientPlatform: json['clientPlatform'] as String? ?? '',
      appVersion: json['appVersion'] as String? ?? '',
    );
  }

  final String clientDevice;
  final String clientPlatform;
  final String appVersion;

  Map<String, dynamic> toJson() => {
    'protocolVersion': kQrSyncProtocolVersion,
    'clientDevice': clientDevice,
    'clientPlatform': clientPlatform,
    'appVersion': appVersion,
  };
}

@immutable
class QrSyncHandshakeResponse {
  const QrSyncHandshakeResponse({
    required this.protocolVersion,
    required this.direction,
    required this.serverDevice,
    required this.subsCount,
    required this.transactionsCount,
    required this.fileCount,
    required this.totalBytes,
    required this.includeWebDavConfig,
  });

  factory QrSyncHandshakeResponse.fromJson(Map<String, dynamic> json) {
    return QrSyncHandshakeResponse(
      protocolVersion: (json['protocolVersion'] as num?)?.toInt() ?? 1,
      direction:
          QrSyncDirection.fromWire(json['direction'] as String?) ??
          QrSyncDirection.desktopToMobile,
      serverDevice: json['serverDevice'] as String? ?? '',
      subsCount: (json['subsCount'] as num?)?.toInt() ?? 0,
      transactionsCount: (json['transactionsCount'] as num?)?.toInt() ?? 0,
      fileCount: (json['fileCount'] as num?)?.toInt() ?? 0,
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
      includeWebDavConfig: json['includeWebDavConfig'] == true,
    );
  }

  final int protocolVersion;
  final QrSyncDirection direction;
  final String serverDevice;
  final int subsCount;
  final int transactionsCount;
  final int fileCount;
  final int totalBytes;
  final bool includeWebDavConfig;

  Map<String, dynamic> toJson() => {
    'protocolVersion': protocolVersion,
    'direction': direction.wireCode,
    'serverDevice': serverDevice,
    'subsCount': subsCount,
    'transactionsCount': transactionsCount,
    'fileCount': fileCount,
    'totalBytes': totalBytes,
    'includeWebDavConfig': includeWebDavConfig,
  };
}

@immutable
class QrSyncBundle {
  const QrSyncBundle({
    required this.protocolVersion,
    required this.deviceName,
    required this.appVersion,
    required this.createdAtMs,
    required this.files,
    required this.fileChecksums,
    this.preferences = const {},
  });

  factory QrSyncBundle.fromRawFiles({
    required String deviceName,
    required String appVersion,
    required Map<String, Uint8List> rawFiles,
    Map<String, dynamic> preferences = const {},
    int protocolVersion = kQrSyncProtocolVersion,
  }) {
    final files = <String, String>{};
    final checksums = <String, String>{};
    rawFiles.forEach((name, bytes) {
      files[name] = base64Encode(bytes);
      checksums[name] = sha256.convert(bytes).toString();
    });
    return QrSyncBundle(
      protocolVersion: protocolVersion,
      deviceName: deviceName,
      appVersion: appVersion,
      createdAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
      files: files,
      fileChecksums: checksums,
      preferences: preferences,
    );
  }

  factory QrSyncBundle.fromJson(Map<String, dynamic> json) {
    return QrSyncBundle(
      protocolVersion: (json['protocolVersion'] as num?)?.toInt() ?? 1,
      deviceName: json['deviceName'] as String? ?? '',
      appVersion: json['appVersion'] as String? ?? '',
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      files: _decodeStringMap(json['files']),
      fileChecksums: _decodeStringMap(json['fileChecksums']),
      preferences: _decodePreferences(json['preferences']),
    );
  }

  final int protocolVersion;
  final String deviceName;
  final String appVersion;
  final int createdAtMs;

  /// File name -> Base64 encoded content.
  final Map<String, String> files;

  /// File name -> 64-char lowercase SHA-256 hex digest.
  final Map<String, String> fileChecksums;
  final Map<String, dynamic> preferences;

  /// Decodes every entry and verifies integrity end to end:
  /// - [files] must be non-empty;
  /// - every entry must have a matching checksum entry;
  /// - Base64 must decode and the SHA-256 digest must match exactly;
  /// - every file must pass [WebDavSyncService.isValidSqliteBytes].
  /// Throws [FormatException] on the first violation.
  Map<String, Uint8List> decodeAndVerify() {
    if (files.isEmpty) {
      throw const FormatException('Bundle contains no database files.');
    }
    final decoded = <String, Uint8List>{};
    for (final entry in files.entries) {
      final name = entry.key;
      final expected = fileChecksums[name];
      if (expected == null || expected.isEmpty) {
        throw FormatException('Missing checksum for file "$name".');
      }
      final Uint8List bytes;
      try {
        bytes = base64Decode(entry.value);
      } on FormatException {
        throw FormatException('File "$name" is not valid Base64 data.');
      }
      final actual = sha256.convert(bytes).toString();
      if (actual != expected.toLowerCase()) {
        throw FormatException('Checksum mismatch for file "$name".');
      }
      if (!WebDavSyncService.isValidSqliteBytes(bytes)) {
        throw FormatException(
          'File "$name" is not a valid SQLite database.',
        );
      }
      decoded[name] = bytes;
    }
    return decoded;
  }

  Map<String, dynamic> toJson() => {
    'protocolVersion': protocolVersion,
    'deviceName': deviceName,
    'appVersion': appVersion,
    'createdAtMs': createdAtMs,
    'files': files,
    'fileChecksums': fileChecksums,
    'preferences': preferences,
  };

  static Map<String, String> _decodeStringMap(Object? raw) {
    if (raw is Map) {
      return {
        for (final MapEntry(:key, :value) in raw.entries)
          if (value is String) key.toString(): value,
      };
    }
    return const {};
  }

  static Map<String, dynamic> _decodePreferences(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return {for (final MapEntry(:key, :value) in raw.entries) key.toString(): value};
    }
    return const {};
  }
}

@immutable
class QrSyncAck {
  const QrSyncAck({
    required this.status,
    required this.appliedFiles,
    required this.completedAtMs,
    this.message,
  });

  factory QrSyncAck.fromJson(Map<String, dynamic> json) {
    final rawFiles = json['appliedFiles'];
    return QrSyncAck(
      status: json['status'] as String? ?? errorStatus,
      appliedFiles: [
        if (rawFiles is List)
          for (final item in rawFiles)
            if (item is String && item.isNotEmpty) item,
      ],
      completedAtMs: (json['completedAtMs'] as num?)?.toInt() ?? 0,
      message: json['message'] as String?,
    );
  }

  static const okStatus = 'ok';
  static const errorStatus = 'error';

  /// Either [okStatus] or [errorStatus].
  final String status;
  final List<String> appliedFiles;
  final int completedAtMs;
  final String? message;

  bool get isOk => status == okStatus;

  Map<String, dynamic> toJson() => {
    'status': status,
    'appliedFiles': appliedFiles,
    'completedAtMs': completedAtMs,
    'message': message,
  };
}

class QrSyncException implements Exception {
  const QrSyncException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() =>
      statusCode == null
      ? 'QrSyncException: $message'
      : 'QrSyncException($statusCode): $message';
}
