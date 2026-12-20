import 'dart:convert';
import 'dart:io';

import 'errors.dart';
import 'fs_util.dart';
import 'model.dart';
import 'names.dart';

/// A loaded project rooted at [root] (always the local working copy).
///
/// Every operation changes the filesystem and the metadata together and rolls
/// both back if anything fails; chapter paths are "/"-separated names.
/// Port of Wordterm's internal/project (project.go, ops.go).
class Project {
  Project(this.root, this.metaPath, this.meta);
  final String root;
  final String metaPath;
  Meta meta;

  // ------------------------------------------------------------ loading

  static String _findMeta(String root) {
    final found = [
      for (final e in Directory(root).listSync(followLinks: false))
        if (e is File && e.path.toLowerCase().endsWith('.json')) e.path,
    ];
    if (found.isEmpty) throw const ProjectException('no project .json file found');
    if (found.length > 1) {
      final names = found.map((f) => f.split(Platform.pathSeparator).last).join(', ');
      throw ProjectException('several .json files found ($names); expected exactly one');
    }
    return found.first;
  }

  static bool isProjectDir(String dir) {
    try {
      _findMeta(dir);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// [folder] is the folder path of the chapter holding [kids] (the chapters' folders
  /// can differ from their names).
  static void _verify(String root, List<Node> kids, String folder, List<String> missing) {
    for (final n in kids) {
      if (n.isChapter) {
        final f = joinPath(folder, n.folder);
        if (!Directory(nativePath(root, f)).existsSync()) {
          missing.add('chapter folder missing: $f');
          continue;
        }
        _verify(root, n.kids, f, missing);
      } else if (!File(_sceneAt(root, folder, n.file)).existsSync()) {
        missing.add('scene file missing: $folder/${n.file}.txt');
      }
    }
  }

  /// Reads and validates the project in [root] and checks that every chapter
  /// folder and scene file exists. Nothing is modified.
  static Project load(String root) {
    final path = _findMeta(root);
    final base = path.split(Platform.pathSeparator).last;
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(File(path).readAsBytesSync()));
    } on FormatException catch (e) {
      throw ProjectException('$base: invalid JSON: ${e.message}');
    }
    final meta = Meta.fromJson(json);
    try {
      meta.validate();
    } on ProjectException catch (e) {
      throw ProjectException('$base: ${e.message}');
    }
    final missing = <String>[];
    _verify(root, meta.chapters, '', missing);
    if (missing.isNotEmpty) throw ProjectException(missing.join('\n'));
    return Project(root, path, meta);
  }

  /// Makes a new project in the non-existing directory [dir]: one chapter with
  /// one empty scene.
  static Project create(String dir, String name, String author, String authorInfo) {
    validateName(name);
    if (pathExists(dir)) throw ProjectException('$dir already exists; not overwriting');
    const first = SceneRef('Chapter1', 'Scene1');
    final p = Project(
      dir,
      nativePath(dir, '$name.json'),
      Meta(
        name: name,
        author: author,
        authorInfo: authorInfo,
        lastOpened: first,
        chapters: [Node.chapter(first.chapter, [Node.scene(first.scene)])],
      ),
    );
    try {
      Directory(nativePath(dir, first.chapter)).createSync(recursive: true);
      writeFileAtomic(sceneFile(dir, first), const []);
      p.writeMeta();
    } catch (_) {
      try {
        Directory(dir).deleteSync(recursive: true);
      } catch (_) {}
      rethrow;
    }
    return p;
  }

  /// Atomically writes the metadata file.
  void writeMeta() {
    final text = const JsonEncoder.withIndent('  ').convert(meta.toJson());
    writeFileAtomic(metaPath, utf8.encode('$text\n'));
  }

  // ------------------------------------------------------------ scenes

  static String chapterDir(String root, String path) => nativePath(root, path);

  /// The file of a scene in the chapter *folder* [folder] (path below [root]).
  static String _sceneAt(String root, String folder, String file) =>
      '${nativePath(root, folder)}${Platform.pathSeparator}$file.txt';

  /// For projects whose chapter folders equal the chapter names (tests, simple
  /// cases): the file of [r], taking `r.chapter` as the folder path. Use
  /// [sceneFilePath] on a loaded project.
  static String sceneFile(String root, SceneRef r) => _sceneAt(root, r.chapter, r.scene);

  /// The folder of the chapter at [chapterPath] (names, "/"-separated).
  String _dir(String chapterPath) => meta.dirPath(chapterPath) ?? chapterPath;

  String chapterFolder(String chapterPath) => nativePath(root, _dir(chapterPath));

  /// The file of scene [r] in this project.
  String sceneFilePath(SceneRef r) => _sceneAt(root, _dir(r.chapter), r.scene);

  String readScene(SceneRef r) {
    final bytes = File(sceneFilePath(r)).readAsBytesSync();
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw ProjectException('${r.chapter}/${r.scene}.txt is not valid UTF-8');
    }
  }

  void writeScene(SceneRef r, String text) =>
      writeFileAtomic(sceneFilePath(r), utf8.encode(text));

  /// Remembers the scene to reopen next time.
  void setLastOpened(SceneRef r) {
    if (meta.lastOpened == r) return;
    meta.lastOpened = r;
    writeMeta();
  }

  static final _space = RegExp(
      r'[\t\n\u000B\u000C\r \u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]+');

  /// Whitespace-separated words (same definition as Wordterm).
  static int countWords(String s) =>
      s.split(_space).where((w) => w.isNotEmpty).length;

  /// Word counts for scene [cur], the chapter holding it (sub-chapters
  /// included) and the whole project. Pass [liveText] to use the editor's
  /// unsaved text for [cur].
  ({int scene, int chapter, int total}) counts(SceneRef cur, {String? liveText}) {
    var scene = 0, chapter = 0;
    int walk(List<Node> kids, String path) {
      var sum = 0;
      for (final n in kids) {
        if (n.isChapter) {
          final cp = joinPath(path, n.name);
          final w = walk(n.kids, cp);
          if (cp == cur.chapter) chapter = w;
          sum += w;
          continue;
        }
        final isCur = path == cur.chapter && n.file == cur.scene;
        final c = countWords(isCur && liveText != null
            ? liveText
            : readScene(SceneRef(path, n.file)));
        if (isCur) scene = c;
        sum += c;
      }
      return sum;
    }

    final total = walk(meta.chapters, '');
    return (scene: scene, chapter: chapter, total: total);
  }

  // ------------------------------------------------------------ operations

  void Function() _snapshot() {
    final chapters = [for (final c in meta.chapters) c.clone()];
    final last = meta.lastOpened;
    final name = meta.name;
    return () {
      meta.chapters = chapters;
      meta.lastOpened = last;
      meta.name = name;
    };
  }

  void _chapterNameFree(List<Node> kids, String name, int except) {
    final problem = chapterNameProblem(name);
    if (problem != null) throw ProjectException(problem);
    for (var i = 0; i < kids.length; i++) {
      final k = kids[i];
      if (k.isChapter && i != except && eqFold(k.name, name)) {
        throw ProjectException('chapter "${k.name}" already exists');
      }
    }
  }

  /// Display names stay unique per chapter when adding or renaming (only
  /// moves may create look-alikes).
  void _sceneNameFree(List<Node> kids, String name, int except) {
    final problem = displayNameProblem(name);
    if (problem != null) throw ProjectException(problem);
    for (var i = 0; i < kids.length; i++) {
      final k = kids[i];
      if (!k.isChapter && i != except && eqFold(k.name, name)) {
        throw ProjectException('scene "${k.name}" already exists in this chapter');
      }
    }
  }

  /// A folder name for [base] that no sibling chapter in [kids] uses (and that does
  /// not exist in [parentFolder] on disk), adding _2, _3, ... on a clash. [self] is the
  /// index of the chapter being renamed or moved (or -1).
  String _freeDir(List<Node> kids, String parentFolder, String base, int self) {
    for (var n = 1;; n++) {
      final cand = n == 1 ? base : '${base}_$n';
      var taken = false;
      for (var i = 0; i < kids.length; i++) {
        if (kids[i].isChapter && i != self && eqFold(kids[i].folder, cand)) taken = true;
      }
      if (!taken &&
          pathExists(nativePath(root, joinPath(parentFolder, cand))) &&
          !(self >= 0 && eqFold(kids[self].folder, cand))) {
        taken = true;
      }
      if (!taken) return cand;
    }
  }

  /// A file stem for [base] unused in [chapter], adding _2, _3, ... on a clash.
  /// [self] is the index of the scene being renamed (or -1).
  String _freeFile(String chapter, List<Node> kids, String base, int self) {
    for (var n = 1;; n++) {
      final cand = n == 1 ? base : '${base}_$n';
      var taken = false;
      for (var i = 0; i < kids.length; i++) {
        if (!kids[i].isChapter && i != self && eqFold(kids[i].file, cand)) taken = true;
      }
      if (!taken &&
          pathExists(_sceneAt(root, _dir(chapter), cand)) &&
          !(self >= 0 && eqFold(kids[self].file, cand))) {
        taken = true;
      }
      if (!taken) return cand;
    }
  }

  void renameProject(String name) {
    validateName(name);
    final restore = _snapshot();
    meta.name = name;
    try {
      writeMeta();
    } catch (_) {
      restore();
      rethrow;
    }
  }

  /// Creates a chapter inside [parent] ("" = project level) at [at] (last if
  /// out of range) and returns its path.
  String addChapter(String parent, int at, String name) {
    final kids = meta.kidsOf(parent);
    if (kids == null) throw ProjectException('no chapter "$parent"');
    if (pathDepth(parent) + 1 > maxDepth) {
      throw const ProjectException('chapters can be nested at most $maxDepth levels deep');
    }
    _chapterNameFree(kids, name, -1);
    final path = joinPath(parent, name);
    final parentFolder = _dir(parent);
    final folder = _freeDir(kids, parentFolder, folderNameFor(name), -1);
    final dir = Directory(nativePath(root, joinPath(parentFolder, folder)))..createSync();
    final restore = _snapshot();
    kids.insert(at < 0 || at > kids.length ? kids.length : at,
        Node.chapter(name)..dir = folder == name ? '' : folder);
    try {
      writeMeta();
    } catch (_) {
      restore();
      try {
        dir.deleteSync();
      } catch (_) {}
      rethrow;
    }
    return path;
  }

  /// Creates an empty scene inside [chapter] at [at] (last if out of range).
  SceneRef addScene(String chapter, int at, String name) {
    final kids = meta.kidsOf(chapter);
    if (chapter.isEmpty || kids == null) {
      throw const ProjectException('a scene must be added inside a chapter');
    }
    _sceneNameFree(kids, name, -1);
    final ref = SceneRef(chapter, _freeFile(chapter, kids, fileStemFor(name), -1));
    final path = sceneFilePath(ref);
    writeFileAtomic(path, const []);
    final restore = _snapshot();
    kids.insert(at < 0 || at > kids.length ? kids.length : at, Node.scene(name, ref.scene));
    try {
      writeMeta();
    } catch (_) {
      restore();
      try {
        File(path).deleteSync();
      } catch (_) {}
      rethrow;
    }
    return ref;
  }

  /// Renames a chapter (ref.scene empty) or a scene; returns the new reference.
  /// A chapter's folder (and so every path beneath it) changes with it.
  SceneRef rename(SceneRef ref, String name) =>
      ref.isChapter ? _renameChapter(ref, name) : _renameScene(ref, name);

  SceneRef _renameChapter(SceneRef ref, String name) {
    final (parent, i) = meta.indexOf(ref);
    if (i < 0) throw ProjectException('no chapter "${ref.chapter}"');
    final kids = meta.kidsOf(parent)!;
    final old = kids[i].name;
    if (old == name) return ref;
    _chapterNameFree(kids, name, i);
    final nw = SceneRef(joinPath(parent, name));
    final parentFolder = _dir(parent);
    final oldFolder = kids[i].folder;
    final newFolder = _freeDir(kids, parentFolder, folderNameFor(name), i);
    final from = nativePath(root, joinPath(parentFolder, oldFolder));
    final to = nativePath(root, joinPath(parentFolder, newFolder));
    final renameFolder = newFolder != oldFolder;
    if (renameFolder) {
      if (!eqFold(oldFolder, newFolder) && pathExists(to)) {
        throw ProjectException('$to already exists');
      }
      Directory(from).renameSync(to);
    }
    final restore = _snapshot();
    kids[i].name = name;
    kids[i].dir = newFolder == name ? '' : newFolder;
    final l = meta.lastOpened;
    if (l != null) {
      meta.lastOpened = SceneRef(rebase(l.chapter, ref.chapter, nw.chapter), l.scene);
    }
    try {
      writeMeta();
    } catch (_) {
      restore();
      if (renameFolder) {
        try {
          Directory(to).renameSync(from);
        } catch (_) {}
      }
      rethrow;
    }
    return nw;
  }

  /// Renames the scene; its file is renamed to match (with a _2, _3... suffix
  /// if that stem is taken).
  SceneRef _renameScene(SceneRef old, String name) {
    final kids = meta.kidsOf(old.chapter);
    if (kids == null) throw ProjectException('no chapter "${old.chapter}"');
    final si = indexScene(kids, old.scene);
    if (si < 0) throw ProjectException('no scene "${old.scene}" in "${old.chapter}"');
    if (kids[si].name == name) return old;
    _sceneNameFree(kids, name, si);
    final nw = SceneRef(old.chapter, _freeFile(old.chapter, kids, fileStemFor(name), si));
    if (nw != old) File(sceneFilePath(old)).renameSync(sceneFilePath(nw));
    final restore = _snapshot();
    kids[si] = Node.scene(name, nw.scene);
    if (meta.lastOpened == old) meta.lastOpened = nw;
    try {
      writeMeta();
    } catch (_) {
      restore();
      if (nw != old) {
        try {
          File(sceneFilePath(nw)).renameSync(sceneFilePath(old));
        } catch (_) {}
      }
      rethrow;
    }
    return nw;
  }

  /// Removes a scene, or a chapter that has nothing in it.
  void delete(SceneRef ref) => ref.isChapter ? _deleteChapter(ref) : _deleteScene(ref);

  void _deleteScene(SceneRef ref) {
    final kids = meta.kidsOf(ref.chapter);
    if (kids == null) throw ProjectException('no chapter "${ref.chapter}"');
    final si = indexScene(kids, ref.scene);
    if (si < 0) throw ProjectException('no scene "${ref.scene}" in "${ref.chapter}"');
    final path = sceneFilePath(ref);
    final data = File(path).readAsBytesSync();
    File(path).deleteSync();
    final restore = _snapshot();
    kids.removeAt(si);
    if (meta.lastOpened == ref) meta.lastOpened = null;
    try {
      writeMeta();
    } catch (_) {
      restore();
      try {
        writeFileAtomic(path, data);
      } catch (_) {}
      rethrow;
    }
  }

  void _deleteChapter(SceneRef ref) {
    final (parent, i) = meta.indexOf(ref);
    if (i < 0) throw ProjectException('no chapter "${ref.chapter}"');
    final kids = meta.kidsOf(parent)!;
    if (kids[i].kids.isNotEmpty) {
      throw ProjectException(
          'chapter "${baseName(ref.chapter)}" is not empty: delete its contents first');
    }
    final dir = chapterFolder(ref.chapter);
    Directory(dir).deleteSync(); // fails if the folder holds anything
    final restore = _snapshot();
    kids.removeAt(i);
    try {
      writeMeta();
    } catch (_) {
      restore();
      try {
        Directory(dir).createSync();
      } catch (_) {}
      rethrow;
    }
  }

  /// Puts [ref] at position [dstIndex] inside chapter [dstParent] ("" = project
  /// level, chapters only) and returns its new reference. Within one chapter
  /// only the metadata changes; between chapters the file or folder moves too.
  SceneRef move(SceneRef ref, String dstParent, int dstIndex) {
    final (srcParent, si) = meta.indexOf(ref);
    if (si < 0) throw const ProjectException('item not found');
    final srcKids = meta.kidsOf(srcParent)!;
    final node = srcKids[si].clone();
    final dstKids = meta.kidsOf(dstParent);
    if (dstKids == null) throw ProjectException('no chapter "$dstParent"');
    if (dstParent.isEmpty && !node.isChapter) {
      throw const ProjectException('a scene must be inside a chapter');
    }
    int clamp(int i, int len) => i < 0 ? 0 : (i > len ? len : i);

    if (srcParent == dstParent) {
      // reorder only
      final restore = _snapshot();
      srcKids.removeAt(si);
      srcKids.insert(clamp(dstIndex, srcKids.length), node);
      try {
        writeMeta();
      } catch (_) {
        restore();
        rethrow;
      }
      return ref;
    }

    late SceneRef newRef;
    void Function() undoFs;
    if (node.isChapter) {
      if (dstParent == ref.chapter || dstParent.startsWith('${ref.chapter}/')) {
        throw const ProjectException('a chapter cannot be moved into itself');
      }
      if (pathDepth(dstParent) + height(node) > maxDepth) {
        throw const ProjectException('chapters can be nested at most $maxDepth levels deep');
      }
      _chapterNameFree(dstKids, node.name, -1);
      newRef = SceneRef(joinPath(dstParent, node.name));
      final dstFolder = _dir(dstParent);
      final newFolder = _freeDir(dstKids, dstFolder, node.folder, -1);
      node.dir = newFolder == node.name ? '' : newFolder;
      final from = chapterFolder(ref.chapter);
      final to = nativePath(root, joinPath(dstFolder, newFolder));
      if (pathExists(to)) throw ProjectException('$to already exists');
      Directory(from).renameSync(to);
      undoFs = () => Directory(to).renameSync(from);
    } else {
      // A name clash in the target chapter is allowed: the file gets a suffix
      // (Intro_2.txt) while the scene keeps its name in the metadata.
      node.file = _freeFile(dstParent, dstKids, fileStemFor(node.name), -1);
      newRef = SceneRef(dstParent, node.file);
      final from = sceneFilePath(ref);
      final to = _sceneAt(root, _dir(dstParent), newRef.scene);
      File(from).renameSync(to);
      undoFs = () => File(to).renameSync(from);
    }

    final restore = _snapshot();
    srcKids.removeAt(si);
    final dst = meta.kidsOf(dstParent)!; // look up again: removal may have shifted things
    dst.insert(clamp(dstIndex, dst.length), node);
    final l = meta.lastOpened;
    if (l != null) {
      if (node.isChapter) {
        meta.lastOpened = SceneRef(rebase(l.chapter, ref.chapter, newRef.chapter), l.scene);
      } else if (l == ref) {
        meta.lastOpened = newRef;
      }
    }
    try {
      writeMeta();
    } catch (_) {
      restore();
      try {
        undoFs();
      } catch (_) {}
      rethrow;
    }
    return newRef;
  }

  /// Moves an item one place up ([d] = -1) or down (+1) among its siblings.
  /// A scene at the edge of its chapter hops into the neighbouring chapter
  /// (last place going up, first going down). Throws [NoMoveException] if it can't.
  SceneRef step(SceneRef ref, int d) {
    final (parent, i) = meta.indexOf(ref);
    if (i < 0) throw const ProjectException('item not found');
    final kids = meta.kidsOf(parent)!;
    final j = i + d;
    if (j >= 0 && j < kids.length) return move(ref, parent, j);
    if (ref.isChapter) throw const NoMoveException();
    final gp = parentPath(parent);
    final gkids = meta.kidsOf(gp)!;
    for (var k = indexChapter(gkids, baseName(parent)) + d;
        k >= 0 && k < gkids.length;
        k += d) {
      if (!gkids[k].isChapter) continue;
      final at = d < 0 ? gkids[k].kids.length : 0;
      return move(ref, joinPath(gp, gkids[k].name), at);
    }
    throw const NoMoveException();
  }

  /// Makes the item the last child of the chapter just before it.
  SceneRef indent(SceneRef ref) {
    final (parent, i) = meta.indexOf(ref);
    if (i < 0) throw const ProjectException('item not found');
    final kids = meta.kidsOf(parent)!;
    if (i == 0 || !kids[i - 1].isChapter) throw const NoMoveException();
    return move(ref, joinPath(parent, kids[i - 1].name), kids[i - 1].kids.length);
  }

  /// Moves the item out of its chapter, to just after that chapter.
  SceneRef outdent(SceneRef ref) {
    final container = ref.isChapter ? parentPath(ref.chapter) : ref.chapter;
    if (container.isEmpty) throw const NoMoveException(); // top-level chapter
    final gp = parentPath(container);
    if (gp.isEmpty && !ref.isChapter) throw const NoMoveException(); // scenes can't sit at project level
    final (_, ci) = meta.indexOf(SceneRef(container));
    return move(ref, gp, ci + 1);
  }
}
