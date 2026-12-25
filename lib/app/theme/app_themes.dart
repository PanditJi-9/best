import 'package:flutter/material.dart';

/// Four curated OEM-grade themes aligned with `01_SUBSYSTEM_SPECS.md` Subsystem 6.
enum BestThemePreset { obsidian, paperInk, softMist, adaptiveCover }

@immutable
class BestTokens extends ThemeExtension<BestTokens> {
  const BestTokens({
    required this.privacyLocal,
    required this.privacyTextCloud,
    required this.privacyImageCloud,
    required this.surfaceElevated,
    required this.hairline,
    required this.arabicLineHeight,
  });

  final Color privacyLocal;
  final Color privacyTextCloud;
  final Color privacyImageCloud;
  final Color surfaceElevated;
  final Color hairline;
  final double arabicLineHeight;

  @override
  BestTokens copyWith({
    Color? privacyLocal,
    Color? privacyTextCloud,
    Color? privacyImageCloud,
    Color? surfaceElevated,
    Color? hairline,
    double? arabicLineHeight,
  }) {
    return BestTokens(
      privacyLocal: privacyLocal ?? this.privacyLocal,
      privacyTextCloud: privacyTextCloud ?? this.privacyTextCloud,
      privacyImageCloud: privacyImageCloud ?? this.privacyImageCloud,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      hairline: hairline ?? this.hairline,
      arabicLineHeight: arabicLineHeight ?? this.arabicLineHeight,
    );
  }

  @override
  BestTokens lerp(ThemeExtension<BestTokens>? other, double t) {
    if (other is! BestTokens) {
      return this;
    }
    return BestTokens(
      privacyLocal:
          Color.lerp(privacyLocal, other.privacyLocal, t) ?? privacyLocal,
      privacyTextCloud:
          Color.lerp(privacyTextCloud, other.privacyTextCloud, t) ??
          privacyTextCloud,
      privacyImageCloud:
          Color.lerp(privacyImageCloud, other.privacyImageCloud, t) ??
          privacyImageCloud,
      surfaceElevated:
          Color.lerp(surfaceElevated, other.surfaceElevated, t) ??
          surfaceElevated,
      hairline: Color.lerp(hairline, other.hairline, t) ?? hairline,
      arabicLineHeight:
          arabicLineHeight + (other.arabicLineHeight - arabicLineHeight) * t,
    );
  }
}

ThemeData buildBestTheme(
  BestThemePreset preset, {
  required Locale locale,
  Color adaptiveSeed = const Color(0xFF4F8EF7),
}) {
  final bool isArabic = locale.languageCode == 'ar';
  final String uiFont = isArabic ? 'IBMPlexSansArabic' : 'Cairo';
  final double bodyHeight = isArabic ? 1.42 : 1.32;

  final (
    ColorScheme scheme,
    Color scaffoldBg,
    BestTokens tokens,
  ) = switch (preset) {
    BestThemePreset.obsidian => (
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF6EA8FE),
        brightness: Brightness.dark,
      ).copyWith(
        surface: const Color(0xFF0A0A0D),
        surfaceContainerHigh: const Color(0xFF14141A),
      ),
      const Color(0xFF000000),
      const BestTokens(
        privacyLocal: Color(0xFF34D399),
        privacyTextCloud: Color(0xFF60A5FA),
        privacyImageCloud: Color(0xFFFBBF24),
        surfaceElevated: Color(0xFF121218),
        hairline: Color(0xFF262630),
        arabicLineHeight: 1.42,
      ),
    ),
    BestThemePreset.paperInk => (
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF1E293B),
        brightness: Brightness.light,
      ).copyWith(
        surface: const Color(0xFFF8F5EE),
        onSurface: const Color(0xFF161616),
        surfaceContainerHigh: const Color(0xFFEEE9DF),
      ),
      const Color(0xFFF8F5EE),
      const BestTokens(
        privacyLocal: Color(0xFF047857),
        privacyTextCloud: Color(0xFF1D4ED8),
        privacyImageCloud: Color(0xFFB45309),
        surfaceElevated: Color(0xFFFFFFFF),
        hairline: Color(0xFFD6D0C4),
        arabicLineHeight: 1.42,
      ),
    ),
    BestThemePreset.softMist => (
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF818CF8),
        brightness: Brightness.dark,
      ).copyWith(
        surface: const Color(0xFF181A20),
        surfaceContainerHigh: const Color(0xFF232630),
      ),
      const Color(0xFF14161C),
      const BestTokens(
        privacyLocal: Color(0xFF4ADE80),
        privacyTextCloud: Color(0xFF93C5FD),
        privacyImageCloud: Color(0xFFFCD34D),
        surfaceElevated: Color(0xFF1F222B),
        hairline: Color(0xFF2F3340),
        arabicLineHeight: 1.42,
      ),
    ),
    BestThemePreset.adaptiveCover => (
      ColorScheme.fromSeed(
        seedColor: adaptiveSeed,
        brightness: Brightness.dark,
      ),
      const Color(0xFF0D1017),
      BestTokens(
        privacyLocal: const Color(0xFF34D399),
        privacyTextCloud: adaptiveSeed,
        privacyImageCloud: const Color(0xFFFBBF24),
        surfaceElevated: const Color(0xFF161B26),
        hairline: const Color(0xFF283142),
        arabicLineHeight: 1.42,
      ),
    ),
  };

  final TextTheme baseText = ThemeData(brightness: scheme.brightness).textTheme;
  final TextTheme textTheme = baseText
      .apply(fontFamily: uiFont)
      .copyWith(
        bodyLarge: baseText.bodyLarge?.copyWith(
          fontFamily: uiFont,
          height: bodyHeight,
        ),
        bodyMedium: baseText.bodyMedium?.copyWith(
          fontFamily: uiFont,
          height: bodyHeight,
        ),
        titleLarge: baseText.titleLarge?.copyWith(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w700,
          height: 1.35,
        ),
        titleMedium: baseText.titleMedium?.copyWith(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w600,
          height: 1.35,
        ),
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scaffoldBg,
    fontFamily: uiFont,
    textTheme: textTheme,
    cardTheme: CardThemeData(
      color: tokens.surfaceElevated,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: tokens.hairline),
      ),
    ),
    extensions: <ThemeExtension<dynamic>>[tokens],
  );
}
