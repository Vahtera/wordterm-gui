import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wordterm_gui/models/project.dart';
import 'package:wordterm_gui/settings/app_settings.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('keeps recent projects newest-first and without duplicates', () async {
    final settings = await AppSettings.load();
    await settings.rememberProject('/projects/one');
    await settings.rememberProject('/projects/two');
    await settings.rememberProject('/projects/one');

    expect(settings.recentProjects, ['/projects/one', '/projects/two']);
  });

  test('stores the last scene separately for each project', () async {
    final settings = await AppSettings.load();
    await settings.setLastOpenedScene(
      '/projects/one',
      const LastOpenedScene(chapter: 'Chapter II', scene: 'Test'),
    );

    expect(settings.lastOpenedScene('/projects/one')?.chapter, 'Chapter II');
    expect(settings.lastOpenedScene('/projects/one')?.scene, 'Test');
    expect(settings.lastOpenedScene('/projects/two'), isNull);
  });
}
