import 'dart:async';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/update_service.dart';

/// Shows the full update-check dialog flow: checking, up-to-date, new
/// version (auto-download or GitHub-only) and error.
///
/// Must be shown inside a [ProviderScope]; the update service is read from
/// [updateServiceProvider].
Future<void> showUpdateCheckDialog(
  BuildContext context, {
  UpdateCheckResult? initialResult,
  bool allowSkipVersion = false,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _UpdateCheckDialog(
        initialResult: initialResult,
        allowSkipVersion: allowSkipVersion,
      ),
    );

enum _DialogPhase {
  checking,
  upToDate,
  updateAvailable,
  androidPermissionNeeded,
  error,
}

class _UpdateCheckDialog extends ConsumerStatefulWidget {
  const _UpdateCheckDialog({this.initialResult, this.allowSkipVersion = false});

  final UpdateCheckResult? initialResult;
  final bool allowSkipVersion;

  @override
  ConsumerState<_UpdateCheckDialog> createState() => _UpdateCheckDialogState();
}

class _UpdateCheckDialogState extends ConsumerState<_UpdateCheckDialog> {
  _DialogPhase _phase = _DialogPhase.checking;
  UpdateCheckResult? _result;
  String? _errorDetail;
  bool _downloading = false;
  int _received = 0;
  int _total = 0;

  /// Fully downloaded apk kept for the Android install-permission guide;
  /// never deleted while the dialog is open.
  File? _pendingApkFile;
  bool _installingPendingApk = false;

  UpdateService get _service => ref.read(updateServiceProvider);

  @override
  void initState() {
    super.initState();
    final initial = widget.initialResult;
    if (initial != null) {
      _result = initial;
      _phase = initial.hasUpdate
          ? _DialogPhase.updateAvailable
          : _DialogPhase.upToDate;
    } else {
      unawaited(_check());
    }
  }

  Future<void> _check() async {
    setState(() {
      _phase = _DialogPhase.checking;
      _result = null;
      _errorDetail = null;
    });
    try {
      final result = await _service.checkForUpdate();
      if (!mounted) return;
      setState(() {
        _result = result;
        _phase = result.hasUpdate
            ? _DialogPhase.updateAvailable
            : _DialogPhase.upToDate;
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _errorDetail = error is UpdateException ? error.message : null;
        _phase = _DialogPhase.error;
      });
    }
  }

  Future<void> _downloadAndInstall() async {
    final result = _result;
    final asset = result?.matchedAsset;
    if (result == null || asset == null) return;
    setState(() {
      _downloading = true;
      _received = 0;
      _total = asset.size;
    });
    try {
      final installer = await _service.downloadUpdate(
        asset,
        onProgress: _onDownloadProgress,
        isCancelled: () => !_downloading,
      );
      if (!mounted) return;
      setState(() => _downloading = false);
      try {
        await _service.launchInstallerAndExit(installer, result.distribution);
      } on UpdatePermissionRequiredException {
        if (!mounted) return;
        setState(() {
          _pendingApkFile = installer;
          _phase = _DialogPhase.androidPermissionNeeded;
        });
        return;
      }
      if (!mounted) return;
      if (result.distribution == AppDistribution.android) {
        // The system installer is taking over and the app stays alive, so
        // close the dialog safely instead of waiting for an exit.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('update.android_installer_confirm'.tr())),
        );
        Navigator.of(context).pop();
      }
    } on UpdateCancelledException {
      if (!mounted) return;
      setState(() => _downloading = false);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _errorDetail = error is UpdateException ? error.message : null;
        _phase = _DialogPhase.error;
      });
    }
  }

  Future<void> _openInstallPermissionSettings() async {
    await _service.openAndroidInstallPermissionSettings();
  }

  Future<void> _installPendingApk() async {
    final file = _pendingApkFile;
    final result = _result;
    if (file == null || result == null || _installingPendingApk) return;
    setState(() => _installingPendingApk = true);
    try {
      await _service.launchInstallerAndExit(file, result.distribution);
      if (!mounted) return;
      Navigator.of(context).pop();
    } on UpdatePermissionRequiredException {
      // The user still has not granted the permission; stay in the guide.
      if (!mounted) return;
      setState(() => _installingPendingApk = false);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _installingPendingApk = false;
        _errorDetail = error is UpdateException ? error.message : null;
        _phase = _DialogPhase.error;
      });
    }
  }

  void _onDownloadProgress(int received, int total) {
    if (!mounted) return;
    setState(() {
      _received = received;
      if (total > 0) _total = total;
    });
  }

  void _cancelDownload() {
    setState(() => _downloading = false);
  }

  Future<void> _skipVersion() async {
    final tag = _result?.latestRelease.tagName;
    if (tag == null) return;
    await _service.skipTag(tag);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _openGitHub() async {
    final url = _result?.latestRelease.htmlUrl ?? kGithubReleasesPageUrl;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Exception {
      // Opening the browser is best-effort; the release page can still be
      // visited manually if the launch fails.
    }
  }

  double? get _progressValue => _total > 0 ? _received / _total : null;

  String get _progressLabel {
    if (_total > 0) {
      final percent = (_received * 100) ~/ _total;
      return '$percent%';
    }
    return formatUpdateSize(_received);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_downloading,
      child: AlertDialog.adaptive(
        title: _buildTitle(),
        content: _buildContent(),
        actions: _buildActions(),
      ),
    );
  }

  Widget _buildTitle() {
    switch (_phase) {
      case _DialogPhase.checking:
        return Text('update.checking'.tr());
      case _DialogPhase.upToDate:
        return Text('update.up_to_date'.tr());
      case _DialogPhase.updateAvailable:
        return Text(_result?.latestRelease.title ?? '');
      case _DialogPhase.androidPermissionNeeded:
        return Text(_result?.latestRelease.title ?? '');
      case _DialogPhase.error:
        return Text('update.check_failed'.tr());
    }
  }

  Widget? _buildContent() {
    final result = _result;
    switch (_phase) {
      case _DialogPhase.checking:
        return const SizedBox(
          width: double.maxFinite,
          height: 96,
          child: Center(child: CircularProgressIndicator()),
        );
      case _DialogPhase.upToDate:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle_outline,
              size: 48,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              'update.current_version'.tr(
                args: <String>[result?.currentVersion.toString() ?? ''],
              ),
            ),
          ],
        );
      case _DialogPhase.updateAvailable:
        if (result == null) return null;
        return _buildUpdateContent(result);
      case _DialogPhase.androidPermissionNeeded:
        return Text('update.android_install_permission_notice'.tr());
      case _DialogPhase.error:
        final detail = _errorDetail;
        if (detail == null || detail.isEmpty) return null;
        return SelectableText(
          detail,
          style: Theme.of(context).textTheme.bodySmall,
        );
    }
  }

  Widget _buildUpdateContent(UpdateCheckResult result) {
    final latest = result.latestRelease;
    final asset = result.matchedAsset;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'update.version_change'.tr(args: <String>[
            result.currentVersion.toString(),
            latest.version.toString(),
          ]),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (asset != null && asset.size > 0) ...[
          const SizedBox(height: 4),
          Text('update.package_size'.tr(args: <String>[formatUpdateSize(asset.size)])),
        ],
        if (result.distribution == AppDistribution.windowsSingleExe) ...[
          const SizedBox(height: 12),
          _buildNotice('update.single_exe_notice'.tr()),
        ],
        if (result.distribution == AppDistribution.android &&
            !result.canAutoDownload) ...[
          const SizedBox(height: 12),
          _buildNotice('update.android_no_apk_notice'.tr()),
        ],
        if (result.distribution == AppDistribution.ios) ...[
          const SizedBox(height: 12),
          _buildNotice('update.ios_notice'.tr()),
        ],
        if (_downloading) ...[
          const SizedBox(height: 16),
          LinearProgressIndicator(value: _progressValue),
          const SizedBox(height: 8),
          Text('update.download_progress'.tr(args: <String>[_progressLabel])),
        ],
        if (latest.notes.isNotEmpty) ...[
          const SizedBox(height: 12),
          _buildReleaseNotes(latest.notes),
        ],
      ],
    );
  }

  List<Widget> _buildActions() {
    final result = _result;
    switch (_phase) {
      case _DialogPhase.checking:
        return const <Widget>[];
      case _DialogPhase.upToDate:
        return <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('dialogs.close_btn'.tr()),
          ),
        ];
      case _DialogPhase.error:
        return <Widget>[
          TextButton(
            onPressed: _openGitHub,
            child: Text('update.open_github'.tr()),
          ),
          TextButton(
            onPressed: _check,
            child: Text('update.retry'.tr()),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('dialogs.close_btn'.tr()),
          ),
        ];
      case _DialogPhase.updateAvailable:
        if (result == null) return const <Widget>[];
        if (_downloading) {
          return <Widget>[
            TextButton(
              onPressed: _cancelDownload,
              child: Text('dialogs.cancel'.tr()),
            ),
          ];
        }
        return <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('update.later'.tr()),
          ),
          if (widget.allowSkipVersion)
            TextButton(
              onPressed: _skipVersion,
              child: Text('update.skip_version'.tr()),
            ),
          if (result.canAutoDownload) ...[
            TextButton(
              onPressed: _openGitHub,
              child: Text('update.open_github'.tr()),
            ),
            FilledButton(
              onPressed: _downloadAndInstall,
              child: Text('update.download_and_install'.tr()),
            ),
          ] else if (result.distribution == AppDistribution.ios)
            FilledButton(
              onPressed: _openGitHub,
              child: Text('update.open_github'.tr()),
            )
          else
            FilledButton(
              onPressed: _openGitHub,
              child: Text('update.download_on_github'.tr()),
            ),
        ];
      case _DialogPhase.androidPermissionNeeded:
        return <Widget>[
          OutlinedButton(
            onPressed: _installingPendingApk
                ? null
                : _openInstallPermissionSettings,
            child: Text('update.open_install_permission'.tr()),
          ),
          FilledButton(
            onPressed: _installingPendingApk ? null : _installPendingApk,
            child: Text('update.install_now'.tr()),
          ),
        ];
    }
  }

  Widget _buildReleaseNotes(String notes) {
    final theme = Theme.of(context);
    final selected = selectReleaseNotesForLocale(
      notes,
      preferChinese: context.locale.languageCode == 'zh',
    );
    final spans = buildReleaseNotesSpans(
      selected,
      theme.textTheme.bodySmall?.copyWith(height: 1.5) ?? const TextStyle(),
      codeBackgroundColor: theme.colorScheme.surfaceContainerHighest
          .withValues(alpha: 0.45),
    );
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 240),
        child: SingleChildScrollView(
          child: SelectableText.rich(
            TextSpan(
              style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
              children: spans,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNotice(String message) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline,
            size: 20,
            color: Theme.of(context).colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(message)),
        ],
      ),
    );
  }
}

/// Extracts the release-notes section matching [preferChinese] from a
/// bilingual changelog body.
///
/// Recognizes bilingual section headings such as `### 中文` / `## 中文` and
/// `### English` / `## English` (case-insensitive, tolerant of surrounding
/// whitespace). When both a Chinese and an English section exist, only the
/// requested section body is returned; otherwise the raw notes are returned
/// trimmed and unchanged.
String selectReleaseNotesForLocale(String raw, {required bool preferChinese}) {
  final chineseHeading = RegExp(r'^\s*#{1,6}\s*中文\s*$');
  final englishHeading = RegExp(
    r'^\s*#{1,6}\s*english\s*$',
    caseSensitive: false,
  );
  final lines = raw.split(RegExp('\r?\n'));
  int? chineseStart;
  int? englishStart;
  for (var i = 0; i < lines.length; i++) {
    if (chineseHeading.hasMatch(lines[i])) {
      chineseStart ??= i;
    } else if (englishHeading.hasMatch(lines[i])) {
      englishStart ??= i;
    }
  }
  if (chineseStart == null || englishStart == null) {
    return raw.trim();
  }
  final start = (preferChinese ? chineseStart : englishStart) + 1;
  final other = preferChinese ? englishStart : chineseStart;
  final end = other > start ? other : lines.length;
  return lines.sublist(start, end).join('\n').trim();
}

/// Renders release notes as rich-text spans with light Markdown cleanup:
/// heading prefixes (`#`) become bold text, list markers (`-` / `*`) become
/// `• `, Markdown links are reduced to their labels, inline `**bold**` and
/// `` `code` `` markers are parsed into styled spans, and runs of blank
/// lines collapse into a single blank line.
List<InlineSpan> buildReleaseNotesSpans(
  String notes,
  TextStyle baseStyle, {
  Color? codeBackgroundColor,
}) {
  final headingPattern = RegExp(r'^#{1,6}\s+');
  final listPattern = RegExp(r'^\s*[-*]\s+');
  final linkPattern = RegExp(r'\[([^\]]+)\]\(([^)]+)\)');
  final inlinePattern = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`');

  final spans = <InlineSpan>[];
  var wroteLine = false;
  var pendingBlank = false;

  for (final rawLine in notes.split(RegExp('\r?\n'))) {
    if (rawLine.trim().isEmpty) {
      // Collapse runs of blank lines into a single blank line.
      if (wroteLine && !pendingBlank) {
        spans.add(const TextSpan(text: '\n'));
        pendingBlank = true;
      }
      continue;
    }
    var line = rawLine;
    var isHeading = false;
    final heading = headingPattern.firstMatch(line);
    if (heading != null) {
      line = line.substring(heading.end);
      isHeading = true;
    }
    final bullet = listPattern.firstMatch(line);
    if (bullet != null) {
      line = '• ${line.substring(bullet.end)}';
    }
    line = line.replaceAllMapped(linkPattern, (match) => match.group(1)!);

    final lineSpans = <InlineSpan>[];
    var cursor = 0;
    for (final match in inlinePattern.allMatches(line)) {
      if (match.start > cursor) {
        lineSpans.add(TextSpan(text: line.substring(cursor, match.start)));
      }
      final boldText = match.group(1);
      final codeText = match.group(2);
      if (boldText != null) {
        lineSpans.add(
          TextSpan(
            text: boldText,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        );
      } else if (codeText != null) {
        lineSpans.add(
          TextSpan(
            text: codeText,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              background: codeBackgroundColor == null
                  ? null
                  : (Paint()..color = codeBackgroundColor),
            ),
          ),
        );
      }
      cursor = match.end;
    }
    if (cursor < line.length) {
      lineSpans.add(TextSpan(text: line.substring(cursor)));
    }

    if (wroteLine) {
      spans.add(const TextSpan(text: '\n'));
    }
    final lineStyle = isHeading
        ? baseStyle.copyWith(fontWeight: FontWeight.w600)
        : baseStyle;
    if (lineSpans.isEmpty) {
      spans.add(TextSpan(text: line, style: lineStyle));
    } else {
      spans.add(TextSpan(style: lineStyle, children: lineSpans));
    }
    wroteLine = true;
    pendingBlank = false;
  }
  return spans;
}

/// Formats a byte count as `B` / `KB` / `MB`.
String formatUpdateSize(int bytes) {
  const kb = 1024;
  const mb = 1024 * 1024;
  if (bytes >= mb) {
    return '${(bytes / mb).toStringAsFixed(1)} MB';
  }
  if (bytes >= kb) {
    return '${(bytes / kb).toStringAsFixed(1)} KB';
  }
  return '$bytes B';
}
