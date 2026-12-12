/// One HTTP exchange. Kept tiny so the WebDAV logic stays pure Dart (testable
/// here) and any HTTP client can carry it: package:http in the app (which also
/// works in a browser), dart:io in tests.
class DavResponse {
  const DavResponse(this.status, this.body, [this.headers = const {}]);
  final int status;
  final List<int> body;

  /// Header names in lower case.
  final Map<String, String> headers;
}

abstract interface class DavTransport {
  /// Sends [method] to [url]. Must not follow redirects for non-GET requests
  /// (a redirected PUT/PROPFIND would silently go to the wrong place); a 3xx
  /// answer is returned as is.
  Future<DavResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
  });

  /// Drops pooled connections. Called before a retry, so a connection the
  /// server (or a proxy) closed while the app was idle is not reused.
  void reset();
}
