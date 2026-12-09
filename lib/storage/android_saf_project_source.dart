import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../models/chapter.dart';
import '../models/scene.dart';
import 'project_source.dart';

class AndroidSafProjectSource implements ProjectSource {
  const AndroidSafProjectSource({
    MethodChannel channel = const MethodChannel(_channelName),
  }) : _channel = channel;

  static const _channelName = 'wordterm_gui/android_saf';

  final MethodChannel _channel;

  Future<String?> pickProjectFolder() async {
    final treeUri = await _channel.invokeMethod<String>('pickProjectFolder');
    if (treeUri == null) return null;
    return _SafLocation(treeUri: treeUri, segments: const []).encode();
  }

  @override
  Future<List<String>> listFiles(String folderPath) async {
    final location = _decodeLocation(folderPath);
    try {
      final files = await _channel.invokeListMethod<String>(
        'listFiles',
        location.toMap(),
      );
      return files ?? const [];
    } on PlatformException catch (error) {
      throw ProjectSourceException(error.message ?? 'Could not list folder.');
    }
  }

  @override
  Future<String> readFileAsText(String filePath) async {
    final location = _decodeLocation(filePath);
    try {
      final bytes = await _channel.invokeMethod<Uint8List>(
        'readFile',
        location.toMap(),
      );
      if (bytes == null) throw ProjectFileNotFoundException(filePath);
      return utf8.decode(bytes).replaceAll('\r\n', '\n');
    } on PlatformException catch (error) {
      if (error.code == 'not_found') {
        throw ProjectFileNotFoundException(filePath);
      }
      throw ProjectSourceException(error.message ?? 'Could not read file.');
    }
  }

  @override
  Future<void> writeFileAsText(String filePath, String content) async {
    final location = _decodeLocation(filePath);
    final treeUri = location.treeUri;
    final segments = location.segments;

    try {
      final result = await _channel.invokeMethod<bool>(
        'writeFile',
        {
          'treeUri': treeUri,
          'segments': segments,
          'content': content,
        },
      );
      if (result != true) {
        throw ProjectSourceException('Failed to write file: $filePath');
      }
    } on PlatformException catch (error) {
      if (error.code == 'not_found') {
        throw ProjectFileNotFoundException(filePath);
      }
      throw ProjectSourceException(error.message ?? 'Could not write file.');
    }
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
  String resolveChildPath(String folderPath, String childName) {
    if (childName.contains('/') ||
        childName.contains('\\') ||
        childName == '.' ||
        childName == '..') {
      throw ArgumentError('A document name must be a single path segment.');
    }
    final location = _decodeLocation(folderPath);
    return _SafLocation(
      treeUri: location.treeUri,
      segments: [...location.segments, childName],
    ).encode();
  }

  @override
  String sceneFilePath(
    String projectFolder,
    Chapter chapter,
    Scene scene,
  ) {
    final folder = resolveChildPath(projectFolder, chapter.name);
    return resolveChildPath(folder, '${scene.file}.txt');
  }

  @override
  Future<void> createDirectory(String folderPath) async {
    final location = _decodeLocation(folderPath);
    final segments = location.segments;

    if (segments.isEmpty) {
      throw ProjectSourceException('Cannot create root directory.');
    }

    try {
      // Find parent and create directory
      final parentSegments = segments.sublist(0, segments.length - 1);
      final dirName = segments.last;

      await _channel.invokeMethod<bool>(
        'createDirectory',
        {
          'treeUri': location.treeUri,
          'segments': [...parentSegments, dirName],
        },
      );
    } on PlatformException catch (error) {
      throw ProjectSourceException(error.message ?? 'Could not create directory.');
    }
  }

  @override
  Future<void> deleteFile(String filePath) async {
    final location = _decodeLocation(filePath);

    try {
      await _channel.invokeMethod<bool>(
        'deleteFile',
        {
          'treeUri': location.treeUri,
          'segments': location.segments,
        },
      );
    } on PlatformException catch (error) {
      if (error.code == 'not_found') {
        throw ProjectFileNotFoundException(filePath);
      }
      throw ProjectSourceException(error.message ?? 'Could not delete file.');
    }
  }

  @override
  Future<void> deleteDirectory(String folderPath, {bool recursive = false}) async {
    final location = _decodeLocation(folderPath);

    try {
      await _channel.invokeMethod<bool>(
        'deleteDirectory',
        {
          'treeUri': location.treeUri,
          'segments': location.segments,
        },
      );
    } on PlatformException catch (error) {
      throw ProjectSourceException(error.message ?? 'Could not delete directory.');
    }
  }

  @override
  Future<void> renameFile(String oldPath, String newPath) async {
    final oldLocation = _decodeLocation(oldPath);
    final newLocation = _decodeLocation(newPath);

    try {
      await _channel.invokeMethod<bool>(
        'renameFile',
        {
          'oldTreeUri': oldLocation.treeUri,
          'oldSegments': oldLocation.segments,
          'newTreeUri': newLocation.treeUri,
          'newSegments': newLocation.segments,
        },
      );
    } on PlatformException catch (error) {
      throw ProjectSourceException(error.message ?? 'Could not rename file.');
    }
  }

  @override
  Future<void> renameDirectory(String oldPath, String newPath) async {
    final oldLocation = _decodeLocation(oldPath);
    final newLocation = _decodeLocation(newPath);

    try {
      await _channel.invokeMethod<bool>(
        'renameDirectory',
        {
          'oldTreeUri': oldLocation.treeUri,
          'oldSegments': oldLocation.segments,
          'newTreeUri': newLocation.treeUri,
          'newSegments': newLocation.segments,
        },
      );
    } on PlatformException catch (error) {
      throw ProjectSourceException(error.message ?? 'Could not rename directory.');
    }
  }

  static _SafLocation _decodeLocation(String value) {
    const prefix = 'saf:';
    if (!value.startsWith(prefix)) {
      throw ArgumentError('Not an Android document-tree path.');
    }
    final decoded = jsonDecode(
      utf8.decode(base64Url
          .decode(base64Url.normalize(value.substring(prefix.length)))),
    );
    if (decoded is! Map<String, dynamic> ||
        decoded['treeUri'] is! String ||
        decoded['segments'] is! List) {
      throw const FormatException('Invalid Android document-tree path.');
    }
    final rawSegments = decoded['segments'] as List;
    if (rawSegments.any((segment) => segment is! String)) {
      throw const FormatException('Invalid Android document path segments.');
    }
    return _SafLocation(
      treeUri: decoded['treeUri'] as String,
      segments: rawSegments.cast<String>(),
    );
  }
}

class _SafLocation {
  const _SafLocation({required this.treeUri, required this.segments});

  final String treeUri;
  final List<String> segments;

  Map<String, Object> toMap() => {
        'treeUri': treeUri,
        'segments': segments,
      };

  String encode() =>
      'saf:${base64Url.encode(utf8.encode(jsonEncode(toMap())))}';
}