import 'package:material_ui/material_ui.dart';

import '../core/session.dart';
import 'dialogs.dart';

String _when(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// Lists working copies that were left with unsaved changes (the app was
/// closed by a crash or by the system). Returns the one to recover, or null
/// ("decide later"). Discarded ones are removed here.
Future<RecoverableSession?> askRecovery(
  BuildContext context,
  List<RecoverableSession> items, {
  required String Function(String storeDescription) describe,
  required String Function(String storeDescription) label,
}) =>
    showDialog<RecoverableSession>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RecoveryDialog(items: items, describe: describe, label: label),
    );

class _RecoveryDialog extends StatefulWidget {
  const _RecoveryDialog({required this.items, required this.describe, required this.label});
  final List<RecoverableSession> items;
  final String Function(String) describe;
  final String Function(String) label;

  @override
  State<_RecoveryDialog> createState() => _RecoveryDialogState();
}

class _RecoveryDialogState extends State<_RecoveryDialog> {
  late final List<RecoverableSession> _items = [...widget.items];

  Future<void> _discard(RecoverableSession r) async {
    final name = r.label.isEmpty ? widget.label(r.storeDescription) : r.label;
    final ok = await confirm(
      context,
      title: 'Discard unsaved changes?',
      message: 'The unsaved changes to "$name" will be lost for good.',
      confirmLabel: 'Discard',
    );
    if (!ok) return;
    Session.discard(r);
    if (!mounted) return;
    setState(() => _items.remove(r));
    if (_items.isEmpty) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Unsaved changes found'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Wordterm was closed before these changes were saved. '
                'You can pick up where you left off.',
              ),
              const SizedBox(height: 12),
              for (final r in _items)
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.label.isEmpty ? widget.label(r.storeDescription) : r.label,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${r.changedFiles} changed file${r.changedFiles == 1 ? '' : 's'} · '
                          'last edited ${_when(r.modified)}',
                          style: theme.textTheme.bodySmall,
                        ),
                        Text(
                          widget.describe(r.storeDescription),
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(onPressed: () => _discard(r), child: const Text('Discard')),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: () => Navigator.of(context).pop(r),
                              child: const Text('Recover'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Decide later'),
        ),
      ],
    );
  }
}
