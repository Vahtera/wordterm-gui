import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wordterm_gui/settings/wordterm_config.dart';

void main() {
  test('reads only supported identity, path, theme, keys, and overrides', () {
    const text = 'author_name = "Anna"\n'
        'default_save_path = "/writing"\n'
        'theme = "ocean"\n'
        'autosave = true\n'
        'autosave_interval = 5\n'
        '[keys]\n'
        'switch_pane = "f4"\n'
        'screenwriter = "ctrl+f"\n'
        'unknown_action = "f8"\n'
        '[themes.ocean]\n'
        'editor_background = "#123456"\n';
    final config = WordtermConfig.parse(text);

    expect(config.authorName, 'Anna');
    expect(config.defaultSavePath, '/writing');
    expect(config.themeId, 'ocean');
    expect(config.keys['switch_pane'], 'f4');
    expect(config.keys['screenwriter'], 'ctrl+f');
    expect(config.keys['help'], 'ctrl+h');
    expect(config.keys, isNot(contains('unknown_action')));
    expect(config.themeOverrides['ocean']?['editor_background'], '#123456');
    expect(config.resolveTheme()['editor_background'], 0xFF123456);
  });

  test('uses Wordterm defaults when keys and optional fields are absent', () {
    final config = WordtermConfig.parse('author_name = "Writer"\n');

    expect(config.authorName, 'Writer');
    expect(config.themeId, 'default');
    expect(config.keys['switch_pane'], 'tab');
    expect(config.keys['screenwriter'], 'ctrl+0');
  });

  test('ignores invalid and conflicting Wordterm hotkeys with a warning', () {
    final config = WordtermConfig.parse(
      '[keys]\nscreenwriter = "esc"\nhelp = "tab"\n',
    );

    expect(config.keys['screenwriter'], 'ctrl+0');
    expect(config.keys['help'], 'ctrl+h');
    expect(config.warning, contains('Ignored key binding'));
  });

  test('honors XDG_CONFIG_HOME for the Linux config location', () {
    expect(
      WordtermConfig.defaultPath(
        environment: const {'XDG_CONFIG_HOME': '/tmp/config'},
      ),
      '/tmp/config/wordterm/config.toml',
    );
  });

  test('reads neighboring theme.conf without modifying Wordterm config files',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('wordterm-config-test-');
    addTearDown(() => directory.delete(recursive: true));
    final configFile = File('${directory.path}/config.toml');
    final themeFile = File('${directory.path}/theme.conf');
    const configText = 'theme = "user"\n';
    const themeText = '[theme]\nnavigator_background = "#123456"\n';
    await configFile.writeAsString(configText);
    await themeFile.writeAsString(themeText);

    final config = await WordtermConfig.load(path: configFile.path);

    expect(config.themeId, 'user');
    expect(config.themeConfText, themeText);
    expect(config.resolveTheme()['navigator_background'], 0xFF123456);
    expect(await configFile.readAsString(), configText);
    expect(await themeFile.readAsString(), themeText);
  });
}
