import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wordterm_gui/models/chapter.dart';
import 'package:wordterm_gui/models/scene.dart';
import 'package:wordterm_gui/storage/io_project_source.dart';

void main() {
  late Directory tempDirectory;
  const source = IoProjectSource();

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('wordterm-test-');
  });

  tearDown(() async {
    await tempDirectory.delete(recursive: true);
  });

  group('IoProjectSource', () {
    test('lists direct files and finds the single project JSON', () async {
      await File(p.join(tempDirectory.path, 'Example.json'))
          .writeAsString('{}');
      await File(p.join(tempDirectory.path, 'notes.txt')).writeAsString('text');
      await Directory(p.join(tempDirectory.path, 'Chapter1')).create();

      final files = await source.listFiles(tempDirectory.path);

      expect(files, containsAll(['Example.json', 'notes.txt']));
      expect(files, isNot(contains('Chapter1')));
      expect(
        await source.findProjectJson(tempDirectory.path),
        p.join(tempDirectory.path, 'Example.json'),
      );
    });

    test('reports when no project JSON exists', () async {
      await expectLater(
        source.findProjectJson(tempDirectory.path),
        throwsA(
          isA<ProjectMetadataException>()
              .having((error) => error.fileCount, 'fileCount', 0)
              .having((error) => error.message, 'message', contains('none')),
        ),
      );
    });

    test('reports when multiple project JSON files exist', () async {
      await File(p.join(tempDirectory.path, 'one.json')).create();
      await File(p.join(tempDirectory.path, 'two.json')).create();

      await expectLater(
        source.findProjectJson(tempDirectory.path),
        throwsA(
          isA<ProjectMetadataException>()
              .having((error) => error.fileCount, 'fileCount', 2),
        ),
      );
    });

    test('reads UTF-8 text and normalizes CRLF line endings', () async {
      final file = File(p.join(tempDirectory.path, 'scene.txt'));
      await file
          .writeAsBytes([0x68, 0xC3, 0xA9, 0x0D, 0x0A, 0x6C, 0x69, 0x6E, 0x65]);

      expect(await source.readFileAsText(file.path), 'h\u00e9\nline');
    });

    test('preserves Nordic characters from Wordterm UTF-8 scenes', () async {
      final file = File(p.join(tempDirectory.path, 'nordic.txt'));
      await file.writeAsString('TÖTTÖRÖÖ');

      expect(await source.readFileAsText(file.path), 'TÖTTÖRÖÖ');
    });
  });

  group('resolveSceneFilePath', () {
    test('uses the chapter folder and scene file name', () {
      final chapter = Chapter(name: 'Chapter II', scenes: const []);
      const scene = Scene(name: 'Test', file: 'Test_2');

      expect(
        resolveSceneFilePath(tempDirectory.path, chapter, scene),
        p.join(tempDirectory.path, 'Chapter II', 'Test_2.txt'),
      );
    });

    test('rejects paths that escape the project folder', () {
      final chapter = Chapter(name: '..', scenes: const []);
      const scene = Scene(name: 'private', file: 'private');

      expect(
        () => resolveSceneFilePath(tempDirectory.path, chapter, scene),
        throwsArgumentError,
      );
    });
  });
}
