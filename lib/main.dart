import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'storage/io_project_source.dart';
import 'storage/project_source.dart';
import 'ui/project_screen.dart';

void main() {
  runApp(const WordtermGuiApp());
}

class WordtermGuiApp extends StatelessWidget {
  const WordtermGuiApp({
    super.key,
    this.projectSource,
    this.folderPicker,
  });

  final ProjectSource? projectSource;
  final Future<String?> Function()? folderPicker;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wordterm',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF52645A)),
        scaffoldBackgroundColor: const Color(0xFFF7F7F4),
        useMaterial3: true,
      ),
      home: ProjectScreen(
        source: projectSource ?? const IoProjectSource(),
        folderPicker: folderPicker ?? _pickProjectFolder,
      ),
    );
  }
}

Future<String?> _pickProjectFolder() => getDirectoryPath();
