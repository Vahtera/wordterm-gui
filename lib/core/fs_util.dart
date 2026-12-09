import 'dart:io';
import 'dart:typed_data';

final String _sep = Platform.pathSeparator;
int _tmpCounter = 0;

bool isTempName(String name) =>
    name.startsWith('.wordterm-') && name.endsWith('.tmp');

String nativePath(String root, String relSlash) => relSlash.isEmpty
    ? root
    : '$root$_sep${relSlash.split('/').join(_sep)}';

bool pathExists(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) !=
    FileSystemEntityType.notFound;

/// Writes to a temp file next to [path], flushes, then renames over it, so
/// readers (and a crash) never see a half-written file.
void writeFileAtomic(String path, List<int> data) {
  final dir = File(path).parent.path;
  final tmp = File('$dir$_sep.wordterm-${pid}-${_tmpCounter++}.tmp');
  try {
    final raf = tmp.openSync(mode: FileMode.write);
    try {
      raf.writeFromSync(data);
      raf.flushSync();
    } finally {
      raf.closeSync();
    }
    tmp.renameSync(path);
  } catch (_) {
    try {
      if (tmp.existsSync()) tmp.deleteSync();
    } catch (_) {}
    rethrow;
  }
}

/// Relative slash-separated paths of the files and directories under [root]
/// (temp files excluded).
({List<String> files, List<String> dirs}) listTreeSync(String root) {
  final files = <String>[], dirs = <String>[];
  final prefix = root.endsWith(_sep) ? root : '$root$_sep';
  for (final e in Directory(root).listSync(recursive: true, followLinks: false)) {
    final rel = e.path.substring(prefix.length).replaceAll(_sep, '/');
    if (e is Directory) {
      dirs.add(rel);
    } else if (e is File && !isTempName(rel.split('/').last)) {
      files.add(rel);
    }
  }
  return (files: files, dirs: dirs);
}

bool bytesEqual(List<int>? a, List<int>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Reads a whole tree into memory: file path -> bytes, directory path + "/" -> null.
Map<String, Uint8List?> readTreeSync(String root) {
  final t = listTreeSync(root);
  return {
    for (final d in t.dirs) '$d/': null,
    for (final f in t.files) f: File(nativePath(root, f)).readAsBytesSync(),
  };
}

bool sameTree(Map<String, Uint8List?> a, Map<String, Uint8List?> b) {
  if (a.length != b.length) return false;
  for (final e in a.entries) {
    if (!b.containsKey(e.key) || !bytesEqual(e.value, b[e.key])) return false;
  }
  return true;
}
