import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../models/project.dart';
import '../models/word_count.dart';
import '../services/project_service.dart';
import '../settings/app_settings.dart';
import '../settings/wordterm_theme.dart';
import '../settings/wordterm_config.dart';
import '../storage/project_source.dart';
import 'reader_settings_dialog.dart';

class ProjectScreen extends StatefulWidget {
  const ProjectScreen({
    required this.source,
    required this.folderPicker,
    super.key,
    this.settings,
    this.onPreferencesChanged,
    this.wordtermConfig = const WordtermConfig(),
    this.themeWarnings = const [],
    this.themeConfLoader,
  });

  final ProjectSource source;
  final Future<String?> Function() folderPicker;
  final AppSettings? settings;
  final VoidCallback? onPreferencesChanged;
  final WordtermConfig wordtermConfig;
  final List<String> themeWarnings;
  final Future<String?> Function()? themeConfLoader;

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
  bool _isProgrammaticallyUpdatingText = false;
  double _navigatorWidth = 280;
  int? _navigatorCursorChapter;
  int? _navigatorCursorScene;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final FocusNode _navigatorFocusNode = FocusNode(
    debugLabel: 'Wordterm navigator pane',
  );
  late final FocusNode _readerFocusNode = FocusNode(
    debugLabel: 'Wordterm reader pane',
  );
  late final TextEditingController _sceneTextController = TextEditingController();
  late final Future<AppSettings> _settingsFuture;
  AppSettings? _settings;

  @override
  void initState() {
    super.initState();
    _settingsFuture = widget.settings == null
        ? AppSettings.load()
        : Future<AppSettings>.value(widget.settings!);
    _sceneTextController.addListener(_onSceneTextChanged);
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
      _navigatorWidth = settings.navigatorWidth;
    });
    if (settings.reopenLastProject && settings.recentProjects.isNotEmpty) {
      unawaited(_loadProject(settings.recentProjects.first));
    }
  }

  Future<AppSettings> _getSettings() async {
    return _settings ??= await _settingsFuture;
  }

  @override
  void dispose() {
    _sceneTextController.removeListener(_onSceneTextChanged);
    _navigatorFocusNode.dispose();
    _readerFocusNode.dispose();
    _sceneTextController.dispose();
    super.dispose();
  }

  void _onSceneTextChanged() {
    if (_isProgrammaticallyUpdatingText) return;
    setState(() {
      _sceneText = _sceneTextController.text;
    });
  }

  Future<void> _showReaderSettings() async {
    final settings = await _getSettings();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => ReaderSettingsDialog(
        settings: settings,
        onChanged: () => widget.onPreferencesChanged?.call(),
        onImportTheme: _importThemeConf,
        wordtermConfig: widget.wordtermConfig,
        themeWarnings: widget.themeWarnings,
      ),
    );
  }

  Future<void> _importThemeConf() async {
    final text = await widget.themeConfLoader?.call() ?? await _pickThemeConf();
    if (text == null) return;
    final settings = await _getSettings();
    await settings.setImportedThemeConf(text);
    await settings.setThemeId('user');
    if (!mounted) return;
    widget.onPreferencesChanged?.call();
  }

  Future<String?> _pickThemeConf() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Theme configuration', extensions: ['conf', 'toml']),
      ],
    );
    return file?.readAsString();
  }

  void _toggleFocusMode() {
    if (_project != null) {
      setState(() => _focusMode = !_focusMode);
    }
  }

  void _togglePaneFocus() {
    if (_project == null || _focusMode) return;
    final focusNode =
        _navigatorFocusNode.hasFocus ? _readerFocusNode : _navigatorFocusNode;
    focusNode.requestFocus();
  }

  KeyEventResult _handleNavigatorKey(FocusNode node, KeyEvent event) {
    final project = _project;
    if (event is! KeyDownEvent || project == null) {
      return KeyEventResult.ignored;
    }
    final locations = <({int chapterIndex, int sceneIndex})>[];
    for (var chapterIndex = 0;
        chapterIndex < project.chapters.length;
        chapterIndex++) {
      for (var sceneIndex = 0;
          sceneIndex < project.chapters[chapterIndex].scenes.length;
          sceneIndex++) {
        locations.add((chapterIndex: chapterIndex, sceneIndex: sceneIndex));
      }
    }
    if (locations.isEmpty) return KeyEventResult.ignored;

    var cursor = locations.indexWhere(
      (location) =>
          location.chapterIndex == _navigatorCursorChapter &&
          location.sceneIndex == _navigatorCursorScene,
    );
    if (cursor < 0) cursor = 0;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter) {
      final location = locations[cursor];
      unawaited(_selectScene(location.chapterIndex, location.sceneIndex));
      return KeyEventResult.handled;
    }

    var next = cursor;
    if (key == LogicalKeyboardKey.arrowDown) {
      next = (cursor + 1).clamp(0, locations.length - 1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      next = (cursor - 1).clamp(0, locations.length - 1);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      final chapter = locations[cursor].chapterIndex;
      next =
          locations.indexWhere((location) => location.chapterIndex > chapter);
      if (next < 0) return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      final chapter = locations[cursor].chapterIndex;
      var previousChapter = -1;
      for (final location in locations) {
        if (location.chapterIndex < chapter &&
            location.chapterIndex > previousChapter) {
          previousChapter = location.chapterIndex;
        }
      }
      if (previousChapter < 0) return KeyEventResult.handled;
      next = locations.indexWhere(
        (location) => location.chapterIndex == previousChapter,
      );
    } else {
      return KeyEventResult.ignored;
    }

    final location = locations[next];
    setState(() {
      _navigatorCursorChapter = location.chapterIndex;
      _navigatorCursorScene = location.sceneIndex;
    });
    return KeyEventResult.handled;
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
      themeWarnings: widget.themeWarnings,
      configWarning: widget.wordtermConfig.warning,
      sceneTextController: _sceneTextController,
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
        _navigatorCursorChapter = location?.chapterIndex;
        _navigatorCursorScene = location?.sceneIndex;
        _mobileShowingReader = false;
        _sceneText = sceneText;
        _sceneFileMissing = sceneFileMissing;
        _isLoadingScene = false;
      });
      // Sync the controller's text after state update
      _isProgrammaticallyUpdatingText = true;
      _sceneTextController.text = _sceneText;
      _sceneTextController.selection = TextSelection.fromPosition(
        TextPosition(offset: _sceneText.length),
      );
      _isProgrammaticallyUpdatingText = false;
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
    if (error is ProjectSourceException) {
      return 'Project file is unavailable: ${error.message}';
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
          final path = widget.source.sceneFilePath(folder, chapter, scene);
          try {
            return countWords(await widget.source.readFileAsText(path));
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
    final path = widget.source.sceneFilePath(folder, chapter, scene);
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
      _navigatorCursorChapter = chapterIndex;
      _navigatorCursorScene = sceneIndex;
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
      // Sync the controller's text after state update
      _isProgrammaticallyUpdatingText = true;
      _sceneTextController.text = _sceneText;
      // Reset cursor to beginning
      _sceneTextController.selection = TextSelection.fromPosition(
        TextPosition(offset: 0),
      );
      _isProgrammaticallyUpdatingText = false;
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _sceneText = '';
        _isLoadingScene = false;
        _errorMessage = 'Could not read this scene: $error';
      });
      _isProgrammaticallyUpdatingText = true;
      _sceneTextController.text = '';
      _sceneTextController.selection = TextSelection.fromPosition(
        TextPosition(offset: 0),
      );
      _isProgrammaticallyUpdatingText = false;
    }
  }

  void _showError(String message) {
    if (!mounted) {
      return;
    }
    setState(() => _errorMessage = message);
  }

  Future<void> _saveScene() async {
    final project = _project;
    final folder = _projectFolder;
    if (project == null || folder == null) return;

    final chapter = project.chapters[_selectedChapterIndex!];
    final scene = chapter.scenes[_selectedSceneIndex!];
    final chapterName = chapter.name;

    try {
      final projectFile = ProjectFile(
        path: folder,
        project: project,
        source: widget.source,
      );
      await projectFile.writeScene(chapterName, scene, _sceneText);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error saving: $error')),
      );
    }
  }

  Future<void> _createNewProject(String name, String author) async {
    final parentFolder = await widget.folderPicker();
    if (parentFolder == null) return;

    try {
      final creator = ProjectCreator(widget.source);
      final projectPath = await creator.create(parentFolder, name, author: author);
      await _loadProject(projectPath);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error creating project: $error')),
      );
    }
  }

  void _showCreateProjectDialog() {
    showDialog<void>(
      context: context,
      builder: (context) {
        final nameController = TextEditingController();
        final authorController = TextEditingController();
        return AlertDialog(
          title: const Text('New Project'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(labelText: 'Project name'),
              ),
              TextField(
                controller: authorController,
                decoration: const InputDecoration(labelText: 'Author'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final name = nameController.text.trim();
                if (name.isNotEmpty) {
                  Navigator.of(context).pop();
                  unawaited(_createNewProject(name, authorController.text));
                }
              },
              child: const Text('Create'),
            ),
          ],
        );
      },
    );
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
              selectedChapterIndex: _navigatorCursorChapter ?? selectedChapter,
              selectedSceneIndex: _navigatorCursorScene ?? selectedScene,
              onSelectScene: selectScene,
            );

        return CallbackShortcuts(
          bindings: {
            if (_parseShortcut(widget.wordtermConfig.keys['screenwriter'])
                case final shortcut?)
              shortcut: _toggleFocusMode,
            if (_parseShortcut(widget.wordtermConfig.keys['switch_pane'])
                case final shortcut?)
              shortcut: _togglePaneFocus,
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
                        if (project != null)
                          IconButton(
                            tooltip: 'Save (Ctrl+S)',
                            onPressed: _saveScene,
                            icon: const Icon(Icons.save_outlined),
                          ),
                        IconButton(
                          tooltip: 'Reading preferences',
                          onPressed: _showReaderSettings,
                          icon: const Icon(Icons.tune),
                        ),
                        if (project != null)
                          IconButton(
                            tooltip: 'Focus mode ($_screenwriterKeyLabel)',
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
                          configWarning: widget.wordtermConfig.warning,
                          themeWarnings: widget.themeWarnings,
                          onOpenProject: _chooseProjectFolder,
                          onOpenRecent: _loadProject,
                          onCreateProject: _showCreateProjectDialog,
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
                                    tooltip:
                                        'Exit focus mode ($_screenwriterKeyLabel)',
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
                                          onKeyEvent: _handleNavigatorKey,
                                          child: SizedBox(
                                            key: const ValueKey(
                                              'navigator-pane',
                                            ),
                                            width: _navigatorWidth,
                                            child: navigator(),
                                          ),
                                        ),
                                        MouseRegion(
                                          cursor:
                                              SystemMouseCursors.resizeColumn,
                                          child: GestureDetector(
                                            key: const ValueKey(
                                              'navigator-divider',
                                            ),
                                            behavior:
                                                HitTestBehavior.translucent,
                                            onHorizontalDragUpdate: (details) {
                                              setState(() {
                                                _navigatorWidth =
                                                    (_navigatorWidth +
                                                            details.delta.dx)
                                                        .clamp(200, 460)
                                                        .toDouble();
                                              });
                                              unawaited(
                                                  _persistNavigatorWidth());
                                            },
                                            child: SizedBox(
                                              width: 7,
                                              child: Center(
                                                child: Container(
                                                  width: 1,
                                                  color: Theme.of(context)
                                                      .dividerTheme
                                                      .color,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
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

  Future<void> _persistNavigatorWidth() async {
    final settings = await _getSettings();
    await settings.setNavigatorWidth(_navigatorWidth);
  }

  String get _screenwriterKeyLabel =>
      (widget.wordtermConfig.keys['screenwriter'] ?? 'f11').toUpperCase();
}

SingleActivator? _parseShortcut(String? binding) {
  if (binding == null || binding.trim().isEmpty) return null;
  final parts = binding.toLowerCase().split('+').map((part) => part.trim());
  final tokens = parts.toList();
  if (tokens.isEmpty || tokens.any((token) => token.isEmpty)) return null;

  var control = false;
  var alt = false;
  var shift = false;
  var meta = false;
  for (final modifier in tokens.take(tokens.length - 1)) {
    switch (modifier) {
      case 'ctrl':
      case 'control':
        control = true;
      case 'alt':
        alt = true;
      case 'shift':
        shift = true;
      case 'meta':
      case 'cmd':
        meta = true;
      default:
        return null;
    }
  }

  final keyName = tokens.last;
  LogicalKeyboardKey? key;
  if (keyName.startsWith('f')) {
    final number = int.tryParse(keyName.substring(1));
    if (number != null && number >= 1 && number <= 24) {
      key = LogicalKeyboardKey(0x00100000800 + number);
    }
  } else if (keyName == 'space') {
    key = LogicalKeyboardKey.space;
  } else if (keyName == 'esc') {
    key = LogicalKeyboardKey.escape;
  } else if (keyName == 'enter') {
    key = LogicalKeyboardKey.enter;
  } else if (keyName.length == 1) {
    key = LogicalKeyboardKey(keyName.codeUnitAt(0));
  }
  if (key == null) return null;
  return SingleActivator(
    key,
    control: control,
    alt: alt,
    shift: shift,
    meta: meta,
  );
}

class _ProjectWelcome extends StatelessWidget {
  const _ProjectWelcome({
    required this.recentProjects,
    required this.onOpenProject,
    required this.onOpenRecent,
    required this.onCreateProject,
    this.errorMessage,
    this.configWarning,
    this.themeWarnings = const [],
  });

  final List<String> recentProjects;
  final VoidCallback onOpenProject;
  final ValueChanged<String> onOpenRecent;
  final VoidCallback onCreateProject;
  final String? errorMessage;
  final String? configWarning;
  final List<String> themeWarnings;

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
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: onCreateProject,
                icon: const Icon(Icons.add_outlined),
                label: const Text('New project...'),
              ),
            ),
            if (errorMessage != null) ...[
              const SizedBox(height: 20),
              _NoticeStrip(message: errorMessage!, isError: true),
            ],
            if (configWarning != null)
              _NoticeStrip(message: configWarning!, isError: true),
            for (final warning in themeWarnings)
              _NoticeStrip(message: warning, isError: true),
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
                  title: Text(_folderDisplayName(folder)),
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
    final themeColors = theme.extension<WordtermThemeColors>();
    final foreground = themeColors?.navigatorForeground == null
        ? null
        : Color(themeColors!.navigatorForeground!);
    return Material(
      color: themeColors?.navigatorBackground == null
          ? theme.colorScheme.surfaceContainerLow
          : Color(themeColors!.navigatorBackground!),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 16, 8),
            child: Text(
              'CONTENTS',
              style: theme.textTheme.labelLarge?.copyWith(color: foreground),
            ),
          ),
          Expanded(
            child: project.chapters.isEmpty
                ? const Center(child: Text('No chapters'))
                : ListView.builder(
                    itemCount: project.chapters.length,
                    itemBuilder: (context, chapterIndex) {
                      final chapter = project.chapters[chapterIndex];
                      return ExpansionTile(
                        key: PageStorageKey(
                          'chapter-$chapterIndex-'
                          '${chapterIndex == selectedChapterIndex}',
                        ),
                        initiallyExpanded: chapterIndex == selectedChapterIndex,
                        textColor: foreground,
                        collapsedTextColor: foreground,
                        iconColor: foreground,
                        collapsedIconColor: foreground,
                        title: Text(chapter.name),
                        children: [
                          for (var sceneIndex = 0;
                              sceneIndex < chapter.scenes.length;
                              sceneIndex++)
                            ListTile(
                              key: ValueKey('scene-$chapterIndex-$sceneIndex'),
                              dense: true,
                              textColor: foreground,
                              iconColor: foreground,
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
    required this.themeWarnings,
    required this.configWarning,
    required this.sceneTextController,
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
  final List<String> themeWarnings;
  final String? configWarning;
  final String? errorMessage;
  final TextEditingController sceneTextController;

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
        if (configWarning != null)
          _NoticeStrip(message: configWarning!, isError: true),
        for (final warning in themeWarnings)
          _NoticeStrip(message: warning, isError: true),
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
                  : Column(
                      children: [
                        if (wordWrap)
                          Expanded(
                            child: TextField(
                              controller: sceneTextController,
                              maxLines: null,
                              expands: true,
                              keyboardType: TextInputType.multiline,
                              textCapitalization: TextCapitalization.sentences,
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
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                              textAlignVertical: TextAlignVertical.top,
                            ),
                          )
                        else
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: TextField(
                                controller: sceneTextController,
                                maxLines: null,
                                expands: true,
                                keyboardType: TextInputType.multiline,
                                textCapitalization: TextCapitalization.sentences,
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
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                                textAlignVertical: TextAlignVertical.top,
                              ),
                            ),
                          ),
                      ],
                    ),
        ),
        if (showStatusLine)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            color: _statusBackground(context),
            child: Text(
              'Scene: $sceneWords words  |  '
              'Chapter: $chapterWords words  |  '
              'Project: $projectWords words',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: _statusForeground(context),
                  ),
            ),
          ),
      ],
    );
  }

  Color _statusBackground(BuildContext context) {
    final themeColors = Theme.of(context).extension<WordtermThemeColors>();
    return themeColors?.navigatorBackground == null
        ? Theme.of(context).colorScheme.surfaceContainerHighest
        : Color(themeColors!.navigatorBackground!);
  }

  Color? _statusForeground(BuildContext context) {
    final color =
        Theme.of(context).extension<WordtermThemeColors>()?.navigatorForeground;
    return color == null ? null : Color(color);
  }
}

/// Gets a human-readable display name for a folder path.
/// Handles both regular file paths and Android SAF URIs.
String _folderDisplayName(String folder) {
  // Check if it's an Android SAF URI (saf:...)
  if (folder.startsWith('saf:')) {
    try {
      final payload = folder.substring('saf:'.length);
      final decodedJson =
          utf8.decode(base64Url.decode(base64Url.normalize(payload)));
      final decoded = jsonDecode(decodedJson);
      if (decoded is Map<String, dynamic>) {
        // Try to get segments - if we have path segments, use the last one
        final segments = decoded['segments'];
        if (segments is List && segments.isNotEmpty) {
          final lastSegment = segments.last;
          if (lastSegment is String && lastSegment.isNotEmpty) {
            return lastSegment;
          }
        }
        // Try to get treeUri and extract folder name from it
        final treeUri = decoded['treeUri'];
        if (treeUri is String) {
          // treeUri may be URL-encoded (e.g., primary%3ADocuments)
          final decodedUri = Uri.decodeComponent(treeUri);
          // treeUri format: content://com.android.externalstorage.documents/tree/primary:Documents
          // The display name is after the colon in the document ID portion
          final parsedUri = Uri.parse(decodedUri);
          final path = parsedUri.path;

          // The treeUri path looks like: /tree/primary:Documents or /tree/primary:Documents/subfolder
          // Find the document ID portion (after /tree/)
          final treeIndex = path.indexOf('/tree/');
          if (treeIndex != -1) {
            final docId = path.substring(treeIndex + 6); // Skip "/tree/"
            if (docId.isNotEmpty) {
              // The docId format is typically "volume:remote_id1/remote_id2/..."
              // We want the first part (volume:display_name) and extract the display name
              final firstSlash = docId.indexOf('/');
              final firstPart = firstSlash == -1 ? docId : docId.substring(0, firstSlash);

              // firstPart should be like "primary:Documents"
              final colonIndex = firstPart.indexOf(':');
              if (colonIndex != -1 && colonIndex + 1 < firstPart.length) {
                return firstPart.substring(colonIndex + 1);
              }
            }
          }
        }
      }
    } catch (e) {
      // If we can't decode, return a readable representation
      // Fall through to other methods
    }
    // Show truncated version if we can't decode
    return folder.length > 30 ? '${folder.substring(0, 30)}...' : folder;
  }

  // Handle treeUri format without saf: prefix (direct Uri from Android)
  // May be URL-encoded (e.g., content://.../tree/primary%3ADocuments)
  final decodedForContent = folder.contains('%') ? Uri.decodeComponent(folder) : folder;
  if (decodedForContent.startsWith('content://')) {
    final uri = Uri.parse(decodedForContent);
    final path = uri.path;
    final lastSlash = path.lastIndexOf('/');
    if (lastSlash != -1 && lastSlash + 1 < path.length) {
      return path.substring(lastSlash + 1);
    }
  }

  // Regular file path
  return p.basename(folder);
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
