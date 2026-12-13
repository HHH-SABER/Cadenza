import 'dart:io';

import 'package:cadenza/utils/support_data_recovery.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

RecoveryCopy _candidate(String relative, String source, String iso) =>
    RecoveryCopy(
      relativePath: relative,
      sourcePath: source,
      modified: DateTime.parse(iso),
    );

void main() {
  group('selectRecoveryCopies', () {
    test('skips every file the live directory already has', () {
      final plan = selectRecoveryCopies(present: {'databases/subs.db'}, candidates: [
        _candidate('databases/subs.db', '/orphan/subs.db', '2026-12-12T18:00:00Z'),
        _candidate('databases/settings.db', '/orphan/settings.db', '2026-12-12T18:00:00Z'),
      ]);
      expect(plan.map((copy) => copy.relativePath), ['databases/settings.db']);
    });

    test('prefers the most recently modified copy of a file', () {
      final plan = selectRecoveryCopies(present: {}, candidates: [
        _candidate('databases/subs.db', '/stale/subs.db', '2026-12-11T22:00:00Z'),
        _candidate('databases/subs.db', '/fresh/subs.db', '2026-12-13T01:12:00Z'),
        _candidate('databases/subs.db', '/middle/subs.db', '2026-12-12T18:17:00Z'),
      ]);
      expect(plan.single.sourcePath, '/fresh/subs.db');
    });

    test('returns nothing when there are no orphans', () {
      final plan = selectRecoveryCopies(
        present: {'databases/subs.db'},
        candidates: [_candidate('databases/subs.db', '/x', '2026-12-13T01:12:00Z')],
      );
      expect(plan, isEmpty);
    });
  });

  group('recoverSupportFiles', () {
    late Directory appData;
    late Directory live;

    setUp(() {
      appData = Directory.systemTemp.createTempSync('cadenza_appdata');
      live = Directory(p.join(appData.path, 'HHH-SABER', 'cadenza'))
        ..createSync(recursive: true);
    });

    tearDown(() => appData.deleteSync(recursive: true));

    void write(Directory dir, String relative, String content) {
      final file = File(p.join(dir.path, relative));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    test('copies databases and prefs out of an orphaned directory', () async {
      final orphan = Directory(p.join(appData.path, 'io.devopen', 'subs_tracker'))
        ..createSync(recursive: true);
      write(orphan, 'shared_preferences.json', '{"a":1}');
      write(orphan, p.join('databases', 'subs.db'), 'subs');
      write(orphan, p.join('databases', 'notes.txt'), 'not ours');

      final copied = await recoverSupportFiles(currentRoot: live);

      expect(copied.toSet(), {
        p.join('databases', 'subs.db'),
        'shared_preferences.json',
      });
      expect(File(p.join(live.path, 'databases', 'subs.db')).readAsStringSync(), 'subs');
      expect(File(p.join(live.path, 'shared_preferences.json')).readAsStringSync(), '{"a":1}');
      expect(File(p.join(live.path, 'databases', 'notes.txt')).existsSync(), isFalse);
      expect(File(p.join(orphan.path, 'databases', 'subs.db')).existsSync(), isTrue);
    });

    test('finds an orphan that has no company level', () async {
      final orphan = Directory(p.join(appData.path, 'subs_tracker'))
        ..createSync(recursive: true);
      write(orphan, p.join('databases', 'brands.db'), 'brands');

      final copied = await recoverSupportFiles(currentRoot: live);

      expect(copied, [p.join('databases', 'brands.db')]);
      expect(File(p.join(live.path, 'databases', 'brands.db')).readAsStringSync(), 'brands');
    });

    test('keeps live data and does nothing on a second run', () async {
      final orphan = Directory(p.join(appData.path, 'Cadenza', 'cadenza'))
        ..createSync(recursive: true);
      write(orphan, p.join('databases', 'subs.db'), 'old');
      write(live, p.join('databases', 'subs.db'), 'current');

      final first = await recoverSupportFiles(currentRoot: live);
      expect(first, isEmpty);
      expect(File(p.join(live.path, 'databases', 'subs.db')).readAsStringSync(), 'current');

      write(orphan, p.join('databases', 'brands.db'), 'brands');
      final second = await recoverSupportFiles(currentRoot: live);
      expect(second, [p.join('databases', 'brands.db')]);

      final third = await recoverSupportFiles(currentRoot: live);
      expect(third, isEmpty);
    });

    test('takes the freshest file when several orphans have it', () async {
      final stale = Directory(p.join(appData.path, 'io.devopen', 'cadenza'))
        ..createSync(recursive: true);
      final fresh = Directory(p.join(appData.path, 'Cadenza', 'cadenza'))
        ..createSync(recursive: true);
      write(stale, p.join('databases', 'settings.db'), 'stale');
      write(fresh, p.join('databases', 'settings.db'), 'fresh');
      File(p.join(stale.path, 'databases', 'settings.db')).setLastModifiedSync(
        DateTime(2026, 12, 11, 20),
      );
      File(p.join(fresh.path, 'databases', 'settings.db')).setLastModifiedSync(
        DateTime(2026, 12, 12, 20),
      );

      await recoverSupportFiles(currentRoot: live);

      expect(
        File(p.join(live.path, 'databases', 'settings.db')).readAsStringSync(),
        'fresh',
      );
    });

    test('ignores directories that are not this app', () async {
      final stranger = Directory(p.join(appData.path, 'SomeVendor', 'other-app'))
        ..createSync(recursive: true);
      write(stranger, p.join('databases', 'subs.db'), 'not ours');

      final copied = await recoverSupportFiles(currentRoot: live);

      expect(copied, isEmpty);
      expect(Directory(p.join(live.path, 'databases')).existsSync(), isFalse);
    });

    test('does nothing when the scan root is missing', () async {
      final copied = await recoverSupportFiles(
        currentRoot: Directory(p.join(appData.path, 'gone', 'deep', 'cadenza')),
      );
      expect(copied, isEmpty);
    });

    test('an older complete root beats a fresher fragment', () async {
      final complete = Directory(p.join(appData.path, 'OldCorp', 'cadenza'))
        ..createSync(recursive: true);
      final fragment = Directory(p.join(appData.path, 'NewCorp', 'cadenza'))
        ..createSync(recursive: true);
      write(complete, p.join('databases', 'subs.db'), 'subs');
      write(complete, p.join('databases', 'settings.db'), 'complete');
      write(fragment, p.join('databases', 'settings.db'), 'fragment');
      File(p.join(fragment.path, 'databases', 'settings.db')).setLastModifiedSync(
        DateTime(2026, 12, 13, 12),
      );
      File(p.join(complete.path, 'databases', 'settings.db')).setLastModifiedSync(
        DateTime(2026, 12, 12, 12),
      );

      final copied = await recoverSupportFiles(currentRoot: live);

      expect(copied.toSet(), {
        p.join('databases', 'subs.db'),
        p.join('databases', 'settings.db'),
      });
      expect(
        File(p.join(live.path, 'databases', 'settings.db')).readAsStringSync(),
        'complete',
      );
    });

    test('recovers -wal and -shm sidecars with their database', () async {
      final orphan = Directory(p.join(appData.path, 'io.devopen', 'cadenza'))
        ..createSync(recursive: true);
      write(orphan, p.join('databases', 'subs.db'), 'subs');
      write(orphan, p.join('databases', 'subs.db-wal'), 'wal');
      write(orphan, p.join('databases', 'subs.db-shm'), 'shm');
      write(orphan, 'shared_preferences.json', '{}');

      final copied = await recoverSupportFiles(currentRoot: live);

      expect(copied.toSet(), {
        p.join('databases', 'subs.db'),
        p.join('databases', 'subs.db-wal'),
        p.join('databases', 'subs.db-shm'),
        'shared_preferences.json',
      });
      expect(
        File(p.join(live.path, 'databases', 'subs.db-wal')).readAsStringSync(),
        'wal',
      );
      expect(
        File(p.join(live.path, 'databases', 'subs.db-shm')).readAsStringSync(),
        'shm',
      );
      expect(
        Directory(p.join(live.path, 'databases'))
            .listSync()
            .whereType<File>()
            .where((file) => file.path.endsWith('.recover.tmp')),
        isEmpty,
      );
    });

    test('a failing file is skipped without blocking the rest', () async {
      final orphan = Directory(p.join(appData.path, 'io.devopen', 'subs_tracker'))
        ..createSync(recursive: true);
      write(orphan, p.join('databases', 'settings.db'), 'settings');
      write(orphan, 'shared_preferences.json', '{"a":1}');
      // The target path is unusable (here: occupied by a directory), which
      // is what a locked or unreadable file looks like to the copy loop.
      Directory(p.join(live.path, 'databases', 'settings.db'))
          .createSync(recursive: true);

      final copied = await recoverSupportFiles(currentRoot: live);

      expect(copied, ['shared_preferences.json']);
      expect(
        File(p.join(live.path, 'shared_preferences.json')).readAsStringSync(),
        '{"a":1}',
      );
      expect(
        File(p.join(live.path, 'databases', 'settings.db.recover.tmp'))
            .existsSync(),
        isFalse,
      );
    });

    test('a sidecar is dropped when its database comes from another root', () async {
      final complete = Directory(p.join(appData.path, 'OldCorp', 'cadenza'))
        ..createSync(recursive: true);
      final fragment = Directory(p.join(appData.path, 'NewCorp', 'cadenza'))
        ..createSync(recursive: true);
      write(complete, p.join('databases', 'subs.db'), 'subs');
      write(complete, p.join('databases', 'settings.db'), 'complete');
      write(fragment, p.join('databases', 'settings.db'), 'fragment');
      write(fragment, p.join('databases', 'settings.db-wal'), 'fragment-wal');
      File(p.join(fragment.path, 'databases', 'settings.db')).setLastModifiedSync(
        DateTime(2026, 12, 13, 12),
      );
      File(p.join(complete.path, 'databases', 'settings.db')).setLastModifiedSync(
        DateTime(2026, 12, 12, 12),
      );

      final copied = await recoverSupportFiles(currentRoot: live);

      expect(copied.toSet(), {
        p.join('databases', 'subs.db'),
        p.join('databases', 'settings.db'),
      });
      expect(
        File(p.join(live.path, 'databases', 'settings.db')).readAsStringSync(),
        'complete',
      );
      expect(
        File(p.join(live.path, 'databases', 'settings.db-wal')).existsSync(),
        isFalse,
      );
    });
  });
}
