import '../errors.dart';
import '../model.dart';
import '../project.dart';
import 'tree.dart';

/// Markdown import and export. Port of Wordterm's internal/importer/mdimport
/// and internal/project/export.go.
///
/// `#` is the project, `##` a chapter, `###` a scene.

final _heading = RegExp(r'^ {0,3}(#{1,6})[ \t]+(.+?)[ \t]*$');
final _closing = RegExp(r'[ \t]+#+[ \t]*$');
final _numPrefix = RegExp(r'^(\d+(?:\.\d+)*\.)[ \t]+');
final _rule = RegExp(r'^(?:-{3,}|\*{3,}|_{3,})$');
final _citation = RegExp(r'[ \t]*\[\d+(?:(?:,[ \t]*|[ \t]*[-–][ \t]*)\d+)*\]');
final _letterOrDigit = RegExp(r'^[\p{L}\p{Nd}._-]$', unicode: true);
const _dropped = '*`\'"’‘“”';

bool hasCitations(String text) => _citation.hasMatch(text);

/// A heading as a name that is safe on common file systems.
String fileName(String title) {
  final t = title.trim().replaceFirstMapped(_numPrefix, (m) => m[1]!);
  final b = StringBuffer();
  var pending = false;
  for (final r in t.runes) {
    final c = String.fromCharCode(r);
    if (_dropped.contains(c)) continue;
    if (_letterOrDigit.hasMatch(c)) {
      if (pending && b.isNotEmpty) b.write('_');
      pending = false;
      b.write(c);
    } else {
      pending = true;
    }
  }
  final ends = RegExp(r'^[_.-]+|[_.-]+$');
  var name = b.toString().replaceAll(ends, '');
  if (name.runes.length > 100) {
    name = String.fromCharCodes(name.runes.take(100)).replaceAll(ends, '');
  }
  return name.isEmpty ? 'Untitled' : name;
}

String _unique(String name, Set<String> used) {
  var cand = name;
  for (var i = 2; used.contains(cand.toLowerCase()); i++) {
    final suffix = '_$i';
    final room = 100 - suffix.length;
    cand = (name.runes.length > room ? String.fromCharCodes(name.runes.take(room)) : name) + suffix;
  }
  used.add(cand.toLowerCase());
  return cand;
}

String _body(List<String> lines, bool strip) {
  var text = lines.join('\n');
  if (strip) text = text.replaceAll(_citation, '');
  final ls = text.split('\n');
  while (ls.isNotEmpty && (ls.last.trim().isEmpty || _rule.hasMatch(ls.last.trim()))) {
    ls.removeLast();
  }
  while (ls.isNotEmpty && ls.first.trim().isEmpty) {
    ls.removeAt(0);
  }
  return ls.join('\n');
}

/// One manuscript per `#` heading. [fallback] names the project when `##` or
/// `###` come before any `#`.
List<Manuscript> parseMarkdown(String source, String fallback, {bool stripCitations = false}) {
  var text = source.replaceAll('\r\n', '\n');
  if (text.startsWith('\uFEFF')) text = text.substring(1);

  // Split at headings of level 1-3, outside code fences.
  final sections = <({int level, String title, List<String> lines})>[
    (level: 0, title: '', lines: [])
  ];
  String? fence;
  for (final line in text.split('\n')) {
    final trimmed = line.replaceFirst(RegExp(r'^ +'), '');
    if (line.length - trimmed.length <= 3 &&
        (trimmed.startsWith('```') || trimmed.startsWith('~~~'))) {
      if (fence == null) {
        fence = trimmed.substring(0, 3);
      } else if (trimmed.startsWith(fence)) {
        fence = null;
      }
    } else if (fence == null) {
      final m = _heading.firstMatch(line);
      if (m != null && m[1]!.length <= 3) {
        sections.add((level: m[1]!.length, title: m[2]!.replaceAll(_closing, '').trim(), lines: []));
        continue;
      }
    }
    sections.last.lines.add(line);
  }

  final results = <Manuscript>[];
  Manuscript? res;
  TreeNode? chapter;
  var chapterNames = <String>{}, sceneNames = <String>{};

  void newResult(String title) {
    res = Manuscript(TreeNode(fileName(title), folder: true), keepLayout: true);
    results.add(res!);
    chapter = null;
    chapterNames = {};
  }

  void newChapter(String title, String body) {
    chapter = TreeNode(_unique(fileName(title), chapterNames), folder: true);
    sceneNames = {};
    if (body.isNotEmpty) {
      chapter!.children.add(TreeNode(_unique('contents', sceneNames), text: body));
    }
    res!.root.children.add(chapter!);
  }

  void needResult(String level) {
    if (res != null) return;
    newResult(fallback);
    res!.warnings.add('a "$level" heading comes before any "#" heading; '
        'the file name is used as the project name');
  }

  var preface = false;
  for (final s in sections) {
    final body = _body(s.lines, stripCitations);
    switch (s.level) {
      case 0:
        preface = body.isNotEmpty;
      case 1:
        newResult(s.title);
        if (body.isNotEmpty) newChapter('Introduction', body);
      case 2:
        needResult('##');
        newChapter(s.title, body);
      case 3:
        needResult('###');
        if (chapter == null) {
          newChapter('Misc', '');
          res!.warnings.add('a "###" heading comes before any "##" heading; '
              'its scene was put in a chapter called "Misc"');
        }
        chapter!.children.add(TreeNode(_unique(fileName(s.title), sceneNames), text: body));
    }
  }
  if (results.isEmpty) {
    throw const ProjectException('no headings found: expected "#", "##" and "###" headings');
  }
  if (preface) results.first.warnings.add('text before the first heading was not imported');
  return results;
}

/// The whole project, or the chapter at [chapterPath], as one document.
String exportMarkdown(Project p, {String? chapterPath}) {
  final out = StringBuffer();
  void walk(List<Node> kids, String path, int level) {
    final hashes = '#' * level;
    for (final n in kids) {
      out.write('$hashes ${n.name} $hashes\n\n');
      if (n.isChapter) {
        walk(n.kids, joinPath(path, n.name), level + 1);
        continue;
      }
      final text = p.readScene(SceneRef(path, n.file)).trim();
      if (text.isNotEmpty) out.write('$text\n\n');
    }
  }

  var title = p.meta.name;
  var kids = p.meta.chapters;
  if (chapterPath != null) {
    kids = p.meta.kidsOf(chapterPath) ??
        (throw ProjectException('chapter "$chapterPath" not found'));
    title = baseName(chapterPath);
  }
  out.write('# $title #\n\n');
  walk(kids, chapterPath ?? '', 2);
  return out.toString();
}
