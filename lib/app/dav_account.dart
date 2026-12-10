import 'dart:convert';

/// A Nextcloud (WebDAV) login: server address and user. The password lives in
/// the platform's secure storage, never here.
class DavAccount {
  const DavAccount(this.server, this.user);

  /// "https://cloud.example.com" or ".../nextcloud"; no trailing slash.
  final String server;
  final String user;

  /// Key under which the app password is kept.
  String get passwordKey => 'dav|$server|$user';

  /// Cleans up what a user types into the server field: adds https://, drops
  /// a trailing slash and anything from "/remote.php" on (people paste the
  /// full WebDAV address). Returns null if it is not an address.
  static String? normalizeServer(String input) {
    var s = input.trim();
    if (s.isEmpty) return null;
    if (!s.contains('://')) s = 'https://$s';
    final u = Uri.tryParse(s);
    if (u == null || u.host.isEmpty || (u.scheme != 'https' && u.scheme != 'http')) return null;
    var path = u.path;
    final cut = path.indexOf('/remote.php');
    if (cut >= 0) path = path.substring(0, cut);
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return '${u.scheme}://${u.host}${u.hasPort ? ':${u.port}' : ''}$path';
  }

  /// URL of a folder in the user's files, [path] being its segments.
  Uri filesRoot([List<String> path = const []]) {
    final base = Uri.parse(server);
    return Uri(
      scheme: base.scheme,
      host: base.host,
      port: base.hasPort ? base.port : null,
      pathSegments: [
        for (final s in base.pathSegments)
          if (s.isNotEmpty) s,
        'remote.php',
        'dav',
        'files',
        user,
        ...path,
      ],
    );
  }
}

/// The text kept in the recent-projects list for a project on Nextcloud.
class DavDescriptor {
  const DavDescriptor(this.account, this.path);
  final DavAccount account;
  final List<String> path;

  static const prefix = 'dav:';
  static bool isDescriptor(String s) => s.startsWith(prefix);

  String get name => path.isEmpty ? account.user : path.last;

  String encode() =>
      '$prefix${base64Url.encode(utf8.encode(jsonEncode({'s': account.server, 'u': account.user, 'p': path})))}';

  static DavDescriptor? decode(String s) {
    if (!isDescriptor(s)) return null;
    try {
      final j = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(s.substring(prefix.length)))));
      if (j is! Map || j['s'] is! String || j['u'] is! String) return null;
      return DavDescriptor(
        DavAccount(j['s'] as String, j['u'] as String),
        [for (final e in (j['p'] is List ? j['p'] as List : const [])) e.toString()],
      );
    } catch (_) {
      return null;
    }
  }

  /// Same project, whatever else changed.
  String get identity => '${account.server}|${account.user}|${path.join('/')}';
}
