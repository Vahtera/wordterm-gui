import 'package:toml/toml.dart';

const themeColorFields = <String>[
  'editor_background',
  'navigator_background',
  'overlay_background',
  'editor_foreground',
  'navigator_foreground',
  'overlay_foreground',
  'title_foreground',
  'frame_foreground',
];

const themeOptions = <(String, String)>[
  ('default', 'Default'),
  ('high-contrast', 'High-contrast'),
  ('pastel', 'Pastel'),
  ('sakura', 'Sakura'),
  ('ocean', 'Ocean'),
  ('user', 'User theme.conf'),
];

class ThemePalette {
  const ThemePalette(this.colors, {this.warnings = const []});

  final Map<String, int?> colors;
  final List<String> warnings;

  int? operator [](String field) => colors[field];
}

class ThemeConfig {
  const ThemeConfig._();

  static const _builtIns = <String, Map<String, String>>{
    'high-contrast': {
      'editor_background': 'black',
      'navigator_background': 'black',
      'overlay_background': 'black',
      'navigator_foreground': 'bright_white',
      'editor_foreground': 'bright_white',
      'overlay_foreground': 'bright_white',
      'title_foreground': 'bright_yellow',
      'frame_foreground': 'bright_green',
    },
    'pastel': {
      'editor_background': 'black',
      'navigator_background': 'dark_gray',
      'overlay_background': 'dark_gray',
      'navigator_foreground': '#aec6cf',
      'editor_foreground': '#fff1d6',
      'overlay_foreground': '#b5ead7',
      'title_foreground': '#ffdac1',
      'frame_foreground': '#c7ceea',
    },
    'sakura': {
      'editor_background': 'black',
      'navigator_background': 'dark_gray',
      'overlay_background': 'dark_gray',
      'navigator_foreground': '#ffd1dc',
      'editor_foreground': '#ffd1dc',
      'overlay_foreground': '#ff9999',
      'title_foreground': '#ff9999',
      'frame_foreground': '#ffd1dc',
    },
    'ocean': {
      'editor_background': '#08161f',
      'navigator_background': '#0d2433',
      'overlay_background': '#123247',
      'navigator_foreground': '#8fe3cf',
      'editor_foreground': '#d7f3ff',
      'overlay_foreground': '#bfe6ff',
      'title_foreground': '#4dd0e1',
      'frame_foreground': '#3b82c4',
    },
  };

  static const _palette = <String, int>{
    'black': 0xFF000000,
    'dark_gray': 0xFF3A3A3A,
    'gray': 0xFF808080,
    'light_gray': 0xFFC0C0C0,
    'white': 0xFFFFFFFF,
    'bright_white': 0xFFFFFFFF,
    'dark_red': 0xFF8B0000,
    'red': 0xFFE03C31,
    'light_red': 0xFFFF8A80,
    'bright_red': 0xFFFF0000,
    'dark_green': 0xFF006400,
    'green': 0xFF2ECC40,
    'light_green': 0xFF90EE90,
    'bright_green': 0xFF00FF00,
    'dark_blue': 0xFF00008B,
    'blue': 0xFF3B82F6,
    'light_blue': 0xFF9ECBFF,
    'bright_blue': 0xFF5C5CFF,
    'dark_yellow': 0xFFB8860B,
    'yellow': 0xFFFFD600,
    'light_yellow': 0xFFFFF59D,
    'bright_yellow': 0xFFFFFF00,
    'dark_cyan': 0xFF008B8B,
    'cyan': 0xFF00BCD4,
    'light_cyan': 0xFFA5F3FC,
    'bright_cyan': 0xFF00FFFF,
    'dark_magenta': 0xFF8B008B,
    'magenta': 0xFFD946EF,
    'light_magenta': 0xFFF0ABFC,
    'bright_magenta': 0xFFFF00FF,
    'dark_orange': 0xFFCC5500,
    'orange': 0xFFFF9800,
    'light_orange': 0xFFFFCC80,
    'dark_pink': 0xFFC2185B,
    'pink': 0xFFFF7EB6,
    'light_pink': 0xFFFFC0D9,
    'dark_purple': 0xFF4A148C,
    'purple': 0xFF9C27B0,
    'light_purple': 0xFFCE93D8,
    'dark_brown': 0xFF5D4037,
    'brown': 0xFF8D6E63,
    'light_brown': 0xFFBCAAA4,
    'dark_teal': 0xFF00695C,
    'teal': 0xFF009688,
    'light_teal': 0xFF80CBC4,
  };

  static ThemePalette resolve(
    String themeId, {
    String? themeConfText,
    Map<String, String> overrides = const {},
  }) {
    final normalizedId = themeId.trim().toLowerCase();
    final warnings = <String>[];
    Map<String, String> values;
    Map<String, int> customColors = const {};

    if (normalizedId == 'user') {
      if (themeConfText == null) {
        warnings.add('theme.conf was not found.');
        values = const {};
      } else {
        try {
          final decoded = TomlDocument.parse(themeConfText).toMap();
          customColors = _parseCustomColors(decoded['colors'], warnings);
          values = _stringTable(decoded['theme']);
        } on FormatException catch (error) {
          warnings.add('theme.conf could not be parsed: ${error.message}');
          values = const {};
        } catch (error) {
          warnings.add('theme.conf could not be parsed: $error');
          values = const {};
        }
      }
    } else if (normalizedId == 'default') {
      values = const {};
    } else if (_builtIns.containsKey(normalizedId)) {
      values = {
        ..._builtIns[normalizedId]!,
        for (final entry in overrides.entries)
          if (entry.value.trim().isNotEmpty) entry.key: entry.value,
      };
    } else {
      warnings.add('Unknown theme "$themeId".');
      values = const {};
    }

    final colors = <String, int?>{};
    for (final field in themeColorFields) {
      final value = values[field];
      if (value == null || value.trim().isEmpty || value == 'default') {
        colors[field] = null;
        continue;
      }
      final color = _resolveColor(value, customColors);
      if (color == null) {
        warnings.add('$field has unknown or invalid color "$value".');
      }
      colors[field] = color;
    }
    return ThemePalette(Map.unmodifiable(colors), warnings: warnings);
  }

  static Map<String, String> _stringTable(Object? value) {
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
  }

  static Map<String, int> _parseCustomColors(
    Object? value,
    List<String> warnings,
  ) {
    if (value is! Map) return const {};
    final colors = <String, int>{};
    for (final entry in value.entries) {
      if (entry.key is! String || entry.value is! String) continue;
      final color = _parseHex(entry.value as String);
      if (color == null) {
        warnings.add('Color "${entry.key}" has an invalid hex value.');
      } else {
        colors[(entry.key as String).replaceAll('-', '_').toLowerCase()] =
            color;
      }
    }
    return colors;
  }

  static int? _resolveColor(String value, Map<String, int> customColors) {
    final normalized = value.trim().toLowerCase();
    if (normalized == 'default' || normalized.isEmpty) return null;
    if (normalized.startsWith('#')) return _parseHex(normalized);
    final key = normalized.replaceAll('-', '_');
    return customColors[key] ?? _palette[key];
  }

  static int? _parseHex(String value) {
    final hex = value.startsWith('#') ? value.substring(1) : value;
    final expanded = hex.length == 3
        ? hex.split('').map((digit) => '$digit$digit').join()
        : hex;
    if (expanded.length != 6 || int.tryParse(expanded, radix: 16) == null) {
      return null;
    }
    return 0xFF000000 | int.parse(expanded, radix: 16);
  }
}
