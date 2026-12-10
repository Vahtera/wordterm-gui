import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/errors.dart';
import '../core/webdav_store.dart';
import 'dav_account.dart';
import 'http_dav_transport.dart';

/// App passwords, kept in the Keychain / Keystore / libsecret.
class DavCredentials {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static Future<String?> read(DavAccount a) async {
    try {
      return await _storage.read(key: a.passwordKey);
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(DavAccount a, String password) async {
    try {
      await _storage.write(key: a.passwordKey, value: password);
    } catch (e) {
      throw ProjectException('Could not store the password securely: $e');
    }
  }

  static Future<void> delete(DavAccount a) async {
    try {
      await _storage.delete(key: a.passwordKey);
    } catch (_) {}
  }
}

/// A project folder on Nextcloud. Behaves like [WebDavStore]; its
/// description is the text kept in the recent-projects list.
class NextcloudStore extends WebDavStore {
  NextcloudStore({
    required this.account,
    required this.path,
    required String password,
    required HttpDavTransport transport,
  }) : super(
          root: account.filesRoot(path),
          user: account.user,
          password: password,
          transport: transport,
        );

  final DavAccount account;
  final List<String> path;

  @override
  String get description => DavDescriptor(account, path).encode();

  /// The store for a recent-projects entry; asks the secure storage for the password.
  static Future<NextcloudStore> fromDescriptor(String descriptor) async {
    final d = DavDescriptor.decode(descriptor);
    if (d == null) throw const ProjectException('This recent entry cannot be opened any more.');
    final password = await DavCredentials.read(d.account);
    if (password == null || password.isEmpty) {
      throw const ProjectException(
          'The Nextcloud password is no longer stored. Use File > Open from Nextcloud… to sign in again.');
    }
    return NextcloudStore(
      account: d.account,
      path: d.path,
      password: password,
      transport: HttpDavTransport(),
    );
  }
}
