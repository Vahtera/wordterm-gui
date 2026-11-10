import 'package:flutter/material.dart';

import '../settings/app_settings.dart';

class ReaderSettingsDialog extends StatefulWidget {
  const ReaderSettingsDialog({
    required this.settings,
    required this.onChanged,
    super.key,
  });

  final AppSettings settings;
  final VoidCallback onChanged;

  @override
  State<ReaderSettingsDialog> createState() => _ReaderSettingsDialogState();
}

class _ReaderSettingsDialogState extends State<ReaderSettingsDialog> {
  late AppAppearance _appearance;
  late ReaderTypeface _typeface;
  late double _fontSize;
  late bool _wordWrap;

  @override
  void initState() {
    super.initState();
    _appearance = widget.settings.appearance;
    _typeface = widget.settings.readerTypeface;
    _fontSize = widget.settings.readerFontSize;
    _wordWrap = widget.settings.wordWrap;
  }

  Future<void> _setAppearance(AppAppearance value) async {
    await widget.settings.setAppearance(value);
    if (!mounted) return;
    setState(() => _appearance = value);
    widget.onChanged();
  }

  Future<void> _setTypeface(ReaderTypeface value) async {
    await widget.settings.setReaderTypeface(value);
    if (!mounted) return;
    setState(() => _typeface = value);
  }

  Future<void> _setFontSize(double value) async {
    await widget.settings.setReaderFontSize(value);
    if (!mounted) return;
    setState(() => _fontSize = value);
  }

  Future<void> _setWordWrap(bool value) async {
    await widget.settings.setWordWrap(value);
    if (!mounted) return;
    setState(() => _wordWrap = value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reading preferences'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Appearance', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              SegmentedButton<AppAppearance>(
                segments: const [
                  ButtonSegment(
                    value: AppAppearance.system,
                    label: Text('System'),
                  ),
                  ButtonSegment(
                    value: AppAppearance.light,
                    label: Text('Light'),
                  ),
                  ButtonSegment(
                    value: AppAppearance.dark,
                    label: Text('Dark'),
                  ),
                ],
                selected: {_appearance},
                onSelectionChanged: (value) => _setAppearance(value.first),
              ),
              const SizedBox(height: 24),
              Text('Typeface', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              SegmentedButton<ReaderTypeface>(
                segments: const [
                  ButtonSegment(
                    value: ReaderTypeface.serif,
                    label: Text('Serif'),
                  ),
                  ButtonSegment(
                    value: ReaderTypeface.monospace,
                    label: Text('Monospace'),
                  ),
                ],
                selected: {_typeface},
                onSelectionChanged: (value) => _setTypeface(value.first),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('Text size',
                      style: Theme.of(context).textTheme.titleSmall),
                  const Spacer(),
                  Text('${_fontSize.round()} px'),
                ],
              ),
              Slider(
                min: 12,
                max: 36,
                divisions: 12,
                value: _fontSize,
                label: '${_fontSize.round()} px',
                onChanged: _setFontSize,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Word wrap'),
                value: _wordWrap,
                onChanged: _setWordWrap,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
