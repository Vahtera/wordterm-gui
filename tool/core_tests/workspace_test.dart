// ignore_for_file: avoid_relative_lib_imports
// dart run tool/core_tests/workspace_test.dart [path to Examples folder]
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

Future<void> main(List<String> args) async {
  final examples = args.isNotEmpty ? args[0] : 'test/fixtures/Examples';
  final tmp = Directory.systemTemp.createTempSync('wt-ws-test-').path;
  final orig = '$tmp/Example';
  copyDir('$examples/Example', orig);
  final base = '$tmp/sessions';

  final progress = <int>[];
  var progressTotal = 0;
  final ws = await Workspace.open(DirStore(orig), tempBase: base, onProgress: (done, total) {
    progress.add(done);
    progressTotal = total;
  });
  check(progress.isNotEmpty && progress.first == 0 && progress.last == progressTotal && progressTotal > 0,
      'open reports progress up to the total (${progress.length} calls, total $progressTotal)');
  check(ws.current == const SceneRef('Chapter1', 'Test'), 'opens last scene');
  check(!ws.hasUnsavedChanges, 'clean on open');

  // browsing does not make it dirty
  ws.select(const SceneRef('Chapter C', 'Perkele'));
  check(!ws.hasUnsavedChanges, 'select does not dirty');

  // typing
  var ticks = 0;
  ws.textChanged.addListener(() => ticks++);
  ws.setText('one two three four');
  check(ws.hasUnsavedChanges && ticks == 1, 'typing dirties and ticks');
  check(ws.counts().scene == 4, 'live scene count');
  final before = ws.counts().total;
  ws.setText('one two three four five six');
  check(ws.counts().total == before + 2, 'total follows the live count');
  check(File('$orig/Chapter C/Perkele.txt').readAsStringSync() != 'one two three four five six',
      'original untouched while typing');

  // switching scenes flushes into the working copy
  ws.select(const SceneRef('Chapter1', 'Scene1'));
  check(ws.project.readScene(const SceneRef('Chapter C', 'Perkele')) == 'one two three four five six',
      'switch flushes to working copy');
  ws.select(const SceneRef('Chapter C', 'Perkele'));
  check(ws.text == 'one two three four five six', 'reselect shows edited text');

  // current scene follows renames and moves
  final r = ws.rename(const SceneRef('Chapter C', 'Perkele'), 'Renamed');
  check(ws.current == r && ws.text == 'one two three four five six', 'current follows scene rename');
  final cr = ws.rename(const SceneRef('Chapter C'), 'Chapter D');
  check(ws.current == const SceneRef('Chapter D', 'Renamed'), 'current follows chapter rename: ${ws.current}');
  final nested = ws.addChapter('Chapter D', 'Inner');
  ws.addScene(nested.chapter, 'Deep');
  final z = ws.addScene('Chapter D', 'Z'); // sits right after the sub-chapter
  ws.select(z);
  ws.setText('one two three four five six');
  final moved = ws.indent(z);
  check(moved.chapter == 'Chapter D/Inner' && ws.current == moved, 'indent scene into sub-chapter: $moved');
  check(ws.text == 'one two three four five six', 'text intact after move');
  check(cr.chapter == 'Chapter D', 'rename returns new ref');
  final back = ws.outdent(moved);
  check(back.chapter == 'Chapter D' && ws.current == back, 'outdent brings it back: $back');
  ws.indent(back);

  // delete current scene falls back to another scene
  ws.delete(ws.current!);
  check(ws.current != null && ws.current != moved, 'deleting current opens another scene');

  // failed operation reports and keeps state
  try {
    ws.delete(const SceneRef('Chapter D'));
    check(false, 'non-empty chapter delete should fail');
  } on ProjectException {
    check(true, 'non-empty chapter delete fails');
  }

  // save writes to the original; hasUnsavedChanges clears
  await ws.save();
  check(!ws.hasUnsavedChanges, 'clean after save');
  check(Project.load(orig).meta.version == 2, 'original is a valid v2 project after save');
  check(File('$orig/Chapter D/Inner/Deep.txt').existsSync(), 'new nested scene saved');
  check(!Directory('$orig/Chapter C').existsSync(), 'old chapter folder gone from original');

  // reload discards
  ws.setText('temporary');
  await ws.reload();
  check(!ws.hasUnsavedChanges && ws.text != 'temporary', 'reload discards unsaved text');

  // outside change
  File('$orig/Chapter1/Scene1.txt').writeAsStringSync('from nextcloud');
  ws.setText('mine');
  var refused = false;
  try {
    await ws.save();
  } on OriginalChangedException {
    refused = true;
  }
  check(refused && ws.hasUnsavedChanges, 'outside change blocks save and stays dirty');
  await ws.save(force: true);
  check(!ws.hasUnsavedChanges, 'forced save clears dirty');

  // new project
  final target = '$tmp/NewOne';
  Directory(target).createSync();
  final nw = await Workspace.createNew(DirStore(target), name: 'NewOne', author: 'A', tempBase: base);
  check(nw.current == const SceneRef('Chapter1', 'Scene1'), 'new project opens first scene');
  nw.setText('hello world');
  await nw.save();
  check(File('$target/Chapter1/Scene1.txt').readAsStringSync() == 'hello world', 'new project saves text');

  ws.dispose();
  nw.dispose();
  Directory(tmp).deleteSync(recursive: true);
  stdout.writeln('passed: $_pass, failed: $_fail');
  exit(_fail == 0 ? 0 : 1);
}
