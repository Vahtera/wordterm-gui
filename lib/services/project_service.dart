import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/chapter.dart';
import '../models/project.dart';
import '../models/scene.dart';
import '../models/word_count.dart';
import '../storage/project_source.dart';

/// A wrapper around Project that provides write operations
class ProjectFile {
  ProjectFile({
    required this.path,
    required this.project,
    required this.source,
  });

  final String path;
  final Project project;
  final ProjectSource source;

  Future<String> get _resolvedMetadataPath async {
    return await source.findProjectJson(path);
  }

  /// Read scene content
  Future<String> readScene(Scene scene, String chapterName) async {
    final scenePath = source.sceneFilePath(path, Chapter(name: chapterName, scenes: [scene]), scene);
    try {
      return await source.readFileAsText(scenePath);
    } on ProjectFileNotFoundException {
      return '';
    }
  }

  /// Write scene content
  Future<void> writeScene(String chapterName, Scene scene, String content) async {
    final scenePath = source.sceneFilePath(path, Chapter(name: chapterName, scenes: [scene]), scene);
    // Normalize line endings
    final normalized = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    await source.writeFileAsText(scenePath, normalized);
  }

  /// Write project metadata
  Future<void> writeMetadata(Project newProject) async {
    final metaPath = await _resolvedMetadataPath;
    final jsonData = newProject.toJson();
    final content = '${JsonEncoder.withIndent("  ").convert(jsonData)}\n';
    await source.writeFileAsText(metaPath, content);
  }

  /// Create a new chapter
  Future<void> createChapter(String name) async {
    final dirPath = source.resolveChildPath(path, name);
    await source.createDirectory(dirPath);
  }

  /// Delete a chapter (must be empty)
  Future<void> deleteChapter(String name, String folder) async {
    final dirPath = source.resolveChildPath(path, folder);
    await source.deleteDirectory(dirPath, recursive: true);
  }

  /// Create a new scene file
  Future<void> createScene(String chapterName, Scene scene) async {
    final scenePath = source.sceneFilePath(path, Chapter(name: chapterName, scenes: [scene]), scene);
    await source.writeFileAsText(scenePath, '');
  }

  /// Delete a scene file
  Future<void> deleteScene(String chapterName, Scene scene) async {
    final scenePath = source.sceneFilePath(path, Chapter(name: chapterName, scenes: [scene]), scene);
    await source.deleteFile(scenePath);
  }

  /// Rename a chapter folder
  Future<void> renameChapterFolder(String oldName, String newName) async {
    final oldPath = source.resolveChildPath(path, oldName);
    final newPath = source.resolveChildPath(path, newName);
    await source.renameDirectory(oldPath, newPath);
  }

  /// Get scene word count
  Future<int> getSceneWordCount(Scene scene, String chapterName) async {
    final content = await readScene(scene, chapterName);
    return countWords(content);
  }

  /// Get all chapter word counts
  Future<List<List<int>>> getChapterWordCounts() async {
    final counts = <List<int>>[];
    for (final chapter in project.chapters) {
      final chapterCounts = <int>[];
      for (final scene in chapter.scenes) {
        final count = await getSceneWordCount(scene, chapter.name);
        chapterCounts.add(count);
      }
      counts.add(chapterCounts);
    }
    return counts;
  }

  /// Check if current scene text differs from file
  Future<bool> sceneFileChanged(String chapterName, Scene scene, String currentText) async {
    final fileText = await readScene(scene, chapterName);
    return fileText != currentText;
  }
}

/// Creates new projects
class ProjectCreator {
  ProjectCreator(this.source);

  final ProjectSource source;

  /// Create a new project with one chapter and one scene
  Future<String> create(String parentDir, String name, {String author = ''}) async {
    final projectDir = p.join(parentDir, name);

    // Check if already exists
    if (await Directory(projectDir).exists()) {
      throw ProjectSourceException('A project with this name already exists.');
    }

    // Create project directory
    await source.createDirectory(projectDir);

    // Create first chapter
    const chapterName = 'Chapter1';
    await source.createDirectory(p.join(projectDir, chapterName));

    // Create first scene
    const sceneName = 'Scene1';
    final project = Project(
      formatVersion: Project.supportedFormatVersion,
      name: name,
      author: author,
      authorInfo: '',
      chapters: [
        Chapter(
          name: chapterName,
          scenes: [
            Scene(name: sceneName, file: sceneName),
          ],
        ),
      ],
      lastOpenedScene: LastOpenedScene(chapter: chapterName, scene: sceneName),
    );

    // Create empty scene file
    final scenePath = source.sceneFilePath(
      projectDir,
      Chapter(name: chapterName, scenes: [Scene(name: sceneName, file: sceneName)]),
      Scene(name: sceneName, file: sceneName),
    );
    await source.writeFileAsText(scenePath, '');

    // Write metadata
    final metaPath = p.join(projectDir, '$name.json');
    await source.writeFileAsText(metaPath, '${JsonEncoder.withIndent("  ").convert(project.toJson())}\n');

    return projectDir;
  }
}