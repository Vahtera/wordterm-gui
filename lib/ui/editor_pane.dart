import 'package:flutter/material.dart';

import '../core/workspace.dart';
import '../settings/app_settings.dart';

/// The scene text editor. It owns one TextEditingController for the whole
/// session; a new scene is loaded into it when [Workspace.textRevision] changes,
/// and the TextField is re-keyed so undo history never crosses scenes.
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
  int _rev = -1;

  Workspace get _ws => widget.workspace;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _loadIfNeeded();
    _ws.stateChanged.addListener(_onState);
  }

  @override
  void dispose() {
    _ws.stateChanged.removeListener(_onState);
    _controller.dispose();
    super.dispose();
  }

  void _loadIfNeeded() {
    if (_rev == _ws.textRevision) return;
    _rev = _ws.textRevision;
    _controller.value = TextEditingValue(
      text: _ws.text,
      selection: const TextSelection.collapsed(offset: 0),
    );
  }

  void _onState() {
    if (!mounted) return;
    setState(_loadIfNeeded);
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

    final field = TextField(
      key: ValueKey('scene-$_rev'),
      controller: _controller,
      focusNode: widget.focusNode,
      readOnly: !_ws.editable,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      style: style,
      cursorWidth: 2,
      decoration: const InputDecoration.collapsed(hintText: ''),
      onChanged: _ws.setText,
    );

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
                  vertical: widget.focusMode ? 48 : 16,
                ),
                child: field,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
