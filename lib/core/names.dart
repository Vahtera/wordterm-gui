import 'errors.dart';

// Port of internal/project/names.go: names must be safe as a file or
// directory name on Linux, Windows and macOS.

final Set<String> _reserved = {
  'con', 'prn', 'aux', 'nul',
  for (var i = 1; i <= 9; i++) ...['com$i', 'lpt$i'],
};

const String _badChars = '<>:"/\\|?*';

/// Returns a description of what is wrong with [n], or null if it is fine.
String? nameProblem(String n) {
  if (n.isEmpty || n.trim() != n) {
    return 'name "$n" must not be empty or start/end with spaces';
  }
  if (n == '.' || n == '..') return 'name "$n" is not allowed';
  if (n.runes.length > 100) return 'name is longer than 100 characters';
  if (n.endsWith('.')) return 'name "$n" must not end with a dot';
  for (final r in n.runes) {
    final ch = String.fromCharCode(r);
    if (r < 32 || _badChars.contains(ch)) {
      return 'name "$n" contains the character "$ch", which is not allowed';
    }
  }
  if (_reserved.contains(n.split('.').first.toLowerCase())) {
    return 'name "$n" is reserved on Windows';
  }
  return null;
}

void validateName(String n) {
  final p = nameProblem(n);
  if (p != null) throw ProjectException(p);
}

/// A *scene's display name* is only ever shown, never used as a file name (the
/// scene's `file` field holds that), so any printable text is fine; it just must
/// not be empty or contain control characters (a line break would break the list).
String? displayNameProblem(String n) {
  if (n.trim().isEmpty) return 'name must not be empty';
  if (n.runes.length > 200) return 'name is longer than 200 characters';
  for (final r in n.runes) {
    if (r < 32 || r == 0x7f) return 'name must not contain control characters or line breaks';
  }
  return null;
}

/// Why [stem] cannot be the file name of a scene (".txt" is added to it), or null.
/// Like [nameProblem] but trailing dots are fine, since the file ends in ".txt".
String? sceneFileProblem(String stem) {
  if (stem.isEmpty || stem.trim() != stem) {
    return 'scene file name "$stem" must not be empty or start/end with spaces';
  }
  if (stem == '.' || stem == '..') return 'scene file name "$stem" is not allowed';
  if (stem.runes.length > 100) return 'scene file name is longer than 100 characters';
  for (final r in stem.runes) {
    final ch = String.fromCharCode(r);
    if (r < 32 || _badChars.contains(ch)) {
      return 'scene file name "$stem" contains the character "$ch", which is not allowed';
    }
  }
  if (_reserved.contains(stem.split('.').first.toLowerCase())) {
    return 'scene file name "$stem" is reserved on Windows';
  }
  return null;
}

/// A file name stem for a scene called [displayName]: the characters that are
/// not allowed in file names are dropped (`You are a - what?` becomes
/// `You are a - what`). Never empty, always accepted by [sceneFileProblem].
String fileStemFor(String displayName) {
  var s = String.fromCharCodes(
    displayName.runes.where((r) => r >= 32 && r != 0x7f && !_badChars.contains(String.fromCharCode(r))),
  ).replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.runes.length > 100) s = String.fromCharCodes(s.runes.take(100)).trim();
  if (s.isEmpty || s == '.' || s == '..') s = 'Scene';
  if (_reserved.contains(s.split('.').first.toLowerCase())) s = '${s}_';
  return s;
}

/// A chapter's display name: any printable text except "/", which separates
/// chapter names in paths. (The folder name is a separate, file-safe field.)
String? chapterNameProblem(String n) {
  final p = displayNameProblem(n);
  if (p != null) return p;
  if (n.contains('/')) return 'a chapter name must not contain "/"';
  return null;
}

/// A folder name for a chapter called [displayName]: characters that folder names
/// cannot contain are dropped, and trailing dots and spaces (not allowed on
/// Windows) are cut. Never empty, always accepted by [nameProblem].
String folderNameFor(String displayName) {
  var s = String.fromCharCodes(
    displayName.runes.where((r) => r >= 32 && r != 0x7f && !_badChars.contains(String.fromCharCode(r))),
  ).replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.runes.length > 100) s = String.fromCharCodes(s.runes.take(100));
  s = s.replaceAll(RegExp(r'[. ]+$'), '');
  if (s.isEmpty) s = 'Chapter';
  if (_reserved.contains(s.split('.').first.toLowerCase())) s = '${s}_';
  return s;
}
