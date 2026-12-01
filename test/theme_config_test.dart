import 'package:flutter_test/flutter_test.dart';
import 'package:wordterm_gui/settings/theme_config.dart';

void main() {
  test('default theme leaves all roles to the platform', () {
    final theme = ThemeConfig.resolve('default');

    expect(theme.colors.keys, containsAll(themeColorFields));
    expect(theme.colors.values.every((color) => color == null), isTrue);
    expect(theme.warnings, isEmpty);
  });

  test('resolves Wordterm built-in palette colors', () {
    final theme = ThemeConfig.resolve('sakura');

    expect(theme['editor_background'], 0xFF000000);
    expect(theme['navigator_background'], 0xFF3A3A3A);
    expect(theme['editor_foreground'], 0xFFFFD1DC);
    expect(theme['title_foreground'], 0xFFFF9999);
  });

  test('supports named, custom, shorthand hex, and default theme colors', () {
    const config = '''
[colors]
midnight = "#123"

[theme]
editor_background = "dark_blue"
navigator_background = "midnight"
editor_foreground = "#ABCDEF"
title_foreground = "default"
''';
    final theme = ThemeConfig.resolve('user', themeConfText: config);

    expect(theme['editor_background'], 0xFF00008B);
    expect(theme['navigator_background'], 0xFF112233);
    expect(theme['editor_foreground'], 0xFFABCDEF);
    expect(theme['title_foreground'], isNull);
    expect(theme.warnings, isEmpty);
  });

  test('invalid colors fall back to platform colors with warnings', () {
    const config = '''
[theme]
editor_background = "not-a-real-color"
''';
    final theme = ThemeConfig.resolve('user', themeConfText: config);

    expect(theme['editor_background'], isNull);
    expect(theme.warnings, hasLength(1));
    expect(theme.warnings.single, contains('editor_background'));
  });

  test('applies config overrides to built-in themes', () {
    final theme = ThemeConfig.resolve(
      'ocean',
      overrides: const {'editor_background': '#123456'},
    );

    expect(theme['editor_background'], 0xFF123456);
    expect(theme['navigator_background'], 0xFF0D2433);
  });
}
