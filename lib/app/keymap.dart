// Key bindings, mirroring Wordterm's internal/settings/settings.go so the GUI
// and the terminal app agree. Pure Dart.

class KeyAction {
  const KeyAction(this.id, this.label, this.defaultKey, {this.navOnly = false});
  final String id, label, defaultKey;

  /// Only fires while the navigator has focus, so printable keys are allowed.
  final bool navOnly;
}

const keyActions = <KeyAction>[
  KeyAction('help', 'Help / keys', 'ctrl+h'),
  KeyAction('switch_pane', 'Switch pane', 'tab'),
  KeyAction('screenwriter', 'Focus (screenwriter) mode', 'ctrl+0'),
  KeyAction('save', 'Save project', 'ctrl+s'),
  KeyAction('quit', 'Quit', 'ctrl+q'),
  KeyAction('rename', 'Rename item', 'ctrl+r', navOnly: true),
  KeyAction('move_up', 'Move item up', 'ctrl+up', navOnly: true),
  KeyAction('move_down', 'Move item down', 'ctrl+down', navOnly: true),
  KeyAction('indent', 'Indent item', 'ctrl+right', navOnly: true),
  KeyAction('outdent', 'Outdent item', 'ctrl+left', navOnly: true),
  KeyAction('add_scene', 'Add scene', 'ctrl++', navOnly: true),
  KeyAction('add_chapter', 'Add chapter', 'ctrl+shift++', navOnly: true),
  KeyAction('delete', 'Delete item', 'ctrl+-', navOnly: true),
];

KeyAction? findKeyAction(String id) {
  for (final a in keyActions) {
    if (a.id == id) return a;
  }
  return null;
}

/// Defaults of earlier Wordterm versions. A stored binding equal to one of
/// them was never customised and moves to the new default.
const legacyKeyDefaults = <String, String>{
  'help': 'f1',
  'switch_pane': 'f3',
  'screenwriter': 'f11',
  'save': 'f10',
  'rename': 'f2',
  'move_up': 'f5',
  'move_down': 'f6',
  'add_scene': '+',
  'delete': '-',
};

/// Keys that always keep their editing/navigation meaning.
const reservedKeys = <String>{
  'up', 'down', 'left', 'right', 'enter', 'backspace', 'delete', 'home', 'end',
  'pgup', 'pgdown', 'shift+tab', 'ctrl+z', 'ctrl+y', 'ctrl+a', 'ctrl+c',
  'ctrl+x', 'ctrl+v', 'shift+left', 'shift+right', 'shift+up', 'shift+down',
  'shift+home', 'shift+end', 'shift+pgup', 'shift+pgdown',
  'ctrl+shift+left', 'ctrl+shift+right',
};

/// Same as the defaults in [keyActions], as a compile-time constant (checked
/// against it by tool/core_tests/keymap_test.dart).
const Map<String, String> defaultKeyMap = {
  'help': 'ctrl+h',
  'switch_pane': 'tab',
  'screenwriter': 'ctrl+0',
  'save': 'ctrl+s',
  'quit': 'ctrl+q',
  'rename': 'ctrl+r',
  'move_up': 'ctrl+up',
  'move_down': 'ctrl+down',
  'indent': 'ctrl+right',
  'outdent': 'ctrl+left',
  'add_scene': 'ctrl++',
  'add_chapter': 'ctrl+shift++',
  'delete': 'ctrl+-',
};

Map<String, String> defaultKeys() => {...defaultKeyMap};

bool _isPrintable(String key) => key == 'space' || key.runes.length == 1;

/// Why [key] cannot be bound to [id] given the [current] bindings, or null.
String? keyError(String id, String key, Map<String, String> current) {
  final a = findKeyAction(id);
  if (a == null) return 'unknown action "$id"';
  if (key == 'esc') return 'Esc is reserved';
  if (key.isEmpty || reservedKeys.contains(key)) {
    return '"$key" cannot be used: it is needed for editing and navigation';
  }
  if (!a.navOnly && _isPrintable(key)) {
    return '"$key" would block typing; use a function key or a Ctrl/Alt combination';
  }
  for (final o in keyActions) {
    if (o.id != id && current[o.id] == key) {
      return '$key is already used by "${o.label}"';
    }
  }
  return null;
}

/// Bindings from a Wordterm config.toml `[keys]` table, resolved like
/// Wordterm itself does (legacy defaults migrate, old "add" means add_scene,
/// invalid or conflicting entries are ignored with a warning).
({Map<String, String> keys, List<String> warnings}) resolveFileKeys(
    Map<String, String> raw) {
  final keys = defaultKeys();
  final warnings = <String>[];
  final input = {...raw};
  if (input.containsKey('add') && !input.containsKey('add_scene')) {
    input['add_scene'] = input['add']!;
  }
  for (final a in keyActions) {
    final v = input[a.id]?.trim().toLowerCase();
    if (v == null || v == a.defaultKey || v == legacyKeyDefaults[a.id]) continue;
    final err = keyError(a.id, v, keys);
    if (err == null) {
      keys[a.id] = v;
    } else {
      warnings.add('Ignored key binding for ${a.label}: $err');
    }
  }
  return (keys: keys, warnings: warnings);
}

/// Applies the GUI's own overrides on top of [base]; invalid ones are skipped.
Map<String, String> applyKeyOverrides(
    Map<String, String> base, Map<String, String> overrides) {
  final keys = {...base};
  for (final a in keyActions) {
    final v = overrides[a.id];
    if (v == null) continue;
    if (keyError(a.id, v, keys) == null) keys[a.id] = v;
  }
  return keys;
}
