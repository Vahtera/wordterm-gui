// dart run tool/core_tests/recovery_test.dart <path to Examples folder>
import 'dart:io';

import 'package:wordterm_gui/core/errors.dart';
import 'package:wordterm_gui/core/model.dart';
import 'package:wordterm_gui/core/project.dart';
import 'package:wordterm_gui/core/session.dart';
import 'package:wordterm_gui/core/store.dart';
import 'package:wordterm_gui/core/workspace.dart';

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
  final examples = args.isNotEmpty ? args[0] : 'Examples';
  final tmp = Directory.systemTemp.createTempSync('wt-recover-test-').path;
  final base = '$tmp/sessions';

  String fresh(String name) {
    final d = '$tmp/$name';
    copyDir('$examples/Example', d);
    return d;
  }

  // A normal session leaves nothing behind.
  {
    final orig = fresh('normal');
    final ws = await Workspace.open(DirStore(orig), tempBase: base);
    ws.setText('typed');
    await ws.save();
    ws.dispose();
    check(Session.findRecoverable(base).isEmpty, 'nothing to recover after a normal close');
    check(Directory(base).listSync().isEmpty, 'working copy removed after a normal close');
  }

  // Crash with unsaved edits and structure changes.
  final orig = fresh('crash');
  late String sessionDir;
  late SceneRef edited;
  {
    final ws = await Workspace.open(DirStore(orig), tempBase: base);
    edited = ws.current!;
    ws.setText('unsaved words that must survive a crash');
    ws.addChapter('', 'Written Before Crash');
    ws.addScene('Written Before Crash', 'Scene A');
    ws.flush(); // the debounce timer would have done this within a second
    sessionDir = ws.session.dir;
    // ...and now the app dies: no save, no dispose.
  }

  var found = Session.findRecoverable(base);
  check(found.length == 1, 'one working copy to recover');
  check(found.first.label == 'Example', 'label kept: ${found.first.label}');
  check(found.first.changedFiles >= 2, 'changed files counted (${found.first.changedFiles})');
  check(found.first.storeDescription == orig, 'knows where the original lives');
  check(File(Project.sceneFile(orig, edited)).readAsStringSync() != 'unsaved words that must survive a crash',
      'original untouched by the crash');

  // Recover and save.
  {
    final s = Session.resume(found.first, DirStore(orig));
    final ws = Workspace.resume(s);
    check(ws.hasUnsavedChanges, 'recovered session starts as unsaved');
    ws.select(edited);
    check(ws.text == 'unsaved words that must survive a crash', 'recovered text is back');
    check(ws.meta.chapters.any((c) => c.name == 'Written Before Crash'), 'recovered structure is back');
    await ws.save();
    check(File(Project.sceneFile(orig, edited)).readAsStringSync() == 'unsaved words that must survive a crash',
        'recovered text saved to the original');
    check(Directory('$orig/Written Before Crash').existsSync(), 'recovered chapter saved');
    check(!ws.hasUnsavedChanges, 'clean after saving');
    ws.dispose();
    check(!Directory(sessionDir).existsSync(), 'recovered working copy removed after closing');
  }

  // Crash, then the original changes while the app is not running (Nextcloud sync, terminal Wordterm).
  final orig2 = fresh('outside');
  {
    final ws = await Workspace.open(DirStore(orig2), tempBase: base);
    ws.select(const SceneRef('Chapter1', 'Scene1'));
    ws.setText('my unsaved version');
    ws.flush();
  }
  File('$orig2/Chapter1/Scene1.txt').writeAsStringSync('edited elsewhere meanwhile');
  found = Session.findRecoverable(base);
  check(found.length == 1, 'second crash found');
  {
    final ws = Workspace.resume(Session.resume(found.first, DirStore(orig2)));
    var refused = false;
    try {
      await ws.save();
    } on OriginalChangedException {
      refused = true;
    }
    check(refused, 'outside change during the crash is still detected');
    check(File('$orig2/Chapter1/Scene1.txt').readAsStringSync() == 'edited elsewhere meanwhile',
        'original not overwritten silently');
    await ws.save(force: true);
    check(File('$orig2/Chapter1/Scene1.txt').readAsStringSync() == 'my unsaved version', 'forced save works');
    ws.dispose();
  }

  // Discarding.
  final orig3 = fresh('discard');
  {
    final ws = await Workspace.open(DirStore(orig3), tempBase: base);
    ws.setText('will be discarded');
    ws.flush();
  }
  found = Session.findRecoverable(base);
  check(found.length == 1, 'third crash found');
  Session.discard(found.first);
  check(Session.findRecoverable(base).isEmpty, 'discarded working copy is gone');

  // A crashed session with nothing unsaved is cleaned up silently.
  final orig4 = fresh('clean');
  {
    final ws = await Workspace.open(DirStore(orig4), tempBase: base);
    ws.select(const SceneRef('Chapter1', 'Scene1')); // browsing only
  }
  check(Session.findRecoverable(base).isEmpty, 'crash without edits needs no recovery');
  check(Directory(base).listSync().isEmpty, 'and its folder is removed');

  // Old folders without the marker are left alone unless they are stale.
  Directory('$base/session-old1/project').createSync(recursive: true);
  check(Session.findRecoverable(base).isEmpty && Directory('$base/session-old1').existsSync(),
      'young folder without marker is left alone');

  Directory(tmp).deleteSync(recursive: true);
  stdout.writeln('passed: $_pass, failed: $_fail');
  exit(_fail == 0 ? 0 : 1);
}
