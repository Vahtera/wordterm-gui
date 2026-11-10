import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/project.dart';

class AppSettings {
  AppSettings(this._preferences);

  static const _recentProjectsKey = 'recentProjects';
  static const _maximumRecentProjects = 8;

  final SharedPreferences _preferences;

  static Future<AppSettings> load() async {
    return AppSettings(await SharedPreferences.getInstance());
  }

  List<String> get recentProjects =>
      _preferences.getStringList(_recentProjectsKey) ?? const [];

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
