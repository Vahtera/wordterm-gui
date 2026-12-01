import '../models/chapter.dart';
import '../models/scene.dart';

abstract interface class ProjectSource {
  Future<List<String>> listFiles(String folderPath);

  Future<String> readFileAsText(String filePath);

  Future<String> findProjectJson(String folderPath);

  String resolveChildPath(String folderPath, String childName);

  String sceneFilePath(
    String projectFolder,
    Chapter chapter,
    Scene scene,
  );
}

class ProjectFileNotFoundException implements Exception {
  const ProjectFileNotFoundException(this.filePath);

  final String filePath;
}

class ProjectSourceException implements Exception {
  const ProjectSourceException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ProjectMetadataException implements Exception {
  const ProjectMetadataException({required this.fileCount});

  final int fileCount;

  String get message => fileCount == 0
      ? 'The project folder must contain exactly one .json file; none were found.'
      : 'The project folder must contain exactly one .json file; '
          '$fileCount were found.';

  @override
  String toString() => 'ProjectMetadataException: $message';
}
