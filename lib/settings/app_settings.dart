import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/project.dart';

enum AppAppearance { system, light, dark }

enum ReaderTypeface { serif, monospace }

class AppSettings {
  AppSettings(this._preferences);

  static const _recentProjectsKey = 'recentProjects';
  static const _maximumRecentProjects = 8;
  static const _appearanceKey = 'appearance';
  static const _readerFontSizeKey = 'readerFontSize';
  static const _readerTypefaceKey = 'readerTypeface';
  static const _wordWrapKey = 'wordWrap';

  final SharedPreferences _preferences;

  static Future<AppSettings> load() async {
    return AppSettings(await SharedPreferences.getInstance());
  }

  List<String> get recentProjects =>
      _preferences.getStringList(_recentProjectsKey) ?? const [];

  AppAppearance get appearance {
    final value = _preferences.getString(_appearanceKey);
    return AppAppearance.values.firstWhere(
      (mode) => mode.name == value,
      orElse: () => AppAppearance.system,
    );
  }

  Future<void> setAppearance(AppAppearance value) =>
      _preferences.setString(_appearanceKey, value.name);

  double get readerFontSize =>
      (_preferences.getDouble(_readerFontSizeKey) ?? 18).clamp(12, 36);

  Future<void> setReaderFontSize(double value) =>
      _preferences.setDouble(_readerFontSizeKey, value.clamp(12, 36));

  ReaderTypeface get readerTypeface {
    final value = _preferences.getString(_readerTypefaceKey);
    return ReaderTypeface.values.firstWhere(
      (typeface) => typeface.name == value,
      orElse: () => ReaderTypeface.serif,
    );
  }

  Future<void> setReaderTypeface(ReaderTypeface value) =>
      _preferences.setString(_readerTypefaceKey, value.name);

  bool get wordWrap => _preferences.getBool(_wordWrapKey) ?? true;

  Future<void> setWordWrap(bool value) =>
      _preferences.setBool(_wordWrapKey, value);

  Future<void> rememberProject(String folderPath) async {
    final recent = recentProjects
        .where((projectPath) => projectPath != folderPath)
        .toList();
    recent.insert(0, folderPath);
    await _preferences.setStringList(
      _recentProjectsKey,
      recent.take(_maximumRecentProjects).toList(growable: false),
    );
  }

  LastOpenedScene? lastOpenedScene(String folderPath) {
    final value = _preferences.getString(_lastSceneKey(folderPath));
    if (value == null) {
      return null;
    }

    try {
      final json = jsonDecode(value);
      if (json is Map<String, dynamic> &&
          json['chapter'] is String &&
          json['scene'] is String) {
        return LastOpenedScene(
          chapter: json['chapter'] as String,
          scene: json['scene'] as String,
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  Future<void> setLastOpenedScene(
    String folderPath,
    LastOpenedScene scene,
  ) {
    return _preferences.setString(
      _lastSceneKey(folderPath),
      jsonEncode({'chapter': scene.chapter, 'scene': scene.scene}),
    );
  }

  String _lastSceneKey(String folderPath) =>
      'lastOpenedScene.${base64Url.encode(utf8.encode(folderPath))}';
}
