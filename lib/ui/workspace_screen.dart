import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/chords.dart';
import '../app/http_dav_transport.dart';
import '../app/nextcloud.dart';
import '../app/keymap.dart';
import '../app/platform.dart' as platform;
import '../app/tree_rows.dart';
import '../core/errors.dart';
import '../core/model.dart';
import '../core/names.dart';
import '../core/session.dart';
import '../core/store.dart';
import '../core/workspace.dart';
import '../settings/app_settings.dart';
import '../settings/wordterm_config.dart';
import 'about_dialog.dart' as about;
import 'dialogs.dart';
import 'editor_pane.dart';
import 'interchange_actions.dart';
import 'key_bindings_dialog.dart';
import 'key_utils.dart';
import 'nextcloud_dialogs.dart';
import 'navigator_pane.dart';
import 'notifier_builder.dart';
import 'reader_settings_dialog.dart';
import 'recovery_dialog.dart';

/// The whole app screen: a welcome view until a project is open, then the
/// navigator + editor + status line.
class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({
    required this.settings,
    required this.wordtermConfig,
    required this.themeWarnings,
    required this.onPreferencesChanged,
    this.themeConfLoader,
    super.key,
  });

  final AppSettings settings;
  final WordtermConfig wordtermConfig;
  final List<String> themeWarnings;
  final VoidCallback onPreferencesChanged;
  final Future<String?> Function()? themeConfLoader;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  Workspace? _ws;
  SceneRef? _selected;
  /// Chapters shown open in the navigator (by path); all others start collapsed.
  final Set<String> _expanded = {};
  bool _busy = false;
  String _busyText = 'Working…';
  Future<bool>? _saveRun; // the save in progress, if any
  bool _focusMode = false;
  double _navWidth = 280;
  late final FocusNode _navFocus = FocusNode(debugLabel: 'navigator');
  late final FocusNode _editorFocus = FocusNode(debugLabel: 'editor');
  late final AppLifecycleListener _lifecycle;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  AppSettings get _settings => widget.settings;

  @override
  void initState() {
    super.initState();
    _navWidth = _settings.navigatorWidth;
    _lifecycle = AppLifecycleListener(
      // Going to the background (or minimised): at least keep the working copy current.
      onHide: () => _ws?.flush(),
      onExitRequested: () async {
        return await _confirmLeave() ? AppExitResponse.exit : AppExitResponse.cancel;
      },
    );
    _navFocus.addListener(_refocus);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_startup()));
  }

  /// First thing after start: offer to recover unsaved work from a crash,
  /// otherwise reopen the last project (if that setting is on).
  Future<void> _startup() async {
    if (!mounted) return;
    var found = const <RecoverableSession>[];
    try {
      found = Session.findRecoverable(platform.workingCopyBase);
    } catch (_) {}
    if (found.isNotEmpty && mounted) {
      final pick = await askRecovery(
        context,
        found,
        describe: platform.detailForDescriptor,
        label: platform.labelForDescriptor,
      );
      if (pick != null) {
        await _recover(pick);
        return;
      }
    }
    if (_ws == null &&
        mounted &&
        platform.unsupportedReason == null &&
        _settings.reopenLastProject &&
        _settings.recentProjects.isNotEmpty) {
      await _openPath(_settings.recentProjects.first);
    }
  }

  Future<void> _recover(RecoverableSession r) async {
    setState(() {
      _busy = true;
      _busyText = 'Recovering…';
    });
    try {
      final store = await platform.resolveStore(r.storeDescription);
      if (store == null) {
        throw const ProjectException('The original location cannot be opened any more.');
      }
      _adopt(Workspace.resume(Session.resume(r, store)));
      _toast('Recovered your unsaved changes. Save to write them into the project.');
    } on ProjectException catch (e) {
      _toast('Could not recover: ${e.message}');
    } catch (e) {
      _toast('Could not recover: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _lifecycle.dispose();
    _navFocus.removeListener(_refocus);
    _navFocus.dispose();
    _editorFocus.dispose();
    _ws?.dispose();
    super.dispose();
  }

  void _refocus() {
    if (mounted) setState(() {}); // selection highlight depends on focus
  }

  // ---------------------------------------------------------------- helpers

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 4)));
  }

  void _guard(void Function() action) {
    try {
      action();
    } on NoMoveException {
      _toast('Cannot move further.');
    } on ProjectException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast('Something went wrong: $e');
    }
    if (mounted) setState(() {});
  }

  /// Returns true if it is fine to close/replace the open project.
  Future<bool> _confirmLeave() async {
    final running = _saveRun;
    if (running != null) await running; // never leave in the middle of a save
    final ws = _ws;
    if (ws == null || !ws.hasUnsavedChanges) return true;
    if (!mounted) return false;
    final choice = await askUnsaved(context, ws.title);
    switch (choice) {
      case UnsavedChoice.cancel:
        return false;
      case UnsavedChoice.discard:
        return true;
      case UnsavedChoice.save:
        return _save();
    }
  }

  // ---------------------------------------------------------------- open / new / save

  void _adopt(Workspace ws) {
    final old = _ws;
    setState(() {
      _ws = ws;
      _selected = ws.current;
      _expanded.clear();
      _focusMode = false;
    });
    old?.dispose();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _editorFocus.requestFocus();
    });
  }

  Future<void> _openStore(ProjectStore store) async {
    if (!await _confirmLeave()) return;
    setState(() {
      _busy = true;
      _busyText = 'Opening…';
    });
    try {
      final ws = await Workspace.open(
        store,
        tempBase: platform.workingCopyBase,
        onProgress: (done, total) {
          if (mounted && total > 0) setState(() => _busyText = 'Opening…  $done of $total files');
        },
      );
      _adopt(ws);
      await _rememberStore(store);
    } on ProjectException catch (e) {
      _toast('Could not open the project: ${e.message}');
    } catch (e) {
      _toast('Could not open the project: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Puts [store] first in the recent list, dropping older entries for the
  /// same project that were saved without its name.
  Future<void> _rememberStore(ProjectStore store) async {
    final id = platform.descriptorIdentity(store.description);
    for (final old in _settings.recentProjects.toList()) {
      if (old != store.description && platform.descriptorIdentity(old) == id) {
        await _settings.forgetProject(old);
      }
    }
    await _settings.rememberProject(store.description);
  }

  /// Opens a recent-projects entry (a folder path, or "saf:..." on Android).
  Future<void> _openPath(String descriptor) async {
    if (platform.descriptorMissing(descriptor)) {
      _toast('The folder no longer exists: $descriptor');
      return;
    }
    final ProjectStore? store;
    try {
      store = await platform.resolveStore(descriptor);
    } on ProjectException catch (e) {
      _toast(e.message);
      return;
    }
    if (store == null) {
      _toast('This recent entry cannot be opened any more.');
      return;
    }
    await _openStore(store);
  }

  Future<void> _chooseAndOpen() async {
  final reason = platform.unsupportedReason;
  if (reason != null) {
    _toast(reason);
    return;
  }

  var initialDirectory = _settings.defaultProjectFolder;

  if (initialDirectory.isEmpty &&
      platform.isDesktop &&
      widget.wordtermConfig.defaultSavePath.isNotEmpty) {
    initialDirectory = widget.wordtermConfig.defaultSavePath;
  }

  if (initialDirectory.isEmpty) {
    initialDirectory = _settings.lastProjectParent;
  }

  if (platform.isDesktop &&
      initialDirectory.isNotEmpty &&
      !Directory(initialDirectory).existsSync()) {
    initialDirectory = '';
  }

  try {
    final picked = await platform.pickFolder(
      confirmText: 'Open project',
      initialDirectory: initialDirectory.isEmpty ? null : initialDirectory,
    );
    if (picked != null) {
      await _openStore(await platform.storeForPicked(picked));
    }
  } on ProjectException catch (e) {
    _toast(e.message);
  }
  }

  Future<void> _openNextcloud() async {
    try {
      final store = await openFromNextcloud(context, _settings);
      if (store != null) await _openStore(store);
    } on ProjectException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _newProject() async {
    final reason = platform.unsupportedReason;
    if (reason != null) {
      _toast(reason);
      return;
    }
    final cfg = widget.wordtermConfig;
    final author = _settings.authorName.isNotEmpty ? _settings.authorName : cfg.authorName;
    // Where to create: the folder set in the preferences, else Wordterm's config.toml
    // (desktop), else the folder used last time.
    var defaultParent = _settings.defaultProjectFolder;
    if (defaultParent.isEmpty && platform.isDesktop && cfg.defaultSavePath.isNotEmpty) {
      defaultParent = cfg.defaultSavePath;
    }
    if (defaultParent.isEmpty) defaultParent = _settings.lastProjectParent;
    if (platform.isDesktop && defaultParent.isNotEmpty && !Directory(defaultParent).existsSync()) {
      defaultParent = '';
    }
    final req = await askNewProject(
      context,
      author: author,
      parent: defaultParent,
      pickFolder: () => platform.pickFolderDescriptor(confirmText: 'Choose'),
      parentLabel: platform.labelForDescriptor,
      editableParent: platform.isDesktop,
    );
    if (req == null || !mounted) return;
    if (!await _confirmLeave()) return;
    setState(() {
      _busy = true;
      _busyText = 'Creating the project…';
    });
    ProjectStore? store;
    try {
      store = await platform.createProjectFolder(req.parent, req.name);
      final ws = await Workspace.createNew(
        store,
        name: req.name,
        author: req.author,
        tempBase: platform.workingCopyBase,
      );
      _adopt(ws);
      await _rememberStore(store);
      await _settings.setLastProjectParent(req.parent);
    } catch (e) {
      if (store != null) await platform.discardProjectFolder(store);
      _toast('Could not create the project: ${e is ProjectException ? e.message : e}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Save as asked by the user (Ctrl+S, the Save button or menu): asks first,
  /// unless the setting is off. Saves that follow another confirmation (the
  /// "unsaved changes" prompt) call [_save] directly.
  Future<bool> _requestSave() async {
    final ws = _ws;
    if (ws == null) return false;
    if (_saveRun != null) return _saveRun!; // already saving: join it
    if (!ws.hasUnsavedChanges) {
      _toast('Nothing to save.');
      return true;
    }
    if (_settings.confirmSave) {
      final ok = await confirm(
        context,
        title: 'Save project?',
        message: 'Write your changes to "${ws.title}"?  (y/n)',
        confirmLabel: 'Save',
        yesNoKeys: true,
      );
      if (!ok || !mounted) return false;
    }
    return _save();
  }

  /// Saves; a second request while one is running joins it.
  Future<bool> _save() {
    final running = _saveRun;
    if (running != null) return running;
    final run = _saveNow().whenComplete(() {
      _saveRun = null;
      if (mounted) setState(() {});
    });
    _saveRun = run;
    setState(() {}); // shows the progress bar
    return run;
  }

  Future<bool> _saveNow() async {
    final ws = _ws;
    if (ws == null) return false;
    _toast('Saving…');
    try {
      await ws.save();
      _toast('Saved.');
      return true;
    } on OriginalChangedException {
      if (!mounted) return false;
      final choice = await askOutsideChange(context);
      switch (choice) {
        case OutsideChoice.cancel:
          return false;
        case OutsideChoice.overwrite:
          try {
            await ws.save(force: true);
            _toast('Saved.');
            return true;
          } catch (e) {
            _toast('Saving failed: $e');
            return false;
          }
        case OutsideChoice.reload:
          await _reloadNow();
          return false;
      }
    } on ProjectException catch (e) {
      _toast('Saving failed: ${e.message}');
      return false;
    } catch (e) {
      _toast('Saving failed: $e');
      return false;
    }
  }

  Future<void> _reloadNow() async {
    final ws = _ws;
    if (ws == null) return;
    try {
      await ws.reload();
      setState(() {
        _selected = ws.current;
        _expanded.clear();
      });
    } catch (e) {
      _toast('Reload failed: $e');
    }
  }

  Future<void> _reload() async {
    final ws = _ws;
    if (ws == null) return;
    if (ws.hasUnsavedChanges) {
      final ok = await confirm(
        context,
        title: 'Reload from disk?',
        message: 'This throws away your unsaved changes and loads the saved project.',
        confirmLabel: 'Reload',
      );
      if (!ok) return;
    }
    await _reloadNow();
  }

  Future<void> _closeProject() async {
    if (!await _confirmLeave()) return;
    final old = _ws;
    setState(() {
      _ws = null;
      _selected = null;
      _focusMode = false;
    });
    old?.dispose();
  }

  Future<void> _quit() async {
    if (!await _confirmLeave()) return;
    await ServicesBinding.instance.exitApplication(AppExitType.required);
  }

  // ---------------------------------------------------------------- import / export

  Future<void> _import(InterchangeFormat format) async {
    final cfg = widget.wordtermConfig;
    final author = _settings.authorName.isNotEmpty ? _settings.authorName : cfg.authorName;
    if (platform.isMobile) return _importMobile(format, author);
    var parent = _settings.defaultProjectFolder;
    if (parent.isEmpty) parent = cfg.defaultSavePath;
    if (parent.isEmpty) parent = _settings.lastProjectParent;
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
    if (parent == '~' || parent.startsWith('~/')) parent = '$home${parent.substring(1)}';
    try {
      final dir = await importProject(
        context,
        format,
        parent: parent,
        author: author,
      );
      if (dir != null && mounted) {
        _toast('Imported into $dir');
        await _openStore(DirStore(dir));
      }
    } catch (e) {
      _toast('Import failed: $e');
    }
  }

  Future<void> _importMobile(InterchangeFormat format, String author) async {
    try {
      final store = await importToStore(
        context,
        format,
        author: author,
        chooseDestination: _chooseImportDestination,
      );
      if (store != null && mounted) await _openStore(store);
    } catch (e) {
      _toast('Import failed: $e');
    }
  }

  /// Nextcloud or a folder in the Files app; returns how to create a project there.
  Future<Future<ProjectStore> Function(String name)?> _chooseImportDestination() async {
    if (!mounted) return null;
    final cloud = await showDialog<bool>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Create the project where?'),
        children: [
          SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Nextcloud…')),
          SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('A folder in Files…')),
        ],
      ),
    );
    if (cloud == null || !mounted) return null;
    if (!cloud) {
      final parent = await platform.pickFolderDescriptor(confirmText: 'Choose');
      if (parent == null) return null;
      return (name) => platform.createProjectFolder(parent, name);
    }
    final parent = await openFromNextcloud(context, _settings, chooseParent: true);
    if (parent == null) return null;
    return (name) async {
      final existing = await parent.children(parent.path);
      if (existing.any((e) => e.name.toLowerCase() == name.toLowerCase())) {
        throw ProjectException('"$name" already exists there; not overwriting.');
      }
      await parent.mkdir(name);
      return NextcloudStore(
        account: parent.account,
        path: [...parent.path, name],
        password: parent.password,
        transport: HttpDavTransport(),
      );
    };
  }

  Future<void> _export(InterchangeFormat format, {bool chapter = false}) async {
    final ws = _ws;
    if (ws == null) return;
    try {
      ws.flush(); // the export includes what has not been saved yet
      final path = await exportProject(
        context,
        ws.project,
        format,
        chapterPath: chapter ? _selected?.chapter : null,
        language: widget.wordtermConfig.language,
        author: _settings.authorName.isNotEmpty
            ? _settings.authorName
            : widget.wordtermConfig.authorName,
      );
      if (path != null) _toast('Exported to $path');
    } catch (e) {
      _toast('Export failed: $e');
    }
  }

  // ---------------------------------------------------------------- tree operations

  void _openScene(SceneRef ref, {bool focusEditor = false}) {
    final ws = _ws;
    if (ws == null || ref.isChapter) return;
    _guard(() => ws.select(ref));
    if (focusEditor) _editorFocus.requestFocus();
  }

  void _onRowTap(TreeRow row) {
    setState(() => _selected = row.ref);
    if (row.node.isChapter) {
      setState(() {
        if (!_expanded.remove(row.ref.chapter)) _expanded.add(row.ref.chapter);
      });
    } else {
      _openScene(row.ref);
      _scaffoldKey.currentState?.closeDrawer();
    }
  }

  void _rebaseExpanded(String from, String to) {
    final updated = {for (final p in _expanded) rebase(p, from, to)};
    _expanded
      ..clear()
      ..addAll(updated);
  }

  /// Opens the chapter at [chapterPath] and all chapters around it, so that
  /// whatever was just added or moved there is visible.
  void _expandPath(String chapterPath) {
    var p = '';
    for (final seg in chapterPath.split('/').where((e) => e.isNotEmpty)) {
      p = joinPath(p, seg);
      _expanded.add(p);
    }
  }

  String _displayName(SceneRef ref) {
    final ws = _ws!;
    return ref.isChapter ? baseName(ref.chapter) : ws.meta.sceneName(ref.chapter, ref.scene);
  }

  Future<void> _addScene() async {
    final ws = _ws;
    if (ws == null) return;
    final sel = _selected;
    String? chapter;
    var at = -1;
    if (sel != null) {
      chapter = sel.chapter;
      if (!sel.isChapter) at = ws.meta.indexOf(sel).$2 + 1;
    } else {
      chapter = ws.current?.chapter;
      if (chapter == null && ws.chapters.isNotEmpty) chapter = ws.chapters.first.name;
    }
    if (chapter == null || chapter.isEmpty) {
      _toast('Add a chapter first.');
      return;
    }
    final name = await promptName(
      context,
      title: 'New scene',
      okLabel: 'Add',
      label: 'Scene name',
      validate: displayNameProblem,
    );
    if (name == null) return;
    _guard(() {
      final r = ws.addScene(chapter!, name, at: at);
      _selected = r;
      ws.select(r);
    });
    _expandPath(chapter);
  }

  Future<void> _addChapter({required bool sub}) async {
    final ws = _ws;
    if (ws == null) return;
    final sel = _selected;
    String parent = '';
    var at = -1;
    if (sel != null) {
      if (sub) {
        parent = sel.chapter;
      } else {
        parent = parentPath(sel.chapter);
        at = ws.meta.indexOf(SceneRef(sel.chapter)).$2 + 1;
      }
    }
    if (sub && parent.isEmpty) {
      _toast('Select a chapter first to add a sub-chapter.');
      return;
    }
    final name = await promptName(
      context,
      title: sub ? 'New sub-chapter' : 'New chapter',
      okLabel: 'Add',
      label: 'Chapter name',
      validate: chapterNameProblem, // any text except "/"; the folder name is derived
    );
    if (name == null) return;
    _guard(() {
      final r = ws.addChapter(parent, name, at: at);
      _selected = r;
    });
    _expandPath(parent);
  }

  Future<void> _rename() async {
    final ws = _ws;
    final sel = _selected;
    if (ws == null || sel == null) return;
    final name = await promptName(
      context,
      title: sel.isChapter ? 'Rename chapter' : 'Rename scene',
      initial: _displayName(sel),
      okLabel: 'Rename',
      validate: sel.isChapter ? chapterNameProblem : displayNameProblem, // file and folder names are derived
    );
    if (name == null) return;
    _guard(() {
      final r = ws.rename(sel, name);
      if (sel.isChapter) _rebaseExpanded(sel.chapter, r.chapter);
      _selected = r;
    });
  }

  Future<void> _delete() async {
    final ws = _ws;
    final sel = _selected;
    if (ws == null || sel == null) return;
    final what = sel.isChapter ? 'chapter' : 'scene';
    final ok = await confirm(
      context,
      title: 'Delete $what?',
      message: 'Delete the $what "${_displayName(sel)}"?\n\n'
          'Nothing is removed from disk until you save, so Reload brings it back.',
      confirmLabel: 'Delete',
    );
    if (!ok) return;
    _guard(() {
      ws.delete(sel);
      _selected = ws.current;
      if (_selected != null) _expandPath(_selected!.chapter);
    });
  }

  void _moveStep(int d) {
    final ws = _ws;
    final sel = _selected;
    if (ws == null || sel == null) return;
    _guard(() {
      final r = ws.step(sel, d);
      if (sel.isChapter) _rebaseExpanded(sel.chapter, r.chapter);
      _expandPath(r.isChapter ? parentPath(r.chapter) : r.chapter);
      _selected = r;
    });
  }

  void _indent(bool out) {
    final ws = _ws;
    final sel = _selected;
    if (ws == null || sel == null) return;
    _guard(() {
      final r = out ? ws.outdent(sel) : ws.indent(sel);
      if (sel.isChapter) _rebaseExpanded(sel.chapter, r.chapter);
      _expandPath(r.isChapter ? parentPath(r.chapter) : r.chapter);
      _selected = r;
    });
  }

  Future<void> _showRowMenu(TreeRow row, Offset position) async {
    setState(() => _selected = row.ref);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(value: 'scene', child: Text('New scene')),
        const PopupMenuItem(value: 'chapter', child: Text('New chapter')),
        if (row.node.isChapter)
          const PopupMenuItem(value: 'sub', child: Text('New sub-chapter')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'rename', child: Text('Rename')),
        const PopupMenuItem(value: 'up', child: Text('Move up')),
        const PopupMenuItem(value: 'down', child: Text('Move down')),
        const PopupMenuItem(value: 'indent', child: Text('Indent (into chapter above)')),
        const PopupMenuItem(value: 'outdent', child: Text('Outdent')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'delete', child: Text('Delete')),
      ],
    );
    switch (choice) {
      case 'scene':
        await _addScene();
      case 'chapter':
        await _addChapter(sub: false);
      case 'sub':
        await _addChapter(sub: true);
      case 'rename':
        await _rename();
      case 'up':
        _moveStep(-1);
      case 'down':
        _moveStep(1);
      case 'indent':
        _indent(false);
      case 'outdent':
        _indent(true);
      case 'delete':
        await _delete();
    }
  }

  // ---------------------------------------------------------------- keyboard

  /// Wordterm's bindings with this app's own changes on top.
  Map<String, String> get _keys =>
      applyKeyOverrides(widget.wordtermConfig.keys, _settings.keyOverrides);

  Chord? _chord(String action) => parseChord(_keys[action] ?? '');

  bool _matches(Chord? c, KeyEvent e) => c != null && chordMatches(c, e);

  static const _reloadChord = Chord(key: 'f9');

  /// Sees every key press, whatever has the focus (a dialog on top blocks it).
  bool _onHardwareKey(KeyEvent e) {
    if (!mounted || e is! KeyDownEvent) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    return _handleKey(e) == KeyEventResult.handled;
  }

  KeyEventResult _handleKey(KeyEvent e) {
    // Focus mode: Esc always leaves it.
    if (e.logicalKey == LogicalKeyboardKey.escape && _focusMode) {
      _setFocusMode(false);
      return KeyEventResult.handled;
    }

    if (_matches(_chord('help'), e)) {
      unawaited(_showHelp());
      return KeyEventResult.handled;
    }
    if (_matches(_chord('quit'), e)) {
      unawaited(_quit());
      return KeyEventResult.handled;
    }

    if (_ws != null) {
      if (_matches(_chord('save'), e)) {
        unawaited(_requestSave());
        return KeyEventResult.handled;
      }
      if (_matches(_chord('screenwriter'), e)) {
        _setFocusMode(!_focusMode);
        return KeyEventResult.handled;
      }
      if (_matches(_chord('switch_pane'), e) && !_focusMode) {
        (_navFocus.hasFocus ? _editorFocus : _navFocus).requestFocus();
        return KeyEventResult.handled;
      }
      if (_matches(_reloadChord, e)) {
        unawaited(_reload());
        return KeyEventResult.handled;
      }

      // Tree actions only act while the navigator has the focus.
      if (_navFocus.hasFocus && !_focusMode) {
        if (e.logicalKey == LogicalKeyboardKey.delete) {
          unawaited(_delete());
          return KeyEventResult.handled;
        }
        // Chords with shift come first so ctrl++ never swallows ctrl+shift++.
        if (_matches(_chord('add_chapter'), e)) {
          unawaited(_addChapter(sub: false));
          return KeyEventResult.handled;
        }
        if (_matches(_chord('add_scene'), e)) {
          unawaited(_addScene());
          return KeyEventResult.handled;
        }
        if (_matches(_chord('rename'), e)) {
          unawaited(_rename());
          return KeyEventResult.handled;
        }
        if (_matches(_chord('move_up'), e)) {
          _moveStep(-1);
          return KeyEventResult.handled;
        }
        if (_matches(_chord('move_down'), e)) {
          _moveStep(1);
          return KeyEventResult.handled;
        }
        if (_matches(_chord('indent'), e)) {
          _indent(false);
          return KeyEventResult.handled;
        }
        if (_matches(_chord('outdent'), e)) {
          _indent(true);
          return KeyEventResult.handled;
        }
        if (_matches(_chord('delete'), e)) {
          unawaited(_delete());
          return KeyEventResult.handled;
        }
      }
    }

    // Fixed shortcuts that are not Wordterm actions.
    final hk = HardwareKeyboard.instance;
    final ctrl = hk.isControlPressed || (Platform.isMacOS && hk.isMetaPressed);
    if (ctrl && e.logicalKey == LogicalKeyboardKey.keyO) {
      unawaited(_chooseAndOpen());
      return KeyEventResult.handled;
    }
    if (ctrl && e.logicalKey == LogicalKeyboardKey.keyN) {
      unawaited(_newProject());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _setFocusMode(bool on) {
    // The editor is rebuilt in a new place as a new text field. Release the
    // focus first, so the new field really *receives* it and opens its text
    // input connection; otherwise it finds itself "already focused", never
    // connects, and typing is ignored until the user clicks.
    _editorFocus.unfocus();
    setState(() => _focusMode = on);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _editorFocus.requestFocus();
    });
  }

  KeyEventResult _onNavigatorKey(FocusNode node, KeyEvent e) {
    final ws = _ws;
    if (ws == null || e is KeyUpEvent) return KeyEventResult.ignored;
    final hk = HardwareKeyboard.instance;
    if (hk.isControlPressed || hk.isAltPressed) return KeyEventResult.ignored;
    final rows = flattenTree(ws.chapters, _expanded);
    if (rows.isEmpty) return KeyEventResult.ignored;
    var i = rows.indexWhere((r) => r.ref == _selected);
    final key = e.logicalKey;

    void selectAt(int idx) => setState(() => _selected = rows[idx.clamp(0, rows.length - 1)].ref);

    if (key == LogicalKeyboardKey.arrowDown) {
      selectAt(i < 0 ? 0 : i + 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      selectAt(i < 0 ? 0 : i - 1);
      return KeyEventResult.handled;
    }
    if (i < 0) return KeyEventResult.ignored;
    final row = rows[i];
    if (key == LogicalKeyboardKey.arrowRight) {
      if (row.node.isChapter) {
        if (!_expanded.contains(row.ref.chapter)) {
          setState(() => _expanded.add(row.ref.chapter));
        } else if (i + 1 < rows.length) {
          selectAt(i + 1);
        }
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (row.node.isChapter && _expanded.contains(row.ref.chapter)) {
        setState(() => _expanded.remove(row.ref.chapter));
      } else {
        final parent = row.node.isChapter ? parentPath(row.ref.chapter) : row.ref.chapter;
        final pi = rows.indexWhere((r) => r.node.isChapter && r.ref.chapter == parent);
        if (pi >= 0) selectAt(pi);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      if (row.node.isChapter) {
        setState(() {
          if (!_expanded.remove(row.ref.chapter)) _expanded.add(row.ref.chapter);
        });
      } else {
        _openScene(row.ref, focusEditor: true);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---------------------------------------------------------------- dialogs

  Future<void> _showHelp() => showKeyBindings(
        context,
        settings: _settings,
        fileKeys: widget.wordtermConfig.keys,
        onChanged: () => setState(() {}),
      );

  Future<void> _showSettings() async {
    await showDialog<void>(
      context: context,
      builder: (context) => ReaderSettingsDialog(
        settings: _settings,
        onChanged: widget.onPreferencesChanged,
        onImportTheme: _importThemeConf,
        wordtermConfig: widget.wordtermConfig,
        themeWarnings: widget.themeWarnings,
      ),
    );
  }

  Future<void> _importThemeConf() async {
    final text = await widget.themeConfLoader?.call() ?? await _pickThemeConf();
    if (text == null) return;
    await _settings.setImportedThemeConf(text);
    await _settings.setThemeId('user');
    widget.onPreferencesChanged();
  }

  Future<String?> _pickThemeConf() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Theme configuration', extensions: ['conf', 'toml']),
      ],
    );
    return file?.readAsString();
  }

  // ---------------------------------------------------------------- menu bar

  String _hint(String action) => _keys[action] ?? '';

  Widget _item(String label, VoidCallback? onTap, {String? hint}) => MenuItemButton(
        onPressed: onTap,
        trailingIcon: (hint == null || hint.isEmpty)
            ? null
            : Padding(
                padding: const EdgeInsets.only(left: 24),
                child: Text(hint, style: const TextStyle(fontSize: 12)),
              ),
        child: Text(label),
      );

  Widget _menuBar(Workspace? ws) {
    final open = ws != null;
    final hasSel = open && _selected != null;
    final recent = _settings.recentProjects.take(8).toList();
    final theme = Theme.of(context);
    final barColor = theme.appBarTheme.backgroundColor ?? theme.colorScheme.surface;
    final line = theme.dividerTheme.color ?? theme.dividerColor;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: barColor,
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: MenuBar(
        style: MenuStyle(
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStatePropertyAll(barColor),
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
          minimumSize: const WidgetStatePropertyAll(Size(double.infinity, 34)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6)),
        ),
        children: [
          SubmenuButton(
            menuChildren: [
              _item('New project…', () => unawaited(_newProject()), hint: 'Ctrl+N'),
              _item('Open project…', () => unawaited(_chooseAndOpen()), hint: 'Ctrl+O'),
              _item('Open from Nextcloud…', () => unawaited(_openNextcloud())),
              SubmenuButton(
                menuChildren: recent.isEmpty
                    ? [_item('(none)', null)]
                    : [
                        for (final path in recent)
                          _item(
                            platform.labelForDescriptor(path),
                            () => unawaited(_openPath(path)),
                          ),
                      ],
                child: const Text('Open recent'),
              ),
              if (platform.isDesktop || Platform.isIOS) ...[
                const Divider(height: 1),
                SubmenuButton(
                  menuChildren: [
                    for (final f in InterchangeFormat.values)
                      _item('${f.label}…', () => unawaited(_import(f))),
                  ],
                  child: const Text('Import'),
                ),
                SubmenuButton(
                  menuChildren: [
                    for (final f in InterchangeFormat.values) ...[
                      _item('Project as ${f.label}…', open ? () => unawaited(_export(f)) : null),
                      _item('Selected chapter as ${f.label}…',
                          hasSel ? () => unawaited(_export(f, chapter: true)) : null),
                    ],
                  ],
                  child: const Text('Export'),
                ),
              ],
              const Divider(height: 1),
              _item('Save', open ? () => unawaited(_requestSave()) : null, hint: _hint('save')),
              _item('Reload from disk', open ? () => unawaited(_reload()) : null, hint: 'f9'),
              _item('Close project', open ? () => unawaited(_closeProject()) : null),
              if (!platform.isMobile) ...[
                const Divider(height: 1),
                _item('Quit', () => unawaited(_quit()), hint: _hint('quit')),
              ],
            ],
            child: const Text('File'),
          ),
          SubmenuButton(
            menuChildren: [
              _item('New scene', open ? () => unawaited(_addScene()) : null, hint: _hint('add_scene')),
              _item('New chapter', open ? () => unawaited(_addChapter(sub: false)) : null, hint: _hint('add_chapter')),
              _item('New sub-chapter', hasSel ? () => unawaited(_addChapter(sub: true)) : null),
              const Divider(height: 1),
              _item('Rename', hasSel ? () => unawaited(_rename()) : null, hint: _hint('rename')),
              _item('Delete', hasSel ? () => unawaited(_delete()) : null, hint: '${_hint('delete')}  /  Del'),
              const Divider(height: 1),
              _item('Move up', hasSel ? () => _moveStep(-1) : null, hint: _hint('move_up')),
              _item('Move down', hasSel ? () => _moveStep(1) : null, hint: _hint('move_down')),
              _item('Indent (into chapter above)', hasSel ? () => _indent(false) : null, hint: _hint('indent')),
              _item('Outdent', hasSel ? () => _indent(true) : null, hint: _hint('outdent')),
            ],
            child: const Text('Edit'),
          ),
          SubmenuButton(
            menuChildren: [
              _item('Focus mode', open ? () => _setFocusMode(!_focusMode) : null, hint: '${_hint('screenwriter')}  /  Esc'),
              _item('Switch navigator / editor', open ? () => (_navFocus.hasFocus ? _editorFocus : _navFocus).requestFocus() : null, hint: _hint('switch_pane')),
            ],
            child: const Text('View'),
          ),
          SubmenuButton(
            menuChildren: [
              _item('Preferences…', () => unawaited(_showSettings())),
              _item('Key bindings…', () => unawaited(_showHelp())),
            ],
            child: const Text('Settings'),
          ),
          SubmenuButton(
            menuChildren: [
              _item('Key bindings', () => unawaited(_showHelp()), hint: _hint('help')),
              _item('About', () => showDialog<void>(context: context, builder: (_) => const about.AboutDialog())),
            ],
            child: const Text('Help'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final ws = _ws;
    final body = ws == null ? _buildWelcome(context) : _buildProject(context, ws);
    // A progress card over everything while a project is being opened, created or recovered.
    return Stack(
      fit: StackFit.expand,
      children: [
        body,
        if (_busy)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black54,
              child: Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(_busyText),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildWelcome(BuildContext context) {
    final recent = _settings.recentProjects;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Wordterm'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.tune),
            onPressed: _showSettings,
          ),
          IconButton(
            tooltip: 'About',
            icon: const Icon(Icons.info_outline),
            onPressed: () => showDialog<void>(context: context, builder: (_) => const about.AboutDialog()),
          ),
        ],
      ),
      body: Column(children: [
        _menuBar(null),
        Expanded(child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: _busy
              ? const CircularProgressIndicator()
              : ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    Row(
                      children: [
                        Image.asset(
                          'assets/icon/app_icon.png',
                          width: 72,
                          height: 72,
                          filterQuality: FilterQuality.medium,
                        ),
                        const SizedBox(width: 16),
                        Text('Welcome', style: theme.textTheme.headlineMedium),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _chooseAndOpen,
                          icon: const Icon(Icons.folder_open),
                          label: const Text('Open project…'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _openNextcloud,
                          icon: const Icon(Icons.cloud_outlined),
                          label: const Text('Open from Nextcloud…'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _newProject,
                          icon: const Icon(Icons.add),
                          label: const Text('New project…'),
                        ),
                      ],
                    ),
                    if (platform.unsupportedReason != null) ...[
                      const SizedBox(height: 16),
                      Text(platform.unsupportedReason!, style: theme.textTheme.bodyMedium),
                    ],
                    if (recent.isNotEmpty) ...[
                      const SizedBox(height: 28),
                      Text('Recent projects', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 8),
                      for (final path in recent)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.history),
                          title: Text(platform.labelForDescriptor(path)),
                          subtitle: Text(platform.detailForDescriptor(path), maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: platform.unsupportedReason != null ? null : () => _openPath(path),
                        ),
                    ],
                  ],
                ),
        ),
      )),
      ]),
    );
  }

  Widget _buildProject(BuildContext context, Workspace ws) {
    final editor = EditorPane(
      key: ObjectKey(ws),
      workspace: ws,
      settings: _settings,
      focusNode: _editorFocus,
      focusMode: _focusMode,
    );

    if (_focusMode) {
      return Scaffold(
        body: Stack(
          children: [
            editor,
            Positioned(
              top: 4,
              right: 4,
              child: SafeArea(
                child: IconButton(
                  tooltip: 'Leave focus mode (Esc)',
                  icon: const Icon(Icons.close_fullscreen),
                  onPressed: () => _setFocusMode(false),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final narrow = MediaQuery.sizeOf(context).width < 720;
    final navigator = NotifierBuilder(
      notifiers: [ws.stateChanged],
      builder: (_) => NavigatorPane(
        rows: flattenTree(ws.chapters, _expanded),
        selected: _selected,
        current: ws.current,
        expanded: _expanded,
        focusNode: _navFocus,
        onKeyEvent: _onNavigatorKey,
        onTap: _onRowTap,
        onMenu: _showRowMenu,
        rowHeight: platform.isMobile ? 44 : 30,
      ),
    );

    return NotifierBuilder(
      notifiers: [ws.stateChanged],
      builder: (_) => PopScope(
        // Android back button: never lose unsaved work silently.
        canPop: !ws.hasUnsavedChanges,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (await _confirmLeave()) await SystemNavigator.pop();
        },
        child: _projectScaffold(ws, editor, navigator, narrow),
      ),
    );
  }

  Widget _projectScaffold(Workspace ws, Widget editor, Widget navigator, bool narrow) {
    final compact = MediaQuery.sizeOf(context).width < 600; // phones: fewer icons
    final hasSel = _selected != null;
    return Scaffold(
      key: _scaffoldKey,
      drawer: narrow ? Drawer(child: SafeArea(child: navigator)) : null,
      appBar: AppBar(
        titleSpacing: 12,
        title: NotifierBuilder(
          notifiers: [ws.stateChanged],
          builder: (_) => Text(
            '${ws.title}${ws.currentSceneName.isEmpty ? '' : ' — ${ws.currentSceneName}'}'
            '${ws.hasUnsavedChanges ? '  ●' : ''}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        actions: [
          NotifierBuilder(
            notifiers: [ws.stateChanged],
            builder: (_) => IconButton(
              tooltip: 'Save (${_hint('save')})',
              icon: const Icon(Icons.save_outlined),
              onPressed: (ws.hasUnsavedChanges && _saveRun == null) ? _requestSave : null,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Add',
            icon: const Icon(Icons.add),
            onSelected: (v) {
              switch (v) {
                case 'scene':
                  unawaited(_addScene());
                case 'chapter':
                  unawaited(_addChapter(sub: false));
                case 'sub':
                  unawaited(_addChapter(sub: true));
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'scene', child: Text('New scene')),
              PopupMenuItem(value: 'chapter', child: Text('New chapter')),
              PopupMenuItem(value: 'sub', child: Text('New sub-chapter')),
            ],
          ),
          if (!compact) ...[
            IconButton(
              tooltip: 'Move up (${_hint('move_up')})',
              icon: const Icon(Icons.arrow_upward),
              onPressed: hasSel ? () => _moveStep(-1) : null,
            ),
            IconButton(
              tooltip: 'Move down (${_hint('move_down')})',
              icon: const Icon(Icons.arrow_downward),
              onPressed: hasSel ? () => _moveStep(1) : null,
            ),
            IconButton(
              tooltip: 'Outdent (${_hint('outdent')})',
              icon: const Icon(Icons.format_indent_decrease),
              onPressed: hasSel ? () => _indent(true) : null,
            ),
            IconButton(
              tooltip: 'Indent into the chapter above (${_hint('indent')})',
              icon: const Icon(Icons.format_indent_increase),
              onPressed: hasSel ? () => _indent(false) : null,
            ),
          ],
          IconButton(
            tooltip: 'Delete selected (${_hint('delete')} / Del)',
            icon: const Icon(Icons.delete_outline),
            onPressed: hasSel ? _delete : null,
          ),
          if (compact)
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (v) {
                switch (v) {
                  case 'up':
                    _moveStep(-1);
                  case 'down':
                    _moveStep(1);
                  case 'outdent':
                    _indent(true);
                  case 'indent':
                    _indent(false);
                  case 'focus':
                    _setFocusMode(true);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'up', enabled: hasSel, child: const Text('Move up')),
                PopupMenuItem(value: 'down', enabled: hasSel, child: const Text('Move down')),
                PopupMenuItem(value: 'outdent', enabled: hasSel, child: const Text('Outdent')),
                PopupMenuItem(value: 'indent', enabled: hasSel, child: const Text('Indent (into chapter above)')),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'focus', child: Text('Focus mode')),
              ],
            )
          else
            IconButton(
              tooltip: 'Focus mode (${_hint('screenwriter')})',
              icon: const Icon(Icons.center_focus_strong_outlined),
              onPressed: () => _setFocusMode(true),
            ),
        ],
      ),
      body: Column(
        children: [
          _menuBar(ws),
          if (_saveRun != null) const LinearProgressIndicator(minHeight: 3),
          Expanded(
            child: Row(
              children: [
                if (!narrow) ...[
                  SizedBox(width: _navWidth, child: navigator),
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragUpdate: (d) =>
                          setState(() => _navWidth = (_navWidth + d.delta.dx).clamp(200.0, 460.0)),
                      onHorizontalDragEnd: (_) => _settings.setNavigatorWidth(_navWidth),
                      child: SizedBox(
                        width: 6,
                        child: VerticalDivider(width: 6, thickness: 1, color: Theme.of(context).dividerTheme.color),
                      ),
                    ),
                  ),
                ],
                Expanded(child: editor),
              ],
            ),
          ),
          _StatusLine(workspace: ws),
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.dividerTheme.color ?? theme.dividerColor)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: NotifierBuilder(
        notifiers: [workspace.stateChanged, workspace.textChanged],
        builder: (_) {
          final cur = workspace.current;
          final k = workspace.counts();
          final where = cur == null
              ? ''
              : [
                  if (cur.chapter.isNotEmpty) ...cur.chapter.split('/'),
                  workspace.currentSceneName,
                ].join(' › ');
          return Row(
            children: [
              Expanded(child: Text(where, style: style, overflow: TextOverflow.ellipsis)),
              Text(
                'Scene ${k.scene} · Chapter ${k.chapter} · Total ${k.total} words'
                '${workspace.hasUnsavedChanges ? '   ● unsaved' : ''}',
                style: style,
              ),
            ],
          );
        },
      ),
    );
  }
}
