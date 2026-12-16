import 'package:material_ui/material_ui.dart';

class WordtermThemeColors extends ThemeExtension<WordtermThemeColors> {
  const WordtermThemeColors({
    required this.navigatorBackground,
    required this.navigatorForeground,
    required this.overlayBackground,
    required this.overlayForeground,
    required this.frameForeground,
  });

  final int? navigatorBackground;
  final int? navigatorForeground;
  final int? overlayBackground;
  final int? overlayForeground;
  final int? frameForeground;

  @override
  WordtermThemeColors copyWith({
    int? navigatorBackground,
    int? navigatorForeground,
    int? overlayBackground,
    int? overlayForeground,
    int? frameForeground,
  }) =>
      WordtermThemeColors(
        navigatorBackground: navigatorBackground ?? this.navigatorBackground,
        navigatorForeground: navigatorForeground ?? this.navigatorForeground,
        overlayBackground: overlayBackground ?? this.overlayBackground,
        overlayForeground: overlayForeground ?? this.overlayForeground,
        frameForeground: frameForeground ?? this.frameForeground,
      );

  @override
  WordtermThemeColors lerp(
    covariant ThemeExtension<WordtermThemeColors>? other,
    double t,
  ) {
    if (other is! WordtermThemeColors) return this;
    int? blend(int? first, int? second) {
      if (first == null || second == null) return t < 0.5 ? first : second;
      return Color.lerp(Color(first), Color(second), t)?.toARGB32();
    }

    return WordtermThemeColors(
      navigatorBackground:
          blend(navigatorBackground, other.navigatorBackground),
      navigatorForeground:
          blend(navigatorForeground, other.navigatorForeground),
      overlayBackground: blend(overlayBackground, other.overlayBackground),
      overlayForeground: blend(overlayForeground, other.overlayForeground),
      frameForeground: blend(frameForeground, other.frameForeground),
    );
  }
}
