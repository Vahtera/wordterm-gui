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
