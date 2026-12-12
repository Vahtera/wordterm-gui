import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/dav_transport.dart';

/// [DavTransport] over package:http (works on every platform, including a browser).
class HttpDavTransport implements DavTransport {
  HttpDavTransport([http.Client? client]) : _client = client ?? http.Client();
  http.Client _client;

  @override
  void reset() {
    _client.close();
    _client = http.Client();
  }

  @override
  Future<DavResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) async {
    final request = http.Request(method, url)
      ..followRedirects = false // a redirected PUT would go to the wrong place
      ..headers.addAll(headers);
    if (body != null) request.bodyBytes = Uint8List.fromList(body);
    final streamed = await _client.send(request).timeout(const Duration(seconds: 60));
    final bytes = await streamed.stream.toBytes();
    return DavResponse(
      streamed.statusCode,
      bytes,
      {for (final e in streamed.headers.entries) e.key.toLowerCase(): e.value},
    );
  }
}
