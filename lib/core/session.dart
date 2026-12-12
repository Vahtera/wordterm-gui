import 'dart:io';
import 'dart:typed_data';

import 'errors.dart';
import 'fs_util.dart';
import 'project.dart';
import 'store.dart';

/// What the session knows about one entry of the original: content (null for
/// directories) and the store's fingerprint for it, if the store has one.
class _Entry {
  const _Entry(this.bytes, this.fp);
  final Uint8List? bytes;
  final String? fp;
}

typedef _Tree = Map<String, _Entry>; // file -> entry, directory + "/" -> entry(null)

bool _sameTree(_Tree a, _Tree b) {
  if (a.length != b.length) return false;
  for (final e in a.entries) {
    final o = b[e.key];
    if (o == null || !bytesEqual(e.value.bytes, o.bytes)) return false;
  }
  return true;
}

/// One editing session: a local working copy of a project. All edits (scene
/// text and structure) happen on [root]; [save] syncs them back to the
/// original through the [ProjectStore]. Port of Wordterm's storage.Session.
class Session {
  Session._(this._store, this.dir, this._baseline);

  ProjectStore? _store;

  /// Session directory under the temp dir.
  final String dir;

  /// The original as we last saw it.
  _Tree _baseline;

  String get root => '$dir${Platform.pathSeparator}project';

  /// The original project's store (null for a new project not saved yet).
  ProjectStore? get store => _store;

  // ------------------------------------------------------------ open

  static Directory _newSessionDir(String tempBase) {
    Directory(tempBase).createSync(recursive: true);
    return Directory(tempBase).createTempSync('session-');
  }

  /// Reads the original. Files whose fingerprint equals the one in [reuse] are
  /// not downloaded again (WebDAV stores report ETags); everything else is read,
  /// a few at a time so slow network stores stay reasonably quick.
  static Future<_Tree> _readStore(ProjectStore s, {_Tree? reuse}) async {
    final out = <String, _Entry>{};
    final toRead = <StoreEntry>[];
    for (final e in await s.list()) {
      if (e.isDir) {
        out['${e.path}/'] = const _Entry(null, null);
        continue;
      }
      if (isTempName(e.path.split('/').last)) continue;
      final old = reuse?[e.path];
      if (e.fingerprint != null && old != null && old.fp == e.fingerprint && old.bytes != null) {
        out[e.path] = old;
      } else {
        toRead.add(e);
      }
    }
    const parallel = 6;
    for (var i = 0; i < toRead.length; i += parallel) {
      final chunk = toRead.skip(i).take(parallel).toList();
      final data = await Future.wait(chunk.map((e) => s.read(e.path)));
      for (var j = 0; j < chunk.length; j++) {
        out[chunk[j].path] = _Entry(data[j], chunk[j].fingerprint);
      }
    }
    return out;
  }

  static void _materialize(_Tree tree, String root) {
    Directory(root).createSync(recursive: true);
    for (final e in tree.entries) {
      final bytes = e.value.bytes;
      if (bytes == null) {
        Directory(nativePath(root, e.key.substring(0, e.key.length - 1)))
            .createSync(recursive: true);
      } else {
        final f = File(nativePath(root, e.key));
        f.parent.createSync(recursive: true);
        f.writeAsBytesSync(bytes);
      }
    }
  }

  /// Copies the project in [store] into a fresh working copy under [tempBase].
  static Future<Session> open(ProjectStore store, {required String tempBase}) async {
    final d = _newSessionDir(tempBase);
    try {
      final tree = await _readStore(store);
      final s = Session._(store, d.path, tree);
      _materialize(tree, s.root);
      return s;
    } catch (_) {
      try {
        d.deleteSync(recursive: true);
      } catch (_) {}
      rethrow;
    }
  }

  /// A brand-new project with no original yet; call [saveAs] to give it one.
  static Session createNew(
    String name,
    String author,
    String authorInfo, {
    required String tempBase,
  }) {
    final d = _newSessionDir(tempBase);
    final s = Session._(null, d.path, {});
    try {
      Project.create(s.root, name, author, authorInfo);
      return s;
    } catch (_) {
      try {
        d.deleteSync(recursive: true);
      } catch (_) {}
      rethrow;
    }
  }

  Project loadProject() => Project.load(root);

  // ------------------------------------------------------------ state

  /// True if the working copy differs from the original as last synced.
  bool hasChanges() {
    final work = readTreeSync(root);
    if (work.length != _baseline.length) return true;
    for (final e in work.entries) {
      final o = _baseline[e.key];
      if (o == null || !bytesEqual(e.value, o.bytes)) return true;
    }
    return false;
  }

  // ------------------------------------------------------------ save

  /// Writes the working copy into the original. Refuses with
  /// [OriginalChangedException] if the original was modified outside this app;
  /// use [forceSave] after the user confirms. A failed save leaves the working
  /// copy untouched.
  Future<void> save() async {
    final s = _requireStore();
    final cur = await _readStore(s, reuse: _baseline);
    if (!_sameTree(cur, _baseline)) throw const OriginalChangedException();
    await _sync(s, cur);
  }

  Future<void> forceSave() async {
    final s = _requireStore();
    await _sync(s, await _readStore(s, reuse: _baseline));
  }

  /// Saves a new project (or a copy) into an empty location and makes it the
  /// session's original.
  Future<void> saveAs(ProjectStore target) async {
    final cur = await _readStore(target);
    if (cur.isNotEmpty) {
      throw ProjectException('${target.description} is not empty; not overwriting');
    }
    await _sync(target, cur);
    _store = target;
  }

  ProjectStore _requireStore() {
    final s = _store;
    if (s == null) throw const ProjectException('this project has not been saved yet');
    return s;
  }

  /// Makes [s] match the working copy. New/changed files are written first;
  /// afterwards stale .txt files and the directories left empty are removed.
  /// Other files that happen to live in the original are never deleted.
  Future<void> _sync(ProjectStore s, _Tree cur) async {
    if (!Directory(root).existsSync()) {
      throw const ProjectException('The working copy is gone (the project was closed).');
    }
    final work = listTreeSync(root);
    for (final d in work.dirs..sort((a, b) => a.length.compareTo(b.length))) {
      if (!cur.containsKey('$d/')) await s.mkdir(d);
    }
    for (final f in work.files) {
      final data = File(nativePath(root, f)).readAsBytesSync();
      if (bytesEqual(cur[f]?.bytes, data)) continue;
      try {
        await s.write(f, data);
      } catch (e) {
        throw ProjectException('saving $f: $e');
      }
    }
    final keep = work.files.toSet();
    for (final f in cur.keys) {
      if (!f.endsWith('/') && f.endsWith('.txt') && !keep.contains(f)) {
        await s.delete(f);
      }
    }
    final want = work.dirs.map((d) => '$d/').toSet();
    final stale = [for (final k in cur.keys) if (k.endsWith('/') && !want.contains(k)) k]
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final d in stale) {
      try {
        await s.delete(d.substring(0, d.length - 1)); // fails harmlessly if not empty
      } catch (_) {}
    }
    _baseline = await _readStore(s, reuse: cur);
  }

  /// Throws away the working copy's changes and re-reads the original.
  /// The old working copy is only removed once the new one is in place.
  Future<void> reload() async {
    final s = _requireStore();
    final tree = await _readStore(s);
    final fresh = '$root.new', old = '$root.old';
    for (final p in [fresh, old]) {
      if (Directory(p).existsSync()) Directory(p).deleteSync(recursive: true);
    }
    try {
      _materialize(tree, fresh);
      Directory(root).renameSync(old);
      try {
        Directory(fresh).renameSync(root);
      } catch (_) {
        Directory(old).renameSync(root);
        rethrow;
      }
    } catch (_) {
      if (Directory(fresh).existsSync()) Directory(fresh).deleteSync(recursive: true);
      rethrow;
    }
    Directory(old).deleteSync(recursive: true);
    _baseline = tree;
  }

  /// Deletes the working copy. Call it only when it is no longer needed.
  void close() {
    final d = Directory(dir);
    if (d.existsSync()) d.deleteSync(recursive: true);
  }
}
