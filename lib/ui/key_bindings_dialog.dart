import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../app/keymap.dart';
import '../settings/app_settings.dart';
import 'key_utils.dart';

/// Lists every key binding and lets the user change it. Changes are kept in
/// this app's own settings; Wordterm's config.toml is never modified.
Future<void> showKeyBindings(
  BuildContext context, {
  required AppSettings settings,
  required Map<String, String> fileKeys,
  required VoidCallback onChanged,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _KeyBindingsDialog(settings: settings, fileKeys: fileKeys, onChanged: onChanged),
    );

class _KeyBindingsDialog extends StatefulWidget {
  const _KeyBindingsDialog({required this.settings, required this.fileKeys, required this.onChanged});
  final AppSettings settings;
  final Map<String, String> fileKeys;
  final VoidCallback onChanged;

  @override
  State<_KeyBindingsDialog> createState() => _KeyBindingsDialogState();
}

class _KeyBindingsDialogState extends State<_KeyBindingsDialog> {
  late Map<String, String> _overrides = {...widget.settings.keyOverrides};

  Map<String, String> get _effective => applyKeyOverrides(widget.fileKeys, _overrides);

  Future<void> _store() async {
    await widget.settings.setKeyOverrides(_overrides);
    widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _change(KeyAction a) async {
    final chord = await showDialog<String>(
      context: context,
      builder: (_) => _CaptureDialog(action: a, current: _effective),
    );
    if (chord == null) return;
    if (chord == widget.fileKeys[a.id]) {
      _overrides.remove(a.id);
    } else {
      _overrides[a.id] = chord;
    }
    await _store();
  }

  Future<void> _resetAll() async {
    _overrides = {};
    await _store();
  }

  @override
  Widget build(BuildContext context) {
    final keys = _effective;
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Key bindings'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final a in keyActions)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Text(a.navOnly ? '${a.label}  (navigator)' : a.label),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          keys[a.id] ?? '',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontWeight: _overrides.containsKey(a.id) ? FontWeight.bold : null,
                          ),
                        ),
                      ),
                      TextButton(onPressed: () => _change(a), child: const Text('Change')),
                      SizedBox(
                        width: 40,
                        child: _overrides.containsKey(a.id)
                            ? IconButton(
                                tooltip: 'Back to ${widget.fileKeys[a.id]}',
                                icon: const Icon(Icons.restore, size: 18),
                                onPressed: () {
                                  _overrides.remove(a.id);
                                  _store();
                                },
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              const Divider(height: 24),
              Text(
                'Also: Delete key deletes the selected item (navigator), '
                'Ctrl+O open, Ctrl+N new project, F9 reload, Esc leaves focus mode.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 6),
              Text(
                'Bold bindings are changed in this app only; Wordterm\'s own '
                'config.toml is left untouched.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _overrides.isEmpty ? null : _resetAll,
          child: const Text('Reset all'),
        ),
        FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ],
    );
  }
}

class _CaptureDialog extends StatefulWidget {
  const _CaptureDialog({required this.action, required this.current});
  final KeyAction action;
  final Map<String, String> current;

  @override
  State<_CaptureDialog> createState() => _CaptureDialogState();
}

class _CaptureDialogState extends State<_CaptureDialog> {
  String? _error;

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.handled;
    final chord = chordFromEvent(e);
    if (chord == null) return KeyEventResult.handled; // only a modifier so far
    if (chord == 'esc') {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    final err = keyError(widget.action.id, chord, widget.current);
    if (err != null) {
      setState(() => _error = err);
    } else {
      Navigator.of(context).pop(chord);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: AlertDialog(
        title: Text('New key for "${widget.action.label}"'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Press the key or key combination you want.\nEsc cancels.'),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        ],
      ),
    );
  }
}
