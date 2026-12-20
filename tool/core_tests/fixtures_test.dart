// ignore_for_file: avoid_relative_lib_imports
// Edge-case projects in test/fixtures (the folders next to Examples).
// dart run tool/core_tests/fixtures_test.dart
import 'dart:convert';
import 'dart:io';

import '../../lib/core/errors.dart';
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

Project? tryLoad(String name, [void Function(ProjectException e)? onError]) {
  try {
    return Project.load('test/fixtures/$name');
  } on ProjectException catch (e) {
    onError?.call(e);
    return null;
  }
}

void main() {
  final both = tryLoad('both_scene_forms');
  check(both != null, 'both_scene_forms loads');
  if (both != null) {
    check(both.meta.chapters.map((c) => c.name).join(',') == 'Ch1,Ch2', 'chapters in order');
    final ch2 = both.meta.chapters[1].kids;
    check(ch2.map((k) => k.name).join(',') == 'Mapped,Scene2', 'scene names, string and object form');
    check(ch2.map((k) => k.file).join(',') == 'MappedFile,Scene2', 'scene files, string and object form');
  }

  final clash = tryLoad('clashing_scene_name');
  check(clash != null && clash.meta.chapters.length == 2, 'same scene name in two chapters is fine');

  String? missing;
  final m = tryLoad('missing_scene_file', (e) => missing = e.message);
  check(m == null && missing != null && missing!.contains('Absent'),
      'a missing scene file is reported, like in terminal Wordterm ($missing)');

  final unknown = tryLoad('unknown_json_key');
  check(unknown != null && unknown.meta.extra['future_setting'] == 'ignored', 'unknown key is kept');
  if (unknown != null) {
    final copy = Directory.systemTemp.createTempSync('wt-fixture-').path;
    for (final e in Directory('test/fixtures/unknown_json_key').listSync(recursive: true)) {
      final rel = e.path.substring('test/fixtures/unknown_json_key'.length + 1);
      if (e is Directory) {
        Directory('$copy/$rel').createSync(recursive: true);
      } else if (e is File) {
        File('$copy/$rel').parent.createSync(recursive: true);
        e.copySync('$copy/$rel');
      }
    }
    final p = Project.load(copy)..addScene('Ch1', -1, 'Another');
    final written = jsonDecode(File(p.metaPath).readAsStringSync()) as Map;
    check(written['future_setting'] == 'ignored', 'unknown key survives a save');
    Directory(copy).deleteSync(recursive: true);
  }

  final names = tryLoad('display_names');
  check(names != null && names.meta.kidsOf('Magewar')!.length == 5,
      'scene names with ? and quotes, and a file ending in dots, load');

  final dirs = tryLoad('chapter_dirs');
  check(dirs != null && dirs.meta.version == 3 && dirs.meta.chapters.first.folder == 'Why Because reasons',
      'format 3 chapter with its own folder loads');

  final v2 = tryLoad('higher_format_version');
  check(v2 != null && v2.meta.version == 2, 'format 2 (flat chapters) loads');

  // a format newer than this app understands
  {
    final dir = Directory.systemTemp.createTempSync('wt-fixture-').path;
    Directory('$dir/Ch1').createSync();
    File('$dir/Ch1/Scene1.txt').writeAsStringSync('');
    File('$dir/P.json').writeAsStringSync(jsonEncode({
      'format_version': 99,
      'name': 'P',
      'chapters': [{'name': 'Ch1', 'scenes': ['Scene1']}],
    }));
    String? msg;
    try {
      Project.load(dir);
    } on ProjectException catch (e) {
      msg = e.message;
    }
    check(msg != null && msg.contains('unsupported'), 'too-new format is refused: $msg');
    Directory(dir).deleteSync(recursive: true);
  }

  String? none, many;
  tryLoad('no_json_file', (e) => none = e.message);
  tryLoad('multiple_json_files', (e) => many = e.message);
  check(none != null && none!.contains('no project'), 'no .json file: $none');
  check(many != null && many!.contains('several'), 'several .json files: $many');

  stdout.writeln('passed: $_pass, failed: $_fail');
  exit(_fail == 0 ? 0 : 1);
}
