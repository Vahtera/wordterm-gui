import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wordterm_gui/main.dart';
import 'package:wordterm_gui/models/chapter.dart';
import 'package:wordterm_gui/models/project.dart';
import 'package:wordterm_gui/models/scene.dart';
import 'package:wordterm_gui/settings/app_settings.dart';
import 'package:wordterm_gui/settings/wordterm_theme.dart';
import 'package:wordterm_gui/settings/wordterm_config.dart';
import 'package:wordterm_gui/storage/project_source.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('offers project opening and recent projects', (tester) async {
    await tester.pumpWidget(
      const WordtermGuiApp(wordtermConfig: WordtermConfig()),
    );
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
        wordtermConfig: const WordtermConfig(),
      ),
    );
    await _pumpUntilVisible(tester, find.text('Open project'));

    await tester.tap(find.text('Open project'));
    await _pumpUntilVisible(tester, find.byType(TextField));

    expect(find.text('Example'), findsOneWidget);
    expect(
      find.byType(TextField),
      findsOneWidget,
    );
    final textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.style?.fontFamily, 'Noto Serif');
    expect(textField.controller?.text, 'TÖTTÖRÖÖ');
    final firstCharacterX = tester.getTopLeft(find.byType(TextField)).dx;
    expect(
      find.text('Scene: 1 words  |  Chapter: 1 words  |  Project: 7 words'),
      findsOneWidget,
    );

    await tester.tap(find.text('Chapter II'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('scene-1-0')));
    await _pumpUntilVisible(tester, find.byType(TextField));
    expect(tester.getTopLeft(find.byType(TextField)).dx, firstCharacterX);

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
        wordtermConfig: const WordtermConfig(),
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

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ocean').last);
    await tester.pumpAndSettle();
    final oceanApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(
      oceanApp.darkTheme!.extension<WordtermThemeColors>()!.navigatorBackground,
      0xFF0D2433,
    );

    final navigatorSurface =
        tester.widgetList<Material>(find.byType(Material)).firstWhere(
              (material) => material.color == const Color(0xFF0D2433),
            );
    expect(navigatorSurface.color, const Color(0xFF0D2433));
  });

  testWidgets('uses separate Navigator and Reader screens on phones', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    await tester.pumpWidget(
      WordtermGuiApp(
        projectSource: _MemoryProjectSource(),
        folderPicker: () async => '/example',
        wordtermConfig: const WordtermConfig(),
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
        wordtermConfig: const WordtermConfig(),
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

  testWidgets('uses customized Wordterm screenwriter hotkey', (tester) async {
    _setViewport(tester, const Size(1280, 800));
    await tester.pumpWidget(
      WordtermGuiApp(
        projectSource: _MemoryProjectSource(),
        folderPicker: () async => '/example',
        wordtermConfig: WordtermConfig.parse('''
[keys]
screenwriter = "ctrl+g"
'''),
      ),
    );
    await _pumpUntilVisible(tester, find.text('Open project'));
    await tester.tap(find.text('Open project'));
    await _pumpUntilVisible(tester, find.text('TÖTTÖRÖÖ'));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(find.byTooltip('Exit focus mode (CTRL+G)'), findsOneWidget);
  });

  testWidgets('imports theme.conf into app preferences', (tester) async {
    _setViewport(tester, const Size(1280, 800));
    await tester.pumpWidget(
      WordtermGuiApp(
        projectSource: _MemoryProjectSource(),
        folderPicker: () async => '/example',
        themeConfLoader: () async => '''
[theme]
navigator_background = "#203040"
navigator_foreground = "#f0f0f0"
''',
        wordtermConfig: const WordtermConfig(),
      ),
    );
    await _pumpUntilVisible(tester, find.text('Open project'));
    await tester.tap(find.text('Open project'));
    await _pumpUntilVisible(tester, find.text('TÖTTÖRÖÖ'));
    await tester.tap(find.byTooltip('Reading preferences'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Import theme.conf'));
    await tester.tap(find.text('Import theme.conf'));
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.system);
    expect(
      app.theme!.extension<WordtermThemeColors>()!.navigatorBackground,
      0xFF203040,
    );
  });

  testWidgets('reopens the recent project and saved scene when enabled', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 800));
    final settings = await AppSettings.load();
    await settings.rememberProject('/example');
    await settings.setReopenLastProject(true);
    await settings.setLastOpenedScene(
      '/example',
      const LastOpenedScene(chapter: 'Chapter II', scene: 'Test'),
    );

    await tester.pumpWidget(
      WordtermGuiApp(
        projectSource: _MemoryProjectSource(),
        folderPicker: () async => '/example',
        settings: settings,
        wordtermConfig: const WordtermConfig(),
      ),
    );
    await _pumpUntilVisible(tester, find.text('mapped text'));

    expect(find.text('Example'), findsOneWidget);
    expect(find.text('mapped text'), findsOneWidget);
    expect(
      find.text('Scene: 2 words  |  Chapter: 6 words  |  Project: 7 words'),
      findsOneWidget,
    );
  });

  testWidgets('navigates scenes with keys and resizes desktop panes', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 800));
    await tester.pumpWidget(
      WordtermGuiApp(
        projectSource: _MemoryProjectSource(),
        folderPicker: () async => '/example',
        wordtermConfig: const WordtermConfig(),
      ),
    );
    await _pumpUntilVisible(tester, find.text('Open project'));
    await tester.tap(find.text('Open project'));
    await _pumpUntilVisible(tester, find.text('TÖTTÖRÖÖ'));

    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _pumpUntilVisible(tester, find.text('another scene has three'));

    final pane = find.byKey(const ValueKey('navigator-pane'));
    final originalWidth = tester.getSize(pane).width;
    await tester.drag(
      find.byKey(const ValueKey('navigator-divider')),
      const Offset(80, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(pane).width, greaterThan(originalWidth));
    expect(tester.getSize(pane).width, lessThanOrEqualTo(460));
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
  String resolveChildPath(String folderPath, String childName) =>
      '$folderPath/$childName';

  @override
  String sceneFilePath(String projectFolder, Chapter chapter, Scene scene) =>
      '$projectFolder/${chapter.name}/${scene.file}.txt';

  @override
  Future<String> readFileAsText(String filePath) async {
    final contents = _files[filePath];
    if (contents == null) {
      throw ProjectFileNotFoundException(filePath);
    }
    return contents;
  }

  @override
  Future<void> writeFileAsText(String filePath, String content) async {
    // In-memory implementation
  }

  @override
  Future<void> createDirectory(String folderPath) async {
    // In-memory implementation
  }

  @override
  Future<void> deleteFile(String filePath) async {
    // In-memory implementation
  }

  @override
  Future<void> deleteDirectory(String folderPath, {bool recursive = false}) async {
    // In-memory implementation
  }

  @override
  Future<void> renameFile(String oldPath, String newPath) async {
    // In-memory implementation
  }

  @override
  Future<void> renameDirectory(String oldPath, String newPath) async {
    // In-memory implementation
  }
}
