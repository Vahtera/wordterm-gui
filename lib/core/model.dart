import 'errors.dart';
import 'names.dart';

/// Newest project format understood.
///   1: chapters contain scenes only.
///   2: chapters may contain chapters.
///   3: a chapter may have a `dir` (its folder name) different from its name, so the
///      name can contain characters a folder name cannot (like `?`).
/// A project is written in the lowest version that can hold it, so older Wordterm
/// builds keep opening projects that do not use the newer features.
const int formatVersion = 3;

/// How many chapter levels may be nested (Windows paths get long).
const int maxDepth = 5;

/// Identifies a scene, or a chapter when [scene] is empty.
/// [chapter] is the chapter's path: names joined by "/" (e.g. "Part 1/Chapter 2").
/// Names cannot contain "/", so the path is unique and is also the folder path.
/// [scene] is the scene's file stem inside that chapter.
class SceneRef {
  const SceneRef(this.chapter, [this.scene = '']);
  final String chapter;
  final String scene;

  bool get isChapter => scene.isEmpty;

  Map<String, Object?> toJson() => {'chapter': chapter, 'scene': scene};

  @override
  bool operator ==(Object other) =>
      other is SceneRef && other.chapter == chapter && other.scene == scene;
  @override
  int get hashCode => Object.hash(chapter, scene);
  @override
  String toString() => isChapter ? '[$chapter]' : '[$chapter] $scene';
}

/// A chapter (a folder holding [kids]) or a scene (a .txt file).
/// [name] is what the user sees; for a scene, [file] is the file stem in its
/// chapter's folder. They differ only when a move had to avoid a clash
/// (name "Intro", file "Intro_2").
class Node {
  Node.scene(this.name, [String? file])
      : isChapter = false,
        file = file ?? name,
        dir = '',
        kids = [];
  Node.chapter(this.name, [List<Node>? kids])
      : isChapter = true,
        file = '',
        dir = '',
        kids = kids ?? [];

  final bool isChapter;
  String name;
  String file; // scenes only
  String dir; // chapters only: the folder name when it differs from [name], else ''
  List<Node> kids; // chapters only: scenes and sub-chapters, in order

  /// The folder a chapter lives in (inside its parent's folder).
  String get folder => dir.isEmpty ? name : dir;

  Node clone() => isChapter
      ? (Node.chapter(name, [for (final k in kids) k.clone()])..dir = dir)
      : Node.scene(name, file);

  /// Scene: a plain string (name == file) or {"name","file"}.
  /// Chapter: {"name","children":[...]} (version 2 layout).
  Object toJson() {
    if (isChapter) {
      return {
        'name': name,
        if (dir.isNotEmpty && dir != name) 'dir': dir,
        'children': [for (final k in kids) k.toJson()],
      };
    }
    return (file.isEmpty || file == name) ? name : {'name': name, 'file': file};
  }

  /// Version 1 layout of a top-level chapter: {"name","scenes":[...]}.
  Object toJsonV1() =>
      {'name': name, 'scenes': [for (final k in kids) k.toJson()]};

  static Node fromJson(Object? j) {
    if (j is String) return Node.scene(j);
    if (j is! Map) throw const ProjectException('invalid chapter/scene entry');
    final name = j['name'] is String ? j['name'] as String : '';
    final file = j['file'] is String ? j['file'] as String : '';
    if (file.isNotEmpty) return Node.scene(name, file);
    final kids = <Node>[
      for (final key in const ['children', 'scenes']) // v2, then v1
        if (j[key] is List) ...[for (final k in j[key] as List) Node.fromJson(k)],
    ];
    final dir = j['dir'] is String ? j['dir'] as String : '';
    return Node.chapter(name, kids)..dir = dir == name ? '' : dir;
  }
}

// ---- chapter paths ("Part 1/Chapter 2"; "" is the project itself) ----

String joinPath(String parent, String name) =>
    parent.isEmpty ? name : '$parent/$name';

String parentPath(String p) {
  final i = p.lastIndexOf('/');
  return i >= 0 ? p.substring(0, i) : '';
}

String baseName(String p) => p.substring(p.lastIndexOf('/') + 1);

int pathDepth(String p) => p.isEmpty ? 0 : '/'.allMatches(p).length + 1;

/// Rewrites [p] after the chapter at [old] was renamed or moved to [nw].
String rebase(String p, String old, String nw) {
  if (p == old) return nw;
  if (p.startsWith('$old/')) return nw + p.substring(old.length);
  return p;
}

int indexChapter(List<Node> nodes, String name) =>
    nodes.indexWhere((n) => n.isChapter && n.name == name);

int indexScene(List<Node> nodes, String file) =>
    nodes.indexWhere((n) => !n.isChapter && n.file == file);

bool eqFold(String a, String b) => a.toLowerCase() == b.toLowerCase();

/// Number of chapter levels in [n]'s subtree ([n] included).
int height(Node n) {
  var h = 0;
  for (final k in n.kids) {
    if (k.isChapter) h = h < height(k) ? height(k) : h;
  }
  return h + 1;
}

bool _hasNesting(List<Node> chapters) =>
    chapters.any((c) => c.kids.any((k) => k.isChapter));

bool _hasDirs(List<Node> nodes) =>
    nodes.any((n) => n.isChapter && (n.dir.isNotEmpty && n.dir != n.name || _hasDirs(n.kids)));

/// The project metadata (the .json file). [chapters] are the top-level
/// chapters; scenes can only live inside chapters. Unknown top-level keys
/// are kept in [extra] and written back unchanged.
class Meta {
  Meta({
    this.version = formatVersion,
    required this.name,
    this.author = '',
    this.authorInfo = '',
    this.lastOpened,
    List<Node>? chapters,
    Map<String, Object?>? extra,
  })  : chapters = chapters ?? [],
        extra = extra ?? {};

  int version;
  String name;
  String author;
  String authorInfo;
  SceneRef? lastOpened;
  List<Node> chapters;
  Map<String, Object?> extra;

  static const _known = {
    'format_version', 'name', 'author', 'author_info',
    'last_opened_scene', 'chapters',
  };

  factory Meta.fromJson(Object? j) {
    if (j is! Map) throw const ProjectException('project file is not a JSON object');
    String s(String k) => j[k] is String ? j[k] as String : '';
    SceneRef? last;
    final lo = j['last_opened_scene'];
    if (lo is Map) {
      last = SceneRef(
        lo['chapter'] is String ? lo['chapter'] as String : '',
        lo['scene'] is String ? lo['scene'] as String : '',
      );
    }
    return Meta(
      version: j['format_version'] is int ? j['format_version'] as int : 0,
      name: s('name'),
      author: s('author'),
      authorInfo: s('author_info'),
      lastOpened: last,
      chapters: j['chapters'] is List
          ? [for (final c in j['chapters'] as List) Node.fromJson(c)]
          : [],
      extra: {
        for (final e in j.entries)
          if (!_known.contains(e.key)) e.key as String: e.value,
      },
    );
  }

  /// Writes the version 1 layout while nothing is nested, version 2 otherwise
  /// (same rule as Wordterm itself, so the two stay byte-compatible).
  Map<String, Object?> toJson() {
    final dirs = _hasDirs(chapters);
    final nested = dirs || _hasNesting(chapters); // format 3 uses the format 2 layout
    return {
      'format_version': dirs ? 3 : (nested ? 2 : 1),
      'name': name,
      'author': author,
      'author_info': authorInfo,
      if (lastOpened != null) 'last_opened_scene': lastOpened!.toJson(),
      'chapters': [
        for (final c in chapters) nested ? c.toJson() : c.toJsonV1(),
      ],
      ...extra,
    };
  }

  /// Checks names, uniqueness (case-insensitively), nesting depth and version.
  void validate() {
    if (version < 1 || version > formatVersion) {
      throw ProjectException(
          'unsupported project format version $version (supported: 1-$formatVersion)');
    }
    final np = nameProblem(name);
    if (np != null) throw ProjectException('project name: $np');
    _validateKids(chapters, '', true);
  }

  static void _validateKids(List<Node> kids, String path, bool root) {
    final chapters = <String>{}, folders = <String>{}, files = <String>{};
    for (final n in kids) {
      if (n.isChapter) {
        final np = chapterNameProblem(n.name);
        if (np != null) throw ProjectException('chapter: $np');
        final fp = nameProblem(n.folder);
        if (fp != null) throw ProjectException('folder of chapter "${n.name}": $fp');
        final p = joinPath(path, n.name);
        if (pathDepth(p) > maxDepth) {
          throw ProjectException('chapter "$p" is nested deeper than $maxDepth levels');
        }
        if (!chapters.add(n.name.toLowerCase())) {
          throw ProjectException('duplicate chapter "$p"');
        }
        if (!folders.add(n.folder.toLowerCase())) {
          throw ProjectException('two chapters in "$path" use the folder "${n.folder}"');
        }
        _validateKids(n.kids, p, false);
        continue;
      }
      if (root) throw ProjectException('scene "${n.name}" must be inside a chapter');
      final a = displayNameProblem(n.name);
      if (a != null) throw ProjectException('scene in "$path": $a');
      final b = sceneFileProblem(n.file);
      if (b != null) throw ProjectException('scene file in "$path": $b');
      if (!files.add(n.file.toLowerCase())) {
        throw ProjectException('duplicate scene file "${n.file}" in chapter "$path"');
      }
    }
  }

  // ---- looking things up ----

  /// The live child list of the chapter at [path] ("" = top-level chapters),
  /// or null if there is no such chapter. Don't keep it across tree changes.
  List<Node>? kidsOf(String path) {
    var cur = chapters;
    if (path.isEmpty) return cur;
    for (final seg in path.split('/')) {
      final i = indexChapter(cur, seg);
      if (i < 0) return null;
      cur = cur[i].kids;
    }
    return cur;
  }

  bool chapterExists(String path) => kidsOf(path) != null;

  /// The folder path (below the project folder) of the chapter whose names make up
  /// [path], or null if there is no such chapter. "" is the project folder itself.
  String? dirPath(String path) {
    if (path.isEmpty) return '';
    var cur = chapters;
    final out = <String>[];
    for (final seg in path.split('/')) {
      final i = indexChapter(cur, seg);
      if (i < 0) return null;
      out.add(cur[i].folder);
      cur = cur[i].kids;
    }
    return out.join('/');
  }

  /// The chapter holding [ref] and ref's position in it (-1 if missing).
  /// [ref] names a chapter when ref.scene is empty.
  (String parent, int index) indexOf(SceneRef ref) {
    if (ref.isChapter) {
      final parent = parentPath(ref.chapter);
      final k = kidsOf(parent);
      return (parent, k == null ? -1 : indexChapter(k, baseName(ref.chapter)));
    }
    final k = kidsOf(ref.chapter);
    return (ref.chapter, k == null ? -1 : indexScene(k, ref.scene));
  }

  bool hasScene(SceneRef r) => !r.isChapter && indexOf(r).$2 >= 0;

  String sceneName(String chapter, String file) {
    final k = kidsOf(chapter);
    if (k != null) {
      final i = indexScene(k, file);
      if (i >= 0) return k[i].name;
    }
    return file;
  }

  static SceneRef? _firstScene(List<Node> kids, String path) {
    for (final n in kids) {
      if (n.isChapter) {
        final r = _firstScene(n.kids, joinPath(path, n.name));
        if (r != null) return r;
      } else {
        return SceneRef(path, n.file);
      }
    }
    return null;
  }

  /// The last opened scene, or the first scene (depth first) if that no longer
  /// exists. Null when the project has no scenes.
  SceneRef? resolve() {
    final l = lastOpened;
    if (l != null && hasScene(l)) return l;
    return _firstScene(chapters, '');
  }
}
