import 'dart:io';

import 'package:toml/toml.dart';

import 'theme_config.dart';

const defaultWordtermKeys = <String, String>{
  'help': 'f1',
  'switch_pane': 'f3',
  'screenwriter': 'f11',
  'save': 'f10',
  'reload': 'f9',
  'quit': 'ctrl+q',
  'rename': 'f2',
  'move_up': 'f5',
  'move_down': 'f6',
  'add': '+',
  'delete': '-',
};

const _keyActionOrder = [
  'help',
  'switch_pane',
  'screenwriter',
  'save',
  'reload',
  'quit',
  'rename',
  'move_up',
  'move_down',
  'add',
  'delete',
];

const _navigatorOnlyActions = {
  'rename',
  'move_up',
  'move_down',
  'add',
  'delete'
};
const _reservedKeys = {
  'up',
  'down',
  'left',
  'right',
  'enter',
  'backspace',
  'delete',
  'home',
  'end',
  'pgup',
  'pgdown',
  'tab',
  'shift+tab',
  'ctrl+z',
  'ctrl+y',
  'ctrl+c',
};

class WordtermConfig {
  const WordtermConfig({
    this.authorName = '',
    this.defaultSavePath = '',
    this.themeId = 'default',
    this.keys = defaultWordtermKeys,
    this.themeOverrides = const {},
    this.themeConfText,
    this.warning,
  });

  final String authorName;
  final String defaultSavePath;
  final String themeId;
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
      themeId: config.themeId,
      keys: config.keys,
      themeOverrides: config.themeOverrides,
      themeConfText: themeConfText,
      warning: warning,
    );
  }

  static WordtermConfig parse(String text) {
    final document = TomlDocument.parse(text).toMap();
    final rawKeys = _stringTable(document['keys']);
    final keys = <String, String>{...defaultWordtermKeys};
    final warnings = <String>[];
    for (final action in _keyActionOrder) {
      final value = rawKeys[action];
      if (value == null) continue;
      final candidate = value.trim().toLowerCase();
      final error = _keyError(action, candidate, keys);
      if (error == null) {
        keys[action] = candidate;
      } else {
        warnings.add('Ignored key binding for $action: $error');
      }
    }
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

  static String? _keyError(
    String action,
    String key,
    Map<String, String> currentKeys,
  ) {
    if (key == 'esc') return 'Esc is reserved.';
    if (key.isEmpty || _reservedKeys.contains(key)) {
      return '"$key" is reserved for navigation or editing.';
    }
    final printable = key == 'space' || key.runes.length == 1;
    if (!_navigatorOnlyActions.contains(action) && printable) {
      return 'printable keys would interfere with typing.';
    }
    final conflict = currentKeys.entries
        .where((entry) => entry.key != action && entry.value == key)
        .firstOrNull;
    if (conflict != null) {
      return 'the key is already assigned to ${conflict.key}.';
    }
    return null;
  }
}
