import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';

/// Section 04 theme: Sora for headings/amounts, Inter for body (16px minimum),
/// 360px mobile-first proportions, 48px pill buttons, thin dividers.
abstract final class MandliTheme {
  static TextStyle headingStyle({
    double fontSize = 24,
    FontWeight fontWeight = FontWeight.w700,
    Color color = MandliColors.ink,
    bool tabularFigures = false,
  }) {
    return GoogleFonts.sora(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      fontFeatures:
          tabularFigures ? const [FontFeature.tabularFigures()] : null,
    );
  }

  static TextStyle bodyStyle({
    double fontSize = 16,
    FontWeight fontWeight = FontWeight.w400,
    Color color = MandliColors.ink,
  }) {
    return GoogleFonts.inter(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: 1.45,
    );
  }

  static ThemeData light() {
    final baseTextTheme = TextTheme(
      headlineLarge: headingStyle(fontSize: 32),
      headlineMedium: headingStyle(fontSize: 24),
      headlineSmall: headingStyle(fontSize: 20),
      titleLarge: headingStyle(fontSize: 18, fontWeight: FontWeight.w600),
      bodyLarge: bodyStyle(fontSize: 16),
      bodyMedium: bodyStyle(fontSize: 16),
      labelLarge: bodyStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: MandliColors.surface,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: MandliColors.cream,
      colorScheme: const ColorScheme.light(
        primary: MandliColors.plum,
        secondary: MandliColors.marigold,
        surface: MandliColors.cream,
        error: MandliColors.red,
        onPrimary: MandliColors.surface,
        onSecondary: MandliColors.ink,
        onSurface: MandliColors.ink,
      ),
      textTheme: baseTextTheme,
      dividerTheme: const DividerThemeData(
        color: MandliColors.divider,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: MandliColors.surface,
        hintStyle: bodyStyle(
          fontSize: 15,
          color: MandliColors.mutedText.withValues(alpha: 0.45),
        ),
        labelStyle: bodyStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: MandliColors.mutedText,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: MandliColors.divider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: MandliColors.divider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: MandliColors.plum, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: MandliColors.red, width: 1.5),
        ),
      ),
    );
  }
}
