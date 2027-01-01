import 'dart:io';

import 'package:toml/toml.dart';

import '../app/keymap.dart';
import 'theme_config.dart';

/// Wordterm's default key bindings (see lib/app/keymap.dart).
const Map<String, String> defaultWordtermKeys = defaultKeyMap;

class WordtermConfig {
  const WordtermConfig({
    this.authorName = '',
    this.defaultSavePath = '',
    this.language = 'en',
    this.themeId = 'default',
    this.keys = defaultWordtermKeys,
    this.themeOverrides = const {},
    this.themeConfText,
    this.warning,
  });

  final String authorName;
  final String defaultSavePath;
  final String themeId;

  /// Language of exported ePubs.
  final String language;
  final Map<String, String> keys;
  final Map<String, Map<String, String>> themeOverrides;
  final String? themeConfText;
  final String? warning;

  static String defaultPath({
    Map<String, String>? environment,
    String? home,
  }) {
    final env = environment ?? Platform.environment;
    final configHome = env['XDG_CONFIG_HOME'];
    if (configHome != null && configHome.isNotEmpty) {
      return '$configHome/wordterm/config.toml';
    }
    final userHome = home ?? Platform.environment['HOME'] ?? '';
    return '$userHome/.config/wordterm/config.toml';
  }

  static Future<WordtermConfig> load({String? path}) async {
    final configPath = path ?? defaultPath();
    final file = File(configPath);
    if (!await file.exists()) return const WordtermConfig();
    late final WordtermConfig config;
    try {
      config = parse(await file.readAsString());
    } on FormatException catch (error) {
      return WordtermConfig(
        warning: 'Wordterm config could not be parsed: ${error.message}',
      );
    } catch (error) {
      return WordtermConfig(
          warning: 'Wordterm config could not be read: $error');
    }

    String? themeConfText;
    var warning = config.warning;
    try {
      final themeFile = File('${file.parent.path}/theme.conf');
      if (await themeFile.exists()) {
        themeConfText = await themeFile.readAsString();
      }
    } catch (error) {
      warning = [warning, 'Wordterm theme.conf could not be read: $error']
          .whereType<String>()
          .join('; ');
    }
    return WordtermConfig(
      authorName: config.authorName,
      defaultSavePath: config.defaultSavePath,
      language: config.language,
      themeId: config.themeId,
      keys: config.keys,
      themeOverrides: config.themeOverrides,
      themeConfText: themeConfText,
      warning: warning,
    );
  }

  static WordtermConfig parse(String text) {
    final document = TomlDocument.parse(text).toMap();
    final resolved = resolveFileKeys(_stringTable(document['keys']));
    final keys = resolved.keys;
    final warnings = <String>[...resolved.warnings];
    final rawThemeOverrides = document['themes'];
    final themeOverrides = <String, Map<String, String>>{};
    if (rawThemeOverrides is Map) {
      for (final entry in rawThemeOverrides.entries) {
        if (entry.key is String) {
          themeOverrides[(entry.key as String).toLowerCase()] =
              _stringTable(entry.value);
        }
      }
    }
    return WordtermConfig(
      authorName: document['author_name'] is String
          ? document['author_name'] as String
          : '',
      defaultSavePath: document['default_save_path'] is String
          ? document['default_save_path'] as String
          : '',
      language: document['language'] is String ? document['language'] as String : 'en',
      themeId: document['theme'] is String
          ? (document['theme'] as String).toLowerCase()
          : 'default',
      keys: Map.unmodifiable(keys),
      themeOverrides: Map.unmodifiable(themeOverrides),
      warning: warnings.isEmpty ? null : warnings.join('; '),
    );
  }

  ThemePalette resolveTheme({String? themeConfText}) => ThemeConfig.resolve(
        themeId,
        themeConfText: themeConfText ?? this.themeConfText,
        overrides: themeOverrides[themeId] ?? const {},
      );

  static Map<String, String> _stringTable(Object? value) {
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
  }
}
