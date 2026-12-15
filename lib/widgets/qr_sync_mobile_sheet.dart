import 'dart:async';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../providers/webdav_sync_provider.dart';
import '../services/qr_sync_client.dart';
import '../services/qr_sync_protocol.dart';
import '../services/webdav_sync_service.dart';

/// Opens the mobile-side QR sync sheet as a full-height, top-rounded modal
/// bottom sheet. On wide viewports the content is clamped to 520 px and
/// centered so the same sheet also works on desktop preview surfaces.
Future<void> showMobileQrSyncSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (_) => const QrSyncMobileSheet(),
  );
}

enum _MobileSyncPhase { scan, connecting, confirm, syncing, completed, error }

/// Mobile side of the LAN QR-code sync flow: scans a `cadenza-sync://`
/// pairing QR code (with a manual link fallback), confirms the pairing
/// summary, then runs the transfer with live step feedback. Riverpod is
/// only touched inside async callbacks (never during `build`).
class QrSyncMobileSheet extends ConsumerStatefulWidget {
  const QrSyncMobileSheet({super.key});

  @override
  ConsumerState<QrSyncMobileSheet> createState() => _QrSyncMobileSheetState();
}

class _QrSyncMobileSheetState extends ConsumerState<QrSyncMobileSheet> {
  MobileScannerController? _scannerController;
  _MobileSyncPhase _phase = _MobileSyncPhase.scan;
  QrSyncConnectedSession? _session;
  QrSyncClientResult? _result;
  QrSyncClientStep _step = QrSyncClientStep.transferring;
  Object? _error;
  bool _torchOn = false;

  /// Debounce guard so one camera frame produces exactly one handshake.
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    _scannerController = MobileScannerController();
  }

  @override
  void dispose() {
    final controller = _scannerController;
    _scannerController = null;
    if (controller != null) {
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null) continue;
      final payload = QrSyncPayload.tryParse(raw);
      if (payload != null) {
        unawaited(_handlePayload(payload));
        return;
      }
    }
  }

  Future<void> _handlePayload(QrSyncPayload payload) async {
    _handled = true;
    final controller = _scannerController;
    if (controller != null) {
      unawaited(controller.stop());
    }
    if (payload.isExpired) {
      if (!mounted) return;
      await _showExpiredDialog();
      if (!mounted) return;
      await _restartScanning();
      return;
    }
    await _connect(payload);
  }

  Future<void> _showExpiredDialog() {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text('qr_sync.qr_expired'.tr()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('qr_sync.rescan'.tr()),
          ),
        ],
      ),
    );
  }

  Future<void> _restartScanning() async {
    if (!mounted) return;
    setState(() {
      _phase = _MobileSyncPhase.scan;
      _handled = false;
      _session = null;
      _result = null;
      _error = null;
    });
    final controller = _scannerController;
    if (controller != null) {
      try {
        await controller.start();
      } on Object catch (_) {
        // Camera may be unavailable (emulator); manual input still works.
      }
    }
  }

  Future<void> _connect(QrSyncPayload payload) async {
    if (!mounted) return;
    setState(() => _phase = _MobileSyncPhase.connecting);
    final packageInfo = await PackageInfo.fromPlatform();
    try {
      final session = await QrSyncClient().connectAndHandshake(
        payload,
        clientDevice: Platform.localHostname,
        clientPlatform: Platform.operatingSystem,
        appVersion: '${packageInfo.version} (${packageInfo.buildNumber})',
      );
      if (!mounted) return;
      setState(() {
        _session = session;
        _phase = _MobileSyncPhase.confirm;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _phase = _MobileSyncPhase.error;
      });
    }
  }

  Future<void> _confirmSync() async {
    final session = _session;
    if (session == null) return;
    final hooks = ref.read(localDbSyncHooksProvider);
    if (!mounted) return;
    setState(() {
      _phase = _MobileSyncPhase.syncing;
      _step = QrSyncClientStep.transferring;
    });
    final packageInfo = await PackageInfo.fromPlatform();
    try {
      final result = await QrSyncClient().executeSync(
        session,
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
        readPreferences: _readPreferences,
        applyPreferences: _applyPreferences,
        deviceName: Platform.localHostname,
        appVersion: '${packageInfo.version} (${packageInfo.buildNumber})',
        onStep: _onStep,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _phase = _MobileSyncPhase.completed;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _phase = _MobileSyncPhase.error;
      });
    }
  }

  void _onStep(QrSyncClientStep step) {
    if (!mounted) return;
    setState(() => _step = step);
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

  Future<void> _toggleTorch() async {
    final controller = _scannerController;
    if (controller == null) return;
    try {
      await controller.toggleTorch();
      if (!mounted) return;
      setState(() => _torchOn = !_torchOn);
    } on Object catch (_) {
      // Torch is unsupported on some devices; the flag stays untouched.
    }
  }

  Future<void> _showManualInputDialog() async {
    final controller = TextEditingController();
    final link = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('qr_sync.manual_input'.tr()),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: 'qr_sync.manual_input_hint'.tr()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('dialogs.cancel'.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text('qr_sync.manual_input_confirm'.tr()),
          ),
        ],
      ),
    );
    controller.dispose();
    if (link == null) return;
    final payload = QrSyncPayload.tryParse(link);
    if (payload == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('qr_sync.invalid_link'.tr())),
      );
      return;
    }
    await _handlePayload(payload);
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
    return '${(mb / 1024).toStringAsFixed(1)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SizedBox(
            height: double.infinity,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: switch (_phase) {
                _MobileSyncPhase.scan => _buildScanPhase(theme, cs),
                _MobileSyncPhase.connecting => _buildConnectingPhase(theme, cs),
                _MobileSyncPhase.confirm => _buildConfirmPhase(theme, cs),
                _MobileSyncPhase.syncing => _buildSyncingPhase(theme, cs),
                _MobileSyncPhase.completed => _buildCompletedPhase(theme, cs),
                _MobileSyncPhase.error => _buildErrorPhase(theme, cs),
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme, ColorScheme cs) {
    return Row(
      children: [
        Icon(Icons.qr_code_scanner_outlined, color: cs.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'qr_sync.entry_title'.tr(),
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
    );
  }

  Widget _buildScanPhase(ThemeData theme, ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(theme, cs),
        const SizedBox(height: 6),
        Text(
          'qr_sync.scan_hint'.tr(),
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _scannerController,
                  onDetect: _onDetect,
                  errorBuilder: (context, error) =>
                      _buildScannerError(theme, cs),
                ),
                Center(
                  child: Container(
                    width: 240,
                    height: 240,
                    decoration: BoxDecoration(
                      border: Border.all(color: cs.onSurface, width: 2),
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            IconButton(
              tooltip: _torchOn
                  ? 'qr_sync.torch_off'.tr()
                  : 'qr_sync.torch_on'.tr(),
              onPressed: () => unawaited(_toggleTorch()),
              icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => unawaited(_showManualInputDialog()),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text('qr_sync.manual_input'.tr()),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildScannerError(ThemeData theme, ColorScheme cs) {
    return Container(
      color: cs.surfaceContainerHighest,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.no_photography_outlined,
            color: cs.onSurfaceVariant,
            size: 40,
          ),
          const SizedBox(height: 12),
          Text(
            'qr_sync.scan_error'.tr(),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectingPhase(ThemeData theme, ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(theme, cs),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(
                  'qr_sync.connecting'.tr(),
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildConfirmPhase(ThemeData theme, ColorScheme cs) {
    final session = _session;
    if (session == null) {
      return _buildConnectingPhase(theme, cs);
    }
    final response = session.handshakeResponse;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(theme, cs),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSummaryRow(
                cs,
                Icons.devices_outlined,
                'qr_sync.summary_device'.tr(args: [response.serverDevice]),
              ),
              const SizedBox(height: 8),
              _buildSummaryRow(
                cs,
                Icons.swap_vert_outlined,
                response.direction == QrSyncDirection.desktopToMobile
                    ? 'qr_sync.direction_d2m'.tr()
                    : 'qr_sync.direction_m2d'.tr(),
              ),
              const SizedBox(height: 8),
              _buildSummaryRow(
                cs,
                Icons.subscriptions_outlined,
                'qr_sync.summary_subs'.tr(args: ['${response.subsCount}']),
              ),
              const SizedBox(height: 8),
              _buildSummaryRow(
                cs,
                Icons.receipt_long_outlined,
                'qr_sync.summary_transactions'
                    .tr(args: ['${response.transactionsCount}']),
              ),
              const SizedBox(height: 8),
              _buildSummaryRow(
                cs,
                Icons.sim_card_download_outlined,
                'qr_sync.summary_files'.tr(args: ['${response.fileCount}']),
              ),
              const SizedBox(height: 8),
              _buildSummaryRow(
                cs,
                Icons.data_usage_outlined,
                'qr_sync.summary_bytes'
                    .tr(args: [_formatBytes(response.totalBytes)]),
              ),
              const SizedBox(height: 8),
              _buildSummaryRow(
                cs,
                Icons.cloud_outlined,
                '${'qr_sync.summary_include_webdav'.tr()}: '
                    '${response.includeWebDavConfig
                        ? 'qr_sync.webdav_included'.tr()
                        : 'qr_sync.webdav_excluded'.tr()}',
              ),
            ],
          ),
        ),
        if (response.direction == QrSyncDirection.desktopToMobile) ...[
          const SizedBox(height: 12),
          Text(
            'qr_sync.overwrite_warning'.tr(),
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.error,
            ),
          ),
        ],
        const Spacer(),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: Text('dialogs.cancel'.tr()),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: () => unawaited(_confirmSync()),
                child: Text('qr_sync.confirm_sync'.tr()),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSummaryRow(ColorScheme cs, IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, size: 18, color: cs.primary),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    );
  }

  Widget _buildSyncingPhase(ThemeData theme, ColorScheme cs) {
    final rows = <(QrSyncClientStep, String)>[
      (QrSyncClientStep.transferring, 'qr_sync.step_transferring'.tr()),
      (QrSyncClientStep.applying, 'qr_sync.step_applying'.tr()),
      (QrSyncClientStep.confirming, 'qr_sync.step_confirming'.tr()),
      (QrSyncClientStep.completed, 'qr_sync.step_completed'.tr()),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(theme, cs),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (step, label) in rows) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _step.index > step.index
                            ? Icons.check_circle
                            : _step.index == step.index
                                ? Icons.sync_outlined
                                : Icons.radio_button_unchecked,
                        size: 18,
                        color: _step.index >= step.index
                            ? cs.primary
                            : cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Text(label, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCompletedPhase(ThemeData theme, ColorScheme cs) {
    final result = _result;
    if (result == null) {
      return _buildConnectingPhase(theme, cs);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(theme, cs),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check_circle_outline, color: cs.primary, size: 64),
                const SizedBox(height: 16),
                Text(
                  'qr_sync.sync_completed'.tr(),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'qr_sync.summary_files'
                      .tr(args: ['${result.appliedFiles.length}']),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text('common.finish'.tr()),
        ),
      ],
    );
  }

  Widget _buildErrorPhase(ThemeData theme, ColorScheme cs) {
    final message = _error?.toString() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(theme, cs),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline, color: cs.error, size: 64),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'qr_sync.status_error'.tr(args: [message]),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
        OutlinedButton(
          onPressed: () => unawaited(_restartScanning()),
          child: Text('qr_sync.rescan'.tr()),
        ),
      ],
    );
  }
}
