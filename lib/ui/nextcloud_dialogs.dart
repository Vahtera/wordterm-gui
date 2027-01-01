import 'package:flutter/material.dart';

import '../app/dav_account.dart';
import '../app/http_dav_transport.dart';
import '../app/nextcloud.dart';
import '../core/errors.dart';
import '../core/webdav_store.dart';
import '../settings/app_settings.dart';

/// Opens a project from Nextcloud: signs in if needed, lets the user browse to
/// the project folder, and returns a store for it (null if cancelled).
///
/// The server and user name are remembered, and so is the password (in the
/// secure storage), so normally the sign-in form is skipped and the folder
/// browser opens right away. "Change account…" in the browser goes back to the form.
/// With [chooseParent] the chosen folder is where a new project will go (the
/// top folder is allowed then).
Future<NextcloudStore?> openFromNextcloud(BuildContext context, AppSettings settings,
    {bool chooseParent = false}) async {
  DavAccount? account;
  String? password;
  if (settings.davServer.isNotEmpty && settings.davUser.isNotEmpty) {
    final saved = DavAccount(settings.davServer, settings.davUser);
    final pw = await DavCredentials.read(saved);
    if (pw != null && pw.isNotEmpty) {
      account = saved;
      password = pw;
    }
  }

  while (true) {
    if (!context.mounted) return null;
    if (account == null || password == null) {
      final login = await showDialog<_Login>(
        context: context,
        builder: (_) => _ConnectDialog(server: settings.davServer, user: settings.davUser),
      );
      if (login == null || !context.mounted) return null;
      account = login.account;
      password = login.password;
      await settings.setDavAccount(account.server, account.user);
      if (!login.stored && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('The password could not be stored securely, so you will have to '
              'enter it again next time.'),
          duration: Duration(seconds: 6),
        ));
      }
    }
    if (!context.mounted) return null;

    final transport = HttpDavTransport();
    final root = NextcloudStore(
      account: account,
      path: const [],
      password: password,
      transport: transport,
    );
    final start = settings.davLastFolder.split('/').where((e) => e.isNotEmpty).toList();
    final result = await showDialog<_BrowseResult>(
      context: context,
      builder: (_) => _FolderBrowser(store: root, startPath: start, chooseParent: chooseParent),
    );
    if (result == null) return null;
    if (result.changeAccount) {
      account = null;
      password = null;
      continue;
    }
    final path = result.path!;
    await settings.setDavLastFolder(
        (chooseParent ? path : path.sublist(0, path.length - 1)).join('/'));
    return NextcloudStore(
      account: account,
      path: path,
      password: password,
      transport: transport,
    );
  }
}

/// What the folder browser returns: a chosen project folder, or "use another account".
class _BrowseResult {
  const _BrowseResult.folder(List<String> this.path) : changeAccount = false;
  const _BrowseResult.change()
      : path = null,
        changeAccount = true;
  final List<String>? path;
  final bool changeAccount;
}

class _Login {
  const _Login(this.account, this.password, {this.stored = true});
  final DavAccount account;
  final String password;

  /// False if the password could not be put into the secure storage.
  final bool stored;
}

class _ConnectDialog extends StatefulWidget {
  const _ConnectDialog({required this.server, required this.user});
  final String server, user;

  @override
  State<_ConnectDialog> createState() => _ConnectDialogState();
}

class _ConnectDialogState extends State<_ConnectDialog> {
  late final TextEditingController _server = TextEditingController(text: widget.server);
  late final TextEditingController _user = TextEditingController(text: widget.user);
  final TextEditingController _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final server = DavAccount.normalizeServer(_server.text);
    final user = _user.text.trim();
    if (server == null) {
      setState(() => _error = 'Enter the server address, e.g. cloud.example.com');
      return;
    }
    if (user.isEmpty) {
      setState(() => _error = 'Enter your Nextcloud user name.');
      return;
    }
    final account = DavAccount(server, user);
    var password = _password.text;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (password.isEmpty) {
        password = await DavCredentials.read(account) ?? '';
        if (password.isEmpty) {
          throw const ProjectException('Enter the app password.');
        }
      }
      await NextcloudStore(
        account: account,
        path: const [],
        password: password,
        transport: HttpDavTransport(),
      ).checkAccess();
      final stored = await DavCredentials.write(account, password);
      if (!mounted) return;
      Navigator.of(context).pop(_Login(account, password, stored: stored));
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not connect: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Connect to Nextcloud'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _server,
                autofocus: true,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Server',
                  hintText: 'cloud.example.com',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _user,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'User name'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _password,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'App password',
                  helperText: 'Leave empty to use the saved one',
                ),
                onSubmitted: (_) => _connect(),
              ),
              const SizedBox(height: 12),
              Text(
                'Create an app password in Nextcloud: Settings → Security → '
                'Devices & sessions → "Create new app password". Use it instead of '
                'your normal password; it can be revoked there at any time.',
                style: theme.textTheme.bodySmall,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _connect,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Connect'),
        ),
      ],
    );
  }
}

/// Browse the account's folders and pick the project folder.
class _FolderBrowser extends StatefulWidget {
  const _FolderBrowser(
      {required this.store, this.startPath = const [], this.chooseParent = false});
  final bool chooseParent;
  final NextcloudStore store;
  final List<String> startPath;

  @override
  State<_FolderBrowser> createState() => _FolderBrowserState();
}

class _FolderBrowserState extends State<_FolderBrowser> {
  late List<String> _path = List<String>.of(widget.startPath);
  List<DavItem>? _items;
  String? _error;
  bool _firstLoad = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _items = null;
      _error = null;
    });
    final wanted = List<String>.of(_path);
    try {
      final items = await widget.store.children(wanted);
      if (!mounted || wanted.join('/') != _path.join('/')) return;
      setState(() => _items = items);
    } on ProjectException catch (e) {
      if (!mounted) return;
      if (_firstLoad && _path.isNotEmpty) {
        // the folder used last time is gone: start at the top instead
        _firstLoad = false;
        _path = [];
        _load();
        return;
      }
      setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    _firstLoad = false;
  }

  void _go(List<String> path) {
    _path = path;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _items;
    final folders = [
      if (items != null) ...items.where((e) => e.isDir),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final looksLikeProject = items != null && items.any((e) => !e.isDir && e.name.toLowerCase().endsWith('.json'));

    return AlertDialog(
      title: Text('${widget.chooseParent ? 'Create the project in' : 'Choose the project folder'}\n${widget.store.account.user} @ ${Uri.tryParse(widget.store.account.server)?.host ?? widget.store.account.server}',
          style: theme.textTheme.titleMedium),
      content: SizedBox(
        width: 480,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ['Nextcloud', ..._path].join(' / '),
              style: theme.textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const Divider(),
            Expanded(
              child: _error != null
                  ? Center(child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)))
                  : items == null
                      ? const Center(child: CircularProgressIndicator())
                      : ListView(
                          children: [
                            if (_path.isNotEmpty)
                              ListTile(
                                dense: true,
                                leading: const Icon(Icons.arrow_upward),
                                title: const Text('Up one level'),
                                onTap: () => _go(_path.sublist(0, _path.length - 1)),
                              ),
                            for (final f in folders)
                              ListTile(
                                dense: true,
                                leading: const Icon(Icons.folder_outlined),
                                title: Text(f.name, overflow: TextOverflow.ellipsis),
                                onTap: () => _go([..._path, f.name]),
                              ),
                            if (folders.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(16),
                                child: Text('No sub-folders here.'),
                              ),
                          ],
                        ),
            ),
            if (looksLikeProject)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Icon(Icons.check_circle_outline, size: 16, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    const Text('This folder looks like a Wordterm project.'),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(const _BrowseResult.change()),
          child: const Text('Change account…'),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: ((_path.isEmpty && !widget.chooseParent) || _items == null)
              ? null
              : () => Navigator.of(context).pop(_BrowseResult.folder(List<String>.of(_path))),
          child: Text(widget.chooseParent ? 'Create here' : 'Open this folder'),
        ),
      ],
    );
  }
}
