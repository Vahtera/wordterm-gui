import 'dart:convert';
import 'dart:typed_data';

import '../errors.dart';
import '../model.dart';
import '../project.dart';
import 'zip.dart';

/// EPUB 3 export. Port of Wordterm's internal/project/epub.go; the markup is
/// the same, so the importers of both apps recognise each other's books.

String _xml(String s) => s
    .replaceAll(RegExp(r'[\x00-\x08\x0B-\x1F\uFFFE\uFFFF]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

final _break = RegExp(r'^(?:(?:\*[ \t]*){3,}|(?:-[ \t]*){3,}|#)$');
final _strong = RegExp(r'\*\*([^*\s](?:[^*]*[^*\s])?)\*\*');
final _em = RegExp(r'\*([^*\s](?:[^*]*[^*\s])?)\*');

String _sceneXhtml(String text) {
  final b = StringBuffer();
  for (var line in text.replaceAll('\r\n', '\n').split('\n')) {
    line = line.trim();
    if (line.isEmpty) continue;
    if (_break.hasMatch(line)) {
      b.write('<p class="break">${_xml(line)}</p>\n');
      continue;
    }
    final s = _xml(line)
        .replaceAllMapped(_strong, (m) => '<strong>${m[1]}</strong>')
        .replaceAllMapped(_em, (m) => '<em>${m[1]}</em>');
    b.write('<p>$s</p>\n');
  }
  return b.toString();
}

class _Toc {
  _Toc(this.name, this.href, this.chapter);
  final String name, href;
  final bool chapter;
  final kids = <_Toc>[];
}

String _page(String lang, String title, String body) => '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="$lang" lang="$lang">
<head>
<title>${_xml(title)}</title>
<link rel="stylesheet" type="text/css" href="style.css"/>
</head>
<body>
$body</body>
</html>
''';

const _css = '''
h1, h2, h3, h4, h5, h6 { text-align: center; }
p { margin: 0; text-indent: 1.4em; }
h1 + p, h2 + p, h3 + p, h4 + p, h5 + p, h6 + p, p.break + p { text-indent: 0; }
p.break { margin: 1em 0; text-align: center; text-indent: 0; }
.title, .author { text-align: center; text-indent: 0; }
''';

void _navList(StringBuffer b, List<_Toc> entries) {
  b.write('<ol>\n');
  for (final e in entries) {
    b.write('<li class="${e.chapter ? 'wt-chapter' : 'wt-scene'}">'
        '<a href="${e.href}">${_xml(e.name)}</a>');
    if (e.kids.isNotEmpty) {
      b.write('\n');
      _navList(b, e.kids);
    }
    b.write('</li>\n');
  }
  b.write('</ol>\n');
}

/// A stable identifier for the same title and author (FNV-1a, shaped as a UUID).
String _uuid(String seed) {
  String hash(int salt) {
    var h = 0x811c9dc5 ^ salt;
    for (final byte in utf8.encode(seed)) {
      h = ((h ^ byte) * 0x01000193) & 0xFFFFFFFF;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  final x = '${hash(1)}${hash(2)}${hash(3)}${hash(4)}';
  return 'urn:uuid:${x.substring(0, 8)}-${x.substring(8, 12)}-8${x.substring(13, 16)}'
      '-8${x.substring(17, 20)}-${x.substring(20)}';
}

/// The whole project, or the chapter at [chapterPath], as a book. [language]
/// is a tag such as "en" or "fi" ('' = undetermined). [fallbackAuthor] is used
/// when the project names no author.
Uint8List exportEpub(Project p, {String? chapterPath, String language = '', String fallbackAuthor = ''}) {
  var title = p.meta.name;
  var nodes = p.meta.chapters;
  var parent = '';
  if (chapterPath != null) {
    final (up, i) = p.meta.indexOf(SceneRef(chapterPath));
    if (i < 0) throw ProjectException('chapter "$chapterPath" not found');
    nodes = [p.meta.kidsOf(up)![i]];
    title = nodes.first.name;
    parent = up;
  }
  if (nodes.isEmpty) {
    throw const ProjectException('nothing to export: the project has no chapters');
  }
  final lang = _xml(language.isEmpty ? 'und' : language);
  final author = p.meta.author.trim().isEmpty ? fallbackAuthor.trim() : p.meta.author.trim();

  var section = 0;
  _Toc write(StringBuffer out, String file, Node n, String path, int level) {
    final id = 's${++section}';
    final entry = _Toc(n.name, '$file#$id', n.isChapter);
    final h = level > 6 ? 6 : level;
    out.write('<section class="${n.isChapter ? 'chapter' : 'scene'}" id="$id">\n'
        '<h$h>${_xml(n.name)}</h$h>\n');
    if (n.isChapter) {
      for (final k in n.kids) {
        entry.kids.add(write(out, file, k, joinPath(path, n.name), level + 1));
      }
    } else {
      out.write(_sceneXhtml(p.readScene(SceneRef(path, n.file))));
    }
    out.write('</section>\n');
    return entry;
  }

  final toc = <_Toc>[];
  final pages = <(String, String)>[];
  final manifest = StringBuffer();
  final spine = StringBuffer('<itemref idref="title"/>\n');
  for (var i = 0; i < nodes.length; i++) {
    final file = 'chapter${'${i + 1}'.padLeft(3, '0')}.xhtml';
    final out = StringBuffer();
    toc.add(write(out, file, nodes[i], parent, 1));
    pages.add((file, _page(lang, nodes[i].name, out.toString())));
    manifest.write('<item id="c${i + 1}" href="$file" media-type="application/xhtml+xml"/>\n');
    spine.write('<itemref idref="c${i + 1}"/>\n');
  }

  final nav = StringBuffer('<nav epub:type="toc" id="toc">\n<h1>Contents</h1>\n');
  _navList(nav, toc);
  nav.write('</nav>\n');

  var order = 0;
  final ncx = StringBuffer();
  void points(List<_Toc> entries) {
    for (final e in entries) {
      order++;
      ncx.write('<navPoint id="n$order" playOrder="$order"><navLabel><text>${_xml(e.name)}'
          '</text></navLabel><content src="${e.href}"/>\n');
      points(e.kids);
      ncx.write('</navPoint>\n');
    }
  }

  points(toc);

  final uid = _uuid('wordterm\x00$title\x00$author');
  final modified = '${DateTime.now().toUtc().toIso8601String().substring(0, 19)}Z';
  final creator = author.isEmpty ? '' : '<dc:creator>${_xml(author)}</dc:creator>\n';
  final titlePage = '<h1 class="title">${_xml(title)}</h1>\n'
      '${author.isEmpty ? '' : '<p class="author">${_xml(author)}</p>\n'}';

  final files = <(String, String)>[
    ('META-INF/container.xml', '''
<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>
'''),
    ('OEBPS/content.opf', '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
<dc:identifier id="uid">$uid</dc:identifier>
<dc:title>${_xml(title)}</dc:title>
<dc:language>$lang</dc:language>
$creator<meta property="dcterms:modified">$modified</meta>
<meta name="generator" content="Wordterm"/>
</metadata>
<manifest>
<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
<item id="css" href="style.css" media-type="text/css"/>
<item id="title" href="title.xhtml" media-type="application/xhtml+xml"/>
$manifest</manifest>
<spine toc="ncx">
$spine</spine>
</package>
'''),
    ('OEBPS/nav.xhtml', _page(lang, title, nav.toString())),
    ('OEBPS/toc.ncx', '''
<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
<head><meta name="dtb:uid" content="$uid"/></head>
<docTitle><text>${_xml(title)}</text></docTitle>
<navMap>
$ncx</navMap>
</ncx>
'''),
    ('OEBPS/style.css', _css),
    ('OEBPS/title.xhtml', _page(lang, title, titlePage)),
    for (final (file, content) in pages) ('OEBPS/$file', content),
  ];

  return writeZip([
    // "mimetype" must come first and uncompressed.
    ('mimetype', ascii.encode('application/epub+zip'), false),
    for (final (name, content) in files) (name, utf8.encode(content), true),
  ]);
}
