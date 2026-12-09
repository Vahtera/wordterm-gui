import 'scene.dart';

class Chapter {
  Chapter({required this.name, required List<Scene> scenes})
      : scenes = List.unmodifiable(scenes);

  factory Chapter.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      throw const FormatException('A chapter must be an object.');
    }

    final name = json['name'];
    if (name is! String) {
      throw const FormatException('The chapter field "name" must be a string.');
    }

    final rawScenes = json['scenes'];
    if (rawScenes is! List) {
      throw const FormatException('The chapter field "scenes" must be a list.');
    }

    return Chapter(
      name: name,
      scenes: rawScenes.map(Scene.fromJson).toList(growable: false),
    );
  }

  final String name;
  final List<Scene> scenes;

  Map<String, dynamic> toJson() => {
        'name': name,
        'scenes': scenes.map((s) => s.toJson()).toList(),
      };
}
