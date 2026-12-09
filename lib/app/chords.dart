// Parsing of Wordterm key bindings ("f10", "ctrl+q", "+", "ctrl++", "space").
// Pure Dart; the UI turns a [Chord] into a key match.

class Chord {
  const Chord({required this.key, this.ctrl = false, this.alt = false, this.shift = false});

  /// Lower-case: "f10", "space", or a single character.
  final String key;
  final bool ctrl, alt, shift;

  /// Function key number (1-24) or null.
  int? get functionKey {
    if (key.length >= 2 && key.startsWith('f')) {
      final n = int.tryParse(key.substring(1));
      if (n != null && n >= 1 && n <= 24) return n;
    }
    return null;
  }

  @override
  String toString() =>
      [if (ctrl) 'ctrl', if (alt) 'alt', if (shift) 'shift', key].join('+');
}

Chord? parseChord(String text) {
  var s = text.trim().toLowerCase();
  if (s.isEmpty) return null;
  var ctrl = false, alt = false, shift = false;
  String key;
  if (s == '+') {
    key = '+';
  } else {
    if (s.endsWith('++')) {
      key = '+';
      s = s.substring(0, s.length - 2);
    } else {
      final i = s.lastIndexOf('+');
      key = i < 0 ? s : s.substring(i + 1);
      s = i < 0 ? '' : s.substring(0, i);
    }
    for (final m in s.split('+').where((e) => e.isNotEmpty)) {
      switch (m) {
        case 'ctrl':
        case 'control':
          ctrl = true;
        case 'alt':
          alt = true;
        case 'shift':
          shift = true;
        default:
          return null;
      }
    }
  }
  if (key.isEmpty) return null;
  return Chord(key: key, ctrl: ctrl, alt: alt, shift: shift);
}
