import 'package:material_ui/material_ui.dart';

import '../app/fonts.dart';
import '../settings/app_settings.dart';

/// The text style of the editor (and of the preview in the settings), from the
/// user's font, size and line height settings.
TextStyle editorTextStyle(BuildContext context, AppSettings? settings) {
  final theme = Theme.of(context);
  final font = resolveEditorFont(
    settings?.editorFont ?? defaultFontId,
    settings?.editorCustomFont ?? '',
  );
  return (theme.textTheme.bodyLarge ?? const TextStyle()).copyWith(
    fontFamily: font.family,
    fontFamilyFallback: font.fallback,
    fontSize: settings?.readerFontSize ?? 18,
    height: settings?.editorLineHeight ?? 1.5,
  );
}
