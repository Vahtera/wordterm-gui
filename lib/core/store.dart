import 'dart:io';
import 'dart:typed_data';

import 'errors.dart';
import 'fs_util.dart';

/// One entry of a project folder, path relative to the project root, "/"-separated.
class StoreEntry {
  const StoreEntry(this.path, {required this.isDir, this.fingerprint});
  final String path;
  final bool isDir;

  /// Opaque value that changes whenever the file's content changes (a WebDAV
  /// ETag). Stores that have one let the session skip re-downloading files
  /// that did not change; null means "unknown, compare the content".
  final String? fingerprint;
}

/// Where the *original* project lives: a normal folder on desktop, an Android
/// SAF tree, an iOS security-scoped folder. The app never edits it directly;
/// a [Session] copies it into a local working copy and only syncs back on Save,
/// so a store only needs these few dumb operations.
abstract interface class ProjectStore {
  /// Every file and directory below the root (root itself excluded).
  Future<List<StoreEntry>> list();
  Future<Uint8List> read(String relPath);

  /// Creates or replaces a file. Parent directories already exist.
  Future<void> write(String relPath, Uint8List data);
  Future<void> mkdir(String relPath);

  /// Deletes a file or an empty directory.
  Future<void> delete(String relPath);

  /// Human-readable location, for messages.
  String get description;
}

/// [ProjectStore] over an ordinary directory (Linux, macOS, Windows, and the
/// app's own folders on mobile).
class DirStore implements ProjectStore {
  DirStore(this.path);
  final String path;

  @override
  String get description => path;

  @override
  Future<List<StoreEntry>> list() async {
    if (!Directory(path).existsSync()) {
      throw ProjectException('$path is not a directory');
    }
    final t = listTreeSync(path);
    return [
      for (final d in t.dirs) StoreEntry(d, isDir: true),
      for (final f in t.files) StoreEntry(f, isDir: false),
    ];
  }

  @override
  Future<Uint8List> read(String relPath) =>
      File(nativePath(path, relPath)).readAsBytes();

  @override
  Future<void> write(String relPath, Uint8List data) async =>
      writeFileAtomic(nativePath(path, relPath), data);

  @override
  Future<void> mkdir(String relPath) async =>
      Directory(nativePath(path, relPath)).createSync(recursive: true);

  @override
  Future<void> delete(String relPath) async {
    final p = nativePath(path, relPath);
    if (FileSystemEntity.isDirectorySync(p)) {
      Directory(p).deleteSync(); // fails if not empty
    } else {
      File(p).deleteSync();
    }
  }
}
