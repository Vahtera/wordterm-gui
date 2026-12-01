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

  test('stores appearance and reader preferences in app settings', () async {
    final settings = await AppSettings.load();
    expect(settings.appearance, AppAppearance.system);
    expect(settings.readerTypeface, ReaderTypeface.serif);
    expect(settings.readerFontSize, 18);
    expect(settings.wordWrap, isTrue);
    expect(settings.themeId, 'default');
    expect(settings.navigatorWidth, 280);
    expect(settings.reopenLastProject, isFalse);

    await settings.setAppearance(AppAppearance.dark);
    await settings.setReaderTypeface(ReaderTypeface.monospace);
    await settings.setReaderFontSize(24);
    await settings.setWordWrap(false);
    await settings.setThemeId('ocean');
    await settings.setImportedThemeConf('[theme]\neditor_background = "black"');
    await settings.setNavigatorWidth(340);
    await settings.setReopenLastProject(true);

    expect(settings.appearance, AppAppearance.dark);
    expect(settings.readerTypeface, ReaderTypeface.monospace);
    expect(settings.readerFontSize, 24);
    expect(settings.wordWrap, isFalse);
    expect(settings.themeId, 'ocean');
    expect(settings.importedThemeConf, contains('editor_background'));
    expect(settings.navigatorWidth, 340);
    expect(settings.reopenLastProject, isTrue);
  });
}
