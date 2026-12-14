// The fonts the editor can use. Pure Dart; the UI turns an entry into a TextStyle.

class EditorFont {
  const EditorFont(
    this.id,
    this.label,
    this.kind, {
    required this.family,
    this.fallback = const [],
    this.bundled = false,
  });

  final String id;
  final String label;

  /// "Serif", "Sans-serif", "Monospace" or "System".
  final String kind;

  /// The font family name for TextStyle.fontFamily.
  final String family;
  final List<String> fallback;

  /// Shipped inside the app (same look on every device) rather than looked up on the system.
  final bool bundled;
}

/// Picked by the user, not part of [editorFonts]: the family name is typed in.
const String customFontId = 'custom';

const String defaultFontId = 'literata';

const List<EditorFont> editorFonts = [
  // Shipped with the app (assets/fonts, SIL Open Font License).
  EditorFont('literata', 'Literata', 'Serif',
      family: 'Literata', fallback: ['serif'], bundled: true),
  EditorFont('lora', 'Lora', 'Serif', family: 'Lora', fallback: ['serif'], bundled: true),
  EditorFont('ebgaramond', 'EB Garamond', 'Serif',
      family: 'EBGaramond', fallback: ['serif'], bundled: true),
  EditorFont('atkinson', 'Atkinson Hyperlegible', 'Sans-serif',
      family: 'AtkinsonHyperlegible', fallback: ['sans-serif'], bundled: true),
  EditorFont('courierprime', 'Courier Prime', 'Monospace',
      family: 'CourierPrime', fallback: ['monospace'], bundled: true),
  EditorFont('jetbrainsmono', 'JetBrains Mono', 'Monospace',
      family: 'JetBrainsMono', fallback: ['monospace'], bundled: true),
  // Whatever the device provides.
  EditorFont('system-serif', 'System serif', 'System',
      family: 'serif', fallback: ['Georgia', 'Noto Serif', 'DejaVu Serif', 'Times New Roman']),
  EditorFont('system-sans', 'System sans-serif', 'System',
      family: 'sans-serif', fallback: ['Helvetica Neue', 'Noto Sans', 'DejaVu Sans', 'Arial']),
  EditorFont('system-mono', 'System monospace', 'System',
      family: 'monospace', fallback: ['Menlo', 'Consolas', 'DejaVu Sans Mono', 'Courier New']),
];

EditorFont? findEditorFont(String id) {
  for (final f in editorFonts) {
    if (f.id == id) return f;
  }
  return null;
}

bool isKnownFontId(String id) => id == customFontId || findEditorFont(id) != null;

/// The family and fallbacks to use for [id]; for [customFontId], the typed
/// [customName] (any font installed on the device).
({String? family, List<String> fallback}) resolveEditorFont(String id, String customName) {
  if (id == customFontId) {
    final name = customName.trim();
    return (family: name.isEmpty ? null : name, fallback: const ['serif']);
  }
  final f = findEditorFont(id) ?? findEditorFont(defaultFontId)!;
  return (family: f.family, fallback: f.fallback);
}

/// How wide the text column may get.
enum TextWidth {
  narrow(620),
  medium(780),
  wide(980),
  full(null);

  const TextWidth(this.maxWidth);

  /// Logical pixels; null = as wide as the window.
  final double? maxWidth;

  String get label => switch (this) {
        narrow => 'Narrow',
        medium => 'Medium',
        wide => 'Wide',
        full => 'Full',
      };
}
