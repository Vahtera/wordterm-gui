// ignore_for_file: avoid_relative_lib_imports
// dart run tool/core_tests/keymap_test.dart
import 'dart:io';

import '../../lib/app/chords.dart';
import '../../lib/app/keymap.dart';

int _fail = 0, _pass = 0;
void check(bool ok, String what) {
  if (ok) {
    _pass++;
  } else {
    _fail++;
    stderr.writeln('FAIL: $what');
  }
}

void main() {
  // table consistency
  check(keyActions.length == defaultKeyMap.length, 'const map covers every action');
  for (final a in keyActions) {
    check(defaultKeyMap[a.id] == a.defaultKey, 'default for ${a.id}');
    check(parseChord(a.defaultKey) != null, 'default chord parses: ${a.defaultKey}');
  }
  final c = parseChord('ctrl+shift++')!;
  check(c.ctrl && c.shift && c.key == '+', 'ctrl+shift++ parses');
  final d = parseChord('ctrl+-')!;
  check(d.ctrl && d.key == '-', 'ctrl+- parses');
  check(parseChord('ctrl++')!.key == '+', 'ctrl++ parses');
  check(parseChord('tab')!.key == 'tab', 'tab parses');

  // file resolution
  var r = resolveFileKeys({});
  check(r.keys['delete'] == 'ctrl+-' && r.warnings.isEmpty, 'defaults');
  r = resolveFileKeys({'delete': '-', 'save': 'f10', 'help': 'f1'});
  check(r.keys['delete'] == 'ctrl+-' && r.keys['save'] == 'ctrl+s' && r.keys['help'] == 'ctrl+h',
      'legacy defaults migrate to the new ones');
  r = resolveFileKeys({'add': 'ctrl+n'});
  check(r.keys['add_scene'] == 'ctrl+n', 'old "add" key means add_scene');
  r = resolveFileKeys({'save': 'f4', 'screenwriter': 'esc', 'help': 'tab', 'quit': 'q'});
  check(r.keys['save'] == 'f4', 'valid custom key kept');
  check(r.keys['screenwriter'] == 'ctrl+0' && r.keys['help'] == 'ctrl+h' && r.keys['quit'] == 'ctrl+q',
      'esc, conflicts and printable global keys rejected');
  check(r.warnings.length == 3, 'three warnings: ${r.warnings}');
  r = resolveFileKeys({'delete': 'x'}); // nav-only actions may use printable keys
  check(r.keys['delete'] == 'x', 'nav-only printable key allowed');

  // overrides
  final base = resolveFileKeys({}).keys;
  var o = applyKeyOverrides(base, {'save': 'f2', 'quit': 'f2', 'rename': 'up'});
  check(o['save'] == 'f2', 'override applied');
  check(o['quit'] == 'ctrl+q', 'conflicting override skipped');
  check(o['rename'] == 'ctrl+r', 'reserved override skipped');
  check(keyError('save', 'ctrl+z', base) != null, 'ctrl+z reserved');
  check(keyError('delete', 'ctrl+s', base) != null, 'conflict with save reported');
  check(keyError('save', 'ctrl+s', base) == null, 'rebinding to itself is fine');

  stdout.writeln('passed: $_pass, failed: $_fail');
  exit(_fail == 0 ? 0 : 1);
}
