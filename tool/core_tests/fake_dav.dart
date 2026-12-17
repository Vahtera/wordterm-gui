// ignore_for_file: avoid_relative_lib_imports
// A small WebDAV server over a directory, for tests. Mimics what Nextcloud
// does where it matters: Depth 1 PROPFIND, ETags, recursive DELETE, 405 on
// existing MKCOL, 409 when a parent is missing, and no redirect following.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../lib/core/dav_transport.dart';

class FakeDav {
  FakeDav(this.dir, {this.user = 'anna', this.password = 'secret'});

  final String dir;
  final String user, password;
  late HttpServer _server;
  final List<String> prefix = const ['remote.php', 'dav', 'files', 'anna'];

  int gets = 0, puts = 0, propfinds = 0, deletes = 0;

  Future<void> start() async {
    _server = await HttpServer.bind('127.0.0.1', 0);
    unawaited(_serve());
  }

  Future<void> stop() => _server.close(force: true);

  Uri url(String rel) => Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: _server.port,
        pathSegments: [...prefix, ...rel.split('/').where((e) => e.isNotEmpty)],
      );

  Future<void> _serve() async {
    await for (final req in _server) {
      try {
        await _handle(req);
      } catch (e) {
        req.response.statusCode = 500;
        req.response.write('$e');
      }
      await req.response.close();
    }
  }

  String _etag(FileSystemEntity e) {
    final st = e.statSync();
    return '"${st.modified.microsecondsSinceEpoch}-${st.size}"';
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    final auth = req.headers.value('authorization');
    final want = 'Basic ${base64Encode(utf8.encode('$user:$password'))}';
    if (auth != want) {
      res.statusCode = 401;
      return;
    }
    final segs = req.uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segs.length < prefix.length ||
        [for (var i = 0; i < prefix.length; i++) segs[i] == prefix[i]].contains(false)) {
      res.statusCode = 404;
      return;
    }
    final rel = segs.sublist(prefix.length);
    final path = [dir, ...rel].join(Platform.pathSeparator);
    final type = FileSystemEntity.typeSync(path);

    switch (req.method) {
      case 'PROPFIND':
        propfinds++;
        if (type == FileSystemEntityType.notFound) {
          res.statusCode = 404;
          return;
        }
        final depth = req.headers.value('depth') ?? '1';
        final items = <FileSystemEntity>[
          if (type == FileSystemEntityType.directory) Directory(path) else File(path),
          if (type == FileSystemEntityType.directory && depth != '0') ...Directory(path).listSync(),
        ];
        final b = StringBuffer('<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">');
        for (final e in items) {
          final isDir = e is Directory;
          final name = e.path.substring(dir.length).split(Platform.pathSeparator).where((s) => s.isNotEmpty);
          final href = '/${[...prefix, ...name].map(Uri.encodeComponent).join('/')}${isDir ? '/' : ''}';
          b.write('<d:response><d:href>$href</d:href><d:propstat><d:prop>');
          b.write(isDir ? '<d:resourcetype><d:collection/></d:resourcetype>' : '<d:resourcetype/>');
          b.write('<d:getetag>${_etag(e).replaceAll('"', '&quot;')}</d:getetag>');
          if (!isDir) b.write('<d:getcontentlength>${(e as File).lengthSync()}</d:getcontentlength>');
          b.write('</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>');
        }
        b.write('</d:multistatus>');
        res.statusCode = 207;
        res.headers.contentType = ContentType('application', 'xml', charset: 'utf-8');
        res.add(utf8.encode(b.toString()));
      case 'GET':
        gets++;
        if (type != FileSystemEntityType.file) {
          res.statusCode = type == FileSystemEntityType.notFound ? 404 : 405;
          return;
        }
        res.add(File(path).readAsBytesSync());
      case 'PUT':
        puts++;
        final parent = Directory(File(path).parent.path);
        if (!parent.existsSync()) {
          res.statusCode = 409;
          return;
        }
        final data = await req.fold<List<int>>([], (a, b) => a..addAll(b));
        File(path).writeAsBytesSync(data);
        res.statusCode = type == FileSystemEntityType.notFound ? 201 : 204;
      case 'MKCOL':
        if (type != FileSystemEntityType.notFound) {
          res.statusCode = 405;
          return;
        }
        if (!Directory(File(path).parent.path).existsSync()) {
          res.statusCode = 409;
          return;
        }
        Directory(path).createSync();
        res.statusCode = 201;
      case 'DELETE':
        deletes++;
        if (type == FileSystemEntityType.notFound) {
          res.statusCode = 404;
          return;
        }
        if (type == FileSystemEntityType.directory) {
          Directory(path).deleteSync(recursive: true); // like a real server
        } else {
          File(path).deleteSync();
        }
        res.statusCode = 204;
      default:
        res.statusCode = 405;
    }
  }
}

/// [DavTransport] over dart:io, not following redirects.
class IoDavTransport implements DavTransport {
  HttpClient _client = HttpClient()..autoUncompress = false;
  int resets = 0;

  @override
  void reset() {
    resets++;
    _client.close(force: true);
    _client = HttpClient()..autoUncompress = false;
  }

  @override
  Future<DavResponse> send(String method, Uri url,
      {Map<String, String> headers = const {}, List<int>? body}) async {
    final req = await _client.openUrl(method, url);
    req.followRedirects = false;
    headers.forEach(req.headers.set);
    if (body != null) {
      req.contentLength = body.length;
      req.add(body);
    }
    final res = await req.close();
    final bytes = await res.fold<List<int>>([], (a, b) => a..addAll(b));
    final h = <String, String>{};
    res.headers.forEach((k, v) => h[k.toLowerCase()] = v.join(','));
    return DavResponse(res.statusCode, bytes, h);
  }

  void close() => _client.close(force: true);
}
