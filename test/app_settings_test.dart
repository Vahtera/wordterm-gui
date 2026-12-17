import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wordterm_gui/app/fonts.dart';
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

  test('editor font, line spacing and text width', () async {
    final settings = await AppSettings.load();
    expect(settings.editorFont, defaultFontId);
    expect(settings.editorLineHeight, 1.5);
    expect(settings.textWidth, TextWidth.medium);
    expect(settings.editorCustomFont, '');

    await settings.setEditorFont('lora');
    await settings.setEditorLineHeight(1.8);
    await settings.setTextWidth(TextWidth.wide);
    await settings.setEditorCustomFont('Palatino');
    expect(settings.editorFont, 'lora');
    expect(settings.editorLineHeight, 1.8);
    expect(settings.textWidth, TextWidth.wide);
    expect(settings.editorCustomFont, 'Palatino');

    await settings.setEditorLineHeight(9); // clamped
    expect(settings.editorLineHeight, 2.2);
    await settings.setEditorFont('no-such-font'); // unknown ids are ignored
    expect(settings.editorFont, defaultFontId);
  });

  test('the old monospace choice carries over to the new font setting', () async {
    final settings = await AppSettings.load();
    await settings.setReaderTypeface(ReaderTypeface.monospace);
    expect(settings.editorFont, 'jetbrainsmono');
  });

  test('asking before saving is on by default and can be turned off', () async {
    final settings = await AppSettings.load();
    expect(settings.confirmSave, isTrue);
    await settings.setConfirmSave(false);
    expect(settings.confirmSave, isFalse);
  });

  test('author name and default folders for new projects', () async {
    final settings = await AppSettings.load();
    expect(settings.authorName, '');
    expect(settings.defaultProjectFolder, '');
    expect(settings.lastProjectParent, '');
    await settings.setAuthorName('  Anna V.  ');
    await settings.setDefaultProjectFolder('/home/anna/Novels');
    await settings.setLastProjectParent('/home/anna/Other');
    expect(settings.authorName, 'Anna V.');
    expect(settings.defaultProjectFolder, '/home/anna/Novels');
    expect(settings.lastProjectParent, '/home/anna/Other');
  });
}
