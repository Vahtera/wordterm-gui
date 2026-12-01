import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wordterm_gui/models/chapter.dart';
import 'package:wordterm_gui/models/scene.dart';
import 'package:wordterm_gui/storage/ios_project_source.dart';
import 'package:wordterm_gui/storage/project_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('wordterm_gui/test_ios_documents');
  const source = IosProjectSource(channel: channel);

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('uses opaque bookmark locations and reads UTF-8 bytes through iOS SAF',
      () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'pickProjectFolder':
          final mockBookmark =
              base64Encode(utf8.encode('mock-bookmark-data'));
          return 'bookmark:$mockBookmark';
        case 'listFiles':
          return [
            'Example.json',
            'Chapter.txt',
          ];
        case 'readFile':
          return Uint8List.fromList(utf8.encode('TÖTTÖRÖÖ\r\n'));
        default:
          throw PlatformException(code: 'not_implemented');
      }
    });

    final folder = await source.pickProjectFolder();
    expect(folder, startsWith('ios:'));

    final metadataPath = await source.findProjectJson(folder!);
    expect(metadataPath, startsWith('ios:'));

    final chapter = Chapter(name: 'Chapter II', scenes: const []);
    const scene = Scene(name: 'Test', file: 'Test_2');
    final scenePath = source.sceneFilePath(folder, chapter, scene);

    // Verify path segments are encoded correctly
    expect(scenePath, startsWith('ios:'));
    expect(await source.readFileAsText(scenePath), 'TÖTTÖRÖÖ\n');

    expect(calls.map((call) => call.method), [
      'pickProjectFolder',
      'listFiles',
      'readFile',
    ]);

    final readArguments = calls.last.arguments as Map;
    expect(readArguments['bookmark'], isA<String>());
    expect(readArguments['segments'], ['Chapter II', 'Test_2.txt']);
  });

  test('maps missing iOS documents to the shared missing-file error', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pickProjectFolder') {
        final mockBookmark =
            base64Encode(utf8.encode('mock-bookmark-data'));
        return 'bookmark:$mockBookmark';
      }
      throw PlatformException(code: 'not_found');
    });

    final folder = await source.pickProjectFolder();
    final file = source.resolveChildPath(folder!, 'missing.txt');

    await expectLater(
      source.readFileAsText(file),
      throwsA(isA<ProjectFileNotFoundException>()),
    );
  });
}