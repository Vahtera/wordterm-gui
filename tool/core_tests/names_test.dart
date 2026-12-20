// ignore_for_file: avoid_relative_lib_imports
// Scene display names vs file names.  dart run tool/core_tests/names_test.dart
import 'dart:convert';
import 'dart:io';

import '../../lib/core/names.dart';
import '../../lib/core/project.dart';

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

void main() {
  // display names: anything printable
  check(displayNameProblem('You are a - what?') == null, '? allowed in a display name');
  check(displayNameProblem('Magic Doesn\'t "Sizzle!"') == null, 'quotes allowed in a display name');
  check(displayNameProblem('a/b\\c:d*e|f<g>h') == null, 'even path characters are fine in a display name');
  check(displayNameProblem('') != null && displayNameProblem('   ') != null, 'empty name refused');
  check(displayNameProblem('two\nlines') != null, 'line break refused');
  // project names stay strict (they are file names); chapter names are display names with a separate folder
  check(nameProblem('What?') != null && nameProblem('a/b') != null, 'project names stay file-safe');
  check(chapterNameProblem('Why? Because: reasons') == null, '? and : allowed in a chapter name');
  check(chapterNameProblem('a/b') != null, '/ not allowed in a chapter name (it separates names in paths)');
  check(folderNameFor('Why? Because: reasons') == 'Why Because reasons', 'folder name derived from a chapter name');
  check(folderNameFor('The end...') == 'The end', 'trailing dots are cut from folder names');
  check(folderNameFor('???') == 'Chapter' && folderNameFor('NUL') == 'NUL_', 'folder names: empty and reserved');
  for (final n in ['What?', 'a:b', 'End.', 'CON', '...', 'ä ö?']) {
    check(nameProblem(folderNameFor(n)) == null, 'folder name of "$n" is always valid');
  }

  // file stems derived from names
  check(fileStemFor('You are a - what?') == 'You are a - what', 'stem drops ?');
  check(fileStemFor('Magic Doesn\'t "Sizzle!"') == 'Magic Doesn\'t Sizzle!', 'stem drops quotes, keeps ! and \'');
  check(fileStemFor('a/b\\c:d*e|f<g>h') == 'abcdefgh', 'stem drops every illegal character');
  check(fileStemFor('  spaced   out  ') == 'spaced out', 'stem trims and collapses spaces');
  check(fileStemFor('???') == 'Scene', 'empty stem becomes "Scene"');
  check(fileStemFor('..') == 'Scene', 'dots only becomes "Scene"');
  check(fileStemFor('CON') == 'CON_', 'reserved Windows name gets a suffix');
  check(fileStemFor('I probably shouldn\'t have...') == 'I probably shouldn\'t have...', 'trailing dots kept (".txt" follows)');
  check(fileStemFor('x' * 150).runes.length == 100, 'stem is capped at 100 characters');
  for (final n in ['What?', '"', 'a:b', 'CON', 'ok name', '...', 'ä ö å ?']) {
    check(sceneFileProblem(fileStemFor(n)) == null, 'stem of "$n" is always a valid file name');
  }
  check(sceneFileProblem('I probably shouldn\'t have...') == null, 'trailing dots allowed in a scene file');
  check(sceneFileProblem('what?') != null, '? not allowed in a scene file');

  // the project from the report loads, as is
  final tmp = Directory.systemTemp.createTempSync('wt-names-').path;
  copyDir('test/fixtures/display_names', '$tmp/p');
  final p = Project.load('$tmp/p');
  check(p.meta.kidsOf('Magewar')!.map((k) => k.name).contains('You are a - what?'), 'report example loads');

  // operations with awkward names
  final r1 = p.addScene('Magewar', -1, 'Does it work?');
  check(r1.scene == 'Does it work' && File(Project.sceneFile('$tmp/p', r1)).existsSync(), 'add: file stem derived from the name');
  check(p.meta.sceneName('Magewar', r1.scene) == 'Does it work?', 'add: display name kept');
  final r2 = p.addScene('Magewar', -1, 'Does it work');
  check(r2.scene == 'Does it work_2', 'add: clashing stem gets a suffix (${r2.scene})');
  final r3 = p.rename(r2, 'Does it work!?');
  check(p.meta.sceneName('Magewar', r3.scene) == 'Does it work!?' && r3.scene == 'Does it work!', 'rename: name and stem change (${r3.scene})');
  final r4 = p.rename(r3, 'Does it work!??'); // only the ?s differ: stem and file stay
  check(r4 == r3, 'rename: same stem keeps the same file');
  p.addChapter('', -1, 'Other');
  final mv = p.move(r1, 'Other', -1);
  check(mv.scene == 'Does it work' && p.meta.sceneName('Other', mv.scene) == 'Does it work?', 'move: stem and name survive');

  // what is written: object form only where name and file differ
  final json = jsonDecode(File(p.metaPath).readAsStringSync()) as Map;
  final first = (json['chapters'] as List).first as Map;
  final kids = (first['children'] ?? first['scenes']) as List; // format 1 writes "scenes"
  check(kids.any((k) => k is Map && k['name'] == 'You are a - what?' && k['file'] == 'You are a - what'),
      'written as {name, file} where they differ');
  check(kids.contains('Intro'), 'written as a plain string where they do not');
  Project.load('$tmp/p'); // still a valid project

  // chapter names accept ? too: the folder gets a derived name
  final ch = p.addChapter('', -1, 'Why?');
  check(ch == 'Why?' && Directory('$tmp/p/Why').existsSync(), 'chapter "Why?" lives in the folder "Why"');

  Directory(tmp).deleteSync(recursive: true);
  stdout.writeln('passed: $_pass, failed: $_fail');
  exit(_fail == 0 ? 0 : 1);
}
