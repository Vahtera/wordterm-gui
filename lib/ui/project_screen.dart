import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../models/project.dart';
import '../settings/app_settings.dart';
import '../storage/io_project_source.dart';
import '../storage/project_source.dart';
import 'reader_settings_dialog.dart';

class ProjectScreen extends StatefulWidget {
  const ProjectScreen({
    required this.source,
    required this.folderPicker,
    super.key,
    this.settings,
    this.onPreferencesChanged,
  });

  final ProjectSource source;
  final Future<String?> Function() folderPicker;
  final AppSettings? settings;
  final VoidCallback? onPreferencesChanged;

  @override
  State<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends State<ProjectScreen> {
  Project? _project;
  String? _projectFolder;
  List<String> _recentProjects = const [];
  List<List<int>> _wordCounts = const [];
  int? _selectedChapterIndex;
  int? _selectedSceneIndex;
  String _sceneText = '';
  String? _errorMessage;
  bool _isLoading = false;
  bool _isLoadingScene = false;
  bool _sceneFileMissing = false;
  bool _focusMode = false;
  bool _mobileShowingReader = false;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final FocusNode _navigatorFocusNode = FocusNode(
    debugLabel: 'Wordterm navigator pane',
  );
  late final FocusNode _readerFocusNode = FocusNode(
    debugLabel: 'Wordterm reader pane',
  );
  late final Future<AppSettings> _settingsFuture;
  AppSettings? _settings;

  @override
  void initState() {
    super.initState();
    _settingsFuture = widget.settings == null
        ? AppSettings.load()
        : Future<AppSettings>.value(widget.settings!);
    unawaited(_loadRecentProjects());
  }

  Future<void> _loadRecentProjects() async {
    final settings = await _settingsFuture;
    if (!mounted) {
      return;
    }
    setState(() {
      _settings = settings;
      _recentProjects = settings.recentProjects;
    });
  }

  Future<AppSettings> _getSettings() async {
    return _settings ??= await _settingsFuture;
  }

  @override
  void dispose() {
    _navigatorFocusNode.dispose();
    _readerFocusNode.dispose();
    super.dispose();
  }

  Future<void> _showReaderSettings() async {
    final settings = await _getSettings();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => ReaderSettingsDialog(
        settings: settings,
        onChanged: () => widget.onPreferencesChanged?.call(),
      ),
    );
  }

  void _toggleFocusMode() {
    if (_project != null) {
      setState(() => _focusMode = !_focusMode);
    }
  }

  void _togglePaneFocus() {
    if (_project == null || _focusMode) return;
    final focusNode =
        _readerFocusNode.hasFocus ? _navigatorFocusNode : _readerFocusNode;
    focusNode.requestFocus();
  }

  Widget _buildReader(Project project, {required bool focusMode}) {
    final settings = _settings;
    return _ReaderPane(
      project: project,
      selectedChapterIndex: _selectedChapterIndex,
      selectedSceneIndex: _selectedSceneIndex,
      sceneText: _sceneText,
      sceneMissing: _sceneFileMissing,
      isLoading: _isLoadingScene,
      wordCounts: _wordCounts,
      errorMessage: _errorMessage,
      fontSize: settings?.readerFontSize ?? 18,
      typeface: settings?.readerTypeface ?? ReaderTypeface.serif,
      wordWrap: settings?.wordWrap ?? true,
      showStatusLine: !focusMode,
    );
  }

  Future<void> _chooseProjectFolder() async {
    try {
      final folder = await widget.folderPicker();
      if (folder != null) {
        await _loadProject(folder);
      }
    } catch (error) {
      _showError('Could not open the project folder: $error');
    }
  }

  Future<void> _loadProject(String folder) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final metadataPath = await widget.source.findProjectJson(folder);
      final metadataText = await widget.source.readFileAsText(metadataPath);
      final decoded = jsonDecode(metadataText);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('The project JSON must contain an object.');
      }

      final project = Project.fromJson(decoded);
      final wordCounts = await _countProjectWords(folder, project);
      final settings = await _getSettings();
      final savedScene =
          settings.lastOpenedScene(folder) ?? project.lastOpenedScene;
      final location = _findScene(project, savedScene) ?? _firstScene(project);
      var sceneText = '';
      var sceneFileMissing = false;
      if (location != null) {
        final scene =
            project.chapters[location.chapterIndex].scenes[location.sceneIndex];
        final content = await _readScene(folder, project, location);
        sceneText = content.text;
        sceneFileMissing = content.missing;
        await settings.setLastOpenedScene(
          folder,
          LastOpenedScene(
            chapter: project.chapters[location.chapterIndex].name,
            scene: scene.name,
          ),
        );
      }
      await settings.rememberProject(folder);

      if (!mounted) {
        return;
      }
      setState(() {
        _project = project;
        _projectFolder = folder;
        _recentProjects = settings.recentProjects;
        _wordCounts = wordCounts;
        _selectedChapterIndex = location?.chapterIndex;
        _selectedSceneIndex = location?.sceneIndex;
        _mobileShowingReader = false;
        _sceneText = sceneText;
        _sceneFileMissing = sceneFileMissing;
        _isLoadingScene = false;
      });
    } catch (error) {
      _showError(_projectError(error));
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  String _projectError(Object error) {
    if (error is ProjectMetadataException) {
      return error.message;
    }
    if (error is FormatException) {
      return 'Could not read the project metadata: ${error.message}';
    }
    return 'Could not open the project: $error';
  }

  Future<List<List<int>>> _countProjectWords(
    String folder,
    Project project,
  ) async {
    final counts = <List<int>>[];
    for (final chapter in project.chapters) {
      final chapterCounts = await Future.wait(
        chapter.scenes.map((scene) async {
          final path = resolveSceneFilePath(folder, chapter, scene);
          try {
            return _wordCount(await widget.source.readFileAsText(path));
          } on ProjectFileNotFoundException {
            return 0;
          }
        }),
      );
      counts.add(chapterCounts);
    }
    return counts;
  }

  Future<({String text, bool missing})> _readScene(
    String folder,
    Project project,
    ({int chapterIndex, int sceneIndex}) location,
  ) async {
    final chapter = project.chapters[location.chapterIndex];
    final scene = chapter.scenes[location.sceneIndex];
    final path = resolveSceneFilePath(folder, chapter, scene);
    try {
      return (text: await widget.source.readFileAsText(path), missing: false);
    } on ProjectFileNotFoundException {
      return (text: '', missing: true);
    }
  }

  ({int chapterIndex, int sceneIndex})? _findScene(
    Project project,
    LastOpenedScene? requested,
  ) {
    if (requested == null) {
      return null;
    }
    for (var chapterIndex = 0;
        chapterIndex < project.chapters.length;
        chapterIndex++) {
      final chapter = project.chapters[chapterIndex];
      if (chapter.name != requested.chapter) {
        continue;
      }
      for (var sceneIndex = 0;
          sceneIndex < chapter.scenes.length;
          sceneIndex++) {
        if (chapter.scenes[sceneIndex].name == requested.scene) {
          return (chapterIndex: chapterIndex, sceneIndex: sceneIndex);
        }
      }
    }
    return null;
  }

  ({int chapterIndex, int sceneIndex})? _firstScene(Project project) {
    for (var chapterIndex = 0;
        chapterIndex < project.chapters.length;
        chapterIndex++) {
      if (project.chapters[chapterIndex].scenes.isNotEmpty) {
        return (chapterIndex: chapterIndex, sceneIndex: 0);
      }
    }
    return null;
  }

  Future<void> _selectScene(int chapterIndex, int sceneIndex) async {
    final project = _project;
    final folder = _projectFolder;
    if (project == null || folder == null) {
      return;
    }

    setState(() {
      _selectedChapterIndex = chapterIndex;
      _selectedSceneIndex = sceneIndex;
      _isLoadingScene = true;
      _sceneFileMissing = false;
      _errorMessage = null;
    });

    try {
      final content = await _readScene(
        folder,
        project,
        (chapterIndex: chapterIndex, sceneIndex: sceneIndex),
      );
      final chapter = project.chapters[chapterIndex];
      final scene = chapter.scenes[sceneIndex];
      final settings = await _getSettings();
      await settings.setLastOpenedScene(
        folder,
        LastOpenedScene(chapter: chapter.name, scene: scene.name),
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _sceneText = content.text;
        _sceneFileMissing = content.missing;
        _isLoadingScene = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _sceneText = '';
        _isLoadingScene = false;
        _errorMessage = 'Could not read this scene: $error';
      });
    }
  }

  void _showError(String message) {
    if (!mounted) {
      return;
    }
    setState(() => _errorMessage = message);
  }

  static int _wordCount(String text) {
    final trimmed = text.trim();
    return trimmed.isEmpty ? 0 : trimmed.split(RegExp(r'\s+')).length;
  }

  @override
  Widget build(BuildContext context) {
    final project = _project;
    final selectedChapter = _selectedChapterIndex;
    final selectedScene = _selectedSceneIndex;
    final title = project == null
        ? 'Wordterm'
        : project.name.isEmpty
            ? p.basename(_projectFolder!)
            : project.name;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isPhone = constraints.maxWidth < 600;
        final isPortraitTablet =
            constraints.maxWidth >= 600 && constraints.maxWidth < 900;

        void selectScene(int chapterIndex, int sceneIndex) {
          unawaited(_selectScene(chapterIndex, sceneIndex));
          if (isPhone) {
            setState(() => _mobileShowingReader = true);
          }
          if (isPortraitTablet) {
            _scaffoldKey.currentState?.closeDrawer();
          }
        }

        Widget navigator() => _ProjectNavigator(
              project: project!,
              selectedChapterIndex: selectedChapter,
              selectedSceneIndex: selectedScene,
              onSelectScene: selectScene,
            );

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.f11): _toggleFocusMode,
            const SingleActivator(LogicalKeyboardKey.f3): _togglePaneFocus,
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              key: _scaffoldKey,
              drawer: project != null && isPortraitTablet && !_focusMode
                  ? Drawer(width: 320, child: navigator())
                  : null,
              appBar: _focusMode
                  ? null
                  : AppBar(
                      leading: project != null &&
                              isPhone &&
                              _mobileShowingReader
                          ? BackButton(
                              onPressed: () =>
                                  setState(() => _mobileShowingReader = false),
                            )
                          : project != null && isPortraitTablet
                              ? Builder(
                                  builder: (context) => IconButton(
                                    tooltip: 'Open contents',
                                    onPressed: () =>
                                        Scaffold.of(context).openDrawer(),
                                    icon: const Icon(Icons.menu),
                                  ),
                                )
                              : null,
                      title: Text(
                        isPhone && _mobileShowingReader && project != null
                            ? _selectedSceneName(project) ?? title
                            : title,
                      ),
                      actions: [
                        IconButton(
                          tooltip: 'Reading preferences',
                          onPressed: _showReaderSettings,
                          icon: const Icon(Icons.tune),
                        ),
                        if (project != null)
                          IconButton(
                            tooltip: 'Focus mode (F11)',
                            onPressed: _toggleFocusMode,
                            icon:
                                const Icon(Icons.center_focus_strong_outlined),
                          ),
                        IconButton(
                          tooltip: 'Open project',
                          onPressed: _isLoading ? null : _chooseProjectFolder,
                          icon: const Icon(Icons.folder_open_outlined),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
              body: _isLoading && project == null
                  ? const Center(child: CircularProgressIndicator())
                  : project == null
                      ? _ProjectWelcome(
                          recentProjects: _recentProjects,
                          errorMessage: _errorMessage,
                          onOpenProject: _chooseProjectFolder,
                          onOpenRecent: _loadProject,
                        )
                      : _focusMode
                          ? Stack(
                              children: [
                                Positioned.fill(
                                  child: _buildReader(project, focusMode: true),
                                ),
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: IconButton.filledTonal(
                                    tooltip: 'Exit focus mode (F11)',
                                    onPressed: _toggleFocusMode,
                                    icon: const Icon(Icons.close_fullscreen),
                                  ),
                                ),
                              ],
                            )
                          : isPhone
                              ? _mobileShowingReader
                                  ? _buildReader(project, focusMode: false)
                                  : navigator()
                              : isPortraitTablet
                                  ? _buildReader(project, focusMode: false)
                                  : Row(
                                      children: [
                                        Focus(
                                          focusNode: _navigatorFocusNode,
                                          child: SizedBox(
                                            width: 280,
                                            child: navigator(),
                                          ),
                                        ),
                                        const VerticalDivider(width: 1),
                                        Expanded(
                                          child: Focus(
                                            focusNode: _readerFocusNode,
                                            child: _buildReader(
                                              project,
                                              focusMode: false,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
            ),
          ),
        );
      },
    );
  }

  String? _selectedSceneName(Project project) {
    final chapterIndex = _selectedChapterIndex;
    final sceneIndex = _selectedSceneIndex;
    if (chapterIndex == null || sceneIndex == null) return null;
    return project.chapters[chapterIndex].scenes[sceneIndex].name;
  }
}

class _ProjectWelcome extends StatelessWidget {
  const _ProjectWelcome({
    required this.recentProjects,
    required this.onOpenProject,
    required this.onOpenRecent,
    this.errorMessage,
  });

  final List<String> recentProjects;
  final VoidCallback onOpenProject;
  final ValueChanged<String> onOpenRecent;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(32),
          children: [
            Text('Read your Wordterm projects',
                style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(
              'Choose a project folder to open it without changing its files.',
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 24),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: onOpenProject,
                icon: const Icon(Icons.folder_open_outlined),
                label: const Text('Open project'),
              ),
            ),
            if (errorMessage != null) ...[
              const SizedBox(height: 20),
              _NoticeStrip(message: errorMessage!, isError: true),
            ],
            const SizedBox(height: 32),
            Text('Recent projects', style: theme.textTheme.titleMedium),
            const Divider(height: 16),
            if (recentProjects.isEmpty)
              Text('No recent projects', style: theme.textTheme.bodyMedium)
            else
              for (final folder in recentProjects)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.description_outlined),
                  title: Text(p.basename(folder)),
                  subtitle: Text(folder,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => onOpenRecent(folder),
                ),
          ],
        ),
      ),
    );
  }
}

class _ProjectNavigator extends StatelessWidget {
  const _ProjectNavigator({
    required this.project,
    required this.selectedChapterIndex,
    required this.selectedSceneIndex,
    required this.onSelectScene,
  });

  final Project project;
  final int? selectedChapterIndex;
  final int? selectedSceneIndex;
  final void Function(int chapterIndex, int sceneIndex) onSelectScene;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 16, 8),
            child: Text('CONTENTS', style: theme.textTheme.labelLarge),
          ),
          Expanded(
            child: project.chapters.isEmpty
                ? const Center(child: Text('No chapters'))
                : ListView.builder(
                    itemCount: project.chapters.length,
                    itemBuilder: (context, chapterIndex) {
                      final chapter = project.chapters[chapterIndex];
                      return ExpansionTile(
                        key: PageStorageKey('chapter-$chapterIndex'),
                        initiallyExpanded: chapterIndex == selectedChapterIndex,
                        title: Text(chapter.name),
                        children: [
                          for (var sceneIndex = 0;
                              sceneIndex < chapter.scenes.length;
                              sceneIndex++)
                            ListTile(
                              key: ValueKey('scene-$chapterIndex-$sceneIndex'),
                              dense: true,
                              selected: chapterIndex == selectedChapterIndex &&
                                  sceneIndex == selectedSceneIndex,
                              contentPadding: const EdgeInsets.only(
                                left: 36,
                                right: 12,
                              ),
                              title: Text(chapter.scenes[sceneIndex].name),
                              onTap: () =>
                                  onSelectScene(chapterIndex, sceneIndex),
                            ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _ReaderPane extends StatelessWidget {
  const _ReaderPane({
    required this.project,
    required this.selectedChapterIndex,
    required this.selectedSceneIndex,
    required this.sceneText,
    required this.sceneMissing,
    required this.isLoading,
    required this.wordCounts,
    required this.fontSize,
    required this.typeface,
    required this.wordWrap,
    required this.showStatusLine,
    this.errorMessage,
  });

  final Project project;
  final int? selectedChapterIndex;
  final int? selectedSceneIndex;
  final String sceneText;
  final bool sceneMissing;
  final bool isLoading;
  final List<List<int>> wordCounts;
  final double fontSize;
  final ReaderTypeface typeface;
  final bool wordWrap;
  final bool showStatusLine;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    final hasSelection =
        selectedChapterIndex != null && selectedSceneIndex != null;
    final chapter =
        hasSelection ? project.chapters[selectedChapterIndex!] : null;
    final scene = chapter == null ? null : chapter.scenes[selectedSceneIndex!];
    final sceneWords = hasSelection
        ? wordCounts[selectedChapterIndex!][selectedSceneIndex!]
        : 0;
    final chapterWords = hasSelection
        ? wordCounts[selectedChapterIndex!].fold<int>(0, (a, b) => a + b)
        : 0;
    final projectWords = wordCounts
        .expand((chapterCounts) => chapterCounts)
        .fold<int>(0, (a, b) => a + b);

    return Column(
      children: [
        if (project.hasNewerFormat)
          const _NoticeStrip(
            message:
                'This project uses a newer format version. Some details may not be recognized.',
          ),
        if (errorMessage != null)
          _NoticeStrip(message: errorMessage!, isError: true),
        if (sceneMissing)
          const _NoticeStrip(
            message:
                'Scene file is missing or unavailable; showing an empty scene.',
          ),
        Expanded(
          child: isLoading
              ? const Center(child: CircularProgressIndicator())
              : scene == null
                  ? const Center(child: Text('This project has no scenes.'))
                  : SingleChildScrollView(
                      scrollDirection:
                          wordWrap ? Axis.vertical : Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 36,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: wordWrap ? 760 : double.infinity,
                          ),
                          child: SelectionArea(
                            child: Text(
                              sceneText,
                              softWrap: wordWrap,
                              style: TextStyle(
                                fontFamily: typeface == ReaderTypeface.serif
                                    ? 'Noto Serif'
                                    : 'monospace',
                                fontFamilyFallback:
                                    typeface == ReaderTypeface.serif
                                        ? const ['serif']
                                        : const ['monospace'],
                                fontSize: fontSize,
                                height: 1.65,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
        ),
        if (showStatusLine)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Text(
              'Scene: $sceneWords words  |  '
              'Chapter: $chapterWords words  |  '
              'Project: $projectWords words',
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
      ],
    );
  }
}

class _NoticeStrip extends StatelessWidget {
  const _NoticeStrip({required this.message, this.isError = false});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final background =
        isError ? colorScheme.errorContainer : colorScheme.secondaryContainer;
    final foreground = isError
        ? colorScheme.onErrorContainer
        : colorScheme.onSecondaryContainer;
    return Container(
      width: double.infinity,
      color: background,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.info_outline,
            size: 18,
            color: foreground,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: TextStyle(color: foreground))),
        ],
      ),
    );
  }
}
