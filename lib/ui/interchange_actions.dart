import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../core/errors.dart';
import '../app/platform.dart' as platform;
import '../app/saf_store.dart';
import '../core/fs_util.dart';
import '../core/interchange/copy_project.dart';
import '../core/interchange/epub_export.dart';
import '../core/interchange/epub_import.dart';
import '../core/interchange/import_writer.dart';
import '../core/interchange/markdown.dart';
import '../core/interchange/tree.dart';
import '../core/names.dart';
import '../core/project.dart';
import '../core/store.dart';
import 'dialogs.dart';

/// File > Import and Export (desktop and iPad/iPhone).

enum InterchangeFormat {
  markdown('Markdown', ['md', 'markdown'], ['net.daringfireball.markdown', 'public.plain-text']),
  epub('ePub', ['epub'], ['org.idpf.epub-container']);

  const InterchangeFormat(this.label, this.extensions, this.utis);
  final String label;
  final List<String> extensions;
  final List<String> utis; // iOS filters by these, not by extension

  XTypeGroup get typeGroup =>
      XTypeGroup(label: label, extensions: extensions, uniformTypeIdentifiers: utis);
}

Future<bool?> _askCitations(BuildContext context) => showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Source references'),
        content: const Text('Remove source references such as [4, 6]?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Remove')),
        ],
      ),
    );

Future<void> _showNotes(BuildContext context, List<String> notes) => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import notes'),
        content: SingleChildScrollView(child: Text(notes.join('\n\n'))),
        actions: [
          FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('OK')),
        ],
      ),
    );

/// Asks for a file and reads it. Returns null if cancelled.
Future<({List<Manuscript> found, List<String> names, String size})?> _readSource(
    BuildContext context, InterchangeFormat format) async {
  final file = await openFile(acceptedTypeGroups: [format.typeGroup], confirmButtonText: 'Import');
  if (file == null || !context.mounted) return null;
  final stem = file.name.replaceAll(RegExp(r'\.[^.]*$'), '');
  final bytes = await file.readAsBytes();

  final List<Manuscript> found;
  if (format == InterchangeFormat.epub) {
    found = [readEpub(bytes)];
  } else {
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      throw const ProjectException('the file is not valid UTF-8');
    }
    var strip = false;
    if (hasCitations(text)) {
      if (!context.mounted) return null;
      final answer = await _askCitations(context);
      if (answer == null) return null;
      strip = answer;
    }
    found = parseMarkdown(text, stem, stripCitations: strip);
  }

  final names = [
    for (final m in found) projectName(m.root.title.isEmpty ? stem : m.root.title)
  ];
  var chapters = 0, scenes = 0, words = 0;
  for (final m in found) {
    final r = previewImport(m);
    chapters += r.chapters;
    scenes += r.scenes;
    words += r.words;
  }
  return (found: found, names: names, size: '$chapters chapters, $scenes scenes, $words words');
}

/// Shows what will be imported and lets a single project be renamed.
Future<bool> _confirmImport(BuildContext context, List<String> names, String size,
    String? Function(String) validate) async {
  if (names.length > 1) {
    return confirm(
      context,
      title: 'Import ${names.length} projects?',
      message: '${names.join(', ')}\n\n$size',
      confirmLabel: 'Import',
    );
  }
  final name = await promptName(
    context,
    title: 'Import $size',
    label: 'Project name',
    initial: names.single,
    okLabel: 'Import',
    validate: validate,
  );
  if (name == null) return false;
  names[0] = name;
  return true;
}

/// Asks for a file, shows what will be imported and creates the project(s).
/// Returns the folder of the first one, or null if nothing was created.
/// Problems are thrown.
Future<String?> importProject(
  BuildContext context,
  InterchangeFormat format, {
  required String parent,
  required String author,
}) async {
  final source = await _readSource(context, format);
  if (source == null) return null;
  final (:found, :names, :size) = source;

  if (parent.isEmpty || !Directory(parent).existsSync()) {
    final picked = await getDirectoryPath(confirmButtonText: 'Create projects here');
    if (picked == null) return null;
    parent = picked;
  }
  if (!context.mounted) return null;

  final ok = await _confirmImport(
    context,
    names,
    size,
    (n) => nameProblem(n) ?? (pathExists(nativePath(parent, n)) ? '"$n" already exists' : null),
  );
  if (!ok) return null;

  String? first;
  final notes = <String>[];
  for (var i = 0; i < found.length; i++) {
    try {
      final r = writeImport(found[i], parent, names[i], author: author);
      first ??= r.dir;
      notes.addAll(r.warnings);
    } catch (e) {
      notes.add('${names[i]}: not imported: $e');
    }
  }
  if (notes.isNotEmpty && context.mounted) await _showNotes(context, notes);
  return first;
}

/// The same for iPad and iPhone, where the destination is not a plain folder:
/// [createFolder] makes a new, empty project folder there (and refuses to
/// reuse one). It is asked for after the name, so [chooseDestination] comes
/// first and returns that function (null if cancelled).
Future<ProjectStore?> importToStore(
  BuildContext context,
  InterchangeFormat format, {
  required String author,
  required Future<Future<ProjectStore> Function(String name)?> Function() chooseDestination,
}) async {
  final source = await _readSource(context, format);
  if (source == null || !context.mounted) return null;
  final (:found, :names, :size) = source;
  if (!await _confirmImport(context, names, size, nameProblem)) return null;
  final createFolder = await chooseDestination();
  if (createFolder == null) return null;

  ProjectStore? first;
  final notes = <String>[];
  for (var i = 0; i < found.length; i++) {
    // Built locally first, then copied to where it belongs.
    final temp = Directory.systemTemp.createTempSync('wordterm-import');
    try {
      final r = writeImport(found[i], temp.path, names[i], author: author);
      final target = await createFolder(names[i]);
      await copyProject(r.dir, target);
      first ??= target;
      notes.addAll(r.warnings);
    } catch (e) {
      notes.add('${names[i]}: not imported: $e');
    } finally {
      temp.deleteSync(recursive: true);
    }
  }
  if (notes.isNotEmpty && context.mounted) await _showNotes(context, notes);
  return first;
}

/// Asks where to save and writes the project, or the chapter at
/// [chapterPath]. Returns the written path, or null if cancelled.
Future<String?> exportProject(
  BuildContext context,
  Project project,
  InterchangeFormat format, {
  String? chapterPath,
  String language = '',
  String author = '',
}) async {
  final Uint8List data = format == InterchangeFormat.epub
      ? exportEpub(project,
          chapterPath: chapterPath, language: language, fallbackAuthor: author)
      : utf8.encode(exportMarkdown(project, chapterPath: chapterPath));
  final ext = format.extensions.first;
  final title = chapterPath?.split('/').last ?? project.meta.name;
  if (platform.isMobile) {
    return SafStore.exportFile('${projectName(title)}.$ext', data);
  }
  final location = await getSaveLocation(
    acceptedTypeGroups: [format.typeGroup],
    suggestedName: '${projectName(title)}.$ext',
    confirmButtonText: 'Export',
  );
  if (location == null) return null;
  var path = location.path;
  if (!format.extensions.any((e) => path.toLowerCase().endsWith('.$e'))) {
    path = '$path.$ext';
    // The file dialog only asked about the name without the extension.
    if (File(path).existsSync()) {
      if (!context.mounted) return null;
      final ok = await confirm(context,
          title: 'Replace file?', message: '$path already exists.', confirmLabel: 'Replace');
      if (!ok) return null;
    }
  }
  writeFileAtomic(path, data);
  return path;
}
