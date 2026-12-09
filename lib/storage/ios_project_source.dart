import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../models/chapter.dart';
import '../models/scene.dart';
import 'project_source.dart';

/// Reads a user-picked project folder through an iOS security-scoped bookmark.
///
/// The stored location is `ios:` plus a base64url JSON payload of the bookmark
/// and path segments. That stays opaque, so scene names that contain `/` cannot
/// be confused with the bookmark itself.
class IosProjectSource implements ProjectSource {
  const IosProjectSource({
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(_channelName);

  static const String _channelName = 'wordterm_gui/ios_documents';

  final MethodChannel _channel;

  /// Opens the system folder picker. Returns null if the user cancels.
  Future<String?> pickProjectFolder() async {
    final result = await _channel.invokeMethod<String>('pickProjectFolder');
    if (result == null || result.isEmpty || !result.startsWith('bookmark:')) {
      return null;
    }
    final bookmark = result.substring('bookmark:'.length);
    return _IosLocation(bookmark: bookmark, segments: const []).encode();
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
    try {
      final bytes = content.codeUnits;
      final result = await _channel.invokeMethod<Uint8List>(
        'writeFile',
        {
          'location': location.toMap(),
          'content': bytes,
        },
      );
      if (result == null) {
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
      throw ArgumentError(
          'A document name must be a single path segment.');
    }
    final location = _decodeLocation(folderPath);
    return _IosLocation(
      bookmark: location.bookmark,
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
  Future<void> createDirectory(String folderPath) {
    throw UnimplementedError('createDirectory not implemented for iOS');
  }

  @override
  Future<void> deleteFile(String filePath) {
    throw UnimplementedError('deleteFile not implemented for iOS');
  }

  @override
  Future<void> deleteDirectory(String folderPath, {bool recursive = false}) {
    throw UnimplementedError('deleteDirectory not implemented for iOS');
  }

  @override
  Future<void> renameFile(String oldPath, String newPath) {
    throw UnimplementedError('renameFile not implemented for iOS');
  }

  @override
  Future<void> renameDirectory(String oldPath, String newPath) {
    throw UnimplementedError('renameDirectory not implemented for iOS');
  }

  static _IosLocation _decodeLocation(String value) {
    const prefix = 'ios:';
    if (!value.startsWith(prefix)) {
      throw ArgumentError('Not an iOS document location.');
    }
    final decoded = jsonDecode(
      utf8.decode(
        base64Url.decode(base64Url.normalize(value.substring(prefix.length))),
      ),
    );
    if (decoded is! Map<String, dynamic> ||
        decoded['bookmark'] is! String ||
        decoded['segments'] is! List) {
      throw const FormatException('Invalid iOS document location.');
    }
    final rawSegments = decoded['segments'] as List;
    if (rawSegments.any((segment) => segment is! String)) {
      throw const FormatException('Invalid iOS document path segments.');
    }
    return _IosLocation(
      bookmark: decoded['bookmark'] as String,
      segments: rawSegments.cast<String>(),
    );
  }
}

class _IosLocation {
  const _IosLocation({required this.bookmark, required this.segments});

  final String bookmark;
  final List<String> segments;

  Map<String, Object> toMap() => {
        'bookmark': bookmark,
        'segments': segments,
      };

  String encode() =>
      'ios:${base64Url.encode(utf8.encode(jsonEncode(toMap())))}';
}