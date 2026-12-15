import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cadenza/services/update_service.dart';
import 'package:cadenza/widgets/update_dialog.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

const _setupAsset = ReleaseAsset(
  name: 'Cadenza-2.2.0-82-x64-setup.exe',
  downloadUrl: 'https://example.com/Cadenza-2.2.0-82-x64-setup.exe',
  size: 48251,
);

const _apkAsset = ReleaseAsset(
  name: 'Cadenza-2.2.0-82.apk',
  downloadUrl: 'https://example.com/Cadenza-2.2.0-82.apk',
  size: 3145728,
);

UpdateCheckResult _fakeResult({
  required AppDistribution distribution,
  required bool hasUpdate,
  ReleaseAsset? matchedAsset,
  String notes = '新增演示更新说明内容',
}) {
  return UpdateCheckResult(
    currentVersion: const AppVersion(major: 2, minor: 1, patch: 2, build: 81),
    latestRelease: ReleaseInfo(
      tagName: 'v2.2.0+82',
      version: const AppVersion(major: 2, minor: 2, patch: 0, build: 82),
      title: 'Cadenza 2.2.0',
      notes: notes,
      htmlUrl: kGithubReleasesPageUrl,
      assets: const <ReleaseAsset>[_setupAsset],
    ),
    distribution: distribution,
    matchedAsset: matchedAsset,
    hasUpdate: hasUpdate,
  );
}

class _MemoryAssetLoader extends AssetLoader {
  const _MemoryAssetLoader(this.translations);

  final Map<String, dynamic> translations;

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) =>
      Future<Map<String, dynamic>?>.value(translations);
}

final Map<String, dynamic> _zhTranslations =
    jsonDecode(File('assets/translations/zh.json').readAsStringSync())
        as Map<String, dynamic>;

/// Never reaches the real installer launch or `exit(0)`.
class _FakeUpdateService extends UpdateService {
  UpdateCheckResult? result;
  int downloadCalls = 0;
  int launchCalls = 0;
  int openSettingsCalls = 0;

  /// When true, [launchInstallerAndExit] throws
  /// [UpdatePermissionRequiredException] to simulate a missing
  /// "install unknown apps" permission.
  bool launchThrowsPermissionException = false;

  @override
  Future<UpdateCheckResult> checkForUpdate() async {
    await Future<void>.delayed(Duration.zero);
    return result!;
  }

  @override
  Future<File> downloadUpdate(
    ReleaseAsset asset, {
    void Function(int received, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    downloadCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    onProgress?.call(asset.size, asset.size);
    return File(
      p.join(Directory.systemTemp.path, 'cadenza_test_installer.exe'),
    );
  }

  @override
  Future<void> launchInstallerAndExit(
    File installerFile,
    AppDistribution distribution,
  ) async {
    launchCalls++;
    if (launchThrowsPermissionException) {
      throw const UpdatePermissionRequiredException(
        'Install unknown apps permission required',
      );
    }
  }

  @override
  Future<bool> openAndroidInstallPermissionSettings() async {
    openSettingsCalls++;
    return true;
  }
}

/// Shared pump for the additional Android/iOS dialog tests below; mirrors the
/// harness of the existing setup/single-exe/up-to-date test.
Future<void> _pumpUpdateApp(WidgetTester tester, _FakeUpdateService fake) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  await EasyLocalization.ensureInitialized();

  await tester.pumpWidget(
    EasyLocalization(
      supportedLocales: const [Locale('en'), Locale('zh')],
      path: 'assets/translations',
      assetLoader: _MemoryAssetLoader(_zhTranslations),
      fallbackLocale: const Locale('en'),
      startLocale: const Locale('zh'),
      child: ProviderScope(
        overrides: [updateServiceProvider.overrideWithValue(fake)],
        child: Builder(
          builder: (appContext) => MaterialApp(
            localizationsDelegates: appContext.localizationDelegates,
            supportedLocales: appContext.supportedLocales,
            locale: appContext.locale,
            home: Scaffold(
              body: Center(
                child: Builder(
                  builder: (dialogContext) => FilledButton(
                    onPressed: () =>
                        unawaited(showUpdateCheckDialog(dialogContext)),
                    child: const Text('OPEN_UPDATE'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openUpdateDialog(WidgetTester tester) async {
  await tester.tap(find.text('OPEN_UPDATE'));
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('update dialog: setup install, single exe and up-to-date flows',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();

    final fake = _FakeUpdateService();

    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('en'), Locale('zh')],
        path: 'assets/translations',
        assetLoader: _MemoryAssetLoader(_zhTranslations),
        fallbackLocale: const Locale('en'),
        startLocale: const Locale('zh'),
        child: ProviderScope(
          overrides: [updateServiceProvider.overrideWithValue(fake)],
          child: Builder(
            builder: (appContext) => MaterialApp(
              localizationsDelegates: appContext.localizationDelegates,
              supportedLocales: appContext.supportedLocales,
              locale: appContext.locale,
              home: Scaffold(
                body: Center(
                  child: Builder(
                    builder: (dialogContext) => FilledButton(
                      onPressed: () =>
                          unawaited(showUpdateCheckDialog(dialogContext)),
                      child: const Text('OPEN_UPDATE'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // a) windowsSetup finds a new version: full auto download & install flow.
    fake.result = _fakeResult(
      distribution: AppDistribution.windowsSetup,
      hasUpdate: true,
      matchedAsset: _setupAsset,
    );
    await tester.tap(find.text('OPEN_UPDATE'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Cadenza 2.2.0'), findsOneWidget);
    expect(find.text('版本 2.1.2+81 → 2.2.0+82'), findsOneWidget);
    expect(find.textContaining('演示更新说明'), findsOneWidget);
    expect(find.text('自动下载并安装'), findsOneWidget);

    await tester.tap(find.text('自动下载并安装'));
    await tester.pump();
    expect(fake.downloadCalls, 1);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('正在下载更新'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(fake.downloadCalls, 1);
    expect(fake.launchCalls, 1);

    await tester.tap(find.text('稍后再说'));
    await tester.pumpAndSettle();
    expect(find.text('版本 2.1.2+81 → 2.2.0+82'), findsNothing);

    // b) windowsSingleExe: notice + GitHub button, never auto download.
    fake.result = _fakeResult(
      distribution: AppDistribution.windowsSingleExe,
      hasUpdate: true,
    );
    await tester.tap(find.text('OPEN_UPDATE'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.textContaining('单文件便携版'), findsOneWidget);
    expect(find.text('前往 GitHub 下载最新版'), findsOneWidget);
    expect(find.text('自动下载并安装'), findsNothing);
    expect(fake.downloadCalls, 1);

    await tester.tap(find.text('稍后再说'));
    await tester.pumpAndSettle();
    expect(find.textContaining('单文件便携版'), findsNothing);

    // c) already up to date.
    fake.result = _fakeResult(
      distribution: AppDistribution.windowsSetup,
      hasUpdate: false,
    );
    await tester.tap(find.text('OPEN_UPDATE'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('当前已是最新版本'), findsOneWidget);
    expect(find.text('当前版本：2.1.2+81'), findsOneWidget);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('当前已是最新版本'), findsNothing);
    expect(fake.downloadCalls, 1);
    expect(fake.launchCalls, 1);
  });

  testWidgets('android: downloads the apk, launches the installer and closes',
      (tester) async {
    final fake = _FakeUpdateService();
    fake.result = _fakeResult(
      distribution: AppDistribution.android,
      hasUpdate: true,
      matchedAsset: _apkAsset,
    );
    await _pumpUpdateApp(tester, fake);
    await _openUpdateDialog(tester);

    expect(find.text('自动下载并安装'), findsOneWidget);
    await tester.tap(find.text('自动下载并安装'));
    await tester.pump();
    expect(fake.downloadCalls, 1);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('正在下载更新'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(fake.downloadCalls, 1);
    expect(fake.launchCalls, 1);
    expect(find.text('自动下载并安装'), findsNothing);
    expect(find.textContaining('已拉起系统安装器'), findsOneWidget);
  });

  testWidgets(
      'android: permission guide reuses the cached apk without re-download',
      (tester) async {
    final fake = _FakeUpdateService();
    fake.launchThrowsPermissionException = true;
    fake.result = _fakeResult(
      distribution: AppDistribution.android,
      hasUpdate: true,
      matchedAsset: _apkAsset,
    );
    await _pumpUpdateApp(tester, fake);
    await _openUpdateDialog(tester);

    await tester.tap(find.text('自动下载并安装'));
    await tester.pumpAndSettle();

    expect(fake.downloadCalls, 1);
    expect(fake.launchCalls, 1);
    expect(find.textContaining('安装未知来源应用'), findsOneWidget);
    expect(find.text('打开安装权限设置'), findsOneWidget);
    expect(find.text('立即安装'), findsOneWidget);

    await tester.tap(find.text('打开安装权限设置'));
    await tester.pumpAndSettle();
    expect(fake.openSettingsCalls, 1);
    expect(fake.downloadCalls, 1);

    fake.launchThrowsPermissionException = false;
    await tester.tap(find.text('立即安装'));
    await tester.pumpAndSettle();

    expect(fake.launchCalls, 2);
    expect(fake.downloadCalls, 1);
    expect(find.text('立即安装'), findsNothing);
  });

  testWidgets('android without apk and ios both fall back to GitHub only',
      (tester) async {
    final fake = _FakeUpdateService();

    // Android release without an apk attachment: notice + GitHub button only.
    fake.result = _fakeResult(
      distribution: AppDistribution.android,
      hasUpdate: true,
    );
    await _pumpUpdateApp(tester, fake);
    await _openUpdateDialog(tester);

    expect(find.textContaining('本次发布未提供 APK 安装包'), findsOneWidget);
    expect(find.text('前往 GitHub 下载最新版'), findsOneWidget);
    expect(find.text('自动下载并安装'), findsNothing);
    expect(fake.downloadCalls, 0);

    await tester.tap(find.text('稍后再说'));
    await tester.pumpAndSettle();

    // iOS: dedicated notice + "Open GitHub" button, never auto-download.
    fake.result = _fakeResult(
      distribution: AppDistribution.ios,
      hasUpdate: true,
    );
    await _openUpdateDialog(tester);

    expect(find.textContaining('iOS 版本不通过应用内更新分发'), findsOneWidget);
    expect(find.text('前往 GitHub'), findsOneWidget);
    expect(find.text('自动下载并安装'), findsNothing);
    expect(fake.downloadCalls, 0);
  });

  group('selectReleaseNotesForLocale', () {
    const bilingual = '''
### 中文

* **修复：** 同步恢复后主页为空的问题
* 支持 `subs.db` 热重载

### English

* **Fix:** empty home screen after sync
''';

    test('extracts only the Chinese section when preferChinese', () {
      final notes = selectReleaseNotesForLocale(bilingual, preferChinese: true);
      expect(notes, contains('同步恢复后主页为空的问题'));
      expect(notes, contains('热重载'));
      expect(notes, isNot(contains('English')));
      expect(notes, isNot(contains('empty home')));
    });

    test('extracts only the English section when not preferChinese', () {
      final notes =
          selectReleaseNotesForLocale(bilingual, preferChinese: false);
      expect(notes, contains('empty home screen after sync'));
      expect(notes, isNot(contains('同步恢复后主页为空的问题')));
    });

    test('returns trimmed raw notes without bilingual headings', () {
      const raw = '  纯文本更新说明，没有分段标题  ';
      final notes = selectReleaseNotesForLocale(raw, preferChinese: true);
      expect(notes, '纯文本更新说明，没有分段标题');
    });
  });

  testWidgets(
      'update dialog renders cleaned bilingual release notes without markdown',
      (tester) async {
    final fake = _FakeUpdateService();
    fake.result = _fakeResult(
      distribution: AppDistribution.windowsSetup,
      hasUpdate: true,
      matchedAsset: _setupAsset,
      notes: '### 中文\n\n* **修复：** 同步恢复后主页为空的问题\n'
          '* 支持 `subs.db` 热重载\n\n### English\n\n'
          '* **Fix:** empty home screen after sync\n',
    );
    await _pumpUpdateApp(tester, fake);
    await _openUpdateDialog(tester);

    // The zh locale picks the Chinese section only.
    expect(find.textContaining('English'), findsNothing);
    expect(find.textContaining('empty home'), findsNothing);
    expect(find.textContaining('• 修复：'), findsOneWidget);
    expect(find.textContaining('subs.db'), findsOneWidget);
    // No raw Markdown markers may leak into the rendered text.
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('`'), findsNothing);
  });
}
