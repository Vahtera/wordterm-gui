import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wordterm_gui/core/interchange/copy_project.dart';
import 'package:wordterm_gui/core/interchange/epub_export.dart';
import 'package:wordterm_gui/core/interchange/epub_import.dart';
import 'package:wordterm_gui/core/interchange/import_writer.dart';
import 'package:wordterm_gui/core/interchange/markdown.dart';
import 'package:wordterm_gui/core/interchange/zip.dart';
import 'package:wordterm_gui/core/project.dart';
import 'package:wordterm_gui/core/model.dart';
import 'package:wordterm_gui/core/store.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('wt-ix'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('Markdown file names', () {
    expect(fileName('Story Catalogue (v14)'), 'Story_Catalogue_v14');
    expect(fileName('1. Major Works & Long-Form Narratives'), '1.Major_Works_Long-Form_Narratives');
    expect(fileName('Hello me, it’s me again'), 'Hello_me_its_me_again');
    expect(fileName('Loose Collection (*Snippets.txt*)'), 'Loose_Collection_Snippets.txt');
    expect(fileName('!!!'), 'Untitled');
  });

  test('Markdown structure, fences and citations', () {
    final r = parseMarkdown(
        'before\n# P\nintro\n\n---\n\n## C\n### S [1]\nx [4, 6]\n```\n# no\n```\n#### deeper\n', 'f',
        stripCitations: true).single;
    expect(r.root.children.map((c) => c.title), ['Introduction', 'C']);
    expect(r.root.children[1].children.single.text, 'x\n```\n# no\n```\n#### deeper');
    expect(r.warnings, hasLength(1));
    expect(() => parseMarkdown('no headings', 'f'), throwsException);
  });

  test('ePub round trip', () {
    final p = Project.create('${tmp.path}/Novel', 'Novel', 'Anna & Co', '');
    p.writeScene(const SceneRef('Chapter1', 'Scene1'),
        'He said <no> & left.\n\n***\n\nIt was *very* **late**, 2 * 3 * 4.\n');
    final sub = p.addChapter('Chapter1', -1, 'What? Now');
    p.addScene(sub, -1, 'Why?');
    p.addChapter('', -1, 'Empty');

    final book = exportEpub(p, language: 'en');
    expect(latin1.decode(book.sublist(30, 58)), 'mimetypeapplication/epub+zip');
    final m = readEpub(book);
    expect(m.warnings, isEmpty);
    final rep = writeImport(m, tmp.path, 'Again');
    final got = Project.load(rep.dir);
    expect(got.meta.author, 'Anna & Co');
    expect(exportMarkdown(got).replaceFirst('# Again #', '# Novel #'), exportMarkdown(p));
    expect(() => writeImport(m, tmp.path, 'Again'), throwsException);
    expect(exportEpub(p, chapterPath: sub), isNotEmpty);
  });

  test('ePub author falls back when the project has none', () {
    final p = Project.create('${tmp.path}/N', 'N', '', '');
    expect(readEpub(exportEpub(p, fallbackAuthor: 'Anna')).author, 'Anna');
  });

  test('EPUB 2 from another program', () {
    final files = {
      'META-INF/container.xml':
          '<container><rootfiles><rootfile full-path="O/b.opf"/></rootfiles></container>',
      'O/b.opf': '<package><metadata><dc:title>Book</dc:title><dc:creator>Me</dc:creator></metadata>'
          '<manifest><item id="n" href="t.ncx" media-type="application/x-dtbncx+xml"/>'
          '<item id="a" href="a.html"/><item id="b" href="b%20b.html"/><item id="c" href="c.html"/>'
          '</manifest><spine toc="n"><itemref idref="a"/><itemref idref="b"/><itemref idref="c"/>'
          '</spine></package>',
      'O/t.ncx': '<ncx><navMap>'
          '<navPoint><navLabel><text>One</text></navLabel><content src="b%20b.html"/></navPoint>'
          '<navPoint><navLabel><text>Two</text></navLabel><content src="c.html#two"/></navPoint>'
          '</navMap></ncx>',
      'O/a.html': '<html><body><h1>Book</h1></body></html>',
      'O/b b.html': '<html><head><style>p{}</style></head><body><h2>One</h2>'
          '<p>Hello&nbsp;<em>there</em>,<br/>friend.</p><hr/></body></html>',
      'O/c.html': '<html><body><p>still one</p><h2 id="two">Two</h2><p>last</p></body></html>',
    };
    final m = readEpub(writeZip([for (final e in files.entries) (e.key, utf8.encode(e.value), true)]));
    expect(m.root.title, 'Book');
    expect(m.author, 'Me');
    final one = m.root.children[0], two = m.root.children[1];
    expect(one.children.single.text, 'Hello\u00a0there,\nfriend.\n* * *\nstill one');
    expect(two.children.single.text, 'last');
    expect(m.warnings, hasLength(1));
  });

  test('copy an imported project to another place', () async {
    final m = parseMarkdown('# P\n## C\n### S\ntext\n', 'p').single;
    final rep = writeImport(m, tmp.path, 'P');
    final to = Directory('${tmp.path}/copy')..createSync();
    await copyProject(rep.dir, DirStore(to.path));
    expect(Project.load(to.path).meta.name, 'P');
  });
}
