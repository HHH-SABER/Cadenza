import 'dart:convert';
import 'dart:io';

import 'package:cadenza/services/update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;

PackageInfo _packageInfo(String version, String buildNumber) => PackageInfo(
      appName: 'Cadenza',
      packageName: 'app.cadenza',
      version: version,
      buildNumber: buildNumber,
    );

List<ReleaseAsset> _releaseAssets() => <ReleaseAsset>[
      const ReleaseAsset(
        name: 'Cadenza-2.2.0-82-x64-single.exe',
        downloadUrl: 'https://example.com/Cadenza-2.2.0-82-x64-single.exe',
        size: 1048576,
      ),
      const ReleaseAsset(
        name: 'Cadenza-2.2.0-82-x64-setup.exe',
        downloadUrl: 'https://example.com/Cadenza-2.2.0-82-x64-setup.exe',
        size: 4980736,
      ),
      const ReleaseAsset(
        name: 'Cadenza-2.2.0-82-x64.msi',
        downloadUrl: 'https://example.com/Cadenza-2.2.0-82-x64.msi',
        size: 5242880,
      ),
    ];

UpdateCheckResult _checkResult({
  required AppDistribution distribution,
  required ReleaseAsset? matchedAsset,
  bool hasUpdate = true,
}) {
  return UpdateCheckResult(
    currentVersion: const AppVersion(major: 2, minor: 1, patch: 2, build: 81),
    latestRelease: ReleaseInfo(
      tagName: 'v2.2.0+82',
      version: const AppVersion(major: 2, minor: 2, patch: 0, build: 82),
      title: 'Cadenza 2.2.0',
      notes: '修复若干问题并优化体验',
      htmlUrl: kGithubReleasesPageUrl,
      assets: _releaseAssets(),
    ),
    distribution: distribution,
    matchedAsset: matchedAsset,
    hasUpdate: hasUpdate,
  );
}

/// Redirects every request to a local test server so the service can be
/// exercised without touching the real GitHub API.
class _RewritingHttpClient implements HttpClient {
  _RewritingHttpClient(this._inner, this._target);

  final HttpClient _inner;
  final Uri _target;

  @override
  Future<HttpClientRequest> getUrl(Uri url) => _inner.getUrl(_target);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _inner.openUrl(method, _target);

  @override
  void close({bool force = false}) => _inner.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
        '${invocation.memberName} is not supported by _RewritingHttpClient',
      );
}

Future<HttpServer> _bindServer(List<int> payload) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    request.response.headers.contentLength = payload.length;
    request.response.add(payload);
    await request.response.close();
  });
  return server;
}

void main() {
  group('AppVersion', () {
    test('tryParse compares major/minor/patch and build', () {
      final newer = AppVersion.tryParse('v2.2.0+82');
      final older = AppVersion.tryParse('2.1.2+81');
      expect(newer, isNotNull);
      expect(older, isNotNull);
      expect(newer! > older!, isTrue);
      expect(newer.compareTo(older) > 0, isTrue);
    });

    test('build number decides when x.y.z is identical', () {
      final base = AppVersion.tryParse('2.1.2+81')!;
      final bumped = AppVersion.tryParse('2.1.2+82')!;
      expect(bumped > base, isTrue);
      expect(base > bumped, isFalse);
    });

    test('parenthesised build parses to the same value as plus notation', () {
      expect(
        AppVersion.tryParse('2.1.2 (81)'),
        AppVersion.tryParse('2.1.2+81'),
      );
    });

    test('invalid input returns null', () {
      expect(AppVersion.tryParse(''), isNull);
      expect(AppVersion.tryParse('abc'), isNull);
      expect(AppVersion.tryParse('2.x.0+82'), isNull);
    });
  });

  group('detectAppDistribution', () {
    test('single exe marker file wins on Windows', () {
      final distribution = detectAppDistribution(
        isWeb: false,
        isWindows: true,
        isAndroid: false,
        resolvedExecutable: p.join(r'F:\Cadenza', 'cadenza.exe'),
        fileExists: (path) => path.endsWith(kSingleExeMarkerFile),
      );
      expect(distribution, AppDistribution.windowsSingleExe);
    });

    test('file name containing single wins on Windows', () {
      final distribution = detectAppDistribution(
        isWeb: false,
        isWindows: true,
        isAndroid: false,
        resolvedExecutable: p.join(
          r'F:\Downloads',
          'Cadenza-2.2.0-82-x64-single.exe',
        ),
        fileExists: (_) => false,
      );
      expect(distribution, AppDistribution.windowsSingleExe);
    });

    test('msi marker file yields windowsMsi', () {
      final distribution = detectAppDistribution(
        isWeb: false,
        isWindows: true,
        isAndroid: false,
        resolvedExecutable: p.join(r'F:\Cadenza', 'cadenza.exe'),
        fileExists: (path) => path.endsWith(kMsiMarkerFile),
      );
      expect(distribution, AppDistribution.windowsMsi);
    });

    test('plain Windows executable without markers yields windowsSetup', () {
      final distribution = detectAppDistribution(
        isWeb: false,
        isWindows: true,
        isAndroid: false,
        resolvedExecutable: r'F:\Cadenza\cadenza.exe',
        fileExists: (_) => false,
      );
      expect(distribution, AppDistribution.windowsSetup);
    });

    test('android platform yields android', () {
      final distribution = detectAppDistribution(
        isWeb: false,
        isWindows: false,
        isAndroid: true,
        resolvedExecutable: '/data/app/cadenza',
        fileExists: (_) => false,
      );
      expect(distribution, AppDistribution.android);
    });

    test('web platform yields other', () {
      final distribution = detectAppDistribution(
        isWeb: true,
        isWindows: false,
        isAndroid: false,
        resolvedExecutable: '/dev/null',
        fileExists: (_) => false,
      );
      expect(distribution, AppDistribution.other);
    });
  });

  group('pickAssetForDistribution / canAutoDownload', () {
    test('windowsSetup picks the x64 setup exe and skips the single exe', () {
      final matched =
          pickAssetForDistribution(_releaseAssets(), AppDistribution.windowsSetup);
      expect(matched?.name, 'Cadenza-2.2.0-82-x64-setup.exe');

      final result = _checkResult(
        distribution: AppDistribution.windowsSetup,
        matchedAsset: matched,
      );
      expect(result.hasUpdate, isTrue);
      expect(result.canAutoDownload, isTrue);
    });

    test('windowsMsi picks the msi asset and can auto download', () {
      final matched =
          pickAssetForDistribution(_releaseAssets(), AppDistribution.windowsMsi);
      expect(matched?.name, 'Cadenza-2.2.0-82-x64.msi');

      final result = _checkResult(
        distribution: AppDistribution.windowsMsi,
        matchedAsset: matched,
      );
      expect(result.hasUpdate, isTrue);
      expect(result.canAutoDownload, isTrue);
    });

    test('windowsSingleExe never matches an asset nor auto downloads', () {
      expect(
        pickAssetForDistribution(
          _releaseAssets(),
          AppDistribution.windowsSingleExe,
        ),
        isNull,
      );

      final result = _checkResult(
        distribution: AppDistribution.windowsSingleExe,
        matchedAsset: null,
      );
      expect(result.hasUpdate, isTrue);
      expect(result.latestRelease.assets, isNotEmpty);
      expect(result.matchedAsset, isNull);
      expect(result.canAutoDownload, isFalse);
    });
  });

  group('UpdateService over a local HttpServer', () {
    test('checkForUpdate parses the GitHub feed and reports hasUpdate',
        () async {
      final payload = utf8.encode(
        jsonEncode(<String, dynamic>{
          'tag_name': 'v2.2.0+82',
          'name': 'Cadenza 2.2.0',
          'body': '修复若干问题并优化体验',
          'html_url': 'https://github.com/HHH-SABER/Cadenza/releases/tag/v2.2.0',
          'draft': false,
          'prerelease': false,
          'assets': <Map<String, dynamic>>[
            <String, dynamic>{
              'name': 'Cadenza-2.2.0-82-x64-setup.exe',
              'browser_download_url':
                  'https://example.com/Cadenza-2.2.0-82-x64-setup.exe',
              'size': 4980736,
            },
          ],
        }),
      );
      final server = await _bindServer(payload);
      addTearDown(() => server.close(force: true));

      final service = UpdateService(
        packageInfoLoader: () async => _packageInfo('2.1.2', '81'),
        distributionDetector: () => AppDistribution.windowsSetup,
        httpClientFactory: () => _RewritingHttpClient(
          HttpClient(),
          Uri.parse('http://127.0.0.1:${server.port}/feed'),
        ),
      );

      final result = await service.checkForUpdate();
      expect(result.currentVersion.toString(), '2.1.2+81');
      expect(result.latestRelease.tagName, 'v2.2.0+82');
      expect(result.latestRelease.version.toString(), '2.2.0+82');
      expect(result.latestRelease.notes, '修复若干问题并优化体验');
      expect(result.distribution, AppDistribution.windowsSetup);
      expect(result.matchedAsset?.name, 'Cadenza-2.2.0-82-x64-setup.exe');
      expect(result.hasUpdate, isTrue);
      expect(result.canAutoDownload, isTrue);
    });

    test('downloadUpdate validates the PE header, reports progress and renames',
        () async {
      final payload = <int>[
        0x4D, 0x5A, 0x90, 0x00, 0x03, 0x00, 0x00, 0x00, //
        0x04, 0x00, 0x00, 0x00,
      ];
      final server = await _bindServer(payload);
      addTearDown(() => server.close(force: true));

      final tempDir = Directory.systemTemp.createTempSync('cadenza_update_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final service = UpdateService(
        httpClientFactory: () => _RewritingHttpClient(
          HttpClient(),
          Uri.parse('http://127.0.0.1:${server.port}/download'),
        ),
        tempDirLoader: () async => tempDir,
      );
      const asset = ReleaseAsset(
        name: 'Cadenza-2.2.0-82-x64-setup.exe',
        downloadUrl: 'https://example.com/Cadenza-2.2.0-82-x64-setup.exe',
        size: 12,
      );

      final progress = <List<int>>[];
      final file = await service.downloadUpdate(
        asset,
        onProgress: (received, total) => progress.add(<int>[received, total]),
      );

      expect(p.basename(file.path), asset.name);
      expect(file.parent.path, contains('cadenza_updates'));
      expect(await file.readAsBytes(), payload);
      expect(await file.length(), payload.length);
      expect(
        File(p.join(file.parent.path, '${asset.name}.part')).existsSync(),
        isFalse,
      );
      expect(progress, isNotEmpty);
      expect(progress.first, <int>[payload.length, payload.length]);
      expect(progress.last, <int>[payload.length, payload.length]);
    });

    test('corrupt file header throws UpdateException and leaves no file',
        () async {
      final payload = List<int>.filled(64, 0x00);
      final server = await _bindServer(payload);
      addTearDown(() => server.close(force: true));

      final tempDir = Directory.systemTemp.createTempSync('cadenza_update_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final service = UpdateService(
        httpClientFactory: () => _RewritingHttpClient(
          HttpClient(),
          Uri.parse('http://127.0.0.1:${server.port}/download'),
        ),
        tempDirLoader: () async => tempDir,
      );
      const asset = ReleaseAsset(
        name: 'Cadenza-2.2.0-82-x64-setup.exe',
        downloadUrl: 'https://example.com/Cadenza-2.2.0-82-x64-setup.exe',
        size: 64,
      );

      await expectLater(
        service.downloadUpdate(asset),
        throwsA(isA<UpdateException>()),
      );

      final workDir = Directory(p.join(tempDir.path, 'cadenza_updates'));
      expect(File(p.join(workDir.path, asset.name)).existsSync(), isFalse);
      expect(File(p.join(workDir.path, '${asset.name}.part')).existsSync(),
          isFalse);
    });
  });

  group('Android / iOS distribution detection', () {
    test('detectAppDistribution reports ios when isIOS is true', () {
      final distribution = detectAppDistribution(
        isWeb: false,
        isWindows: false,
        isAndroid: false,
        isIOS: true,
        resolvedExecutable: '/Applications/Cadenza.app/cadenza',
        fileExists: (_) => false,
      );
      expect(distribution, AppDistribution.ios);
    });

    test('android supports auto download while ios does not', () {
      expect(AppDistribution.android.supportsAutoDownload, isTrue);
      expect(AppDistribution.ios.supportsAutoDownload, isFalse);
    });

    test('android matches the apk asset while ios matches nothing', () {
      const apkAsset = ReleaseAsset(
        name: 'Cadenza-2.2.0-82.apk',
        downloadUrl: 'https://example.com/Cadenza-2.2.0-82.apk',
        size: 3145728,
      );

      final androidMatch = pickAssetForDistribution(
        <ReleaseAsset>[apkAsset],
        AppDistribution.android,
      );
      expect(androidMatch?.name, 'Cadenza-2.2.0-82.apk');
      final androidResult = _checkResult(
        distribution: AppDistribution.android,
        matchedAsset: androidMatch,
      );
      expect(androidResult.canAutoDownload, isTrue);

      final iosMatch = pickAssetForDistribution(
        <ReleaseAsset>[apkAsset],
        AppDistribution.ios,
      );
      expect(iosMatch, isNull);
      final iosResult = _checkResult(
        distribution: AppDistribution.ios,
        matchedAsset: iosMatch,
      );
      expect(iosResult.canAutoDownload, isFalse);
    });
  });

  group('apk download over a local HttpServer', () {
    test('valid PK zip magic downloads successfully', () async {
      final payload = <int>[0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00];
      final server = await _bindServer(payload);
      addTearDown(() => server.close(force: true));

      final tempDir = Directory.systemTemp.createTempSync('cadenza_update_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final service = UpdateService(
        httpClientFactory: () => _RewritingHttpClient(
          HttpClient(),
          Uri.parse('http://127.0.0.1:${server.port}/download'),
        ),
        tempDirLoader: () async => tempDir,
      );
      const asset = ReleaseAsset(
        name: 'Cadenza-2.2.0-82.apk',
        downloadUrl: 'https://example.com/Cadenza-2.2.0-82.apk',
        size: 8,
      );

      final file = await service.downloadUpdate(asset);
      expect(p.basename(file.path), asset.name);
      expect(await file.readAsBytes(), payload);
      expect(
        File(p.join(file.parent.path, '${asset.name}.part')).existsSync(),
        isFalse,
      );
    });

    test('bad apk header throws UpdateException and leaves no file', () async {
      final payload = List<int>.filled(64, 0x00);
      final server = await _bindServer(payload);
      addTearDown(() => server.close(force: true));

      final tempDir = Directory.systemTemp.createTempSync('cadenza_update_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final service = UpdateService(
        httpClientFactory: () => _RewritingHttpClient(
          HttpClient(),
          Uri.parse('http://127.0.0.1:${server.port}/download'),
        ),
        tempDirLoader: () async => tempDir,
      );
      const asset = ReleaseAsset(
        name: 'Cadenza-2.2.0-82.apk',
        downloadUrl: 'https://example.com/Cadenza-2.2.0-82.apk',
        size: 64,
      );

      await expectLater(
        service.downloadUpdate(asset),
        throwsA(isA<UpdateException>()),
      );

      final workDir = Directory(p.join(tempDir.path, 'cadenza_updates'));
      expect(File(p.join(workDir.path, asset.name)).existsSync(), isFalse);
      expect(
        File(p.join(workDir.path, '${asset.name}.part')).existsSync(),
        isFalse,
      );
    });
  });

  group('launchInstallerAndExit on Android', () {
    test('uses the injected apk installer and never exits the app', () async {
      final exitCalls = <int>[];
      final installed = <File>[];
      final service = UpdateService(
        androidApkInstaller: (file) async {
          installed.add(file);
        },
        exitApp: exitCalls.add,
      );
      final apkFile = File(
        p.join(Directory.systemTemp.path, 'cadenza_test_update.apk'),
      );

      await service.launchInstallerAndExit(apkFile, AppDistribution.android);

      expect(installed, <File>[apkFile]);
      expect(exitCalls, isEmpty);
    });

    test('propagates UpdatePermissionRequiredException without exiting',
        () async {
      final exitCalls = <int>[];
      final service = UpdateService(
        androidApkInstaller: (file) {
          throw const UpdatePermissionRequiredException('permission required');
        },
        exitApp: exitCalls.add,
      );
      final apkFile = File(
        p.join(Directory.systemTemp.path, 'cadenza_test_update.apk'),
      );

      await expectLater(
        service.launchInstallerAndExit(apkFile, AppDistribution.android),
        throwsA(isA<UpdatePermissionRequiredException>()),
      );
      expect(exitCalls, isEmpty);
    });

    test('ios distribution is rejected with UpdateException', () async {
      final exitCalls = <int>[];
      final service = UpdateService(
        exitApp: exitCalls.add,
      );
      final apkFile = File(
        p.join(Directory.systemTemp.path, 'cadenza_test_update.apk'),
      );

      await expectLater(
        service.launchInstallerAndExit(apkFile, AppDistribution.ios),
        throwsA(isA<UpdateException>()),
      );
      expect(exitCalls, isEmpty);
    });
  });
}
