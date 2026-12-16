import 'package:material_ui/material_ui.dart';

import 'app/platform.dart' as platform;
import 'settings/app_settings.dart';
import 'settings/theme_config.dart';
import 'settings/wordterm_theme.dart';
import 'settings/wordterm_config.dart';
import 'ui/workspace_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await platform.initPlatform();
  runApp(const WordtermGuiApp());
}

class WordtermGuiApp extends StatefulWidget {
  const WordtermGuiApp({
    super.key,
    this.settings,
    this.wordtermConfig,
    this.themeConfLoader,
  });

  final AppSettings? settings;
  final WordtermConfig? wordtermConfig;
  final Future<String?> Function()? themeConfLoader;

  @override
  State<WordtermGuiApp> createState() => _WordtermGuiAppState();
}

class _WordtermGuiAppState extends State<WordtermGuiApp> {
  late final Future<(AppSettings, WordtermConfig)> _bootstrapFuture;

  @override
  void initState() {
    super.initState();
    _bootstrapFuture = _loadSettings();
  }

  Future<(AppSettings, WordtermConfig)> _loadSettings() async {
    final settings = widget.settings ?? await AppSettings.load();
    final wordtermConfig = widget.wordtermConfig ?? await WordtermConfig.load();
    if (settings.savedThemeId == null) {
      await settings.setThemeId(wordtermConfig.themeId);
    }
    return (settings, wordtermConfig);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(AppSettings, WordtermConfig)>(
      future: _bootstrapFuture,
      builder: (context, snapshot) {
        final bootstrap = snapshot.data;
        if (bootstrap == null) {
          return const MaterialApp(
            home: Scaffold(body: Center(child: CircularProgressIndicator())),
          );
        }
        final settings = bootstrap.$1;
        final wordtermConfig = bootstrap.$2;
        final palette = ThemeConfig.resolve(
          settings.themeId,
          themeConfText:
              settings.importedThemeConf ?? wordtermConfig.themeConfText,
          overrides:
              wordtermConfig.themeOverrides[settings.themeId] ?? const {},
        );

        return MaterialApp(
          title: 'Wordterm',
          theme: _buildTheme(Brightness.light, palette),
          darkTheme: _buildTheme(Brightness.dark, palette),
          themeMode: switch (settings.appearance) {
            AppAppearance.system => ThemeMode.system,
            AppAppearance.light => ThemeMode.light,
            AppAppearance.dark => ThemeMode.dark,
          },
          home: WorkspaceScreen(
            settings: settings,
            wordtermConfig: wordtermConfig,
            themeWarnings: palette.warnings,
            themeConfLoader: widget.themeConfLoader,
            onPreferencesChanged: () => setState(() {}),
          ),
        );
      },
    );
  }
}

ThemeData _buildTheme(Brightness brightness, ThemePalette palette) {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF52645A),
    brightness: brightness,
  );
  final editorBackground = palette['editor_background'];
  final editorForeground = palette['editor_foreground'];
  final titleForeground = palette['title_foreground'];
  final frameForeground = palette['frame_foreground'];
  final overlayBackground = palette['overlay_background'];
  final overlayForeground = palette['overlay_foreground'];
  return ThemeData(
    colorScheme: colorScheme,
    scaffoldBackgroundColor: brightness == Brightness.light
        ? editorBackground != null
            ? Color(editorBackground)
            : const Color(0xFFF7F7F4)
        : Color(editorBackground ?? colorScheme.surface.toARGB32()),
    appBarTheme: AppBarTheme(
      foregroundColor: titleForeground == null
          ? colorScheme.onSurface
          : Color(titleForeground),
    ),
    textTheme: ThemeData(brightness: brightness).textTheme.apply(
          bodyColor: editorForeground == null
              ? colorScheme.onSurface
              : Color(editorForeground),
          displayColor: editorForeground == null
              ? colorScheme.onSurface
              : Color(editorForeground),
        ),
    dividerTheme: DividerThemeData(
      color: frameForeground == null
          ? colorScheme.outlineVariant
          : Color(frameForeground),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: overlayBackground == null
          ? colorScheme.surface
          : Color(overlayBackground),
      titleTextStyle: TextStyle(
        color: overlayForeground == null
            ? colorScheme.onSurface
            : Color(overlayForeground),
      ),
      contentTextStyle: TextStyle(
        color: overlayForeground == null
            ? colorScheme.onSurface
            : Color(overlayForeground),
      ),
    ),
    extensions: [
      WordtermThemeColors(
        navigatorBackground: palette['navigator_background'],
        navigatorForeground: palette['navigator_foreground'],
        overlayBackground: palette['overlay_background'],
        overlayForeground: palette['overlay_foreground'],
        frameForeground: frameForeground,
      ),
    ],
    useMaterial3: true,
  );
}
