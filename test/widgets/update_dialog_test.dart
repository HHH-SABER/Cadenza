import 'dart:async';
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

UpdateCheckResult _fakeResult({
  required AppDistribution distribution,
  required bool hasUpdate,
  ReleaseAsset? matchedAsset,
}) {
  return UpdateCheckResult(
    currentVersion: const AppVersion(major: 2, minor: 1, patch: 2, build: 81),
    latestRelease: const ReleaseInfo(
      tagName: 'v2.2.0+82',
      version: AppVersion(major: 2, minor: 2, patch: 0, build: 82),
      title: 'Cadenza 2.2.0',
      notes: '新增演示更新说明内容',
      htmlUrl: kGithubReleasesPageUrl,
      assets: <ReleaseAsset>[_setupAsset],
    ),
    distribution: distribution,
    matchedAsset: matchedAsset,
    hasUpdate: hasUpdate,
  );
}

/// Never reaches the real installer launch or `exit(0)`.
class _FakeUpdateService extends UpdateService {
  UpdateCheckResult? result;
  int downloadCalls = 0;
  int launchCalls = 0;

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
  ) {
    launchCalls++;
    return Future<void>.value();
  }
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
}
