import 'dart:async';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:qr_flutter/qr_flutter.dart';

import '../providers/subs_controller.dart';
import '../providers/transactions_controller.dart';
import '../providers/webdav_sync_provider.dart';
import '../services/qr_sync_protocol.dart';
import '../services/qr_sync_server.dart';
import '../services/webdav_sync_service.dart';

/// Opens the desktop-side QR sync sheet: a rounded [Dialog] on wide
/// viewports, a modal bottom sheet on narrow ones.
Future<void> showDesktopQrSyncSheet(BuildContext context) {
  final isWide = MediaQuery.sizeOf(context).width >= 600;
  if (isWide) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: const QrSyncDesktopSheet(),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const QrSyncDesktopSheet(),
  );
}

/// Desktop side of the LAN QR-code sync flow: hosts a temporary
/// [QrSyncServer], shows the pairing QR code and mirrors the server's
/// live state. The server touches Riverpod only inside async callbacks
/// (never during `build`).
class QrSyncDesktopSheet extends ConsumerStatefulWidget {
  const QrSyncDesktopSheet({super.key});

  @override
  ConsumerState<QrSyncDesktopSheet> createState() =>
      _QrSyncDesktopSheetState();
}

class _QrSyncDesktopSheetState extends ConsumerState<QrSyncDesktopSheet> {
  QrSyncServer? _server;
  Timer? _countdownTimer;
  QrSyncDirection _direction = QrSyncDirection.desktopToMobile;
  bool _includeWebDav = true;

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrapServer());
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    final server = _server;
    _server = null;
    if (server != null) {
      server.removeListener(_onServerStateChanged);
      unawaited(server.stop());
      server.dispose();
    }
    super.dispose();
  }

  void _onServerStateChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _bootstrapServer() async {
    final packageInfo = await PackageInfo.fromPlatform();
    final hooks = ref.read(localDbSyncHooksProvider);
    final server = QrSyncServer(
      snapshotLocalDatabases: () async {
        final dbDir = await hooks.getDbDir();
        return WebDavSyncService.snapshotLocalDatabases(
          dbDir: dbDir,
          dbFileNames: WebDavSyncService.defaultDbFileNames,
          closeDatabases: hooks.closeDatabases,
          reopenDatabases: hooks.reopenDatabases,
        );
      },
      applyIncomingDatabases: (files) async {
        final dbDir = await hooks.getDbDir();
        await WebDavSyncService.atomicReplaceLocalDatabases(
          dbDir: dbDir,
          files: files,
          closeDatabases: hooks.closeDatabases,
          reopenDatabases: hooks.reopenDatabases,
        );
      },
      getDataSummary: _readDataSummary,
      readPreferences: _readPreferences,
      applyPreferences: _applyPreferences,
      deviceName: Platform.localHostname,
      appVersion: '${packageInfo.version} (${packageInfo.buildNumber})',
    );
    server.addListener(_onServerStateChanged);
    if (!mounted) {
      server.dispose();
      return;
    }
    setState(() => _server = server);
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {});
      }
    });
    await _restartServer();
  }

  Future<({int subsCount, int transactionsCount, int fileCount, int totalBytes})>
      _readDataSummary() async {
    var subsCount = 0;
    var transactionsCount = 0;
    try {
      subsCount = (await ref.read(subsControllerProvider.future)).length;
    } catch (_) {
      // Controllers may be unavailable mid-sync; report as empty.
    }
    try {
      transactionsCount =
          (await ref.read(transactionsControllerProvider.future)).length;
    } catch (_) {
      // Same as above.
    }
    var fileCount = 0;
    var totalBytes = 0;
    try {
      final dbDir = await ref.read(localDbSyncHooksProvider).getDbDir();
      for (final name in WebDavSyncService.defaultDbFileNames) {
        final file = File(p.join(dbDir, name));
        if (file.existsSync()) {
          fileCount++;
          totalBytes += file.lengthSync();
        }
      }
    } catch (_) {
      // Sizes are informational only; never fail the handshake for them.
    }
    return (
      subsCount: subsCount,
      transactionsCount: transactionsCount,
      fileCount: fileCount,
      totalBytes: totalBytes,
    );
  }

  Future<Map<String, dynamic>> _readPreferences({
    required bool includeWebDavConfig,
  }) async {
    final prefs = <String, dynamic>{
      'locale': context.locale.toString(),
    };
    if (includeWebDavConfig) {
      try {
        final config = await ref.read(webDavConfigControllerProvider.future);
        if (config.isConfigured) {
          prefs['webdav'] = <String, dynamic>{
            'url': config.url,
            'username': config.username,
            'password': config.password,
          };
        }
      } catch (_) {
        // Leave the WebDAV block out if the config cannot be loaded.
      }
    }
    return prefs;
  }

  Future<void> _applyPreferences(Map<String, dynamic> prefs) async {
    final localeCode = prefs['locale'];
    if (localeCode is String && localeCode.isNotEmpty && mounted) {
      for (final supported in context.supportedLocales) {
        if (_localeMatches(supported, localeCode)) {
          if (supported != context.locale) {
            await context.setLocale(supported);
          }
          break;
        }
      }
    }
    if (!mounted) return;
    final webdav = prefs['webdav'];
    if (webdav is Map) {
      final url = (webdav['url'] as String?) ?? '';
      final config = WebDavConfig(
        url: url.trim().isEmpty ? defaultNutstoreWebDavUrl : url.trim(),
        username: (webdav['username'] as String?) ?? '',
        password: (webdav['password'] as String?) ?? '',
      );
      await ref
          .read(webDavConfigControllerProvider.notifier)
          .saveConfig(config);
      ref.invalidate(webDavConfigControllerProvider);
    }
  }

  /// Matches [code] (e.g. `zh`, `zh_CN`) against a supported [locale],
  /// accepting a bare language code when the locale has no country.
  bool _localeMatches(Locale locale, String code) {
    if (locale.toString() == code) return true;
    final parts = code.split('_');
    if (locale.languageCode != parts.first) return false;
    final country = parts.length > 1 ? parts.last : null;
    return locale.countryCode == null || locale.countryCode == country;
  }

  Future<void> _restartServer() async {
    final server = _server;
    if (server == null) return;
    try {
      await server.start(
        direction: _direction,
        includeWebDavConfig: _includeWebDav,
      );
    } catch (_) {
      // start() already published the failure through its state.
    }
  }

  void _handleDirectionChanged(Set<QrSyncDirection> selection) {
    final next = selection.first;
    if (next == _direction) return;
    setState(() => _direction = next);
    unawaited(_restartServer());
  }

  void _handleIncludeWebDavChanged(bool value) {
    setState(() => _includeWebDav = value);
    unawaited(_restartServer());
  }

  Future<void> _copyPairingLink(QrSyncPayload payload) async {
    await Clipboard.setData(ClipboardData(text: payload.toQrUri()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('qr_sync.link_copied'.tr())),
    );
  }

  String? _remainingLabel(DateTime? expiresAt) {
    final at = expiresAt;
    if (at == null) return null;
    final remaining = at.difference(DateTime.now());
    if (remaining.isNegative) return '00:00';
    final minutes = remaining.inMinutes;
    final seconds = remaining.inSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final server = _server;

    final Widget body;
    if (server == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = ListenableBuilder(
        listenable: server,
        builder: (context, _) {
          final state = server.state;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.qr_code_2_outlined, color: cs.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'qr_sync.desktop_title'.tr(),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'dialogs.cancel'.tr(),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'qr_sync.desktop_subtitle'.tr(),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<QrSyncDirection>(
                segments: [
                  ButtonSegment(
                    value: QrSyncDirection.desktopToMobile,
                    label: Text('qr_sync.direction_d2m'.tr()),
                  ),
                  ButtonSegment(
                    value: QrSyncDirection.mobileToDesktop,
                    label: Text('qr_sync.direction_m2d'.tr()),
                  ),
                ],
                selected: {_direction},
                onSelectionChanged: _handleDirectionChanged,
              ),
              SwitchListTile(
                value: _includeWebDav,
                onChanged: _handleIncludeWebDavChanged,
                title: Text('qr_sync.include_webdav'.tr()),
                contentPadding: EdgeInsets.zero,
              ),
              const SizedBox(height: 12),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: _buildQr(state),
                ),
              ),
              if (state.availableIps.length > 1) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey<String>('qr-ip-${state.selectedIp}'),
                  initialValue: state.selectedIp,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'qr_sync.select_ip'.tr(),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final ip in state.availableIps)
                      DropdownMenuItem(value: ip, child: Text(ip)),
                  ],
                  onChanged: (ip) {
                    if (ip != null) {
                      server.switchIp(ip);
                    }
                  },
                ),
              ],
              const SizedBox(height: 12),
              _buildStatusBadge(context, state),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(_restartServer()),
                      icon: const Icon(Icons.refresh, size: 18),
                      label: Text('qr_sync.refresh_qr'.tr()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: state.payload == null
                          ? null
                          : () =>
                              unawaited(_copyPairingLink(state.payload!)),
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      label: Text('qr_sync.copy_link'.tr()),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      );
    }

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
        child: SingleChildScrollView(child: body),
      ),
    );
  }

  Widget _buildQr(QrSyncServerState state) {
    final payload = state.payload;
    if (payload == null) {
      return const SizedBox(
        width: 220,
        height: 220,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return QrImageView(
      data: payload.toQrUri(),
      size: 220,
      errorCorrectionLevel: QrErrorCorrectLevel.M,
    );
  }

  Widget _buildStatusBadge(BuildContext context, QrSyncServerState state) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final (String label, IconData icon, Color background, Color foreground) =
        switch (state.phase) {
      QrSyncServerPhase.starting ||
      QrSyncServerPhase.idle => (
        'qr_sync.status_starting'.tr(),
        Icons.hourglass_top_outlined,
        cs.surfaceContainerHighest,
        cs.onSurface,
      ),
      QrSyncServerPhase.waitingForScan => (
        'qr_sync.status_waiting_for_scan'.tr(),
        Icons.qr_code_scanner_outlined,
        cs.primaryContainer,
        cs.onPrimaryContainer,
      ),
      QrSyncServerPhase.peerConnected => (
        'qr_sync.status_peer_connected'.tr(args: [state.peerDeviceName ?? '']),
        Icons.smartphone_outlined,
        cs.primaryContainer,
        cs.onPrimaryContainer,
      ),
      QrSyncServerPhase.transferring => (
        'qr_sync.status_transferring'.tr(),
        Icons.sync_outlined,
        cs.secondaryContainer,
        cs.onSecondaryContainer,
      ),
      QrSyncServerPhase.completed => (
        'qr_sync.status_completed'.tr(),
        Icons.check_circle_outline,
        cs.primaryContainer,
        cs.onPrimaryContainer,
      ),
      QrSyncServerPhase.expired => (
        'qr_sync.status_expired'.tr(),
        Icons.schedule_outlined,
        cs.errorContainer,
        cs.onErrorContainer,
      ),
      QrSyncServerPhase.error => (
        'qr_sync.status_error'.tr(args: [state.message ?? '']),
        Icons.error_outline,
        cs.errorContainer,
        cs.onErrorContainer,
      ),
    };
    final showCountdown =
        state.phase == QrSyncServerPhase.waitingForScan ||
            state.phase == QrSyncServerPhase.peerConnected ||
            state.phase == QrSyncServerPhase.transferring;
    final remaining = showCountdown ? _remainingLabel(state.expiresAt) : null;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, color: foreground, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
          ),
          if (remaining != null)
            Text(
              'qr_sync.expires_in'.tr(args: [remaining]),
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
        ],
      ),
    );
  }
}
