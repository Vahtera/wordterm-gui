import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wordterm_gui/models/project.dart';
import 'package:wordterm_gui/storage/io_project_source.dart';
import 'package:wordterm_gui/storage/project_source.dart';

const source = IoProjectSource();

void main() {
  group('fixture projects via IoProjectSource', () {
    test('reads both scene string and scene object forms in order', () async {
      final folder = Directory('test/fixtures/both_scene_forms').absolute.path;
      final project = await _loadProject(folder);

      expect(project.chapters.map((c) => c.name), ['Ch1', 'Ch2']);
      expect(project.chapters[0].scenes.map((s) => s.name), ['Scene1']);
      expect(project.chapters[0].scenes.map((s) => s.file), ['Scene1']);
      expect(project.chapters[1].scenes.map((s) => s.name), ['Mapped', 'Scene2']);
      expect(project.chapters[1].scenes.map((s) => s.file), ['MappedFile', 'Scene2']);
    });

    test('keeps clashing scene names distinct across chapters', () async {
      final folder = Directory('test/fixtures/clashing_scene_name').absolute.path;
      final project = await _loadProject(folder);

      expect(project.chapters.map((c) => c.name), ['Alpha', 'Beta']);
      expect(
        project.chapters[0].scenes.map((s) => s.name),
        ['Shared Name'],
      );
      expect(
        project.chapters[1].scenes.map((s) => s.name),
        ['Shared Name'],
      );
    });

    test('opens a missing scene file as empty without crashing', () async {
      final folder = Directory('test/fixtures/missing_scene_file').absolute.path;
      final project = await _loadProject(folder);

      final present = _find(project, 'Ch1', 'Present');
      final absent = _find(project, 'Ch1', 'Absent');
      expect(present, isNotNull);
      expect(absent, isNotNull);

      final presentText = await _sceneText(folder, project, present);
      final absentText = await _sceneText(folder, project, absent);
      expect(presentText.text, contains('Present scene text'));
      expect(absentText.text, isEmpty);
      expect(absentText.missing, isTrue);
    });

    test('ignores unknown JSON keys', () async {
      final folder = Directory('test/fixtures/unknown_json_key').absolute.path;
      final project = await _loadProject(folder);

      expect(project.name, 'Unknown Key');
      expect(project.chapters.map((c) => c.name), ['Ch1']);
    });

    test('accepts a higher format version and exposes hasNewerFormat', () async {
      final folder =
          Directory('test/fixtures/higher_format_version').absolute.path;
      final project = await _loadProject(folder);

      expect(project.formatVersion, 2);
      expect(project.hasNewerFormat, isTrue);
    });

    test('errors when there are zero project JSON files', () async {
      final folder = Directory('test/fixtures/no_json_file').absolute.path;
      await expectLater(
        source.findProjectJson(folder),
        throwsA(
          isA<ProjectMetadataException>()
              .having((e) => e.fileCount, 'fileCount', 0),
        ),
      );
    });

    test('errors when there are multiple project JSON files', () async {
      final folder = Directory('test/fixtures/multiple_json_files').absolute.path;
      await expectLater(
        source.findProjectJson(folder),
        throwsA(
          isA<ProjectMetadataException>()
              .having((e) => e.fileCount, 'fileCount', 2),
        ),
      );
    });
  });
}

Future<Project> _loadProject(String folder) async {
  final metadataPath = await source.findProjectJson(folder);
  final metadataText = await source.readFileAsText(metadataPath);
  return Project.fromJson(jsonDecode(metadataText) as Map<String, dynamic>);
}

({int chapterIndex, int sceneIndex}) _find(
  Project project,
  String chapterName,
  String sceneName,
) {
  for (var chapterIndex = 0;
      chapterIndex < project.chapters.length;
      chapterIndex++) {
    final chapter = project.chapters[chapterIndex];
    if (chapter.name != chapterName) continue;
    for (var sceneIndex = 0;
        sceneIndex < chapter.scenes.length;
        sceneIndex++) {
      if (chapter.scenes[sceneIndex].name == sceneName) {
        return (chapterIndex: chapterIndex, sceneIndex: sceneIndex);
      }
    }
  }
  throw StateError('Scene $chapterName/$sceneName not found');
}

Future<({String text, bool missing})> _sceneText(
  String folder,
  Project project,
  ({int chapterIndex, int sceneIndex}) location,
) async {
  final chapter = project.chapters[location.chapterIndex];
  final scene = chapter.scenes[location.sceneIndex];
  final path = source.sceneFilePath(folder, chapter, scene);
  try {
    return (text: await source.readFileAsText(path), missing: false);
  } on ProjectFileNotFoundException {
    return (text: '', missing: true);
  }
}
