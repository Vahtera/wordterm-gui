import 'package:flutter/material.dart';

import '../settings/app_settings.dart';
import '../settings/theme_config.dart';
import '../settings/wordterm_config.dart';

class ReaderSettingsDialog extends StatefulWidget {
  const ReaderSettingsDialog({
    required this.settings,
    required this.onChanged,
    required this.onImportTheme,
    required this.wordtermConfig,
    required this.themeWarnings,
    super.key,
  });

  final AppSettings settings;
  final VoidCallback onChanged;
  final Future<void> Function() onImportTheme;
  final WordtermConfig wordtermConfig;
  final List<String> themeWarnings;

  @override
  State<ReaderSettingsDialog> createState() => _ReaderSettingsDialogState();
}

class _ReaderSettingsDialogState extends State<ReaderSettingsDialog> {
  late AppAppearance _appearance;
  late ReaderTypeface _typeface;
  late double _fontSize;
  late bool _wordWrap;
  late bool _reopenLastProject;
  late String _themeId;
  String? _importError;

  @override
  void initState() {
    super.initState();
    _appearance = widget.settings.appearance;
    _typeface = widget.settings.readerTypeface;
    _fontSize = widget.settings.readerFontSize;
    _wordWrap = widget.settings.wordWrap;
    _reopenLastProject = widget.settings.reopenLastProject;
    _themeId = widget.settings.themeId;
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

  Future<void> _setReopenLastProject(bool value) async {
    await widget.settings.setReopenLastProject(value);
    if (!mounted) return;
    setState(() => _reopenLastProject = value);
  }

  Future<void> _setTheme(String? value) async {
    if (value == null) return;
    await widget.settings.setThemeId(value);
    if (!mounted) return;
    setState(() {
      _themeId = value;
      _importError = null;
    });
    widget.onChanged();
  }

  Future<void> _importTheme() async {
    try {
      await widget.onImportTheme();
      if (mounted) {
        setState(() {
          _importError = null;
          _themeId = widget.settings.themeId;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _importError = 'Could not import theme: $error');
      }
    }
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
              Text('Theme', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _themeId,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: themeOptions
                    .map((option) => DropdownMenuItem(
                          value: option.$1,
                          child: Text(option.$2),
                        ))
                    .toList(),
                onChanged: _setTheme,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _importTheme,
                  icon: const Icon(Icons.file_open_outlined),
                  label: const Text('Import theme.conf'),
                ),
              ),
              if (_importError != null)
                Text(
                  _importError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              for (final warning in widget.themeWarnings)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    warning,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              const SizedBox(height: 24),
              Text(
                'Wordterm config (read-only)',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              _ConfigValue(
                  label: 'Author', value: widget.wordtermConfig.authorName),
              _ConfigValue(
                label: 'Default save path',
                value: widget.wordtermConfig.defaultSavePath,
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
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Reopen last project on launch'),
                value: _reopenLastProject,
                onChanged: _setReopenLastProject,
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

class _ConfigValue extends StatelessWidget {
  const _ConfigValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 132, child: Text(label)),
          Expanded(
            child: Text(
              value.isEmpty ? 'Not set' : value,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
