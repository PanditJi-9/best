import 'package:flutter/material.dart';

/// App-level accessibility palettes layered on top of the curated
/// [BestThemePreset] palettes. Keeping them here leaves `best_ui` untouched.
enum AppThemeVariant { standard, oledBlack, highContrast, warm }

AppThemeVariant appThemeVariantFromName(Object? name) {
  if (name is String) {
    for (final value in AppThemeVariant.values) {
      if (value.name == name) return value;
    }
  }
  return AppThemeVariant.standard;
}

/// Applies an alternate palette over a base [ThemeData].
///
/// OLED and warm only rewrite the dark surfaces when the app is dark so the
/// light theme stays readable; high contrast tightens both brightnesses.
ThemeData applyAppThemeVariant(
  ThemeData base,
  AppThemeVariant variant,
  Brightness brightness,
) {
  switch (variant) {
    case AppThemeVariant.standard:
      return base;
    case AppThemeVariant.oledBlack:
      if (brightness != Brightness.dark) return base;
      final scheme = base.colorScheme.copyWith(
        surface: const Color(0xFF000000),
        surfaceContainerLowest: const Color(0xFF000000),
        surfaceContainerLow: const Color(0xFF050506),
        surfaceContainer: const Color(0xFF0A0A0C),
        surfaceContainerHigh: const Color(0xFF101013),
        surfaceContainerHighest: const Color(0xFF18181D),
        onSurface: const Color(0xFFF7F4EF),
        onSurfaceVariant: const Color(0xFFC9C4BC),
        outline: const Color(0xFF8A8580),
        outlineVariant: const Color(0xFF2C2C33),
      );
      return base.copyWith(
        colorScheme: scheme,
        scaffoldBackgroundColor: Colors.black,
        canvasColor: Colors.black,
      );
    case AppThemeVariant.highContrast:
      final dark = brightness == Brightness.dark;
      final scheme = base.colorScheme.copyWith(
        primary: dark ? const Color(0xFFFFD400) : const Color(0xFF0033CC),
        onPrimary: dark ? const Color(0xFF000000) : Colors.white,
        secondary: dark ? const Color(0xFF00E5FF) : const Color(0xFF005A66),
        onSecondary: dark ? const Color(0xFF000000) : Colors.white,
        surface: dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
        surfaceContainerLowest:
            dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
        surfaceContainerLow:
            dark ? const Color(0xFF0A0A0A) : const Color(0xFFF2F2F2),
        surfaceContainer:
            dark ? const Color(0xFF111111) : const Color(0xFFE6E6E6),
        surfaceContainerHigh:
            dark ? const Color(0xFF1A1A1A) : const Color(0xFFDADADA),
        surfaceContainerHighest:
            dark ? const Color(0xFF242424) : const Color(0xFFCCCCCC),
        onSurface: dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000),
        onSurfaceVariant:
            dark ? const Color(0xFFEDEDED) : const Color(0xFF1A1A1A),
        outline: dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000),
        outlineVariant:
            dark ? const Color(0xFFBDBDBD) : const Color(0xFF3D3D3D),
        error: dark ? const Color(0xFFFF8A80) : const Color(0xFFB00020),
      );
      return base.copyWith(
        colorScheme: scheme,
        scaffoldBackgroundColor: scheme.surface,
        canvasColor: scheme.surface,
      );
    case AppThemeVariant.warm:
      if (brightness == Brightness.dark) {
        final scheme = base.colorScheme.copyWith(
          surface: const Color(0xFF19130E),
          surfaceContainerLowest: const Color(0xFF100B07),
          surfaceContainerLow: const Color(0xFF201812),
          surfaceContainer: const Color(0xFF271E17),
          surfaceContainerHigh: const Color(0xFF2F241C),
          surfaceContainerHighest: const Color(0xFF3A2D23),
          onSurface: const Color(0xFFF4E8D8),
          onSurfaceVariant: const Color(0xFFD2C1AE),
          primary: const Color(0xFFF08A5D),
          onPrimary: const Color(0xFF2B1408),
          secondary: const Color(0xFFE8B76A),
          outline: const Color(0xFF8E7B68),
          outlineVariant: const Color(0xFF4A3A2D),
        );
        return base.copyWith(
          colorScheme: scheme,
          scaffoldBackgroundColor: scheme.surface,
          canvasColor: scheme.surface,
        );
      }
      final scheme = base.colorScheme.copyWith(
        surface: const Color(0xFFF6EEDF),
        surfaceContainerLowest: const Color(0xFFFFFBF3),
        surfaceContainerLow: const Color(0xFFFBF4E7),
        surfaceContainer: const Color(0xFFF0E5D2),
        surfaceContainerHigh: const Color(0xFFE9DCC6),
        surfaceContainerHighest: const Color(0xFFE1D2B9),
        onSurface: const Color(0xFF2B2117),
        onSurfaceVariant: const Color(0xFF5E5041),
        primary: const Color(0xFFB5542F),
        onPrimary: Colors.white,
        secondary: const Color(0xFF8C6120),
        outline: const Color(0xFF8C7C69),
        outlineVariant: const Color(0xFFD3C3AC),
      );
      return base.copyWith(
        colorScheme: scheme,
        scaffoldBackgroundColor: scheme.surface,
        canvasColor: scheme.surface,
      );
  }
}

/// Removes page transitions when the reader asks for reduced motion.
class NoAnimationPageTransitionsBuilder extends PageTransitionsBuilder {
  const NoAnimationPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

ThemeData applyReducedMotion(ThemeData theme) {
  return theme.copyWith(
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.iOS: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.linux: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.macOS: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.windows: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.fuchsia: NoAnimationPageTransitionsBuilder(),
      },
    ),
  );
}
