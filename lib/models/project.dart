import 'chapter.dart';

class Project {
  Project({
    required this.formatVersion,
    required this.name,
    required this.author,
    required this.authorInfo,
    required this.lastOpenedScene,
    required List<Chapter> chapters,
  }) : chapters = List.unmodifiable(chapters);

  factory Project.fromJson(Map<String, dynamic> json) {
    final formatVersion = json['format_version'];
    if (formatVersion is! int) {
      throw const FormatException(
        'The project field "format_version" must be an integer.',
      );
    }

    final name = _optionalString(json, 'name');
    final author = _optionalString(json, 'author');
    final authorInfo = _optionalString(json, 'author_info');
    final lastOpenedScene = _parseLastOpenedScene(json['last_opened_scene']);
    final rawChapters = json['chapters'];
    if (rawChapters is! List) {
      throw const FormatException(
          'The project field "chapters" must be a list.');
    }

    return Project(
      formatVersion: formatVersion,
      name: name,
      author: author,
      authorInfo: authorInfo,
      lastOpenedScene: lastOpenedScene,
      chapters: rawChapters.map(Chapter.fromJson).toList(growable: false),
    );
  }

  final int formatVersion;
  final String name;
  final String author;
  final String authorInfo;
  final LastOpenedScene? lastOpenedScene;
  final List<Chapter> chapters;

  bool get hasNewerFormat => formatVersion > supportedFormatVersion;

  static const supportedFormatVersion = 1;

  Map<String, dynamic> toJson() => {
        'format_version': formatVersion,
        'name': name,
        'author': author,
        'author_info': authorInfo,
        if (lastOpenedScene != null) 'last_opened_scene': lastOpenedScene!.toJson(),
        'chapters': chapters.map((c) => c.toJson()).toList(),
      };

  static String _optionalString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) {
      return '';
    }
    if (value is String) {
      return value;
    }
    throw FormatException('The project field "$key" must be a string.');
  }

  static LastOpenedScene? _parseLastOpenedScene(Object? json) {
    if (json == null) {
      return null;
    }
    if (json is! Map<String, dynamic>) {
      throw const FormatException(
        'The project field "last_opened_scene" must be an object.',
      );
    }

    final chapter = json['chapter'];
    final scene = json['scene'];
    if (chapter is! String || scene is! String) {
      throw const FormatException(
        'The last_opened_scene fields "chapter" and "scene" must be strings.',
      );
    }
    return LastOpenedScene(chapter: chapter, scene: scene);
  }
}

class LastOpenedScene {
  const LastOpenedScene({required this.chapter, required this.scene});

  final String chapter;
  final String scene;

  Map<String, dynamic> toJson() => {
        'chapter': chapter,
        'scene': scene,
      };
}
