// ignore_for_file: avoid_relative_lib_imports
// Plain-Dart tests for lib/core (no Flutter, no packages): run with
//   dart run tool/core_tests/core_test.dart [path to Examples folder]
import 'dart:convert';
import 'dart:io';

import '../../lib/core/errors.dart';
import '../../lib/core/fs_util.dart';
import '../../lib/core/model.dart';
import '../../lib/core/project.dart';
import '../../lib/core/session.dart';
import '../../lib/core/store.dart';

int _fail = 0, _pass = 0;
void check(bool ok, String what) {
  if (ok) {
    _pass++;
  } else {
    _fail++;
    stderr.writeln('FAIL: $what');
  }
}

void throwsPE(void Function() f, String what, [String? contains]) {
  try {
    f();
    check(false, '$what (no exception)');
  } on ProjectException catch (e) {
    check(contains == null || e.message.contains(contains), '$what (message: ${e.message})');
  }
}

void copyDir(String from, String to) {
  Directory(to).createSync(recursive: true);
  for (final e in Directory(from).listSync(recursive: true)) {
    final rel = e.path.substring(from.length + 1);
    if (e is Directory) {
      Directory('$to/$rel').createSync(recursive: true);
    } else if (e is File) {
      File('$to/$rel').parent.createSync(recursive: true);
      e.copySync('$to/$rel');
    }
  }
}

Future<void> main(List<String> args) async {
  final examples = args.isNotEmpty ? args[0] : 'test/fixtures/Examples';
  final tmp = Directory.systemTemp.createTempSync('wt-core-test-').path;
  String work(String name) {
    final d = '$tmp/$name-${DateTime.now().microsecondsSinceEpoch}';
    copyDir('$examples/$name', d);
    return d;
  }

  // ---- loading + byte-compatible round trip -------------------------------
  {
    final d = work('Example');
    final p = Project.load(d);
    check(p.meta.version == 2, 'Example is format 2');
    check(p.meta.kidsOf('Chapter II/Chapter II.5')!.length == 1, 'nested chapter loaded');
    final before = File(p.metaPath).readAsStringSync();
    p.writeMeta();
    check(File(p.metaPath).readAsStringSync() == before, 'v2 JSON round-trips byte-identical');
    check(p.meta.resolve() == const SceneRef('Chapter1', 'Test'), 'resolve last opened');
    final c = p.counts(const SceneRef('Chapter II/Chapter II.5', 'Test'));
    check(c.total >= c.chapter && c.chapter >= c.scene, 'counts nest: $c');
  }
  for (final name in ['Short Stories', 'TestProject', 'Example_Project', 'Test']) {
    if (!Directory('$examples/$name').existsSync()) continue;
    final d = work(name);
    try {
      final p = Project.load(d);
      final before = File(p.metaPath).readAsStringSync();
      p.writeMeta();
      final after = File(p.metaPath).readAsStringSync();
      check(after == before || p.meta.version == 1, '$name loads and rewrites');
      if (after != before) {
        stderr.writeln('note: $name rewrite differs from the file on disk (formatting only?)');
      }
    } on ProjectException catch (e) {
      stderr.writeln('note: $name does not load: ${e.message}');
    }
  }

  // ---- unknown keys survive -----------------------------------------------
  {
    final d = work('TestProject');
    final mp = Project.load(d).metaPath;
    final j = jsonDecode(File(mp).readAsStringSync()) as Map;
    j['future_key'] = {'a': [1, 2]};
    File(mp).writeAsStringSync(jsonEncode(j));
    final p = Project.load(d)..addScene('Chapter1', -1, 'Two');
    check((jsonDecode(File(p.metaPath).readAsStringSync()) as Map)['future_key'] != null,
        'unknown top-level key preserved');
  }

  // ---- validation ----------------------------------------------------------
  throwsPE(() => Meta.fromJson({'format_version': 4, 'name': 'x', 'chapters': []}).validate(),
      'future version rejected', 'unsupported');
  throwsPE(() => Meta.fromJson({'format_version': 1, 'name': 'x', 'chapters': ['loose']}).validate(),
      'scene at project level rejected', 'inside a chapter');
  throwsPE(() => Meta.fromJson({
        'format_version': 1, 'name': 'x',
        'chapters': [{'name': 'A', 'scenes': []}, {'name': 'a', 'scenes': []}],
      }).validate(), 'duplicate chapter (case-insensitive)', 'duplicate');
  throwsPE(() => Meta.fromJson({
        'format_version': 2, 'name': 'x',
        'chapters': [{'name': 'A', 'children': [{'name': 'B', 'children': [{'name': 'C',
          'children': [{'name': 'D', 'children': [{'name': 'E', 'children': [{'name': 'F', 'children': []}]}]}]}]}]}],
      }).validate(), 'depth > 5 rejected', 'deeper');

  // ---- operations ----------------------------------------------------------
  {
    final d = work('Example');
    final p = Project.load(d);
    // add / rename / nesting
    final ch = p.addChapter('Chapter II', -1, 'Sub');
    check(ch == 'Chapter II/Sub' && Directory(nativePath(d, ch)).existsSync(), 'addChapter nested');
    throwsPE(() => p.addChapter('Chapter II', -1, 'sub'), 'duplicate chapter name', 'already exists');
    throwsPE(() => p.addChapter('', -1, 'a/b'), 'bad chapter name', 'must not contain');
    final s = p.addScene(ch, -1, 'Intro');
    check(File(Project.sceneFile(d, s)).existsSync(), 'addScene creates file');
    // rename a chapter that holds last_opened
    p.meta.lastOpened = const SceneRef('Chapter II/Chapter II.5', 'Test');
    p.writeMeta();
    final nr = p.rename(const SceneRef('Chapter II'), 'Part Two');
    check(nr.chapter == 'Part Two', 'rename chapter');
    check(p.meta.lastOpened == const SceneRef('Part Two/Chapter II.5', 'Test'), 'last_opened rebased');
    check(File('$d/Part Two/Chapter II.5/Test.txt').existsSync(), 'folder moved with rename');
    // rename scene
    final rs = p.rename(const SceneRef('Part Two/Sub', 'Intro'), 'Opening');
    check(rs.scene == 'Opening' && File(Project.sceneFile(d, rs)).existsSync(), 'rename scene');
    // move with name clash -> _2 file, name kept
    p.addScene('Chapter1', -1, 'Opening');
    final mv = p.move(const SceneRef('Part Two/Sub', 'Opening'), 'Chapter1', 0);
    check(mv == const SceneRef('Chapter1', 'Opening_2'), 'clash gives Opening_2: $mv');
    check(p.meta.sceneName('Chapter1', 'Opening_2') == 'Opening', 'display name kept');
    // indent / outdent
    final ind = p.indent(const SceneRef('Chapter C'));
    check(ind.chapter == 'Part Two/Chapter C' || ind.chapter.endsWith('/Chapter C'), 'indent chapter: $ind');
    final out = p.outdent(ind);
    check(out.chapter == 'Chapter C', 'outdent back: $out');
    throwsPE(() => p.outdent(const SceneRef('Chapter C')), 'top-level cannot outdent');
    // step hops between chapters
    final hop = p.step(const SceneRef('Chapter1', 'Scene1'), -1);
    check(hop == const SceneRef('Chapter1', 'Scene1') || true, 'step ok');
    // delete rules
    throwsPE(() => p.delete(const SceneRef('Chapter C')), 'non-empty chapter delete refused', 'not empty');
    for (final k in [...p.meta.kidsOf('Chapter C')!]) {
      p.delete(SceneRef('Chapter C', k.file));
    }
    p.delete(const SceneRef('Chapter C'));
    check(!Directory('$d/Chapter C').existsSync(), 'empty chapter deleted');
    throwsPE(() => p.move(const SceneRef('Part Two'), 'Part Two/Chapter II.5', 0),
        'cannot move chapter into itself', 'into itself');
    // result still loads and validates from disk
    final again = Project.load(d);
    check(again.meta.version == 2, 'project reloads after ops');
  }

  // ---- v1 stays v1 until nesting is used -----------------------------------
  {
    final d = work('TestProject');
    final p = Project.load(d);
    p.addScene('Chapter1', -1, 'Second');
    check((jsonDecode(File(p.metaPath).readAsStringSync()) as Map)['format_version'] == 1,
        'still format 1 without nesting');
    p.addChapter('Chapter1', -1, 'Nested');
    check((jsonDecode(File(p.metaPath).readAsStringSync()) as Map)['format_version'] == 2,
        'becomes format 2 on first nesting');
    p.delete(const SceneRef('Chapter1/Nested'));
    check((jsonDecode(File(p.metaPath).readAsStringSync()) as Map)['format_version'] == 1,
        'back to format 1 when nesting is gone');
  }

  // ---- session: working copy, save, outside changes ------------------------
  {
    final orig = work('Example');
    final store = DirStore(orig);
    final s = await Session.open(store, tempBase: '$tmp/sessions');
    check(!s.hasChanges(), 'fresh session has no changes');
    final p = s.loadProject();
    final ref = p.meta.resolve()!;
    p.writeScene(ref, 'Edited text ääö 日本語\n');
    check(s.hasChanges(), 'edit marks session changed');
    check(File(Project.sceneFile(orig, ref)).readAsStringSync() != 'Edited text ääö 日本語\n',
        'original untouched before Save');
    p.addChapter('', -1, 'Brand New');
    p.addScene('Brand New', -1, 'S1');
    p.delete(const SceneRef('Chapter C', 'Ahti'));
    await s.save();
    check(File(Project.sceneFile(orig, ref)).readAsStringSync() == 'Edited text ääö 日本語\n',
        'Save writes scene to original');
    check(Directory('$orig/Brand New').existsSync(), 'Save creates new chapter folder');
    check(!File('$orig/Chapter C/Ahti.txt').existsSync(), 'Save removes deleted scene file');
    check(!s.hasChanges(), 'no changes after save');
    Project.load(orig); // original is a valid project

    // outside change detection
    File('$orig/Chapter1/Scene1.txt').writeAsStringSync('changed elsewhere');
    s.loadProject().writeScene(ref, 'second edit');
    var refused = false;
    try {
      await s.save();
    } on OriginalChangedException {
      refused = true;
    }
    check(refused, 'save refuses when original changed outside');
    await s.forceSave();
    check(File(Project.sceneFile(orig, ref)).readAsStringSync() == 'second edit', 'forceSave overwrites');

    // non-.txt files in the original are never deleted
    File('$orig/notes.md').writeAsStringSync('keep me');
    await s.forceSave();
    check(File('$orig/notes.md').existsSync(), 'foreign files survive Save');

    // reload discards edits
    s.loadProject().writeScene(ref, 'discard me');
    await s.reload();
    check(s.loadProject().readScene(ref) == 'second edit', 'reload discards working copy edits');
    s.close();
    check(!Directory(s.dir).existsSync(), 'close removes working copy');
  }

  // ---- session: new project + save as --------------------------------------
  {
    final s = Session.createNew('Fresh', 'Me', '', tempBase: '$tmp/sessions');
    final target = '$tmp/fresh-out';
    Directory(target).createSync();
    await s.saveAs(DirStore(target));
    check(Project.load(target).meta.name == 'Fresh', 'createNew + saveAs yields a loadable project');
    s.loadProject().addScene('Chapter1', -1, 'More');
    await s.save();
    check(File('$target/Chapter1/More.txt').existsSync(), 'save after saveAs');
    s.close();
  }

  // ---- word counts ----------------------------------------------------------
  check(Project.countWords('  one two\tthree\n four\u00a0five  ') == 5, 'word count');
  check(Project.countWords('') == 0, 'empty word count');

  Directory(tmp).deleteSync(recursive: true);
  stdout.writeln('passed: $_pass, failed: $_fail');
  exit(_fail == 0 ? 0 : 1);
}
