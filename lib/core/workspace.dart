import 'dart:async';

import 'errors.dart';
import 'model.dart';
import 'notifier.dart';
import 'project.dart';
import 'session.dart';
import 'store.dart';

/// Everything the editing UI needs, with no Flutter in it: the open project
/// (always the local working copy), the current scene's text, dirty tracking,
/// word counts, and the structural operations. The UI is a thin layer on top.
///
/// Rules:
///  * Typing only touches [text]; it is flushed to the working copy shortly
///    after (and before any structural operation, scene switch or save).
///  * Nothing reaches the original project until [save].
class Workspace {
  Workspace._(this.session, this.project) {
    session.label = project.meta.name;
    session.persist();
    _dirty = session.hasChanges(); // a recovered working copy starts out unsaved
    _rebuildCounts();
    final r = project.meta.resolve();
    if (r != null) select(r);
  }

  final Session session;
  Project project;

  /// Fires when the tree, the current scene, the dirty flag or an error changes.
  final Notifier stateChanged = Notifier();

  /// Fires on every edit of the text (word counts, status line).
  final Notifier textChanged = Notifier();

  SceneRef? _current;
  String _text = '';
  bool _textDirty = false; // text not yet flushed to the working copy
  bool _dirty = false; // anything not yet saved to the original
  bool _editable = true;
  String? _sceneError;
  Timer? _flushTimer;
  bool _disposed = false;
  Future<void>? _saving;
  Map<String, int> _counts = {};
  int _rev = 0;

  /// Caret/selection of the editor for the text revision [selectionRevision]
  /// (kept here because the editor widget is rebuilt when focus mode toggles).
  int selectionBase = 0, selectionExtent = 0, selectionRevision = -1;

  // ------------------------------------------------------------ opening

  static Future<Workspace> open(
    ProjectStore store, {
    required String tempBase,
    void Function(int done, int total)? onProgress,
  }) async {
    final s = await Session.open(store, tempBase: tempBase, onProgress: onProgress);
    try {
      return Workspace._(s, s.loadProject());
    } catch (_) {
      s.close();
      rethrow;
    }
  }

  /// Continues a working copy recovered after a crash (see [Session.findRecoverable]).
  static Workspace resume(Session session) =>
      Workspace._(session, session.loadProject());

  /// A new project, saved straight away into [target] (an empty location).
  static Future<Workspace> createNew(
    ProjectStore target, {
    required String name,
    required String author,
    String authorInfo = '',
    required String tempBase,
  }) async {
    final s = Session.createNew(name, author, authorInfo, tempBase: tempBase);
    try {
      await s.saveAs(target);
      return Workspace._(s, s.loadProject());
    } catch (_) {
      s.close();
      rethrow;
    }
  }

  // ------------------------------------------------------------ state

  Meta get meta => project.meta;
  String get title => project.meta.name;
  List<Node> get chapters => project.meta.chapters;
  SceneRef? get current => _current;
  String get text => _text;

  /// False when the current scene could not be read; typing is then refused so
  /// the file is never overwritten with an empty text.
  bool get editable => _editable && _current != null;
  String? get sceneError => _sceneError;

  /// Bumps whenever [text] is replaced from outside the editor (another scene
  /// opened, project reloaded), so the editor knows to reload its buffer.
  int get textRevision => _rev;

  /// True when there is anything not saved to the original project yet.
  bool get hasUnsavedChanges => _dirty || _textDirty;

  String get currentSceneName =>
      _current == null ? '' : meta.sceneName(_current!.chapter, _current!.scene);

  void _changed() {
    if (!_disposed) stateChanged.notify();
  }

  // ------------------------------------------------------------ text

  /// The user edited the current scene.
  void setText(String t) {
    if (!editable || t == _text) return;
    _text = t;
    _textDirty = true;
    final wasDirty = _dirty;
    _dirty = true;
    final c = _current!;
    _counts[_key(c)] = Project.countWords(t);
    _flushTimer?.cancel();
    _flushTimer = Timer(const Duration(milliseconds: 600), flush);
    if (!wasDirty) _changed();
    if (!_disposed) textChanged.notify();
  }


  /// Writes the current text to the working copy (not to the original).
  void flush() {
    _flushTimer?.cancel();
    if (!_textDirty || !editable) return;
    project.writeScene(_current!, _text);
    _textDirty = false;
  }

  /// Opens a scene. Flushes the current one first.
  void select(SceneRef ref) {
    if (ref.isChapter || !meta.hasScene(ref)) return;
    if (ref == _current && _sceneError == null) return;
    flush();
    _current = ref;
    meta.lastOpened = ref; // in memory only; persisted on save
    try {
      _text = project.readScene(ref);
      _editable = true;
      _sceneError = null;
    } on ProjectException catch (e) {
      _text = '';
      _editable = false;
      _sceneError = e.message;
    } catch (e) {
      _text = '';
      _editable = false;
      _sceneError = 'Could not read the scene: $e';
    }
    _rev++;
    _changed();
    textChanged.notify();
  }

  // ------------------------------------------------------------ counts

  static String _key(SceneRef r) => '${r.chapter}\u0000${r.scene}';

  void _rebuildCounts() {
    final m = <String, int>{};
    void walk(List<Node> kids, String path) {
      for (final n in kids) {
        if (n.isChapter) {
          walk(n.kids, joinPath(path, n.name));
        } else {
          final r = SceneRef(path, n.file);
          try {
            m[_key(r)] = Project.countWords(project.readScene(r));
          } catch (_) {
            m[_key(r)] = 0;
          }
        }
      }
    }

    walk(meta.chapters, '');
    _counts = m;
  }

  /// Words in the current scene, in the chapter holding it (sub-chapters
  /// included) and in the whole project.
  ({int scene, int chapter, int total}) counts() {
    var scene = 0, chapter = 0;
    final cur = _current;
    int walk(List<Node> kids, String path) {
      var sum = 0;
      for (final n in kids) {
        if (n.isChapter) {
          final cp = joinPath(path, n.name);
          final w = walk(n.kids, cp);
          if (cur != null && cp == cur.chapter) chapter = w;
          sum += w;
        } else {
          final c = _counts[_key(SceneRef(path, n.file))] ?? 0;
          if (cur != null && path == cur.chapter && n.file == cur.scene) scene = c;
          sum += c;
        }
      }
      return sum;
    }

    final total = walk(meta.chapters, '');
    return (scene: scene, chapter: chapter, total: total);
  }

  // ------------------------------------------------------------ structure

  /// Runs a structural operation: flushes text first, then fixes up the current
  /// scene (the core operations already rebase `lastOpened`, which mirrors it).
  T _op<T>(T Function() body) {
    flush();
    final T result;
    try {
      result = body();
    } finally {
      // Even a failed operation may have been rolled back partially; resync.
      _afterStructureChange();
    }
    _dirty = true;
    _changed();
    return result;
  }

  void _afterStructureChange() {
    final l = meta.lastOpened;
    SceneRef? next;
    if (l != null && meta.hasScene(l)) {
      next = l;
    } else if (_current != null && meta.hasScene(_current!)) {
      next = _current;
    } else {
      next = meta.resolve();
    }
    _rebuildCounts();
    if (next != _current) {
      _current = null;
      if (next != null) {
        select(next);
      } else {
        _text = '';
        _editable = false;
        _sceneError = null;
        _rev++;
        textChanged.notify();
      }
    } else if (next != null) {
      meta.lastOpened = next;
    }
  }

  SceneRef addChapter(String parent, String name, {int at = -1}) =>
      _op(() => SceneRef(project.addChapter(parent, at, name)));

  SceneRef addScene(String chapter, String name, {int at = -1}) =>
      _op(() => project.addScene(chapter, at, name));

  SceneRef rename(SceneRef ref, String name) => _op(() => project.rename(ref, name));

  void delete(SceneRef ref) => _op(() => project.delete(ref));

  SceneRef step(SceneRef ref, int d) => _op(() => project.step(ref, d));

  SceneRef indent(SceneRef ref) => _op(() => project.indent(ref));

  SceneRef outdent(SceneRef ref) => _op(() => project.outdent(ref));

  void renameProject(String name) => _op(() => project.renameProject(name));

  // ------------------------------------------------------------ save / reload

  /// Saves to the original. Throws [OriginalChangedException] if it changed
  /// outside this app; call again with [force] after the user agrees.
  Future<void> save({bool force = false}) {
    // A second request while one is running just waits for it.
    final running = _saving;
    if (running != null) return running;
    final f = _doSave(force).whenComplete(() => _saving = null);
    _saving = f;
    return f;
  }

  /// True while a save is in progress.
  bool get isSaving => _saving != null;

  Future<void> _doSave(bool force) async {
    flush();
    final cur = _current;
    if (cur != null && meta.lastOpened != cur) meta.lastOpened = cur;
    if (cur != null) project.writeMeta();
    if (force) {
      await session.forceSave();
    } else {
      await session.save();
    }
    _dirty = false;
    _changed();
  }

  /// Throws away everything not saved and re-reads the original.
  Future<void> reload() async {
    _flushTimer?.cancel();
    _textDirty = false;
    await session.reload();
    project = session.loadProject();
    _dirty = false;
    _current = null;
    _rebuildCounts();
    _text = '';
    _rev++;
    final r = project.meta.resolve();
    if (r != null) select(r);
    _changed();
    textChanged.notify();
  }

  /// Ends the session and removes the working copy.
  void dispose() {
    _disposed = true;
    _flushTimer?.cancel();
    final running = _saving;
    if (running != null) {
      // Never delete the working copy under a save that is still running.
      running.catchError((Object _) {}).whenComplete(session.close);
    } else {
      session.close();
    }
  }
}
