import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../core/workspace.dart';
import '../settings/app_settings.dart';

/// The scene text editor. It owns one TextEditingController for the whole
/// session; a new scene is loaded into it when [Workspace.textRevision] changes,
/// and the TextField is re-keyed so undo history never crosses scenes.
///
/// Normal mode: the TextField scrolls itself. Focus mode (typewriter): the text
/// sits in a scroll view with half a screen of space above and below, and after
/// every edit or caret move the view is scrolled so that the caret's line is in
/// the vertical middle, also on the first and last lines.
class EditorPane extends StatefulWidget {
  const EditorPane({
    required this.workspace,
    required this.settings,
    required this.focusNode,
    required this.focusMode,
    super.key,
  });

  final Workspace workspace;
  final AppSettings? settings;
  final FocusNode focusNode;
  final bool focusMode;

  @override
  State<EditorPane> createState() => _EditorPaneState();
}

class _EditorPaneState extends State<EditorPane> {
  late final TextEditingController _controller;
  final ScrollController _scroll = ScrollController();
  final GlobalKey _viewportKey = GlobalKey(debugLabel: 'editor viewport');
  int _rev = -1;

  Workspace get _ws => widget.workspace;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _loadIfNeeded();
    _controller.addListener(_onControllerChanged);
    _ws.stateChanged.addListener(_onState);
    if (widget.focusMode) _centerCaret();
  }

  @override
  void didUpdateWidget(EditorPane old) {
    super.didUpdateWidget(old);
    if (widget.focusMode && !old.focusMode) _centerCaret();
  }

  @override
  void dispose() {
    _ws.stateChanged.removeListener(_onState);
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Puts the current scene's text into the controller when it changed from outside.
  void _loadIfNeeded() {
    if (_rev == _ws.textRevision) return;
    _rev = _ws.textRevision;
    final len = _ws.text.length;
    var base = 0, extent = 0;
    if (_ws.selectionRevision == _rev) {
      // Same text as before (e.g. focus mode toggled): keep the caret.
      base = _ws.selectionBase.clamp(0, len);
      extent = _ws.selectionExtent.clamp(0, len);
    }
    _controller.value = TextEditingValue(
      text: _ws.text,
      selection: TextSelection(baseOffset: base, extentOffset: extent),
    );
    _ws.selectionRevision = _rev;
    _ws.selectionBase = base;
    _ws.selectionExtent = extent;
  }

  void _onState() {
    if (!mounted) return;
    setState(_loadIfNeeded);
    if (widget.focusMode) _centerCaret();
  }

  void _onControllerChanged() {
    final sel = _controller.selection;
    if (sel.isValid && _rev == _ws.textRevision) {
      _ws.selectionRevision = _rev;
      _ws.selectionBase = sel.baseOffset;
      _ws.selectionExtent = sel.extentOffset;
    }
    if (widget.focusMode) _centerCaret();
  }

  // ------------------------------------------------------------ typewriter scrolling

  RenderEditable? _findEditable(RenderObject? root) {
    RenderEditable? found;
    void visit(RenderObject o) {
      if (found != null) return;
      if (o is RenderEditable) {
        found = o;
        return;
      }
      o.visitChildren(visit);
    }

    if (root != null) visit(root);
    return found;
  }

  bool _centerScheduled = false;

  /// After the next frame (when the text has been laid out), scroll so that the
  /// caret's line is in the vertical middle of the editor.
  void _centerCaret() {
    if (_centerScheduled) return;
    _centerScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _centerScheduled = false;
      if (!mounted || !widget.focusMode || !_scroll.hasClients) return;
      // The focus node's context belongs to the text field (EditableText), whose
      // render tree holds the RenderEditable.
      final fieldBox = widget.focusNode.context?.findRenderObject();
      final viewportBox = _viewportKey.currentContext?.findRenderObject();
      final editable = _findEditable(fieldBox);
      final sel = _controller.selection;
      if (editable == null || !editable.attached || viewportBox is! RenderBox || !sel.isValid) {
        return;
      }
      if (!viewportBox.attached || !viewportBox.hasSize) return;
      final caret = editable.getLocalRectForCaret(TextPosition(offset: sel.extentOffset));
      final caretY = editable.localToGlobal(caret.center).dy;
      final middleY = viewportBox.localToGlobal(Offset(0, viewportBox.size.height / 2)).dy;
      final delta = caretY - middleY;
      if (delta.abs() < 0.5) return;
      final position = _scroll.position;
      final target = (position.pixels + delta).clamp(0.0, position.maxScrollExtent);
      if (delta.abs() > caret.height * 3) {
        // a big move (click elsewhere, new scene): glide
        _scroll.animateTo(target, duration: const Duration(milliseconds: 160), curve: Curves.easeOut);
      } else {
        _scroll.jumpTo(target);
      }
    });
  }

  // ------------------------------------------------------------ build

  TextField _field(TextStyle style, {required bool expands}) {
    return TextField(
      key: ValueKey('scene-$_rev'),
      controller: _controller,
      focusNode: widget.focusNode,
      autofocus: widget.focusMode,
      readOnly: !_ws.editable,
      maxLines: null,
      expands: expands,
      textAlignVertical: TextAlignVertical.top,
      style: style,
      cursorWidth: 2,
      decoration: const InputDecoration.collapsed(hintText: ''),
      onChanged: _ws.setText,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = widget.settings;
    final serif = (settings?.readerTypeface ?? ReaderTypeface.serif) == ReaderTypeface.serif;
    final style = (theme.textTheme.bodyLarge ?? const TextStyle()).copyWith(
      fontFamily: serif ? 'Noto Serif' : 'monospace',
      fontFamilyFallback: serif ? const ['serif'] : const ['monospace'],
      fontSize: settings?.readerFontSize ?? 18,
      height: 1.65,
    );

    if (_ws.current == null) {
      return Center(
        child: Text(
          'No scene selected.\nOpen one from the navigator, or add a scene.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
      );
    }

    final Widget editor;
    if (widget.focusMode) {
      editor = LayoutBuilder(
        builder: (context, c) {
          // Half a screen above and below, so the first and last lines can also
          // be brought to the middle.
          final pad = c.maxHeight / 2;
          return ConstrainedBox(
            key: _viewportKey,
            constraints: BoxConstraints.tight(Size(c.maxWidth, c.maxHeight)),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => widget.focusNode.requestFocus(),
              // No scrollbar and no overscroll glow in focus mode: nothing may
              // flash at the edge of the page while you write.
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  scrollbars: false,
                  overscroll: false,
                ),
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: EdgeInsets.symmetric(vertical: pad),
                  child: _field(style, expands: false),
                ),
              ),
            ),
          );
        },
      );
    } else {
      editor = _field(style, expands: true);
    }

    final error = _ws.sceneError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Container(
            color: theme.colorScheme.errorContainer,
            padding: const EdgeInsets.all(12),
            child: Text(error, style: TextStyle(color: theme.colorScheme.onErrorContainer)),
          ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: widget.focusMode ? 780 : 1100),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.focusMode ? 24 : 20,
                  vertical: widget.focusMode ? 0 : 16,
                ),
                child: editor,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
