import 'dart:io';

import 'package:path/path.dart' as p;

/// Everything the app persists lives flat under its support directory: the
/// SQLite files in `databases/` and `shared_preferences.json` beside them.
const databaseFolder = 'databases';
const looseSupportFiles = {'shared_preferences.json'};

/// Product folder names this app has shipped under, so a directory left behind
/// by an earlier build is still recognised.
const knownProductNames = {'cadenza', 'subs_tracker'};

/// Suffixes SQLite puts next to a database that was not closed cleanly.
const _sidecarSuffixes = ['-wal', '-shm'];

/// A support-directory file that could be pulled back into the live directory.
class RecoveryCopy {
  const RecoveryCopy({
    required this.relativePath,
    required this.sourcePath,
    required this.modified,
    this.fromCompleteRoot = false,
  });

  /// Path inside the support directory, e.g. `databases/subs.db`.
  final String relativePath;

  final String sourcePath;
  final DateTime modified;

  /// True when the directory this copy came from also holds `subs.db`, i.e.
  /// it is a complete data set rather than a stray fragment; such a copy is
  /// trusted over a fresher fragment.
  final bool fromCompleteRoot;
}

/// Pure: for every file [present] is missing, keep the best copy from
/// [candidates]. A file the live directory already has is never proposed,
/// so current data always wins over an older orphan. Among candidates for
/// the same file, one from a complete root beats one from a fragment, and
/// only on equal footing does the newer modification time win.
List<RecoveryCopy> selectRecoveryCopies({
  required Set<String> present,
  required List<RecoveryCopy> candidates,
}) {
  final freshest = <String, RecoveryCopy>{};
  for (final candidate in candidates) {
    if (present.contains(candidate.relativePath)) continue;
    final held = freshest[candidate.relativePath];
    if (held == null || _beats(candidate, held)) {
      freshest[candidate.relativePath] = candidate;
    }
  }
  return freshest.values.toList()
    ..sort((a, b) => a.relativePath.compareTo(b.relativePath));
}

/// Whether [candidate] replaces [held] as the copy of the same file.
bool _beats(RecoveryCopy candidate, RecoveryCopy held) {
  if (candidate.fromCompleteRoot != held.fromCompleteRoot) {
    return candidate.fromCompleteRoot;
  }
  return candidate.modified.isAfter(held.modified);
}

/// The database path a `-wal`/`-shm` sidecar belongs to, or null when
/// [relativePath] is not a sidecar.
String? _sidecarParent(String relativePath) {
  for (final suffix in _sidecarSuffixes) {
    if (relativePath.endsWith(suffix)) {
      return relativePath.substring(0, relativePath.length - suffix.length);
    }
  }
  return null;
}

List<Directory> _directoriesIn(Directory dir) {
  try {
    return dir.listSync().whereType<Directory>().toList();
  } on FileSystemException {
    return const [];
  }
}

List<File> _filesIn(Directory dir) {
  try {
    return dir.listSync().whereType<File>().toList();
  } on FileSystemException {
    return const [];
  }
}

/// Collects the recoverable files of [root] as `relative path -> file`.
Map<String, File> supportFilesOf(Directory root) {
  final found = <String, File>{};
  for (final name in looseSupportFiles) {
    final file = File(p.join(root.path, name));
    if (file.existsSync()) found[name] = file;
  }
  final folder = Directory(p.join(root.path, databaseFolder));
  if (!folder.existsSync()) return found;
  for (final file in _filesIn(folder)) {
    if (p.extension(file.path).toLowerCase() != '.db') continue;
    final relative = p.join(databaseFolder, p.basename(file.path));
    found[relative] = file;
    // An uncleanly closed database has `-wal`/`-shm` sidecars next to it;
    // they ride along with the database itself.
    for (final suffix in _sidecarSuffixes) {
      final sidecar = File('${file.path}$suffix');
      if (sidecar.existsSync()) found['$relative$suffix'] = sidecar;
    }
  }
  return found;
}

/// On Windows the support directory is `<RoamingAppData>\<CompanyName>\<ProductName>`,
/// and both names are read from the exe's version info, so changing them in
/// `windows/runner/Runner.rc` moves the data set and the app starts empty.
///
/// Copies every file the live directory is missing from a sibling directory
/// that still holds it, before any database is opened. Nothing is ever
/// overwritten or deleted, so this is a no-op while the layout is unchanged.
/// Returns the relative paths that were copied.
Future<List<String>> recoverSupportFiles({
  required Directory currentRoot,
  Directory? scanRoot,
}) async {
  final root = scanRoot ?? currentRoot.parent.parent;
  if (!root.existsSync()) return const [];

  final present = supportFilesOf(currentRoot).keys.toSet();
  final coreFiles = <String>{
    ...looseSupportFiles,
    p.join(databaseFolder, 'subs.db'),
    p.join(databaseFolder, 'settings.db'),
    p.join(databaseFolder, 'transactions.db'),
    p.join(databaseFolder, 'brands.db'),
  };
  if (present.containsAll(coreFiles)) return const [];

  final candidates = <RecoveryCopy>[];
  final bases = [root, ..._directoriesIn(root)];
  final orphans = [
    for (final base in bases)
      for (final productName in knownProductNames)
        Directory(p.join(base.path, productName)),
  ];
  for (final orphan in orphans) {
    if (!orphan.existsSync()) continue;
    if (p.equals(orphan.path, currentRoot.path)) continue;
    final files = supportFilesOf(orphan);
    // A directory that still holds the subscriptions database is a complete
    // data set, not a fragment; its copies are preferred.
    final complete = files.containsKey(p.join(databaseFolder, 'subs.db'));
    for (final entry in files.entries) {
      candidates.add(
        RecoveryCopy(
          relativePath: entry.key,
          sourcePath: entry.value.path,
          modified: entry.value.lastModifiedSync(),
          fromCompleteRoot: complete,
        ),
      );
    }
  }

  final plan = _paired(
    selectRecoveryCopies(present: present, candidates: candidates),
  );
  final recovered = <String>[];
  for (final copy in plan) {
    final target = File(p.join(currentRoot.path, copy.relativePath));
    final tmp = File('${target.path}.recover.tmp');
    try {
      target.parent.createSync(recursive: true);
      // Copy-then-rename, so a failure halfway through never leaves a
      // half-written file under the real name.
      await File(copy.sourcePath).copy(tmp.path);
      await tmp.rename(target.path);
    } catch (_) {
      // One locked or unreadable file must not abort startup: drop the
      // partial copy and let the remaining files through.
      if (tmp.existsSync()) {
        try {
          tmp.deleteSync();
        } catch (_) {
          // Best effort; a leftover temp file is harmless.
        }
      }
      continue;
    }
    recovered.add(copy.relativePath);
  }
  return recovered;
}

/// Drops sidecars whose database was picked from another directory: a
/// sidecar has to stay with the copy it belongs to, or SQLite would replay
/// pages of a foreign database into the recovered one.
List<RecoveryCopy> _paired(List<RecoveryCopy> plan) {
  final byPath = {
    for (final copy in plan) copy.relativePath: copy,
  };
  final kept = <RecoveryCopy>[];
  for (final copy in plan) {
    final dbPath = _sidecarParent(copy.relativePath);
    if (dbPath == null) {
      kept.add(copy);
      continue;
    }
    final db = byPath[dbPath];
    if (db != null &&
        p.equals(p.dirname(db.sourcePath), p.dirname(copy.sourcePath))) {
      kept.add(copy);
    }
  }
  return kept;
}
