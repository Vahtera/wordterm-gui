import 'package:flutter/material.dart';

import '../app/fonts.dart';
import '../app/platform.dart' as platform;
import '../settings/app_settings.dart';
import '../settings/theme_config.dart';
import '../settings/wordterm_config.dart';
import 'editor_style.dart';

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
  late String _fontId;
  late double _fontSize;
  late double _lineHeight;
  late TextWidth _textWidth;
  late final TextEditingController _customFont;
  late final TextEditingController _author;
  late String _defaultFolder;
  late bool _confirmSave;
  late bool _reopenLastProject;
  late String _themeId;
  String? _importError;

  @override
  void initState() {
    super.initState();
    _appearance = widget.settings.appearance;
    _fontId = widget.settings.editorFont;
    _fontSize = widget.settings.readerFontSize;
    _lineHeight = widget.settings.editorLineHeight;
    _textWidth = widget.settings.textWidth;
    _customFont = TextEditingController(text: widget.settings.editorCustomFont);
    _author = TextEditingController(text: widget.settings.authorName);
    _defaultFolder = widget.settings.defaultProjectFolder;
    _confirmSave = widget.settings.confirmSave;
    _reopenLastProject = widget.settings.reopenLastProject;
    _themeId = widget.settings.themeId;
  }

  @override
  void dispose() {
    _customFont.dispose();
    _author.dispose();
    super.dispose();
  }

  Future<void> _setAppearance(AppAppearance value) async {
    await widget.settings.setAppearance(value);
    if (!mounted) return;
    setState(() => _appearance = value);
    widget.onChanged();
  }

  Future<void> _setAuthor(String value) async {
    await widget.settings.setAuthorName(value);
  }

  Future<void> _chooseDefaultFolder() async {
    final picked = await platform.pickFolderDescriptor(confirmText: 'Use this folder');
    if (picked == null || !mounted) return;
    await widget.settings.setDefaultProjectFolder(picked);
    if (mounted) setState(() => _defaultFolder = picked);
  }

  Future<void> _clearDefaultFolder() async {
    await widget.settings.setDefaultProjectFolder('');
    if (mounted) setState(() => _defaultFolder = '');
  }

  Future<void> _setFont(String id) async {
    await widget.settings.setEditorFont(id);
    if (!mounted) return;
    setState(() => _fontId = id);
    widget.onChanged();
  }

  Future<void> _setCustomFont(String name) async {
    await widget.settings.setEditorCustomFont(name);
    if (!mounted) return;
    setState(() {});
    widget.onChanged();
  }

  Future<void> _setFontSize(double value) async {
    await widget.settings.setReaderFontSize(value);
    if (!mounted) return;
    setState(() => _fontSize = value);
    widget.onChanged();
  }

  Future<void> _setLineHeight(double value) async {
    await widget.settings.setEditorLineHeight(value);
    if (!mounted) return;
    setState(() => _lineHeight = value);
    widget.onChanged();
  }

  Future<void> _setTextWidth(TextWidth value) async {
    await widget.settings.setTextWidth(value);
    if (!mounted) return;
    setState(() => _textWidth = value);
    widget.onChanged();
  }

  Future<void> _setConfirmSave(bool value) async {
    await widget.settings.setConfirmSave(value);
    if (!mounted) return;
    setState(() => _confirmSave = value);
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
              Text('New projects', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              TextField(
                controller: _author,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: 'Author name',
                  helperText: widget.wordtermConfig.authorName.isEmpty
                      ? 'Used as the author of new projects'
                      : 'Empty: use "${widget.wordtermConfig.authorName}" from Wordterm\'s config.toml',
                  helperMaxLines: 2,
                ),
                onChanged: _setAuthor,
              ),
              const SizedBox(height: 12),
              Text('Default folder', style: Theme.of(context).textTheme.bodyMedium),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _defaultFolder.isNotEmpty
                          ? platform.labelForDescriptor(_defaultFolder) +
                              (platform.isMobile ? '' : '   ($_defaultFolder)')
                          : (widget.wordtermConfig.defaultSavePath.isNotEmpty && platform.isDesktop
                              ? 'From config.toml: ${widget.wordtermConfig.defaultSavePath}'
                              : 'Not set (the folder used last time is offered)'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  TextButton(onPressed: _chooseDefaultFolder, child: const Text('Choose…')),
                  if (_defaultFolder.isNotEmpty)
                    TextButton(onPressed: _clearDefaultFolder, child: const Text('Clear')),
                ],
              ),
              const SizedBox(height: 24),
              Text('Font', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              DropdownButton<String>(
                isExpanded: true,
                value: _fontId,
                items: [
                  for (final f in editorFonts)
                    DropdownMenuItem(
                      value: f.id,
                      child: Text(
                        '${f.label}  ·  ${f.kind}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: f.family,
                          fontFamilyFallback: f.fallback,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  const DropdownMenuItem(
                    value: customFontId,
                    child: Text('Other…  ·  type a font name'),
                  ),
                ],
                onChanged: (id) {
                  if (id != null) _setFont(id);
                },
              ),
              if (_fontId == customFontId)
                TextField(
                  controller: _customFont,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Font family name',
                    helperText: 'Any font installed on this device, e.g. Georgia, Palatino, Iosevka',
                    helperMaxLines: 2,
                  ),
                  onChanged: _setCustomFont,
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text('Text size', style: Theme.of(context).textTheme.titleSmall),
                  const Spacer(),
                  Text('${_fontSize.round()} px'),
                ],
              ),
              Slider(
                min: 12,
                max: 36,
                divisions: 24,
                value: _fontSize.clamp(12, 36),
                label: '${_fontSize.round()} px',
                onChanged: _setFontSize,
              ),
              Row(
                children: [
                  Text('Line spacing', style: Theme.of(context).textTheme.titleSmall),
                  const Spacer(),
                  Text(_lineHeight.toStringAsFixed(2)),
                ],
              ),
              Slider(
                min: 1.2,
                max: 2.2,
                divisions: 20,
                value: _lineHeight.clamp(1.2, 2.2),
                label: _lineHeight.toStringAsFixed(2),
                onChanged: _setLineHeight,
              ),
              Text('Text width', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              SegmentedButton<TextWidth>(
                segments: [
                  for (final w in TextWidth.values) ButtonSegment(value: w, label: Text(w.label)),
                ],
                selected: {_textWidth},
                onSelectionChanged: (value) => _setTextWidth(value.first),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: Theme.of(context).dividerColor),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: _textWidth.maxWidth ?? double.infinity),
                    child: Text(
                      'Sumuinen aamu valkeni hiljaa järven yllä, ja vanha tuuli '
                      'kuiskasi ikkunaluukulle. Öisin kuului vain veden liplatus.',
                      style: editorTextStyle(context, widget.settings),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ask before saving'),
                subtitle: const Text('Like terminal Wordterm: "Save project? (y/n)"'),
                value: _confirmSave,
                onChanged: _setConfirmSave,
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
