import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/chapter.dart';
import '../models/scene.dart';
import 'project_source.dart';

class IoProjectSource implements ProjectSource {
  const IoProjectSource();

  @override
  Future<List<String>> listFiles(String folderPath) async {
    final entries =
        await Directory(folderPath).list(followLinks: false).toList();
    return entries
        .whereType<File>()
        .map((file) => p.basename(file.path))
        .toList(growable: false);
  }

  @override
  Future<String> readFileAsText(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw ProjectFileNotFoundException(filePath);
    }
    final text = await file.readAsString(encoding: utf8);
    return text.replaceAll('\r\n', '\n');
  }

  @override
  Future<String> findProjectJson(String folderPath) async {
    final jsonFiles = (await listFiles(folderPath))
        .where((file) => p.extension(file) == '.json')
        .toList(growable: false);
    if (jsonFiles.length != 1) {
      throw ProjectMetadataException(fileCount: jsonFiles.length);
    }
    return resolveChildPath(folderPath, jsonFiles.single);
  }

  @override
  String resolveChildPath(String folderPath, String childName) =>
      p.join(folderPath, childName);

  @override
  String sceneFilePath(
    String projectFolder,
    Chapter chapter,
    Scene scene,
  ) =>
      resolveSceneFilePath(projectFolder, chapter, scene);
}

String resolveSceneFilePath(
  String projectFolder,
  Chapter chapter,
  Scene scene,
) {
  final projectRoot = p.normalize(p.absolute(projectFolder));
  final scenePath = p.normalize(
    p.join(projectRoot, chapter.name, '${scene.file}.txt'),
  );
  if (!p.isWithin(projectRoot, scenePath)) {
    throw ArgumentError(
        'The scene path must remain inside the project folder.');
  }
  return scenePath;
}
