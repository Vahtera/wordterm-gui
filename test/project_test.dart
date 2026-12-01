import 'package:flutter_test/flutter_test.dart';
import 'package:wordterm_gui/models/project.dart';

void main() {
  group('Project.fromJson', () {
    test('parses scene strings and scene objects in metadata order', () {
      final project = Project.fromJson({
        'format_version': 1,
        'name': 'Example',
        'author': 'Writer',
        'author_info': 'Bio',
        'last_opened_scene': {'chapter': 'Chapter II', 'scene': 'Test'},
        'chapters': [
          {
            'name': 'Chapter1',
            'scenes': ['Scene1', 'Test'],
          },
          {
            'name': 'Chapter II',
            'scenes': [
              {'name': 'Test', 'file': 'Test_2'},
              'Test2',
            ],
          },
        ],
        'future_project_option': true,
      });

      expect(project.name, 'Example');
      expect(project.author, 'Writer');
      expect(project.authorInfo, 'Bio');
      expect(project.lastOpenedScene?.chapter, 'Chapter II');
      expect(project.lastOpenedScene?.scene, 'Test');
      expect(project.chapters.map((chapter) => chapter.name), [
        'Chapter1',
        'Chapter II',
      ]);
      expect(project.chapters[0].scenes[0].name, 'Scene1');
      expect(project.chapters[0].scenes[0].file, 'Scene1');
      expect(project.chapters[1].scenes[0].name, 'Test');
      expect(project.chapters[1].scenes[0].file, 'Test_2');
      expect(project.chapters[1].scenes[1].name, 'Test2');
    });

    test('defaults absent optional metadata', () {
      final project = Project.fromJson({
        'format_version': 1,
        'chapters': [],
      });

      expect(project.name, isEmpty);
      expect(project.author, isEmpty);
      expect(project.authorInfo, isEmpty);
      expect(project.lastOpenedScene, isNull);
    });

    test('accepts a higher format version and exposes a warning condition', () {
      final project = Project.fromJson({
        'format_version': 2,
        'chapters': [],
      });

      expect(project.formatVersion, 2);
      expect(project.hasNewerFormat, isTrue);
    });

    test('rejects a missing format version', () {
      expect(
        () => Project.fromJson({'chapters': []}),
        throwsFormatException,
      );
    });

    test('rejects a non-integer format version', () {
      expect(
        () => Project.fromJson({'format_version': '1', 'chapters': []}),
        throwsFormatException,
      );
    });

    test('rejects a missing chapters list', () {
      expect(
        () => Project.fromJson({'format_version': 1}),
        throwsFormatException,
      );
    });

    test('rejects malformed scene objects', () {
      expect(
        () => Project.fromJson({
          'format_version': 1,
          'chapters': [
            {
              'name': 'Chapter1',
              'scenes': [
                {'name': 'Scene1'}
              ]
            },
          ],
        }),
        throwsFormatException,
      );
    });
  });
}
