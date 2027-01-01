import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/errors.dart';
import '../core/store.dart';

/// A project folder on a phone or tablet, reached through a native bridge with
/// the same few calls on both platforms: Android's Storage Access Framework
/// (MainActivity.kt) and an iOS security-scoped bookmark (AppDelegate.swift).
/// [treeUri] identifies the picked folder; [base] is an optional sub-folder.
class SafStore implements ProjectStore {
  SafStore(this.treeUri, {this.base = '', this.name = ''});

  static const MethodChannel _channel = MethodChannel('wordterm_gui/folder_store');

  final String treeUri;

  /// "/"-separated folder below the tree root that is the project root.
  final String base;

  /// The folder's display name as the provider shows it (may be empty).
  final String name;

  /// Same project, whatever the saved name: used to avoid duplicate recents.
  String get identity => '$treeUri|$base';

  // ------------------------------------------------------------ descriptor

  /// Text form kept in the recent-projects list.
  String get descriptor =>
      'saf:${base64Url.encode(utf8.encode(jsonEncode({'treeUri': treeUri, 'base': base, if (name.isNotEmpty) 'name': name})))}';

  @override
  String get description => descriptor;

  static bool isDescriptor(String s) => s.startsWith('saf:');

  /// Reads a descriptor (also the older format with a "segments" list).
  static SafStore? decode(String s) {
    if (!isDescriptor(s)) return null;
    try {
      final j = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(s.substring(4)))));
      if (j is! Map || j['treeUri'] is! String) return null;
      final base = j['base'] is String
          ? j['base'] as String
          : (j['segments'] is List ? (j['segments'] as List).join('/') : '');
      return SafStore(j['treeUri'] as String,
          base: base, name: j['name'] is String ? j['name'] as String : '');
    } catch (_) {
      return null;
    }
  }

  /// A short name for lists: the project folder's name.
  static String labelFor(String descriptor) {
    final store = decode(descriptor);
    if (store == null) return descriptor;
    if (store.name.isNotEmpty) return store.name;
    if (store.base.isNotEmpty) return store.base.split('/').last;
    final segs = Uri.parse(store.treeUri).pathSegments;
    final doc = segs.isNotEmpty ? segs.last : store.treeUri; // e.g. primary:Documents/Novel
    final tail = doc.split('/').where((e) => e.isNotEmpty).lastOrNull ?? doc;
    final colon = tail.lastIndexOf(':');
    return colon >= 0 && colon + 1 < tail.length ? tail.substring(colon + 1) : tail;
  }

  // ------------------------------------------------------------ picking / creating

  /// This store with [name] filled in from the provider (unchanged on failure).
  Future<SafStore> withResolvedName() async {
    if (name.isNotEmpty) return this;
    try {
      final n = await _channel.invokeMethod<String>(
          'displayName', {'treeUri': treeUri, 'path': base});
      if (n == null || n.isEmpty) return this;
      return SafStore(treeUri, base: base, name: n);
    } on PlatformException {
      return this;
    }
  }

  /// Shows the system folder picker; returns the tree URI or null if cancelled.
  static Future<String?> pickFolder() async {
    try {
      return await _channel.invokeMethod<String>('pickProjectFolder');
    } on PlatformException catch (e) {
      throw ProjectException(e.message ?? 'Could not open the folder picker.');
    }
  }

  /// iOS only: "Save to Files" for a finished document. Returns the saved
  /// file's name, or null if cancelled.
  static Future<String?> exportFile(String name, Uint8List data) async {
    try {
      return await _channel.invokeMethod<String>('exportFile', {'name': name, 'data': data});
    } on PlatformException catch (e) {
      throw ProjectException(e.message ?? 'Could not save the file.');
    }
  }

  /// Creates the folder [name] inside [parent] and returns a store for it.
  /// Refuses if it already exists.
  static Future<SafStore> createChild(SafStore parent, String name) async {
    final existing = await parent.list(recursive: false);
    if (existing.any((e) => e.path == name)) {
      throw ProjectException('"$name" already exists there; not overwriting.');
    }
    await parent.mkdir(name);
    final base = parent.base.isEmpty ? name : '${parent.base}/$name';
    return SafStore(parent.treeUri, base: base, name: name);
  }

  // ------------------------------------------------------------ ProjectStore

  String _full(String rel) =>
      base.isEmpty ? rel : (rel.isEmpty ? base : '$base/$rel');

  Future<T?> _call<T>(String method, Map<String, Object?> args) async {
    try {
      return await _channel.invokeMethod<T>(method, {'treeUri': treeUri, ...args});
    } on PlatformException catch (e) {
      throw ProjectException(e.message ?? 'Storage access failed.');
    }
  }

  /// Everything below the folder; with [recursive] false only its direct children.
  @override
  Future<List<StoreEntry>> list({bool recursive = true}) async {
    final raw = await _call<List<Object?>>('list', {'path': base, 'recursive': recursive}) ?? const [];
    return [
      for (final e in raw)
        if (e is Map)
          StoreEntry(e['path'] as String, isDir: e['isDir'] == true),
    ];
  }

  @override
  Future<Uint8List> read(String relPath) async {
    final data = await _call<Uint8List>('read', {'path': _full(relPath)});
    if (data == null) throw ProjectException('Could not read $relPath');
    return data;
  }

  @override
  Future<void> write(String relPath, Uint8List data) =>
      _call<bool>('write', {'path': _full(relPath), 'data': data});

  @override
  Future<void> mkdir(String relPath) => _call<bool>('mkdir', {'path': _full(relPath)});

  @override
  Future<void> delete(String relPath) => _call<bool>('delete', {'path': _full(relPath)});
}
