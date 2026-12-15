import 'dart:convert';
import 'dart:io';

/// Cross-platform automated QA gate for Cadenza:
/// 1. Static anti-pattern scan across `lib/` (zero-tolerance + baseline-guarded);
/// 2. `flutter analyze --no-pub --fatal-infos --fatal-warnings`;
/// 3. `flutter test --no-pub` (with loopback proxy bypass for Windows hosts).
Future<void> main(List<String> args) async {
  final updateBaseline = args.contains('--update-baseline');
  final skipAnalyze = args.contains('--skip-analyze');
  final skipTests = args.contains('--skip-tests');

  final root = Directory.current;
  final libDir = Directory('${root.path}/lib');
  if (!libDir.existsSync()) {
    stderr.writeln('Run this script from the Cadenza package root.');
    exitCode = 2;
    return;
  }

  final baselineFile = File('${root.path}/tool/qa_baseline.json');
  final findings = _scanAntiPatterns(libDir);

  final zeroToleranceViolations = <_Finding>[];
  final baselineCounts = <String, int>{};

  for (final f in findings) {
    if (f.zeroTolerance) {
      zeroToleranceViolations.add(f);
    } else {
      baselineCounts[f.rule] = (baselineCounts[f.rule] ?? 0) + 1;
    }
  }

  if (zeroToleranceViolations.isNotEmpty) {
    stderr.writeln(
      'QA Gate FAILED: ${zeroToleranceViolations.length} zero-tolerance anti-pattern(s) detected:',
    );
    for (final v in zeroToleranceViolations) {
      stderr.writeln('  [${v.rule}] ${v.path}:${v.line} -> ${v.snippet}');
    }
    exitCode = 1;
    return;
  }

  if (updateBaseline) {
    baselineFile.parent.createSync(recursive: true);
    final payload = <String, Object>{
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
      'rules': baselineCounts,
    };
    baselineFile.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(payload)}\n',
    );
    stdout.writeln('Updated QA baseline at ${baselineFile.path}: $baselineCounts');
  } else {
    if (!baselineFile.existsSync()) {
      stderr.writeln(
        'Missing ${baselineFile.path}. Run `dart run tool/qa_check.dart --update-baseline`.',
      );
      exitCode = 2;
      return;
    }
    final raw = jsonDecode(baselineFile.readAsStringSync()) as Map<String, Object?>;
    final allowed = (raw['rules'] as Map<String, Object?>?) ?? const {};
    var regressed = false;
    for (final entry in baselineCounts.entries) {
      final limit = (allowed[entry.key] as num?)?.toInt() ?? 0;
      if (entry.value > limit) {
        regressed = true;
        stderr.writeln(
          'QA Gate FAILED: [${entry.key}] regressed (${entry.value} > baseline $limit):',
        );
        for (final f in findings.where((e) => e.rule == entry.key)) {
          stderr.writeln('  ${f.path}:${f.line} -> ${f.snippet}');
        }
      }
    }
    if (regressed) {
      exitCode = 1;
      return;
    }
    stdout.writeln('Static anti-pattern scan passed ($baselineCounts).');
  }

  final flutterBin = _resolveFlutterBinary();
  final cleanEnv = _sanitizedTestEnvironment();

  if (!skipAnalyze) {
    stdout.writeln('Running flutter analyze...');
    final analyzeRes = await _runStreaming(
      flutterBin,
      ['analyze', '--no-pub', '--fatal-infos', '--fatal-warnings'],
      environment: cleanEnv,
    );
    if (analyzeRes != 0) {
      exitCode = analyzeRes;
      return;
    }
  }

  if (!skipTests) {
    stdout.writeln('Running flutter test...');
    final testRes = await _runStreaming(
      flutterBin,
      ['test', '--no-pub'],
      environment: cleanEnv,
    );
    if (testRes != 0) {
      exitCode = testRes;
      return;
    }
  }

  stdout.writeln('All QA checks passed.');
}

class _Finding {
  const _Finding({
    required this.rule,
    required this.path,
    required this.line,
    required this.snippet,
    required this.zeroTolerance,
  });

  final String rule;
  final String path;
  final int line;
  final String snippet;
  final bool zeroTolerance;
}

List<_Finding> _scanAntiPatterns(Directory libDir) {
  final results = <_Finding>[];
  final dartFiles = libDir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) {
        final p = f.path.replaceAll(r'\', '/');
        return p.endsWith('.dart') &&
            !p.endsWith('.g.dart') &&
            !p.endsWith('.freezed.dart');
      })
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  final alignedDropdownRe = RegExp(r'\balignedDropdown\s*:\s*true\b');
  final textScalerNoScaleRe = RegExp(r'\bTextScaler\.noScaling\b');
  final unsafeZeroIndexRe = RegExp(r'\.name\[0\]');
  final pieHashKeyRe = RegExp(r'ValueKey\([^)]*\.hashCode\)');
  final rawFontFamilyRe = RegExp(r'\bfontFamily\s*:');
  final dropdownStartRe = RegExp(r'\bDropdownButton(?:FormField)?<');
  final iconButtonStartRe = RegExp(r'\bIconButton\s*\(');
  final broadWatchRe = RegExp(
    r'\bref\.watch\((settingsControllerProvider|subsControllerProvider|transactionsControllerProvider|exchangeRateSyncProvider)\)(?!\s*\.select\b)',
  );

  for (final file in dartFiles) {
    final relPath = _relativePath(file.path);
    final lines = file.readAsLinesSync();
    final allowRawFont =
        relPath == 'lib/utils/app_theme.dart' ||
        relPath == 'lib/providers/theme_provider.dart';

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lineNum = i + 1;
      final trimmed = line.trim();
      if (trimmed.startsWith('//')) continue;

      if (alignedDropdownRe.hasMatch(line)) {
        results.add(
          _Finding(
            rule: 'UI_ALIGNED_DROPDOWN',
            path: relPath,
            line: lineNum,
            snippet: trimmed,
            zeroTolerance: true,
          ),
        );
      }
      if (textScalerNoScaleRe.hasMatch(line) &&
          !line.contains('qa-ignore: A11Y_TEXT_SCALER_LOCK')) {
        results.add(
          _Finding(
            rule: 'A11Y_TEXT_SCALER_LOCK',
            path: relPath,
            line: lineNum,
            snippet: trimmed,
            zeroTolerance: true,
          ),
        );
      }
      if (unsafeZeroIndexRe.hasMatch(line)) {
        results.add(
          _Finding(
            rule: 'UI_UNSAFE_STRING_INDEX_ZERO',
            path: relPath,
            line: lineNum,
            snippet: trimmed,
            zeroTolerance: true,
          ),
        );
      }
      if (pieHashKeyRe.hasMatch(line)) {
        results.add(
          _Finding(
            rule: 'PERF_PIE_HASHCODE_KEY',
            path: relPath,
            line: lineNum,
            snippet: trimmed,
            zeroTolerance: true,
          ),
        );
      }
      if (!allowRawFont && rawFontFamilyRe.hasMatch(line)) {
        results.add(
          _Finding(
            rule: 'UI_RAW_FONT_FAMILY',
            path: relPath,
            line: lineNum,
            snippet: trimmed,
            zeroTolerance: true,
          ),
        );
      }
      if (dropdownStartRe.hasMatch(line)) {
        final window = _sliceWindow(lines, i, 12);
        final hasWidthOrExpanded =
            window.contains('isExpanded: true') ||
            window.contains('menuWidth:');
        if (!hasWidthOrExpanded) {
          results.add(
            _Finding(
              rule: 'UI_NARROW_DROPDOWN',
              path: relPath,
              line: lineNum,
              snippet: trimmed,
              zeroTolerance: true,
            ),
          );
        }
      }
      if (iconButtonStartRe.hasMatch(line)) {
        final window = _sliceWindow(lines, i, 12);
        if (!window.contains('tooltip:')) {
          results.add(
            _Finding(
              rule: 'A11Y_ICON_TOOLTIP',
              path: relPath,
              line: lineNum,
              snippet: trimmed,
              zeroTolerance: false,
            ),
          );
        }
      }
      if (broadWatchRe.hasMatch(line) &&
          !_sliceWindow(lines, i, 3).contains('.select(')) {
        results.add(
          _Finding(
            rule: 'PERF_BROAD_REF_WATCH',
            path: relPath,
            line: lineNum,
            snippet: trimmed,
            zeroTolerance: false,
          ),
        );
      }
    }
  }

  return results;
}

String _sliceWindow(List<String> lines, int start, int span) {
  final end = (start + span).clamp(0, lines.length);
  return lines.sublist(start, end).join(' ');
}

String _relativePath(String absolute) {
  final normRoot = Directory.current.path.replaceAll(r'\', '/');
  final normFile = absolute.replaceAll(r'\', '/');
  if (normFile.startsWith('$normRoot/')) {
    return normFile.substring(normRoot.length + 1);
  }
  return normFile;
}

String _resolveFlutterBinary() {
  if (Platform.isWindows) {
    final preferred = File(r'F:\flutter\bin\flutter.bat');
    if (preferred.existsSync()) return preferred.path;
    return 'flutter.bat';
  }
  return 'flutter';
}

Map<String, String> _sanitizedTestEnvironment() {
  final env = Map<String, String>.from(Platform.environment);
  for (final key in [
    'HTTP_PROXY',
    'HTTPS_PROXY',
    'ALL_PROXY',
    'http_proxy',
    'https_proxy',
    'all_proxy',
  ]) {
    env[key] = '';
  }
  env['NO_PROXY'] = '127.0.0.1,localhost';
  env['no_proxy'] = '127.0.0.1,localhost';
  return env;
}

Future<int> _runStreaming(
  String executable,
  List<String> arguments, {
  required Map<String, String> environment,
}) async {
  final process = await Process.start(
    executable,
    arguments,
    environment: environment,
    runInShell: Platform.isWindows,
    mode: ProcessStartMode.inheritStdio,
  );
  return process.exitCode;
}
