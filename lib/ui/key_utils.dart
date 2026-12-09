import 'dart:io';

import 'package:flutter/services.dart';

import '../app/chords.dart';

final Map<String, LogicalKeyboardKey> _named = {
  'tab': LogicalKeyboardKey.tab,
  'up': LogicalKeyboardKey.arrowUp,
  'down': LogicalKeyboardKey.arrowDown,
  'left': LogicalKeyboardKey.arrowLeft,
  'right': LogicalKeyboardKey.arrowRight,
  'enter': LogicalKeyboardKey.enter,
  'backspace': LogicalKeyboardKey.backspace,
  'delete': LogicalKeyboardKey.delete,
  'home': LogicalKeyboardKey.home,
  'end': LogicalKeyboardKey.end,
  'pgup': LogicalKeyboardKey.pageUp,
  'pgdown': LogicalKeyboardKey.pageDown,
  'space': LogicalKeyboardKey.space,
  'esc': LogicalKeyboardKey.escape,
};

final List<LogicalKeyboardKey> _functionKeys = [
  LogicalKeyboardKey.f1, LogicalKeyboardKey.f2, LogicalKeyboardKey.f3,
  LogicalKeyboardKey.f4, LogicalKeyboardKey.f5, LogicalKeyboardKey.f6,
  LogicalKeyboardKey.f7, LogicalKeyboardKey.f8, LogicalKeyboardKey.f9,
  LogicalKeyboardKey.f10, LogicalKeyboardKey.f11, LogicalKeyboardKey.f12,
  LogicalKeyboardKey.f13, LogicalKeyboardKey.f14, LogicalKeyboardKey.f15,
  LogicalKeyboardKey.f16, LogicalKeyboardKey.f17, LogicalKeyboardKey.f18,
  LogicalKeyboardKey.f19, LogicalKeyboardKey.f20, LogicalKeyboardKey.f21,
  LogicalKeyboardKey.f22, LogicalKeyboardKey.f23, LogicalKeyboardKey.f24,
];

bool _ctrlDown(HardwareKeyboard hk) =>
    hk.isControlPressed || (Platform.isMacOS && hk.isMetaPressed);

/// Does key-down event [e] (with the modifiers currently held) trigger [c]?
bool chordMatches(Chord c, KeyEvent e) {
  final hk = HardwareKeyboard.instance;
  if (_ctrlDown(hk) != c.ctrl || hk.isAltPressed != c.alt) return false;
  final key = e.logicalKey;

  final fn = c.functionKey;
  final named = fn != null ? _functionKeys[fn - 1] : _named[c.key];
  if (named != null) return key == named && hk.isShiftPressed == c.shift;

  if (c.key == '+' && key == LogicalKeyboardKey.numpadAdd) return true;
  if (c.key == '-' && key == LogicalKeyboardKey.numpadSubtract) return true;
  if (c.ctrl || c.alt) {
    // With a modifier the produced character is unreliable (control codes),
    // so compare the key's own label.
    return hk.isShiftPressed == c.shift && key.keyLabel.toLowerCase() == c.key;
  }
  final ch = e.character;
  if (ch != null && ch.toLowerCase() == c.key) return true;
  return key.keyLabel.toLowerCase() == c.key;
}

bool _isModifierKey(LogicalKeyboardKey k) =>
    k == LogicalKeyboardKey.controlLeft ||
    k == LogicalKeyboardKey.controlRight ||
    k == LogicalKeyboardKey.shiftLeft ||
    k == LogicalKeyboardKey.shiftRight ||
    k == LogicalKeyboardKey.altLeft ||
    k == LogicalKeyboardKey.altRight ||
    k == LogicalKeyboardKey.metaLeft ||
    k == LogicalKeyboardKey.metaRight ||
    k == LogicalKeyboardKey.altGraph ||
    k == LogicalKeyboardKey.capsLock ||
    k == LogicalKeyboardKey.numLock ||
    k == LogicalKeyboardKey.scrollLock ||
    k == LogicalKeyboardKey.fn;

/// The chord string ("ctrl+shift+up", "f4", "+") for what the user just
/// pressed, or null for a lone modifier key.
String? chordFromEvent(KeyEvent e) {
  final key = e.logicalKey;
  if (_isModifierKey(key)) return null;
  final hk = HardwareKeyboard.instance;
  final ctrl = _ctrlDown(hk), alt = hk.isAltPressed, shift = hk.isShiftPressed;

  String? name;
  var needsShift = true; // printable keys alone don't record shift
  final fi = _functionKeys.indexOf(key);
  if (fi >= 0) {
    name = 'f${fi + 1}';
  } else if (key == LogicalKeyboardKey.numpadAdd) {
    name = '+';
  } else if (key == LogicalKeyboardKey.numpadSubtract) {
    name = '-';
  } else {
    for (final entry in _named.entries) {
      if (entry.value == key) name = entry.key;
    }
  }
  if (name == null) {
    final raw = (ctrl || alt) ? key.keyLabel : (e.character ?? key.keyLabel);
    final label = raw.toLowerCase();
    if (label.runes.length != 1) return null;
    name = label;
    needsShift = ctrl || alt;
  }
  return [
    if (ctrl) 'ctrl',
    if (alt) 'alt',
    if (shift && needsShift) 'shift',
    name,
  ].join('+');
}
