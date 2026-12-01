import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wordterm_gui/models/chapter.dart';
import 'package:wordterm_gui/models/scene.dart';
import 'package:wordterm_gui/storage/android_saf_project_source.dart';
import 'package:wordterm_gui/storage/project_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('wordterm_gui/test_android_saf');
  const source = AndroidSafProjectSource(channel: channel);

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('uses opaque document paths and reads UTF-8 bytes through SAF',
      () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'pickProjectFolder':
          return 'content://com.android.externalstorage.documents/tree/primary%3ADocuments';
        case 'listFiles':
          return ['Example.json'];
        case 'readFile':
          return Uint8List.fromList(utf8.encode('TÖTTÖRÖÖ\r\n'));
        default:
          throw PlatformException(code: 'not_implemented');
      }
    });

    final folder = await source.pickProjectFolder();
    expect(folder, startsWith('saf:'));
    final metadataPath = await source.findProjectJson(folder!);
    expect(metadataPath, startsWith('saf:'));

    final chapter = Chapter(name: 'Chapter II', scenes: const []);
    const scene = Scene(name: 'Test', file: 'Test_2');
    final scenePath = source.sceneFilePath(folder, chapter, scene);
    expect(await source.readFileAsText(scenePath), 'TÖTTÖRÖÖ\n');
    expect(calls.map((call) => call.method), [
      'pickProjectFolder',
      'listFiles',
      'readFile',
    ]);
    final readArguments = calls.last.arguments as Map;
    expect(readArguments['treeUri'], startsWith('content://'));
    expect(readArguments['segments'], ['Chapter II', 'Test_2.txt']);
  });

  test('maps missing SAF documents to the shared missing-file error', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pickProjectFolder') {
        return 'content://com.android.externalstorage.documents/tree/primary%3ADocuments';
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
