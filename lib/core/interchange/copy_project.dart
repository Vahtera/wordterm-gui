import 'dart:io';

import '../fs_util.dart';
import '../store.dart';

/// Copies the project in the local folder [dir] into the empty [target] (a
/// folder picked on iPad, or on Nextcloud). The project .json goes last, so an
/// interrupted copy never looks like a finished project. On failure, what was
/// written is removed again as far as possible.
Future<void> copyProject(String dir, ProjectStore target) async {
  final tree = listTreeSync(dir);
  final dirs = tree.dirs..sort((a, b) => a.length.compareTo(b.length));
  final files = tree.files..sort((a, b) => a.endsWith('.json') ? 1 : (b.endsWith('.json') ? -1 : 0));
  final made = <String>[];
  try {
    for (final d in dirs) {
      await target.mkdir(d);
      made.add(d);
    }
    for (final f in files) {
      await target.write(f, File(nativePath(dir, f)).readAsBytesSync());
      made.add(f);
    }
  } catch (_) {
    for (final path in made.reversed) {
      try {
        await target.delete(path);
      } catch (_) {}
    }
    rethrow;
  }
}
