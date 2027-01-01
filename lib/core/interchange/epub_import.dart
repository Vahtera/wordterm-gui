import 'dart:convert';
import 'dart:typed_data';

import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';

import '../errors.dart';
import 'tree.dart';
import 'zip.dart';

/// EPUB 2 / 3 import as plain text. Port of Wordterm's internal/importer/epub.
/// The table of contents decides the structure. Books made by Wordterm say which
/// entry is a chapter or scene and keep italic and bold as *word* and **word**.

class _Entry {
  String title = '', file = '', frag = '';
  bool chapter = false, scene = false, placed = false;
  final kids = <_Entry>[];
  final text = <String>[];
}

String _local(String name) => name.substring(name.indexOf(':') + 1);

String? _attr(XmlStartElementEvent e, String name) {
  for (final a in e.attributes) {
    if (_local(a.name) == name) return a.value;
  }
  return null;
}

String _words(String s) => s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');

List<XmlEvent> _events(ZipReader zip, String name) {
  var text = utf8.decode(zip.read(name), allowMalformed: true);
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  try {
    return parseEvents(text, entityMapping: const XmlDefaultEntityMapping.html5()).toList();
  } on XmlException catch (e) {
    throw ProjectException('$name: ${e.message}');
  }
}

/// A link found in the file [from], as (file, fragment).
(String, String) _resolve(String from, String href) {
  final hash = href.indexOf('#');
  final frag = hash < 0 ? '' : href.substring(hash + 1);
  var path = hash < 0 ? href : href.substring(0, hash);
  try {
    path = Uri.decodeComponent(path);
  } catch (_) {}
  if (path.isEmpty) return (from, frag);
  final out = from.split('/')..removeLast();
  for (final part in path.split('/')) {
    if (part == '..') {
      if (out.isNotEmpty) out.removeLast();
    } else if (part != '.' && part.isNotEmpty) {
      out.add(part);
    }
  }
  return (out.join('/'), frag);
}

void _point(_Entry e, (String, String) target) {
  e.file = target.$1;
  e.frag = target.$2;
}

/// The table of contents of an EPUB 3 navigation document.
List<_Entry> _parseNav(String file, List<XmlEvent> events) {
  final root = _Entry();
  final stack = [root];
  final label = StringBuffer();
  var inToc = 0;
  var inLabel = false;

  void end(String name) {
    if (inToc == 0) return;
    if (name == 'nav') {
      inToc--;
    } else if (name == 'li' && stack.length > 1) {
      stack.removeLast();
    } else if ((name == 'a' || name == 'span') && inLabel) {
      inLabel = false;
      stack.last.title = _words(label.toString());
    }
  }

  for (final t in events) {
    if (t is XmlStartElementEvent) {
      final name = _local(t.name);
      if (name == 'nav') {
        if (inToc > 0 || _attr(t, 'type') == 'toc') inToc++;
      } else if (inToc > 0 && name == 'li') {
        final cls = _attr(t, 'class');
        final e = _Entry()
          ..chapter = cls == 'wt-chapter'
          ..scene = cls == 'wt-scene';
        stack.last.kids.add(e);
        stack.add(e);
      } else if (inToc > 0 &&
          (name == 'a' || name == 'span') &&
          !inLabel &&
          stack.length > 1 &&
          stack.last.title.isEmpty) {
        inLabel = true;
        label.clear();
        final href = _attr(t, 'href');
        if (href != null && href.isNotEmpty) {
          _point(stack.last, _resolve(file, href));
        }
      }
      if (t.isSelfClosing) end(name);
    } else if (t is XmlEndElementEvent) {
      end(_local(t.name));
    } else if (inLabel && t is XmlTextEvent) {
      label.write(t.value);
    } else if (inLabel && t is XmlCDATAEvent) {
      label.write(t.value);
    }
  }
  return root.kids;
}

/// The table of contents of an EPUB 2 book.
List<_Entry> _parseNcx(String file, List<XmlEvent> events) {
  final root = _Entry();
  final stack = [root];
  var inMap = false, inLabel = false;
  for (final t in events) {
    if (t is XmlStartElementEvent) {
      final name = _local(t.name);
      if (name == 'navMap') inMap = true;
      if (!inMap) continue;
      if (name == 'navPoint' && !t.isSelfClosing) {
        final e = _Entry();
        stack.last.kids.add(e);
        stack.add(e);
      } else if (name == 'navLabel' && !t.isSelfClosing) {
        inLabel = true;
      } else if (name == 'content' && stack.length > 1) {
        _point(stack.last, _resolve(file, _attr(t, 'src') ?? ''));
      }
    } else if (t is XmlEndElementEvent) {
      final name = _local(t.name);
      if (name == 'navMap') inMap = false;
      if (name == 'navPoint' && stack.length > 1) stack.removeLast();
      if (name == 'navLabel') inLabel = false;
    } else if (inLabel && t is XmlTextEvent) {
      stack.last.title = _words('${stack.last.title} ${t.value}');
    }
  }
  return root.kids;
}

const _blocks = {
  'p', 'div', 'li', 'blockquote', 'tr', 'section', 'article', 'body', 'ul', 'ol', 'table', 'pre'
};
final _headingName = RegExp(r'^h[1-6]$');

/// Calls [text] for every paragraph of a page and [at] for every element id,
/// in reading order. With [marks], italic and bold are kept.
void _paragraphs(List<XmlEvent> events, bool marks, void Function(String id) at,
    void Function(String s, bool isHeading) text) {
  final b = StringBuffer();
  var heading = false;
  var skip = 0;

  void flush() {
    final s = b.toString().replaceAll(RegExp(r'[ \t\r\n]+'), ' ').replaceAll(RegExp(r'^ | $'), '');
    b.clear();
    if (s.isNotEmpty) text(s, heading);
  }

  void mark(String name) {
    if (marks && name == 'em') b.write('*');
    if (marks && name == 'strong') b.write('**');
  }

  void end(String name) {
    if (skip > 0) {
      skip--;
      return;
    }
    mark(name);
    if (_blocks.contains(name) || _headingName.hasMatch(name)) {
      flush();
      heading = false;
    }
  }

  for (final t in events) {
    if (t is XmlStartElementEvent) {
      final name = _local(t.name).toLowerCase();
      if (skip > 0 || const {'head', 'script', 'style', 'nav'}.contains(name)) {
        if (!t.isSelfClosing) skip++;
        continue;
      }
      if (_blocks.contains(name) || _headingName.hasMatch(name) || name == 'br' || name == 'hr') {
        flush();
        heading = _headingName.hasMatch(name);
      }
      final id = _attr(t, 'id');
      if (id != null && id.isNotEmpty) {
        flush();
        at(id);
      }
      if (name == 'hr') text('* * *', false);
      mark(name);
      if (t.isSelfClosing) end(name);
    } else if (t is XmlEndElementEvent) {
      end(_local(t.name).toLowerCase());
    } else if (skip == 0 && t is XmlTextEvent) {
      b.write(t.value);
    } else if (skip == 0 && t is XmlCDATAEvent) {
      b.write(t.value);
    }
  }
  flush();
}

TreeNode? _convert(_Entry e, bool ours, bool top) {
  final text = e.text.join('\n');
  final chapter = ours ? e.chapter || !e.scene : top || e.kids.isNotEmpty;
  if (!chapter) return TreeNode(e.title, text: text);
  final n = TreeNode(e.title, folder: true);
  if (text.isNotEmpty) {
    n.children.add(TreeNode(e.kids.isEmpty ? e.title : 'contents', text: text));
  }
  for (final k in e.kids) {
    final c = _convert(k, ours, false);
    if (c != null) n.children.add(c);
  }
  return n.children.isEmpty && !ours ? null : n; // a cover or divider page
}

Manuscript readEpub(Uint8List bytes) {
  final zip = ZipReader(bytes);
  var opfName = '';
  for (final t in _events(zip, 'META-INF/container.xml')) {
    if (t is XmlStartElementEvent && _local(t.name) == 'rootfile') {
      opfName = _attr(t, 'full-path') ?? '';
      break;
    }
  }
  if (opfName.isEmpty) throw const ProjectException('the book names no content file');

  var ours = false;
  var title = '', field = '', tocId = '', navFile = '', ncxFile = '';
  final authors = <String>[], refs = <String>[];
  final hrefs = <String, String>{};
  final value = StringBuffer();
  for (final t in _events(zip, opfName)) {
    if (t is XmlStartElementEvent) {
      switch (_local(t.name)) {
        case 'title' || 'creator':
          if (!t.isSelfClosing) field = _local(t.name);
          value.clear();
        case 'meta':
          ours = ours || _attr(t, 'name') == 'generator' && _attr(t, 'content') == 'Wordterm';
        case 'item':
          final (file, _) = _resolve(opfName, _attr(t, 'href') ?? '');
          hrefs[_attr(t, 'id') ?? ''] = file;
          if ((_attr(t, 'properties') ?? '').split(' ').contains('nav')) navFile = file;
          if (_attr(t, 'media-type') == 'application/x-dtbncx+xml') ncxFile = file;
        case 'spine':
          tocId = _attr(t, 'toc') ?? '';
        case 'itemref':
          refs.add(_attr(t, 'idref') ?? '');
      }
    } else if (field.isNotEmpty && t is XmlTextEvent) {
      value.write(t.value);
    } else if (t is XmlEndElementEvent && _local(t.name) == field) {
      final v = value.toString().trim();
      if (field == 'title' && title.isEmpty) title = v;
      if (field == 'creator' && v.isNotEmpty) authors.add(v);
      field = '';
    }
  }
  if (ncxFile.isEmpty) ncxFile = hrefs[tocId] ?? '';
  final spine = [
    for (final id in refs)
      if (hrefs[id] != null && hrefs[id] != navFile) hrefs[id]!
  ];
  if (spine.isEmpty) throw const ProjectException('the book has no pages');

  // Refuse encrypted text (DRM). Encrypted fonts do not matter.
  if (zip.has('META-INF/encryption.xml')) {
    for (final t in _events(zip, 'META-INF/encryption.xml')) {
      if (t is XmlStartElementEvent &&
          _local(t.name) == 'CipherReference' &&
          spine.contains(_resolve('', _attr(t, 'URI') ?? '').$1)) {
        throw const ProjectException("the book's text is encrypted (DRM) and cannot be imported");
      }
    }
  }

  var toc = navFile.isEmpty ? <_Entry>[] : _parseNav(navFile, _events(zip, navFile));
  if (toc.isEmpty && ncxFile.isNotEmpty) toc = _parseNcx(ncxFile, _events(zip, ncxFile));

  final result = Manuscript(TreeNode(title, folder: true), author: authors.join(', '));
  if (toc.isEmpty) {
    result.warnings.add('the book has no table of contents; each page became a chapter');
    toc = [
      for (var i = 0; i < spine.length; i++)
        _Entry()
          ..title = 'Chapter${i + 1}'
          ..file = spine[i]
    ];
  }

  // Walk the pages in reading order, giving each paragraph to the last
  // contents entry that was passed.
  final starts = <String, List<_Entry>>{};
  void index(List<_Entry> es) {
    for (final e in es) {
      (starts['${e.file}#${e.frag}'] ??= []).add(e);
      index(e.kids);
    }
  }

  index(toc);
  _Entry? cur;
  var front = false;
  for (final file in spine) {
    void begin(String frag) {
      for (final e in starts.remove('$file#$frag') ?? const <_Entry>[]) {
        cur = e..placed = true;
      }
    }

    begin('');
    _paragraphs(_events(zip, file), ours, begin, (text, heading) {
      final e = cur;
      if (e == null) {
        front = true;
      } else if (heading &&
          e.text.isEmpty &&
          _words(text).toLowerCase() == _words(e.title).toLowerCase()) {
        // the entry's own heading
      } else {
        e.text.add(text);
      }
    });
  }
  for (final es in starts.values) {
    for (final e in es) {
      result.warnings.add('contents entry "${e.title}" points to a place that was not found');
    }
  }
  if (front && !ours) {
    result.warnings
        .add('text before the first contents entry (title page and the like) was not imported');
  }
  for (final e in toc) {
    final n = _convert(e, ours, true);
    if (n != null) result.root.children.add(n);
  }
  return result;
}
