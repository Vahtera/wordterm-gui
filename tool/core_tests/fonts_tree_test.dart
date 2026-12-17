// ignore_for_file: avoid_relative_lib_imports
// dart run tool/core_tests/fonts_tree_test.dart
import 'dart:io';

import '../../lib/app/fonts.dart';
import '../../lib/app/tree_rows.dart';
import '../../lib/core/model.dart';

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
  // ---- fonts ----
  final ids = editorFonts.map((f) => f.id).toList();
  check(ids.toSet().length == ids.length, 'font ids are unique');
  check(findEditorFont(defaultFontId) != null, 'default font exists');
  check(isKnownFontId('lora') && isKnownFontId(customFontId) && !isKnownFontId('comic'), 'known ids');
  final lit = resolveEditorFont('literata', '');
  check(lit.family == 'Literata' && lit.fallback.contains('serif'), 'bundled font resolves');
  check(resolveEditorFont('nonsense', '').family == 'Literata', 'unknown id falls back to the default');
  check(resolveEditorFont(customFontId, '  Palatino ').family == 'Palatino', 'custom name is trimmed');
  check(resolveEditorFont(customFontId, ' ').family == null, 'empty custom name means "no family"');
  check(editorFonts.where((f) => f.bundled).length == 6, 'six bundled fonts');
  check(TextWidth.full.maxWidth == null && TextWidth.narrow.maxWidth! < TextWidth.wide.maxWidth!, 'text widths');

  // ---- tree rows: everything starts collapsed ----
  final tree = [
    Node.chapter('A', [
      Node.scene('a1'),
      Node.chapter('A.1', [Node.scene('deep')]),
    ]),
    Node.chapter('B', [Node.scene('b1')]),
  ];
  var rows = flattenTree(tree, <String>{});
  check(rows.length == 2 && rows.every((r) => r.node.isChapter), 'collapsed: only chapters are shown');
  rows = flattenTree(tree, {'A'});
  check(rows.map((r) => r.node.name).join(',') == 'A,a1,A.1,B', 'expanding A shows its children, A.1 stays closed');
  rows = flattenTree(tree, {'A', 'A/A.1'});
  check(rows.map((r) => r.node.name).join(',') == 'A,a1,A.1,deep,B', 'nested expansion');
  check(rows[3].depth == 2, 'depth of a nested scene');
  rows = flattenTree(tree, {'A/A.1'}); // parent closed: nested open state has no effect
  check(rows.length == 2, 'a child cannot be seen while its parent is closed');

  stdout.writeln('passed: $_pass, failed: $_fail');
  exit(_fail == 0 ? 0 : 1);
}
