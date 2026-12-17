import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/names.dart';

/// Asks for a chapter/scene/project name; validates it with the same rules
/// Wordterm uses (safe file names on Linux, Windows and macOS).
Future<String?> promptName(
  BuildContext context, {
  required String title,
  String initial = '',
  String okLabel = 'OK',
  String label = 'Name',
  String? Function(String)? validate,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _PromptDialog(
        title: title,
        initial: initial,
        okLabel: okLabel,
        label: label,
        validate: validate ?? nameProblem,
      ),
    );

class _PromptDialog extends StatefulWidget {
  const _PromptDialog({
    required this.title,
    required this.initial,
    required this.okLabel,
    required this.label,
    required this.validate,
  });
  final String title, initial, okLabel, label;
  final String? Function(String) validate;

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  late final TextEditingController _c = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void initState() {
    super.initState();
    _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _c.text.trim();
    final problem = widget.validate(v);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        child: TextField(
          controller: _c,
          autofocus: true,
          decoration: InputDecoration(labelText: widget.label, errorText: _error),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: Text(widget.okLabel)),
      ],
    );
  }
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'OK',
  bool yesNoKeys = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      Widget dialog = AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          // Enter confirms: the confirm button has the focus from the start.
          FilledButton(
            autofocus: yesNoKeys,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      );
      if (yesNoKeys) {
        // Like terminal Wordterm: y = yes, n = no.
        dialog = Focus(
          onKeyEvent: (node, e) {
            if (e is! KeyDownEvent) return KeyEventResult.ignored;
            final c = e.character?.toLowerCase();
            if (c == 'y') {
              Navigator.of(ctx).pop(true);
              return KeyEventResult.handled;
            }
            if (c == 'n') {
              Navigator.of(ctx).pop(false);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: dialog,
        );
      }
      return dialog;
    },
  );
  return r ?? false;
}

enum UnsavedChoice { save, discard, cancel }

Future<UnsavedChoice> askUnsaved(BuildContext context, String projectName) async {
  final r = await showDialog<UnsavedChoice>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('Unsaved changes'),
      content: Text('"$projectName" has changes that are not saved yet.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(UnsavedChoice.cancel),
            child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(UnsavedChoice.discard),
            child: const Text('Discard')),
        FilledButton(
            onPressed: () => Navigator.of(ctx).pop(UnsavedChoice.save),
            child: const Text('Save')),
      ],
    ),
  );
  return r ?? UnsavedChoice.cancel;
}

enum OutsideChoice { overwrite, reload, cancel }

Future<OutsideChoice> askOutsideChange(BuildContext context) async {
  final r = await showDialog<OutsideChoice>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('Project changed outside Wordterm'),
      content: const Text(
        'The project on disk was modified since you opened it (for example by '
        'Nextcloud or the terminal version of Wordterm).\n\n'
        'Overwrite replaces it with your version. Reload throws away your '
        'unsaved changes and loads what is on disk.',
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(OutsideChoice.cancel),
            child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(OutsideChoice.reload),
            child: const Text('Reload')),
        FilledButton(
            onPressed: () => Navigator.of(ctx).pop(OutsideChoice.overwrite),
            child: const Text('Overwrite')),
      ],
    ),
  );
  return r ?? OutsideChoice.cancel;
}

class NewProjectRequest {
  const NewProjectRequest(this.name, this.author, this.parent);
  final String name, author, parent;
}

Future<NewProjectRequest?> askNewProject(
  BuildContext context, {
  required String author,
  required String parent,
  required Future<String?> Function() pickFolder,
  String Function(String)? parentLabel,
  bool editableParent = true,
}) =>
    showDialog<NewProjectRequest>(
      context: context,
      builder: (_) => _NewProjectDialog(
        author: author,
        parent: parent,
        pickFolder: pickFolder,
        parentLabel: parentLabel ?? (s) => s,
        editableParent: editableParent,
      ),
    );

class _NewProjectDialog extends StatefulWidget {
  const _NewProjectDialog({
    required this.author,
    required this.parent,
    required this.pickFolder,
    required this.parentLabel,
    required this.editableParent,
  });
  final String author, parent;
  final Future<String?> Function() pickFolder;
  final String Function(String) parentLabel;
  final bool editableParent;

  @override
  State<_NewProjectDialog> createState() => _NewProjectDialogState();
}

class _NewProjectDialogState extends State<_NewProjectDialog> {
  late final TextEditingController _name = TextEditingController();
  late final TextEditingController _author = TextEditingController(text: widget.author);
  late final TextEditingController _parent = TextEditingController(
      text: widget.parent.isEmpty || widget.editableParent ? widget.parent : widget.parentLabel(widget.parent));
  String? _nameError, _parentError;
  late String _parentValue = widget.parent; // the real value when the field is read-only

  @override
  void dispose() {
    _name.dispose();
    _author.dispose();
    _parent.dispose();
    super.dispose();
  }

  Future<void> _browse() async {
    final p = await widget.pickFolder();
    if (p == null) return;
    setState(() {
      _parentValue = p;
      _parent.text = widget.editableParent ? p : widget.parentLabel(p);
    });
  }

  void _submit() {
    final name = _name.text.trim();
    final np = nameProblem(name);
    final parent = widget.editableParent ? _parent.text.trim() : _parentValue;
    setState(() {
      _nameError = np;
      _parentError = parent.isEmpty ? 'Choose where to create the project' : null;
    });
    if (np != null || parent.isEmpty) return;
    Navigator.of(context).pop(NewProjectRequest(name, _author.text.trim(), parent));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New project'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(labelText: 'Project name', errorText: _nameError),
            ),
            const SizedBox(height: 8),
            TextField(controller: _author, decoration: const InputDecoration(labelText: 'Author')),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _parent,
                    readOnly: !widget.editableParent,
                    decoration: InputDecoration(labelText: 'Create in folder', errorText: _parentError),
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton(onPressed: _browse, child: const Text('Browse…')),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Create')),
      ],
    );
  }
}
