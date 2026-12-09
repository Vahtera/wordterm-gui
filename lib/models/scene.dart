class Scene {
  const Scene({required this.name, required this.file});

  factory Scene.fromJson(Object? json) {
    if (json is String) {
      return Scene(name: json, file: json);
    }

    if (json is Map<String, dynamic>) {
      return Scene(
        name: _requiredString(json, 'name', 'scene'),
        file: _requiredString(json, 'file', 'scene'),
      );
    }

    throw const FormatException('A scene must be a string or an object.');
  }

  final String name;
  final String file;

  Map<String, dynamic> toJson() => {
        'name': name,
        'file': file,
      };
}

String _requiredString(Map<String, dynamic> json, String key, String context) {
  final value = json[key];
  if (value is String) {
    return value;
  }
  throw FormatException('The $context field "$key" must be a string.');
}
