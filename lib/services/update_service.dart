import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show immutable, kIsWeb;
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// GitHub Releases API endpoint returning the latest stable release.
const String kGithubReleasesApiUrl =
    'https://api.github.com/repos/HHH-SABER/Cadenza/releases/latest';

/// Human-facing GitHub releases page, used as a fallback destination.
const String kGithubReleasesPageUrl =
    'https://github.com/HHH-SABER/Cadenza/releases/latest';

/// Marker file shipped next to the executable of the single-file build.
const String kSingleExeMarkerFile = 'cadenza_single_exe.flag';

/// Marker file shipped next to the executable of the MSI build.
const String kMsiMarkerFile = 'cadenza_msi.flag';

/// SharedPreferences key storing the release tag the user chose to skip.
const String kSkippedUpdateTagPrefKey = 'skipped_update_tag';

/// How the running app was distributed, which gates auto-update behaviour.
enum AppDistribution {
  windowsSetup,
  windowsMsi,
  windowsSingleExe,
  android,
  ios,
  other;

  /// Only Windows packages with a plain installer and the Android apk can be
  /// downloaded and launched automatically by the app itself.
  bool get supportsAutoDownload =>
      this == windowsSetup || this == windowsMsi || this == android;
}

/// Pure distribution detection so tests can inject a fake file system.
AppDistribution detectAppDistribution({
  required bool isWeb,
  required bool isWindows,
  required bool isAndroid,
  bool isIOS = false,
  required String resolvedExecutable,
  required bool Function(String path) fileExists,
}) {
  if (isWeb) return AppDistribution.other;
  if (isWindows) {
    final exeDir = p.dirname(resolvedExecutable);
    final exeName = p.basename(resolvedExecutable).toLowerCase();
    if (fileExists(p.join(exeDir, kSingleExeMarkerFile)) ||
        exeName.contains('single')) {
      return AppDistribution.windowsSingleExe;
    }
    if (fileExists(p.join(exeDir, kMsiMarkerFile))) {
      return AppDistribution.windowsMsi;
    }
    return AppDistribution.windowsSetup;
  }
  if (isAndroid) return AppDistribution.android;
  if (isIOS) return AppDistribution.ios;
  return AppDistribution.other;
}

/// Chooses the release asset matching [distribution], or null when no asset
/// matches or auto-download is not supported at all.
ReleaseAsset? pickAssetForDistribution(
  List<ReleaseAsset> assets,
  AppDistribution distribution,
) {
  switch (distribution) {
    case AppDistribution.windowsSetup:
      for (final asset in assets) {
        final name = asset.name.toLowerCase();
        if (name.contains('single')) continue;
        if (name.endsWith('-x64-setup.exe') || name.endsWith('setup.exe')) {
          return asset;
        }
      }
      return null;
    case AppDistribution.windowsMsi:
      for (final asset in assets) {
        if (asset.name.toLowerCase().endsWith('.msi')) return asset;
      }
      return null;
    case AppDistribution.windowsSingleExe:
      // Never auto-download for the single-file build; the user is pointed
      // to GitHub instead.
      return null;
    case AppDistribution.android:
      for (final asset in assets) {
        if (asset.name.toLowerCase().endsWith('.apk')) return asset;
      }
      return null;
    case AppDistribution.ios:
      // iOS installs happen through the App Store / GitHub manually; never
      // auto-download anything.
      return null;
    case AppDistribution.other:
      return null;
  }
}

/// Immutable semantic version: `major.minor.patch+build`.
@immutable
class AppVersion implements Comparable<AppVersion> {
  const AppVersion({
    required this.major,
    required this.minor,
    required this.patch,
    required this.build,
  });

  final int major;
  final int minor;
  final int patch;
  final int build;

  static final RegExp _parsePattern = RegExp(
    r'^v?(\d+)\.(\d+)(?:\.(\d+))?(?:(?:\s*[+\-]\s*|\s*\()(\d+)\)?)?$',
  );

  /// Parses `v2.2.0+82`, `2.2.0+82`, `2.2.0 (82)`, `2.2.0-82`, `2.2.0`.
  /// Missing patch/build default to 0. Returns null when unparseable.
  static AppVersion? tryParse(String raw) {
    final match = _parsePattern.firstMatch(raw.trim());
    if (match == null) return null;
    final major = int.tryParse(match.group(1)!);
    final minor = int.tryParse(match.group(2)!);
    final patch = int.tryParse(match.group(3) ?? '0');
    final build = int.tryParse(match.group(4) ?? '0');
    if (major == null || minor == null || patch == null || build == null) {
      return null;
    }
    return AppVersion(major: major, minor: minor, patch: patch, build: build);
  }

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    return build.compareTo(other.build);
  }

  bool operator >(AppVersion other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) =>
      other is AppVersion &&
      other.major == major &&
      other.minor == minor &&
      other.patch == patch &&
      other.build == build;

  @override
  int get hashCode => Object.hash(major, minor, patch, build);

  @override
  String toString() => '$major.$minor.$patch+$build';
}

/// A downloadable file attached to a release.
class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.size,
  });

  final String name;
  final String downloadUrl;

  /// Size in bytes; 0 when the feed did not report one.
  final int size;
}

/// A GitHub release, already narrowed to stable releases only.
class ReleaseInfo {
  const ReleaseInfo({
    required this.tagName,
    required this.version,
    required this.title,
    required this.notes,
    required this.htmlUrl,
    required this.assets,
  });

  final String tagName;
  final AppVersion version;
  final String title;
  final String notes;
  final String htmlUrl;
  final List<ReleaseAsset> assets;
}

/// Outcome of [UpdateService.checkForUpdate].
class UpdateCheckResult {
  const UpdateCheckResult({
    required this.currentVersion,
    required this.latestRelease,
    required this.distribution,
    required this.matchedAsset,
    required this.hasUpdate,
  });

  final AppVersion currentVersion;
  final ReleaseInfo latestRelease;
  final AppDistribution distribution;

  /// Asset the app can download itself, or null (e.g. single-file build).
  final ReleaseAsset? matchedAsset;
  final bool hasUpdate;

  /// True when the app can handle the whole update flow itself.
  bool get canAutoDownload =>
      hasUpdate && distribution.supportsAutoDownload && matchedAsset != null;
}

/// Thrown when the user cancels an in-flight download.
class UpdateCancelledException implements Exception {
  const UpdateCancelledException();

  @override
  String toString() => 'Update was cancelled';
}

/// Thrown when checking or downloading an update fails.
class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thrown when installing an Android apk first requires the user to grant
/// the "install unknown apps" permission.
class UpdatePermissionRequiredException extends UpdateException {
  const UpdatePermissionRequiredException(super.message);
}

ReleaseInfo _parseRelease(Map<String, dynamic> json) {
  final tagName = json['tag_name'];
  if (tagName is! String || tagName.isEmpty) {
    throw const UpdateException('Release feed is missing a tag name');
  }
  final version = AppVersion.tryParse(tagName);
  if (version == null) {
    throw UpdateException('Unrecognised release tag: $tagName');
  }
  final title = json['name'];
  final notes = json['body'];
  final htmlUrl = json['html_url'];
  final assets = <ReleaseAsset>[];
  final rawAssets = json['assets'];
  if (rawAssets is List) {
    for (final raw in rawAssets) {
      if (raw is! Map) continue;
      final name = raw['name'];
      final url = raw['browser_download_url'];
      final size = raw['size'];
      if (name is! String || url is! String) continue;
      assets.add(
        ReleaseAsset(
          name: name,
          downloadUrl: url,
          size: size is num ? size.toInt() : 0,
        ),
      );
    }
  }
  return ReleaseInfo(
    tagName: tagName,
    version: version,
    title: title is String && title.isNotEmpty ? title : tagName,
    notes: notes is String ? notes : '',
    htmlUrl: htmlUrl is String && htmlUrl.isNotEmpty
        ? htmlUrl
        : kGithubReleasesPageUrl,
    assets: assets,
  );
}

AppDistribution _defaultDistributionDetector() {
  if (kIsWeb) return AppDistribution.other;
  return detectAppDistribution(
    isWeb: false,
    isWindows: Platform.isWindows,
    isAndroid: Platform.isAndroid,
    isIOS: Platform.isIOS,
    resolvedExecutable: Platform.resolvedExecutable,
    fileExists: (path) => File(path).existsSync(),
  );
}

bool _startsWith(List<int> bytes, List<int> magic) {
  if (bytes.length < magic.length) return false;
  for (var i = 0; i < magic.length; i++) {
    if (bytes[i] != magic[i]) return false;
  }
  return true;
}

/// Checks GitHub for a newer release, downloads it and launches the
/// installer. All I/O can be injected for testing.
class UpdateService {
  UpdateService({
    HttpClient Function()? httpClientFactory,
    AppDistribution Function()? distributionDetector,
    Future<PackageInfo> Function()? packageInfoLoader,
    Future<void> Function(File, AppDistribution)? installerLauncher,
    void Function(int)? exitApp,
    Future<Directory> Function()? tempDirLoader,
    Future<bool> Function()? androidCanInstallCheck,
    Future<bool> Function()? androidOpenInstallSettings,
    Future<void> Function(File)? androidApkInstaller,
  }) : _httpClientFactory = httpClientFactory,
       _distributionDetector = distributionDetector,
       _packageInfoLoader = packageInfoLoader,
       _installerLauncher = installerLauncher,
       _exitApp = exitApp,
       _tempDirLoader = tempDirLoader,
       _androidCanInstallCheck = androidCanInstallCheck,
       _androidOpenInstallSettings = androidOpenInstallSettings,
       _androidApkInstaller = androidApkInstaller;

  static const Duration _requestTimeout = Duration(seconds: 15);

  static const List<int> _exeMagic = <int>[0x4D, 0x5A];
  static const List<int> _msiMagic = <int>[0xD0, 0xCF, 0x11, 0xE0];
  static const List<int> _apkMagic = <int>[0x50, 0x4B, 0x03, 0x04];

  /// Native side implements this channel on Android (MainActivityImpl.kt).
  static const MethodChannel _apkInstallerChannel = MethodChannel(
    'app.cadenza/apk_installer',
  );

  final HttpClient Function()? _httpClientFactory;
  final AppDistribution Function()? _distributionDetector;
  final Future<PackageInfo> Function()? _packageInfoLoader;
  final Future<void> Function(File, AppDistribution)? _installerLauncher;
  final void Function(int)? _exitApp;
  final Future<Directory> Function()? _tempDirLoader;
  final Future<bool> Function()? _androidCanInstallCheck;
  final Future<bool> Function()? _androidOpenInstallSettings;
  final Future<void> Function(File)? _androidApkInstaller;

  /// Fetches the latest stable release and compares it with the running
  /// version.
  Future<UpdateCheckResult> checkForUpdate() async {
    final info = await (_packageInfoLoader ?? PackageInfo.fromPlatform)();
    final current = AppVersion.tryParse('${info.version}+${info.buildNumber}');
    if (current == null) {
      throw UpdateException(
        'Cannot parse current app version: ${info.version}+${info.buildNumber}',
      );
    }
    final client = (_httpClientFactory ?? HttpClient.new)();
    try {
      final request = await client
          .getUrl(Uri.parse(kGithubReleasesApiUrl))
          .timeout(_requestTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'Cadenza/$current');
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      final response = await request.close().timeout(_requestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw UpdateException(
          'HTTP ${response.statusCode} while checking for updates',
        );
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_requestTimeout);
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const UpdateException('Unexpected update feed payload');
      }
      if (decoded['draft'] == true || decoded['prerelease'] == true) {
        throw const UpdateException('Latest release is a draft or prerelease');
      }
      final latest = _parseRelease(decoded);
      final distribution =
          (_distributionDetector ?? _defaultDistributionDetector)();
      return UpdateCheckResult(
        currentVersion: current,
        latestRelease: latest,
        distribution: distribution,
        matchedAsset: pickAssetForDistribution(latest.assets, distribution),
        hasUpdate: latest.version > current,
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Streams [asset] into `<temp>/cadenza_updates/<name>.part`, validates the
  /// result and renames it over the final file. Cancelling deletes the
  /// partial file and throws [UpdateCancelledException].
  Future<File> downloadUpdate(
    ReleaseAsset asset, {
    void Function(int received, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final tempDir = await (_tempDirLoader ?? getTemporaryDirectory)();
    final workDir = Directory(p.join(tempDir.path, 'cadenza_updates'));
    await workDir.create(recursive: true);
    final partFile = File(p.join(workDir.path, '${asset.name}.part'));

    final client = (_httpClientFactory ?? HttpClient.new)();
    IOSink? sink;
    try {
      final request = await client
          .getUrl(Uri.parse(asset.downloadUrl))
          .timeout(_requestTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'Cadenza');
      final response = await request.close().timeout(_requestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw UpdateException(
          'HTTP ${response.statusCode} while downloading ${asset.name}',
        );
      }
      final total = response.contentLength > 0 ? response.contentLength : 0;
      sink = partFile.openWrite();
      var received = 0;
      await for (final chunk in response) {
        if (isCancelled?.call() ?? false) {
          throw const UpdateCancelledException();
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      return await _finalizeDownload(partFile, asset, workDir);
    } catch (_) {
      await sink?.close();
      if (partFile.existsSync()) {
        partFile.deleteSync();
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<File> _finalizeDownload(
    File partFile,
    ReleaseAsset asset,
    Directory workDir,
  ) async {
    final stat = partFile.statSync();
    if (stat.size <= 0) {
      throw UpdateException('Downloaded ${asset.name} is empty');
    }
    if (asset.size > 0 && stat.size != asset.size) {
      throw UpdateException(
        'Downloaded ${asset.name} has unexpected size '
        '${stat.size} (expected ${asset.size})',
      );
    }
    final header = await partFile
        .openRead(0, 4)
        .expand((chunk) => chunk)
        .toList();
    final nameLower = asset.name.toLowerCase();
    if (nameLower.endsWith('.exe') && !_startsWith(header, _exeMagic)) {
      throw UpdateException('Downloaded ${asset.name} is not a valid exe');
    }
    if (nameLower.endsWith('.msi') && !_startsWith(header, _msiMagic)) {
      throw UpdateException('Downloaded ${asset.name} is not a valid msi');
    }
    if (nameLower.endsWith('.apk') && !_startsWith(header, _apkMagic)) {
      throw UpdateException('Downloaded ${asset.name} is not a valid apk');
    }
    final finalFile = File(p.join(workDir.path, asset.name));
    if (finalFile.existsSync()) {
      finalFile.deleteSync();
    }
    await partFile.rename(finalFile.path);
    return finalFile;
  }

  /// Whether Android currently allows installing apk files from this app,
  /// i.e. the "install unknown apps" permission is already granted.
  Future<bool> canInstallAndroidApk() async {
    final check = _androidCanInstallCheck;
    if (check != null) return check();
    try {
      return await _apkInstallerChannel.invokeMethod<bool>(
            'canRequestPackageInstalls',
          ) ??
          false;
    } on PlatformException catch (e) {
      throw UpdateException(
        e.message ?? 'Failed to check the apk install permission',
      );
    }
  }

  /// Opens the Android settings page where the user can grant the
  /// "install unknown apps" permission for this app.
  Future<bool> openAndroidInstallPermissionSettings() async {
    final open = _androidOpenInstallSettings;
    if (open != null) return open();
    try {
      return await _apkInstallerChannel.invokeMethod<bool>(
            'openInstallPermissionSettings',
          ) ??
          false;
    } on PlatformException catch (e) {
      throw UpdateException(
        e.message ?? 'Failed to open the install permission settings',
      );
    }
  }

  /// Hands [file] over to the native Android installer; the system install
  /// UI takes over and this app keeps running.
  Future<void> _defaultAndroidApkInstaller(File file) async {
    try {
      await _apkInstallerChannel.invokeMethod<bool>(
        'installApk',
        <String, String>{'path': file.path},
      );
    } on PlatformException catch (e) {
      if (e.code == 'PERMISSION_REQUIRED') {
        throw UpdatePermissionRequiredException(
          e.message ?? 'Install permission required',
        );
      }
      throw UpdateException(e.message ?? 'Failed to install the apk');
    }
  }

  /// Launches the downloaded installer detached, then exits the app so the
  /// installer can replace it. On Android the system installer takes over
  /// while this app stays alive, so the method returns without exiting.
  Future<void> launchInstallerAndExit(
    File installerFile,
    AppDistribution distribution,
  ) async {
    final launcher = _installerLauncher;
    if (distribution == AppDistribution.android) {
      if (launcher != null) {
        await launcher(installerFile, distribution);
      } else {
        await (_androidApkInstaller ?? _defaultAndroidApkInstaller)(
          installerFile,
        );
      }
      // The system installer dialog is in charge now; the process must stay
      // alive, so never exit here.
      return;
    }
    if (launcher != null) {
      await launcher(installerFile, distribution);
    } else {
      switch (distribution) {
        case AppDistribution.windowsSetup:
          await Process.start(
            installerFile.path,
            <String>[
              '/SILENT',
              '/SUPPRESSMSGBOXES',
              '/NORESTART',
              '/CLOSEAPPLICATIONS',
              '/RESTARTAPPLICATIONS',
              '/DIR=${p.dirname(Platform.resolvedExecutable)}',
            ],
            mode: ProcessStartMode.detached,
          );
        case AppDistribution.windowsMsi:
          await Process.start(
            'msiexec.exe',
            <String>['/i', installerFile.path, '/passive'],
            mode: ProcessStartMode.detached,
          );
        case AppDistribution.android:
          // Already handled and returned early above.
          break;
        case AppDistribution.windowsSingleExe:
        case AppDistribution.ios:
        case AppDistribution.other:
          throw UpdateException(
            'Automatic installation is not supported for $distribution',
          );
      }
    }
    (_exitApp ?? exit)(0);
  }

  /// Whether the user previously chose to skip release [tag].
  Future<bool> isTagSkipped(String tag) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(kSkippedUpdateTagPrefKey) == tag;
  }

  /// Remembers [tag] as skipped so the update prompt stays quiet.
  Future<void> skipTag(String tag) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kSkippedUpdateTagPrefKey, tag);
  }
}

final Provider<UpdateService> updateServiceProvider = Provider<UpdateService>((
  ref,
) {
  return UpdateService();
});
