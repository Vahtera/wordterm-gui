import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import '../app/fonts.dart';


enum AppAppearance { system, light, dark }

enum ReaderTypeface { serif, monospace }

class AppSettings {
  AppSettings(this._preferences);

  static const _recentProjectsKey = 'recentProjects';
  static const _maximumRecentProjects = 8;
  static const _appearanceKey = 'appearance';
  static const _themeIdKey = 'themeId';
  static const _themeConfKey = 'themeConfText';
  static const _readerFontSizeKey = 'readerFontSize';
  static const _readerTypefaceKey = 'readerTypeface';
  static const _editorFontKey = 'editorFont';
  static const _editorCustomFontKey = 'editorCustomFont';
  static const _editorLineHeightKey = 'editorLineHeight';
  static const _textWidthKey = 'textWidth';
  static const _wordWrapKey = 'wordWrap';
  static const _navigatorWidthKey = 'navigatorWidth';
  static const _reopenLastProjectKey = 'reopenLastProject';
  static const _keyOverridesKey = 'keyOverrides';
  static const _confirmSaveKey = 'confirmSave';
  static const _authorNameKey = 'authorName';
  static const _defaultProjectFolderKey = 'defaultProjectFolder';
  static const _lastProjectParentKey = 'lastProjectParent';
  static const _davServerKey = 'davServer';
  static const _davUserKey = 'davUser';
  static const _davLastFolderKey = 'davLastFolder';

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

  String? get savedThemeId => _preferences.getString(_themeIdKey);

  String get themeId => savedThemeId ?? 'default';

  Future<void> setThemeId(String value) =>
      _preferences.setString(_themeIdKey, value);

  String? get importedThemeConf => _preferences.getString(_themeConfKey);

  Future<void> setImportedThemeConf(String value) =>
      _preferences.setString(_themeConfKey, value);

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

  /// The editor font: an id from [editorFonts], or [customFontId]. Without a
  /// stored choice it follows the old serif/monospace setting.
  String get editorFont {
    final v = _preferences.getString(_editorFontKey);
    if (v != null && isKnownFontId(v)) return v;
    return readerTypeface == ReaderTypeface.monospace ? 'jetbrainsmono' : defaultFontId;
  }

  Future<void> setEditorFont(String id) => _preferences.setString(_editorFontKey, id);

  /// Font family name typed in by the user (used when [editorFont] is custom).
  String get editorCustomFont => _preferences.getString(_editorCustomFontKey) ?? '';

  Future<void> setEditorCustomFont(String name) =>
      _preferences.setString(_editorCustomFontKey, name);

  double get editorLineHeight =>
      (_preferences.getDouble(_editorLineHeightKey) ?? 1.5).clamp(1.2, 2.2);

  Future<void> setEditorLineHeight(double value) =>
      _preferences.setDouble(_editorLineHeightKey, value.clamp(1.2, 2.2));

  TextWidth get textWidth {
    final v = _preferences.getString(_textWidthKey);
    return TextWidth.values.firstWhere((w) => w.name == v, orElse: () => TextWidth.medium);
  }

  Future<void> setTextWidth(TextWidth value) =>
      _preferences.setString(_textWidthKey, value.name);

  /// Author of new projects, set in this app (empty: use Wordterm's config.toml, if any).
  String get authorName => _preferences.getString(_authorNameKey) ?? '';

  Future<void> setAuthorName(String value) => _preferences.setString(_authorNameKey, value.trim());

  /// Where new projects are created by default: a folder path, or on Android/iOS a
  /// remembered folder ("saf:..."). Empty: Wordterm's config.toml, else the last used folder.
  String get defaultProjectFolder => _preferences.getString(_defaultProjectFolderKey) ?? '';

  Future<void> setDefaultProjectFolder(String value) =>
      _preferences.setString(_defaultProjectFolderKey, value);

  /// The folder the last new project was created in.
  String get lastProjectParent => _preferences.getString(_lastProjectParentKey) ?? '';

  Future<void> setLastProjectParent(String value) =>
      _preferences.setString(_lastProjectParentKey, value);

  /// Ask "Save project?" before saving, like terminal Wordterm.
  bool get confirmSave => _preferences.getBool(_confirmSaveKey) ?? true;

  Future<void> setConfirmSave(bool value) => _preferences.setBool(_confirmSaveKey, value);

  bool get wordWrap => _preferences.getBool(_wordWrapKey) ?? true;

  Future<void> setWordWrap(bool value) =>
      _preferences.setBool(_wordWrapKey, value);

  double get navigatorWidth =>
      (_preferences.getDouble(_navigatorWidthKey) ?? 280).clamp(200, 460);

  Future<void> setNavigatorWidth(double value) =>
      _preferences.setDouble(_navigatorWidthKey, value.clamp(200, 460));

  bool get reopenLastProject =>
      _preferences.getBool(_reopenLastProjectKey) ?? false;

  Future<void> setReopenLastProject(bool value) =>
      _preferences.setBool(_reopenLastProjectKey, value);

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

  Future<void> forgetProject(String folderPath) => _preferences.setStringList(
        _recentProjectsKey,
        recentProjects.where((p) => p != folderPath).toList(growable: false),
      );

  /// The Nextcloud account used last (the password is in secure storage).
  String get davServer => _preferences.getString(_davServerKey) ?? '';
  String get davUser => _preferences.getString(_davUserKey) ?? '';

  /// The Nextcloud folder (path inside the user's files) a project was last
  /// opened from; the folder browser starts there.
  String get davLastFolder => _preferences.getString(_davLastFolderKey) ?? '';

  Future<void> setDavLastFolder(String path) => _preferences.setString(_davLastFolderKey, path);

  Future<void> setDavAccount(String server, String user) async {
    await _preferences.setString(_davServerKey, server);
    await _preferences.setString(_davUserKey, user);
  }

  /// Key bindings changed inside this app (action id -> chord).
  Map<String, String> get keyOverrides {
    final raw = _preferences.getString(_keyOverridesKey);
    if (raw == null) return const {};
    try {
      final json = jsonDecode(raw);
      if (json is Map) {
        return {
          for (final e in json.entries)
            if (e.key is String && e.value is String) e.key as String: e.value as String,
        };
      }
    } catch (_) {}
    return const {};
  }

  Future<void> setKeyOverrides(Map<String, String> value) =>
      _preferences.setString(_keyOverridesKey, jsonEncode(value));
}
