import 'dart:convert';
import 'dart:typed_data';

import 'dav_transport.dart';
import 'errors.dart';
import 'store.dart';

/// One child of a WebDAV collection.
class DavItem {
  const DavItem(this.name, this.isDir, this.fingerprint);
  final String name;
  final bool isDir;
  final String? fingerprint;
}

/// A project folder on a WebDAV server (Nextcloud, ownCloud, ...).
///
/// [root] is the project folder's URL, e.g.
/// https://cloud.example.com/remote.php/dav/files/anna/Novels/Example.
/// Only plain WebDAV is used: PROPFIND (Depth 1), GET, PUT, MKCOL, DELETE.
class WebDavStore implements ProjectStore {
  WebDavStore({
    required this.root,
    required this.user,
    required this.password,
    required this.transport,
    this.retryDelay = const Duration(milliseconds: 800),
  }) : _baseSegments = [for (final s in root.pathSegments) if (s.isNotEmpty) s];

  final Uri root;
  final String user;
  final String password;
  final DavTransport transport;
  final Duration retryDelay;
  final List<String> _baseSegments;

  @override
  String get description => root.toString();

  static const _propfindBody =
      '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop>'
      '<d:resourcetype/><d:getetag/><d:getcontentlength/><d:getlastmodified/>'
      '</d:prop></d:propfind>';

  // ------------------------------------------------------------ requests

  Map<String, String> get _auth => {
        'Authorization': 'Basic ${base64Encode(utf8.encode('$user:$password'))}',
      };

  Uri _url(List<String> segments, {bool collection = false}) {
    return Uri(
      scheme: root.scheme,
      host: root.host,
      port: root.hasPort ? root.port : null,
      pathSegments: [..._baseSegments, ...segments, if (collection) ''],
    );
  }

  static List<String> _segments(String rel) {
    final parts = rel.split('/').where((e) => e.isNotEmpty).toList();
    if (parts.contains('..') || parts.contains('.')) {
      throw const ProjectException('Invalid path.');
    }
    return parts;
  }

  /// Server or proxy trouble that is usually gone a moment later.
  static const _transient = {502, 503, 504, 520, 521, 522, 523, 524};

  /// Sends a request, retrying on transient failures (network errors, 5xx from a
  /// proxy) up to three times on a fresh connection. All the methods used here
  /// are safe to repeat.
  Future<DavResponse> _send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) async {
    Object? lastError;
    DavResponse? last;
    for (var attempt = 0; attempt < 3; attempt++) {
      if (attempt > 0) {
        transport.reset();
        await Future<void>.delayed(retryDelay * attempt);
      }
      try {
        final r = await transport.send(method, url, headers: {..._auth, ...headers}, body: body);
        if (_transient.contains(r.status) && attempt < 2) {
          last = r;
          continue;
        }
        return r;
      } on ProjectException {
        rethrow;
      } catch (e) {
        lastError = e;
        last = null;
      }
    }
    if (last != null) return last;
    throw ProjectException('Could not reach the server: $lastError');
  }

  ProjectException _fail(DavResponse r, String action, String what) {
    switch (r.status) {
      case 401:
        return const ProjectException(
            'The server refused the login. Check the user name and the app password.');
      case 403:
        return ProjectException('The server denied access ($action $what).');
      case 404:
        return ProjectException('Not found on the server: $what');
      case 423:
        return ProjectException('$what is locked on the server.');
      case 507:
        return const ProjectException('The server storage is full.');
      case 301:
      case 302:
      case 307:
      case 308:
        final to = r.headers['location'];
        return ProjectException(
            'The server redirected the request${to == null ? '' : ' to $to'}. '
            'Use the exact server address (https://…).');
      default:
        final server = r.headers['server'];
        var text = utf8
            .decode(r.body, allowMalformed: true)
            .replaceAll(RegExp(r'<[^>]*>'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (text.length > 120) text = text.substring(0, 120);
        final detail = [
          'HTTP ${r.status}',
          if (server != null) server,
          if (text.isNotEmpty) text,
        ].join(', ');
        final hint = _transient.contains(r.status)
            ? ' The server, or a proxy in front of it (e.g. Cloudflare), did not answer properly; try again.'
            : '';
        return ProjectException('$action $what failed ($detail).$hint');
    }
  }

  // ------------------------------------------------------------ PROPFIND

  /// Children of the collection at [segments] (the collection itself excluded).
  Future<List<DavItem>> children(List<String> segments) async {
    final url = _url(segments, collection: true);
    final r = await _send('PROPFIND', url, headers: {
      'Depth': '1',
      'Content-Type': 'application/xml; charset=utf-8',
    }, body: utf8.encode(_propfindBody));
    if (r.status != 207 && r.status != 200) {
      throw _fail(r, 'listing', segments.isEmpty ? 'the project folder' : segments.join('/'));
    }
    final own = _baseSegments.length + segments.length;
    final out = <DavItem>[];
    for (final e in parseMultistatus(utf8.decode(r.body, allowMalformed: true))) {
      final rest = e.segments.length - _baseSegments.length - segments.length;
      if (e.segments.length <= own) continue; // the collection itself
      if (rest != 1) continue; // only direct children
      out.add(DavItem(e.segments.last, e.isDir, e.fingerprint));
    }
    return out;
  }

  /// Checks that the server answers and the folder exists (throws otherwise).
  Future<void> checkAccess() async {
    final r = await _send('PROPFIND', _url(const [], collection: true), headers: {
      'Depth': '0',
      'Content-Type': 'application/xml; charset=utf-8',
    }, body: utf8.encode(_propfindBody));
    if (r.status != 207 && r.status != 200) throw _fail(r, 'opening', 'the folder');
  }

  // ------------------------------------------------------------ ProjectStore

  @override
  Future<List<StoreEntry>> list() async {
    // Level by level; the folders of one level are listed a few at a time.
    final out = <StoreEntry>[];
    var level = <List<String>>[const []];
    const parallel = 6;
    while (level.isNotEmpty) {
      final next = <List<String>>[];
      for (var i = 0; i < level.length; i += parallel) {
        final chunk = level.skip(i).take(parallel).toList();
        final results = await Future.wait(chunk.map(children));
        for (var j = 0; j < chunk.length; j++) {
          for (final c in results[j]) {
            final path = [...chunk[j], c.name];
            out.add(StoreEntry(path.join('/'),
                isDir: c.isDir, fingerprint: c.isDir ? null : c.fingerprint));
            if (c.isDir) next.add(path);
          }
        }
      }
      level = next;
    }
    return out;
  }

  @override
  Future<Uint8List> read(String relPath) async {
    final segs = _segments(relPath);
    final r = await _send('GET', _url(segs));
    if (r.status != 200) throw _fail(r, 'reading', relPath);
    return Uint8List.fromList(r.body);
  }

  @override
  Future<void> write(String relPath, Uint8List data) async {
    final segs = _segments(relPath);
    if (segs.isEmpty) throw const ProjectException('A file name is required.');
    final r = await _send('PUT', _url(segs),
        headers: {'Content-Type': 'application/octet-stream'}, body: data);
    if (r.status != 200 && r.status != 201 && r.status != 204) {
      throw _fail(r, 'writing', relPath);
    }
  }

  @override
  Future<void> mkdir(String relPath) async {
    final segs = _segments(relPath);
    for (var i = 1; i <= segs.length; i++) {
      final r = await _send('MKCOL', _url(segs.sublist(0, i), collection: true));
      // 201 created, 405 already exists
      if (r.status != 201 && r.status != 405 && r.status != 200) {
        throw _fail(r, 'creating folder', segs.sublist(0, i).join('/'));
      }
    }
  }

  /// Deletes a file or an *empty* folder. (WebDAV itself would delete a whole
  /// folder with everything in it, so emptiness is checked first.)
  @override
  Future<void> delete(String relPath) async {
    final segs = _segments(relPath);
    if (segs.isEmpty) throw const ProjectException('A name is required.');
    final probe = await _send('PROPFIND', _url(segs), headers: {
      'Depth': '1',
      'Content-Type': 'application/xml; charset=utf-8',
    }, body: utf8.encode(_propfindBody));
    if (probe.status == 404) return;
    if (probe.status != 207 && probe.status != 200) throw _fail(probe, 'deleting', relPath);
    final entries = parseMultistatus(utf8.decode(probe.body, allowMalformed: true));
    if (entries.length > 1) {
      throw ProjectException('$relPath is not empty');
    }
    final isDir = entries.isNotEmpty && entries.first.isDir;
    final r = await _send('DELETE', _url(segs, collection: isDir));
    if (r.status != 200 && r.status != 204 && r.status != 404) {
      throw _fail(r, 'deleting', relPath);
    }
  }
}

// ---------------------------------------------------------------- XML

/// One `<response>` of a multistatus answer.
class DavResponseEntry {
  const DavResponseEntry(this.segments, this.isDir, this.fingerprint);

  /// The decoded path segments of the href.
  final List<String> segments;
  final bool isDir;
  final String? fingerprint;
}

String _decodeEntities(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m[2]!, radix: m[1] == 'x' ? 16 : 10);
      return code == null ? m[0]! : String.fromCharCode(code);
    })
    .replaceAll('&amp;', '&');

String? _tagText(String xml, String tag) {
  final m = RegExp('<(?:[\\w.-]+:)?$tag(?:\\s[^>]*)?>(.*?)</(?:[\\w.-]+:)?$tag>', dotAll: true)
      .firstMatch(xml);
  return m == null ? null : _decodeEntities(m[1]!.trim());
}

/// Reads a WebDAV multistatus body. Tolerant of namespace prefixes (d:, D:, none).
List<DavResponseEntry> parseMultistatus(String xml) {
  final out = <DavResponseEntry>[];
  final responses = RegExp(r'<(?:[\w.-]+:)?response(?:\s[^>]*)?>(.*?)</(?:[\w.-]+:)?response>',
      dotAll: true);
  for (final m in responses.allMatches(xml)) {
    final block = m[1]!;
    final href = _tagText(block, 'href');
    if (href == null) continue;
    final path = Uri.tryParse(href)?.pathSegments ?? const <String>[];
    final isDir = RegExp(r'<(?:[\w.-]+:)?resourcetype(?:\s[^>]*)?>.*?<(?:[\w.-]+:)?collection\s*/?>',
            dotAll: true)
        .hasMatch(block);
    final etag = _tagText(block, 'getetag');
    final size = _tagText(block, 'getcontentlength');
    final modified = _tagText(block, 'getlastmodified');
    final fp = (etag != null && etag.isNotEmpty)
        ? etag
        : (size != null || modified != null ? '${size ?? ''}|${modified ?? ''}' : null);
    out.add(DavResponseEntry([for (final s in path) if (s.isNotEmpty) s], isDir, fp));
  }
  return out;
}
