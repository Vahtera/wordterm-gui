import 'dart:io';
import 'dart:typed_data';

import 'errors.dart';
import 'fs_util.dart';
import 'project.dart';
import 'store.dart';

/// One editing session: a local working copy of a project. All edits (scene
/// text and structure) happen on [root]; [save] syncs them back to the
/// original through the [ProjectStore]. Port of Wordterm's storage.Session.
class Session {
  Session._(this._store, this.dir, this._baseline);

  ProjectStore? _store;

  /// Session directory under the temp dir.
  final String dir;

  /// The original as we last saw it: file -> bytes, directory + "/" -> null.
  Map<String, Uint8List?> _baseline;

  String get root => '$dir${Platform.pathSeparator}project';

  /// The original project's store (null for a new project not saved yet).
  ProjectStore? get store => _store;

  // ------------------------------------------------------------ open

  static Directory _newSessionDir(String tempBase) {
    Directory(tempBase).createSync(recursive: true);
    return Directory(tempBase).createTempSync('session-');
  }

  static Future<Map<String, Uint8List?>> _readStore(ProjectStore s) async {
    final out = <String, Uint8List?>{};
    for (final e in await s.list()) {
      if (e.isDir) {
        out['${e.path}/'] = null;
      } else if (!isTempName(e.path.split('/').last)) {
        out[e.path] = await s.read(e.path);
      }
    }
    return out;
  }

  static void _materialize(Map<String, Uint8List?> tree, String root) {
    Directory(root).createSync(recursive: true);
    for (final e in tree.entries) {
      if (e.value == null) {
        Directory(nativePath(root, e.key.substring(0, e.key.length - 1)))
            .createSync(recursive: true);
      } else {
        final f = File(nativePath(root, e.key));
        f.parent.createSync(recursive: true);
        f.writeAsBytesSync(e.value!);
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
  bool hasChanges() => !sameTree(readTreeSync(root), _baseline);

  // ------------------------------------------------------------ save

  /// Writes the working copy into the original. Refuses with
  /// [OriginalChangedException] if the original was modified outside this app;
  /// use [forceSave] after the user confirms. A failed save leaves the working
  /// copy untouched.
  Future<void> save() async {
    final s = _requireStore();
    final cur = await _readStore(s);
    if (!sameTree(cur, _baseline)) throw const OriginalChangedException();
    await _sync(s, cur);
  }

  Future<void> forceSave() async {
    final s = _requireStore();
    await _sync(s, await _readStore(s));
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
  Future<void> _sync(ProjectStore s, Map<String, Uint8List?> cur) async {
    final work = listTreeSync(root);
    for (final d in work.dirs..sort((a, b) => a.length.compareTo(b.length))) {
      if (!cur.containsKey('$d/')) await s.mkdir(d);
    }
    for (final f in work.files) {
      final data = File(nativePath(root, f)).readAsBytesSync();
      if (bytesEqual(cur[f], data)) continue;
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
    _baseline = await _readStore(s);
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
