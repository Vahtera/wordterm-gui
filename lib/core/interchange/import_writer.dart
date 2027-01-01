import 'dart:convert';
import 'dart:io';

import '../errors.dart';
import '../fs_util.dart';
import '../model.dart';
import '../names.dart';
import '../project.dart';
import 'tree.dart';

/// Turns a [Manuscript] into a new project. Port of Wordterm's
/// internal/importer/write.go.

class ImportReport {
  ImportReport(this.dir, this.chapters, this.scenes, this.words, this.warnings);
  final String dir; // '' for a preview
  final int chapters, scenes, words;
  final List<String> warnings;
}

String _truncate(String s, int n) =>
    s.runes.length <= n ? s : String.fromCharCodes(s.runes.take(n));

/// A title as a name usable for a new project on Linux, Windows and macOS.
String projectName(String title) {
  var name = title
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ')
      .replaceAll(RegExp(r'[/\\:]'), '-')
      .replaceAll(RegExp(r'["<>|?*]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  name = _truncate(name, 100).replaceAll(RegExp(r'[ .]+$'), '');
  if (name.isEmpty) return 'Imported';
  if (nameProblem(name) != null) {
    name = '${name}_'; // e.g. a reserved Windows name such as "Aux"
    if (nameProblem(name) != null) return 'Imported';
  }
  return name;
}

String _unique(String name, Set<String> used) {
  var cand = name;
  for (var i = 2; used.contains(cand.toLowerCase()); i++) {
    final suffix = ' $i';
    cand = _truncate(name, 100 - suffix.length).replaceAll(RegExp(r'[ .]+$'), '') + suffix;
  }
  used.add(cand.toLowerCase());
  return cand;
}

String _cleanTitle(String s, String fallback) {
  final t = _truncate(
          s
              .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ')
              .replaceAll('/', '-')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim(),
          100)
      .trim();
  return t.isEmpty ? fallback : t;
}

/// Tidies scene text. With [keepLayout] blank lines stay; otherwise they are
/// dropped and paragraphs are separated by one blank line.
String _format(String text, bool keepLayout) {
  var lines = [
    for (final l in text.replaceAll('\r\n', '\n').split('\n'))
      l.replaceAll(RegExp(r'[ \t]+$'), '')
  ];
  if (!keepLayout) lines = [for (final l in lines) if (l.isNotEmpty) l];
  final out = lines.join(keepLayout ? '\n' : '\n\n').replaceAll(RegExp(r'^\n+|\n+$'), '');
  return out.isEmpty ? '' : '$out\n';
}

/// The names already used inside one chapter.
class _Taken {
  final chapters = <String>{}, folders = <String>{}, files = <String>{};
}

class _Builder {
  _Builder(this.root, this.keepLayout);
  final String? root; // null when previewing
  final bool keepLayout;
  final warnings = <String>[];
  SceneRef? first;
  var chapters = 0, scenes = 0, words = 0;

  Node _chapter(String title, String fallback, _Taken used) {
    final name = _unique(_cleanTitle(title, fallback), used.chapters);
    final folder = _unique(folderNameFor(name), used.folders);
    return Node.chapter(name)..dir = folder == name ? '' : folder;
  }

  void _fill(Node ch, List<TreeNode> kids, String path, String dir) {
    if (root != null) Directory(nativePath(root!, dir)).createSync(recursive: true);
    chapters++;
    _addKids(ch, kids, path, dir, _Taken());
  }

  void _addKids(Node ch, List<TreeNode> kids, String path, String dir, _Taken used) {
    for (final k in kids) {
      final nChapters = ch.kids.where((n) => n.isChapter).length;
      if (k.folder) {
        if (pathDepth(path) >= maxDepth) {
          warnings.add('folder "${k.title}" is nested deeper than $maxDepth levels; '
              'its scenes were moved up into chapter "$path"');
          _addKids(ch, k.children, path, dir, used);
          continue;
        }
        final title = isDefaultTitle(k.title) ? 'Chapter${nChapters + 1}' : k.title;
        final sub = _chapter(title, 'Chapter', used);
        _fill(sub, k.children, joinPath(path, sub.name), joinPath(dir, sub.folder));
        ch.kids.add(sub);
        continue;
      }
      final title = isDefaultTitle(k.title) ? 'Scene${ch.kids.length - nChapters + 1}' : k.title;
      final display = _cleanTitle(title, 'Scene');
      final file = _unique(fileStemFor(display), used.files);
      final text = _format(k.text, keepLayout);
      if (root != null) {
        writeFileAtomic(Project.sceneFile(root!, SceneRef(dir, file)), utf8.encode(text));
      }
      first ??= SceneRef(path, file);
      scenes++;
      words += Project.countWords(text);
      ch.kids.add(Node.scene(display, file));
    }
  }

  /// Scenes are only allowed inside chapters, so each run of loose documents at
  /// the top is gathered into a chapter named after the manuscript.
  List<Node> build(TreeNode top) {
    final rootTitle = top.title.trim().isEmpty ? 'Manuscript' : top.title.trim();
    final out = <Node>[];
    final used = _Taken();
    var loose = <TreeNode>[];
    var runs = 0;

    void add(String title, String fallback, List<TreeNode> kids) {
      final ch = _chapter(title, fallback, used);
      _fill(ch, kids, ch.name, ch.folder);
      out.add(ch);
    }

    void flush() {
      if (loose.isEmpty) return;
      runs++;
      add(runs > 1 ? '$rootTitle $runs' : rootTitle, 'Manuscript', loose);
      loose = [];
    }

    for (final n in top.children) {
      if (!n.folder) {
        loose.add(n);
        continue;
      }
      flush();
      add(isDefaultTitle(n.title) ? 'Chapter${out.length + 1}' : n.title, 'Chapter', n.children);
    }
    flush();
    if (out.isEmpty) throw const ProjectException('nothing to import: the manuscript has no text');
    return out;
  }

  ImportReport report(Manuscript m, String dir) =>
      ImportReport(dir, chapters, scenes, words, [...m.warnings, ...warnings]);
}

/// What [writeImport] would create, without touching the disk.
ImportReport previewImport(Manuscript m) {
  final b = _Builder(null, m.keepLayout)..build(m.root);
  return b.report(m, '');
}

/// Creates the project `parent/name`. Never touches an existing folder, and
/// removes what it created if anything fails.
ImportReport writeImport(Manuscript m, String parent, String name, {String author = ''}) {
  name = projectName(name);
  if (!Directory(parent).existsSync()) {
    throw ProjectException('The folder does not exist: $parent');
  }
  final dir = nativePath(parent, name);
  if (pathExists(dir)) throw ProjectException('$dir already exists; not overwriting');
  Directory(dir).createSync();
  try {
    final b = _Builder(dir, m.keepLayout);
    final chapters = b.build(m.root);
    final meta = Meta(
        name: name,
        author: m.author.isNotEmpty ? m.author : author,
        lastOpened: b.first,
        chapters: chapters)
      ..validate();
    Project(dir, nativePath(dir, '$name.json'), meta).writeMeta();
    Project.load(dir);
    return b.report(m, dir);
  } catch (_) {
    Directory(dir).deleteSync(recursive: true);
    rethrow;
  }
}
