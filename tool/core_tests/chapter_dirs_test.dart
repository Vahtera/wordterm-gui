// ignore_for_file: avoid_relative_lib_imports
// Chapters whose name differs from their folder name (format 3).
// dart run tool/core_tests/chapter_dirs_test.dart
import 'dart:convert';
import 'dart:io';

import '../../lib/core/errors.dart';
import '../../lib/core/model.dart';
import '../../lib/core/project.dart';
import '../../lib/core/store.dart';
import '../../lib/core/workspace.dart';

int _fail = 0, _pass = 0;
void check(bool ok, String what) {
  if (ok) {
    _pass++;
  } else {
    _fail++;
    stderr.writeln('FAIL: $what');
  }
}

void copyDir(String from, String to) {
  Directory(to).createSync(recursive: true);
  for (final e in Directory(from).listSync(recursive: true)) {
    final rel = e.path.substring(from.length + 1);
    if (e is Directory) {
      Directory('$to/$rel').createSync(recursive: true);
    } else if (e is File) {
      e.copySync('$to/$rel');
    }
  }
}

Map<String, Object?> readJson(Project p) =>
    jsonDecode(File(p.metaPath).readAsStringSync()) as Map<String, Object?>;

Future<void> main() async {
  final tmp = Directory.systemTemp.createTempSync('wt-dirs-').path;
  copyDir('test/fixtures/chapter_dirs', '$tmp/p');

  // ---- loading and reading ----
  final p = Project.load('$tmp/p');
  check(p.meta.version == 3, 'format 3 loads');
  const special = 'Why? Because: reasons';
  const sub = 'Why? Because: reasons/Sub: part 2?';
  check(p.meta.dirPath(sub) == 'Why Because reasons/Sub part 2', 'folder path of a nested special chapter');
  check(p.readScene(const SceneRef(special, 'Intro')) == 'intro text here\n', 'scene read through the chapter folder');
  check(p.readScene(const SceneRef(sub, 'Deep')) == 'deep words\n', 'nested scene read');
  final c = p.counts(const SceneRef(sub, 'Deep'));
  check(c.scene == 2 && c.chapter == 2 && c.total == 6, 'word counts across special chapters (${c.scene}/${c.chapter}/${c.total})');

  // ---- adding ----
  final who = p.addChapter('', -1, 'Who?');
  check(who == 'Who?' && Directory('$tmp/p/Who').existsSync(), 'new chapter "Who?" gets the folder "Who"');
  check((readJson(p)['chapters'] as List).any((c) => c is Map && c['name'] == 'Who?' && c['dir'] == 'Who'), '"dir" written');
  final who2 = p.addChapter('', -1, 'Who*'); // derives the same folder name as "Who?"
  check(who2 == 'Who*' && Directory('$tmp/p/Who_2').existsSync(), 'clashing folder gets a suffix: Who_2');
  final nested = p.addChapter(special, -1, 'What now?');
  check(Directory('$tmp/p/Why Because reasons/What now').existsSync(), 'sub-chapter folder inside the parent\'s folder');
  final s = p.addScene(nested, -1, 'Does it work?');
  check(File('$tmp/p/Why Because reasons/What now/Does it work.txt').existsSync(), 'scene file in the nested folder');
  p.writeScene(s, 'hello');
  check(File('$tmp/p/Why Because reasons/What now/Does it work.txt').readAsStringSync() == 'hello', 'scene written there');
  check(Project.load('$tmp/p').meta.kidsOf(nested)!.length == 1, 'project reloads from disk');

  // ---- renaming ----
  final r1 = p.rename(const SceneRef('Who?'), 'Who??'); // same derived folder: nothing moves on disk
  check(r1.chapter == 'Who??' && Directory('$tmp/p/Who').existsSync(), 'rename keeping the folder name');
  final r2 = p.rename(r1, 'Whom?');
  check(r2.chapter == 'Whom?' && Directory('$tmp/p/Whom').existsSync() && !Directory('$tmp/p/Who').existsSync(),
      'rename changes the folder with the derived name');
  p.rename(r2, 'Plain two');
  check(Directory('$tmp/p/Plain two').existsSync(), 'rename to a plain name');
  check(!(readJson(p)['chapters'] as List).any((c) => c is Map && c['name'] == 'Plain two' && c.containsKey('dir')),
      'no "dir" when the folder equals the name');
  try {
    p.rename(const SceneRef('Who*'), 'Plain two');
    check(false, 'duplicate chapter name must be refused');
  } on ProjectException {
    check(true, 'duplicate chapter name refused');
  }
  try {
    p.rename(const SceneRef('Who*'), 'a/b');
    check(false, '/ in a chapter name must be refused');
  } on ProjectException {
    check(true, '/ in a chapter name refused');
  }

  // ---- moving ----
  final mv = p.move(const SceneRef(sub), 'Plain', -1);
  check(mv.chapter == 'Plain/Sub: part 2?' && File('$tmp/p/Plain/Sub part 2/Deep.txt').existsSync(), 'special chapter moved with its content');
  check(p.readScene(const SceneRef('Plain/Sub: part 2?', 'Deep')) == 'deep words\n', 'scene readable after the move');
  final back = p.outdent(mv);
  check(back.chapter == 'Sub: part 2?' && Directory('$tmp/p/Sub part 2').existsSync(), 'outdent to the top level');
  // a folder-name clash at the destination: the folder gets a suffix, the name stays
  p.addChapter('Plain', -1, 'Sub part 2'); // plain name = folder name "Sub part 2" inside Plain
  final clash = p.move(back, 'Plain', -1);
  check(clash.chapter == 'Plain/Sub: part 2?' && Directory('$tmp/p/Plain/Sub part 2_2').existsSync(),
      'clashing folder renamed on move (Sub part 2_2)');
  final sceneMoved = p.move(const SceneRef(special, 'Intro'), 'Plain/Sub: part 2?', -1);
  check(File('$tmp/p/Plain/Sub part 2_2/Intro.txt').existsSync(), 'scene moved into a chapter with a different folder name');
  check(sceneMoved.chapter == 'Plain/Sub: part 2?', 'its reference uses the chapter names');

  // ---- deleting ----
  try {
    p.delete(const SceneRef('Plain/Sub: part 2?'));
    check(false, 'non-empty chapter must not be deleted');
  } on ProjectException {
    check(true, 'non-empty chapter refused');
  }
  p.delete(sceneMoved);
  p.delete(const SceneRef('Plain/Sub: part 2?', 'Deep'));
  p.delete(const SceneRef('Plain/Sub: part 2?'));
  check(!Directory('$tmp/p/Plain/Sub part 2_2').existsSync(), 'empty special chapter deleted with its folder');

  // ---- the version only rises when needed ----
  copyDir('test/fixtures/Examples/TestProject', '$tmp/t');
  final t = Project.load('$tmp/t');
  check(readJson(t)['format_version'] == 1, 'plain project is format 1');
  t.addChapter('', -1, 'Special?');
  check(readJson(t)['format_version'] == 3, 'a chapter with its own folder makes it format 3');
  t.rename(const SceneRef('Special?'), 'Special');
  check(readJson(t)['format_version'] == 1, 'and back to format 1 when no chapter needs it');

  // ---- bad files ----
  void expectLoadFails(String what, Map<String, Object?> json, String contains) {
    final d = Directory.systemTemp.createTempSync('wt-dirs-bad-').path;
    Directory('$d/Ch').createSync();
    File('$d/P.json').writeAsStringSync(jsonEncode(json));
    String? msg;
    try {
      Project.load(d);
    } on ProjectException catch (e) {
      msg = e.message;
    }
    check(msg != null && msg.contains(contains), '$what: $msg');
    Directory(d).deleteSync(recursive: true);
  }

  expectLoadFails('unsafe folder name refused', {
    'format_version': 3, 'name': 'P',
    'chapters': [{'name': 'A?', 'dir': 'A?', 'children': []}],
  }, 'folder of chapter');
  expectLoadFails('two chapters, one folder refused', {
    'format_version': 3, 'name': 'P',
    'chapters': [{'name': 'A?', 'dir': 'Ch', 'children': []}, {'name': 'B?', 'dir': 'ch', 'children': []}],
  }, 'use the folder');
  expectLoadFails('missing folder reported', {
    'format_version': 3, 'name': 'P',
    'chapters': [{'name': 'A?', 'dir': 'Nope', 'children': []}],
  }, 'Nope');

  // ---- through the workspace and a save to a store ----
  copyDir('test/fixtures/chapter_dirs', '$tmp/orig');
  final ws = await Workspace.open(DirStore('$tmp/orig'), tempBase: '$tmp/sessions');
  ws.select(const SceneRef(special, 'Intro'));
  ws.setText('edited in the workspace');
  final nc = ws.addChapter('', 'Brand new?');
  ws.addScene(nc.chapter, 'First');
  await ws.save();
  check(File('$tmp/orig/Why Because reasons/Intro.txt').readAsStringSync() == 'edited in the workspace',
      'edit saved into the chapter folder');
  check(File('$tmp/orig/Brand new/First.txt').existsSync(), 'new special chapter saved with its folder');
  check(Project.load('$tmp/orig').meta.chapters.any((c) => c.name == 'Brand new?'), 'saved project loads');
  ws.dispose();

  Directory(tmp).deleteSync(recursive: true);
  stdout.writeln('passed: $_pass, failed: $_fail');
  exit(_fail == 0 ? 0 : 1);
}
