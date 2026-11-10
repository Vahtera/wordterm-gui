import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'settings/app_settings.dart';
import 'storage/io_project_source.dart';
import 'storage/project_source.dart';
import 'ui/project_screen.dart';

void main() {
  runApp(const WordtermGuiApp());
}

class WordtermGuiApp extends StatefulWidget {
  const WordtermGuiApp({
    super.key,
    this.projectSource,
    this.folderPicker,
    this.settings,
  });

  final ProjectSource? projectSource;
  final Future<String?> Function()? folderPicker;
  final AppSettings? settings;

  @override
  State<WordtermGuiApp> createState() => _WordtermGuiAppState();
}

class _WordtermGuiAppState extends State<WordtermGuiApp> {
  late final Future<AppSettings> _settingsFuture;

  @override
  void initState() {
    super.initState();
    _settingsFuture = widget.settings == null
        ? AppSettings.load()
        : Future<AppSettings>.value(widget.settings!);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppSettings>(
      future: _settingsFuture,
      builder: (context, snapshot) {
        final settings = snapshot.data;
        if (settings == null) {
          return const MaterialApp(
            home: Scaffold(body: Center(child: CircularProgressIndicator())),
          );
        }

        return MaterialApp(
          title: 'Wordterm',
          theme: _buildTheme(Brightness.light),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: switch (settings.appearance) {
            AppAppearance.system => ThemeMode.system,
            AppAppearance.light => ThemeMode.light,
            AppAppearance.dark => ThemeMode.dark,
          },
          home: ProjectScreen(
            source: widget.projectSource ?? const IoProjectSource(),
            folderPicker: widget.folderPicker ?? _pickProjectFolder,
            settings: settings,
            onPreferencesChanged: () => setState(() {}),
          ),
        );
      },
    );
  }
}

ThemeData _buildTheme(Brightness brightness) {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF52645A),
    brightness: brightness,
  );
  return ThemeData(
    colorScheme: colorScheme,
    scaffoldBackgroundColor: brightness == Brightness.light
        ? const Color(0xFFF7F7F4)
        : colorScheme.surface,
    useMaterial3: true,
  );
}

Future<String?> _pickProjectFolder() => getDirectoryPath();
