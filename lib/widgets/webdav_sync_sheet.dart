import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/webdav_sync_provider.dart';
import '../services/webdav_sync_service.dart';

Future<void> showWebDavSyncSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    useRootNavigator: true,
    isScrollControlled: true,
    context: context,
    builder: (context) => const WebDavSyncSheet(),
  );
}

class WebDavSyncSheet extends ConsumerStatefulWidget {
  const WebDavSyncSheet({super.key});

  @override
  ConsumerState<WebDavSyncSheet> createState() => _WebDavSyncSheetState();
}

class _WebDavSyncSheetState extends ConsumerState<WebDavSyncSheet> {
  final _formKey = GlobalKey<FormState>();
  final _urlCtrl = TextEditingController(text: defaultNutstoreWebDavUrl);
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  bool _initialized = false;
  bool _obscurePassword = true;
  bool _busy = false;
  String? _statusText;
  bool _statusIsError = false;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  void _populateOnce(WebDavConfig config) {
    if (_initialized) return;
    _initialized = true;
    _urlCtrl.text = config.url.isEmpty ? defaultNutstoreWebDavUrl : config.url;
    _userCtrl.text = config.username;
    _passCtrl.text = config.password;
  }

  WebDavConfig _buildConfig(DateTime? lastSyncAt) => WebDavConfig(
    url: _urlCtrl.text.trim().isEmpty
        ? defaultNutstoreWebDavUrl
        : _urlCtrl.text.trim(),
    username: _userCtrl.text.trim(),
    password: _passCtrl.text,
    lastSyncAt: lastSyncAt,
  );

  Future<WebDavConfig?> _saveForm(DateTime? lastSyncAt) async {
    if (!(_formKey.currentState?.validate() ?? false)) return null;
    final cfg = _buildConfig(lastSyncAt);
    await ref.read(webDavConfigControllerProvider.notifier).saveConfig(cfg);
    return cfg;
  }

  Future<void> _handleSave(DateTime? lastSyncAt) async {
    final cfg = await _saveForm(lastSyncAt);
    if (cfg == null || !mounted) return;
    setState(() {
      _statusText = 'webdav.saved'.tr();
      _statusIsError = false;
    });
  }

  Future<void> _handleTest(DateTime? lastSyncAt) async {
    final cfg = await _saveForm(lastSyncAt);
    if (cfg == null || !mounted) return;
    setState(() {
      _busy = true;
      _statusText = null;
    });
    try {
      final outcome = await ref
          .read(webDavSyncServiceProvider)
          .testConnection(cfg);
      if (!mounted) return;
      setState(() {
        switch (outcome) {
          case SyncSuccess():
            _statusText = 'webdav.test_success'.tr();
            _statusIsError = false;
          case SyncFailure(:final message):
            _statusText = 'webdav.failed'.tr(args: [message]);
            _statusIsError = true;
          case SyncConflict():
            break;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusText = 'webdav.failed'.tr(args: ['$e']);
          _statusIsError = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _handleSync(
    SyncDirection direction,
    DateTime? lastSyncAt, {
    bool force = false,
  }) async {
    final cfg = await _saveForm(lastSyncAt);
    if (cfg == null || !mounted) return;
    setState(() {
      _busy = true;
      _statusText = null;
    });
    var shouldReSync = false;
    try {
      final service = ref.read(webDavSyncServiceProvider);
      final outcome = direction == SyncDirection.upload
          ? await service.upload(cfg, force: force)
          : await service.pull(cfg, force: force);
      if (!mounted) return;

      switch (outcome) {
        case SyncSuccess(:final syncedAt, :final syncedFiles):
          await ref
              .read(webDavConfigControllerProvider.notifier)
              .markSynced(syncedAt);
          if (!mounted) return;
          setState(() {
            _statusText = direction == SyncDirection.upload
                ? 'webdav.upload_success'.tr(args: ['${syncedFiles.length}'])
                : 'webdav.pull_success'.tr(args: ['${syncedFiles.length}']);
            _statusIsError = false;
          });
        case SyncConflict(:final remoteUpdatedAt, :final localTimestamp):
          if (mounted) setState(() => _busy = false);
          final confirmed = await _confirmConflict(
            direction,
            remoteUpdatedAt,
            localTimestamp,
          );
          shouldReSync = confirmed && mounted;
        case SyncFailure(:final message):
          setState(() {
            _statusText = 'webdav.failed'.tr(args: [message]);
            _statusIsError = true;
          });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusText = 'webdav.failed'.tr(args: ['$e']);
          _statusIsError = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
    if (shouldReSync && mounted) {
      await _handleSync(direction, lastSyncAt, force: true);
    }
  }

  Future<bool> _confirmConflict(
    SyncDirection direction,
    DateTime remoteUpdatedAt,
    DateTime? localTimestamp,
  ) async {
    final fmt = DateFormat.yMd(context.locale.toString()).add_Hm();
    final remoteText = fmt.format(remoteUpdatedAt);
    final localText = localTimestamp == null ? '—' : fmt.format(localTimestamp);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('webdav.conflict_title'.tr()),
        content: Text(
          direction == SyncDirection.upload
              ? 'webdav.conflict_upload_body'.tr(args: [remoteText, localText])
              : 'webdav.conflict_pull_body'.tr(args: [localText, remoteText]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('dialogs.cancel'.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('webdav.overwrite'.tr()),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final configAsync = ref.watch(webDavConfigControllerProvider);
    final config = configAsync.value ?? const WebDavConfig();
    if (configAsync.hasValue) {
      _populateOnce(config);
    }

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final lastSyncLabel = config.lastSyncAt == null
        ? 'webdav.never_synced'.tr()
        : DateFormat.yMd(
            context.locale.toString(),
          ).add_Hm().format(config.lastSyncAt!);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.cloud_sync_outlined, color: cs.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'webdav.title'.tr(),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'webdav.hint'.tr(),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _urlCtrl,
                  enabled: !_busy,
                  decoration: InputDecoration(
                    labelText: 'webdav.server_url'.tr(),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'dialogs.required'.tr()
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _userCtrl,
                  enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: 'webdav.username'.tr(),
                    hintText: 'intro.email_hint'.tr(),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'dialogs.required'.tr()
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _passCtrl,
                  enabled: !_busy,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                    labelText: 'webdav.password'.tr(),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      onPressed: () => setState(
                        () => _obscurePassword = !_obscurePassword,
                      ),
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (v) => (v == null || v.isEmpty)
                      ? 'dialogs.required'.tr()
                      : null,
                ),
                const SizedBox(height: 10),
                Text(
                  'webdav.last_sync'.tr(args: [lastSyncLabel]),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                if (_statusText != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _statusIsError
                          ? cs.errorContainer
                          : cs.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _statusText!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: _statusIsError
                            ? cs.onErrorContainer
                            : cs.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _handleSave(config.lastSyncAt),
                        child: Text('webdav.save'.tr()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _handleTest(config.lastSyncAt),
                        child: Text('webdav.test_connection'.tr()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _handleSync(
                                SyncDirection.upload,
                                config.lastSyncAt,
                              ),
                        icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                        label: Text('webdav.upload'.tr()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _busy
                            ? null
                            : () => _handleSync(
                                SyncDirection.pull,
                                config.lastSyncAt,
                              ),
                        icon: const Icon(
                          Icons.cloud_download_outlined,
                          size: 18,
                        ),
                        label: Text('webdav.pull'.tr()),
                      ),
                    ),
                  ],
                ),
                if (_busy) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
