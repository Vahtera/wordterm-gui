import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wordterm_gui/main.dart';
import 'package:wordterm_gui/storage/project_source.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('offers project opening and recent projects', (tester) async {
    await tester.pumpWidget(const WordtermGuiApp());
    await _pumpUntilVisible(tester, find.text('Open project'));

    expect(find.text('Open project'), findsOneWidget);
    expect(find.text('Recent projects'), findsOneWidget);
    expect(find.text('No recent projects'), findsOneWidget);
  });

  testWidgets('opens and navigates scenes in project order', (tester) async {
    _setViewport(tester, const Size(1280, 800));
    await tester.pumpWidget(
      WordtermGuiApp(
        projectSource: _MemoryProjectSource(),
        folderPicker: () async => '/example',
      ),
    );
    await _pumpUntilVisible(tester, find.text('Open project'));

    await tester.tap(find.text('Open project'));
    await _pumpUntilVisible(tester, find.text('TÖTTÖRÖÖ'));

    expect(find.text('Example'), findsOneWidget);
    expect(
      find.text('TÖTTÖRÖÖ'),
      findsOneWidget,
    );
    final readerText = tester.widget<Text>(find.text('TÖTTÖRÖÖ'));
    expect(readerText.style?.fontFamily, 'Noto Serif');
    expect(
      find.text('Scene: 1 words  |  Chapter: 1 words  |  Project: 7 words'),
      findsOneWidget,
    );

    await tester.tap(find.text('Chapter II'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('scene-1-0')));
    await _pumpUntilVisible(tester, find.text('mapped text'));

    expect(
      find.text('Scene: 2 words  |  Chapter: 6 words  |  Project: 7 words'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('scene-1-2')));
    await _pumpUntilVisible(
      tester,
      find.text(
          'Scene file is missing or unavailable; showing an empty scene.'),
    );
    expect(
      find.text('Scene: 0 words  |  Chapter: 6 words  |  Project: 7 words'),
      findsOneWidget,
    );
  });

  testWidgets('supports focus mode and live appearance changes', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 800));
    await tester.pumpWidget(
      WordtermGuiApp(
        projectSource: _MemoryProjectSource(),
        folderPicker: () async => '/example',
      ),
    );
    await _pumpUntilVisible(tester, find.text('Open project'));
    await tester.tap(find.text('Open project'));
    await _pumpUntilVisible(tester, find.text('TÖTTÖRÖÖ'));

    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pump();
    expect(find.text('CONTENTS'), findsNothing);
    expect(find.text('Scene: 2 words'), findsNothing);
    expect(find.byTooltip('Exit focus mode (F11)'), findsOneWidget);

    await tester.tap(find.byTooltip('Exit focus mode (F11)'));
    await tester.pump();
    expect(find.text('CONTENTS'), findsOneWidget);

    await tester.tap(find.byTooltip('Reading preferences'));
    await tester.pumpAndSettle();
    expect(find.text('Reading preferences'), findsOneWidget);
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
    final navigatorSurface = tester
        .widgetList<Material>(find.byType(Material))
        .firstWhere(
          (material) =>
              material.color == app.darkTheme!.colorScheme.surfaceContainerLow,
        );
    expect(
      navigatorSurface.color,
      app.darkTheme!.colorScheme.surfaceContainerLow,
    );
  });

  testWidgets('uses separate Navigator and Reader screens on phones', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    await tester.pumpWidget(
      WordtermGuiApp(
        projectSource: _MemoryProjectSource(),
        folderPicker: () async => '/example',
      ),
    );
    await _pumpUntilVisible(tester, find.text('Open project'));
    await tester.tap(find.text('Open project'));
    await _pumpUntilVisible(tester, find.text('CONTENTS'));

    expect(find.text('TÖTTÖRÖÖ'), findsNothing);
    await tester.tap(find.text('Scene1'));
    await _pumpUntilVisible(tester, find.text('TÖTTÖRÖÖ'));
    expect(find.text('CONTENTS'), findsNothing);
    expect(find.byType(BackButton), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pump();
    expect(find.text('CONTENTS'), findsOneWidget);
  });

  testWidgets('uses a Navigator drawer on portrait tablets', (tester) async {
    _setViewport(tester, const Size(768, 1024));
    await tester.pumpWidget(
      WordtermGuiApp(
        projectSource: _MemoryProjectSource(),
        folderPicker: () async => '/example',
      ),
    );
    await _pumpUntilVisible(tester, find.text('Open project'));
    await tester.tap(find.text('Open project'));
    await _pumpUntilVisible(tester, find.text('TÖTTÖRÖÖ'));

    expect(find.text('CONTENTS'), findsNothing);
    await tester.tap(find.byTooltip('Open contents'));
    await tester.pumpAndSettle();
    expect(find.text('CONTENTS'), findsOneWidget);

    await tester.tap(find.text('Chapter II'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('scene-1-0')));
    await _pumpUntilVisible(tester, find.text('mapped text'));
    await tester.pumpAndSettle();
    expect(find.text('CONTENTS'), findsNothing);
  });
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpUntilVisible(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 50; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) {
      return;
    }
  }
  fail('Timed out waiting for $finder');
}

class _MemoryProjectSource implements ProjectSource {
  static const _files = {
    '/example/Example.json': '''
{
  "format_version": 1,
  "name": "Example",
  "chapters": [
    {"name": "Chapter1", "scenes": ["Scene1"]},
    {"name": "Chapter II", "scenes": [
      {"name": "Test", "file": "Test_2"}, "Test2", "Missing"
    ]}
  ]
}
''',
    '/example/Chapter1/Scene1.txt': 'TÖTTÖRÖÖ',
    '/example/Chapter II/Test_2.txt': 'mapped text',
    '/example/Chapter II/Test2.txt': 'another scene has three',
  };

  @override
  Future<String> findProjectJson(String folderPath) async =>
      '$folderPath/Example.json';

  @override
  Future<List<String>> listFiles(String folderPath) async => const [];

  @override
  Future<String> readFileAsText(String filePath) async {
    final contents = _files[filePath];
    if (contents == null) {
      throw ProjectFileNotFoundException(filePath);
    }
    return contents;
  }
}
