import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

/// One builder for both brightnesses, tuned for a poster-first reading app.
///
/// The 2.0 theme is "Ink & Ember": warm near-black surfaces in the dark theme,
/// warm paper in the light theme, one sealed vermilion for action, and amber
/// for editorial accents. Amiri carries display roles; the working UI face
/// carries controls, metadata and body copy. The reader and the player keep
/// their own black stage, so artwork never competes with app chrome.
///
/// The component themes below are not decoration: they are the reason a new
/// screen can be written with plain `FilledButton`, `Chip` and `IconButton`
/// and still land on the app's 48 dp target, radius and colour. A screen that
/// hand-rolls those values is the thing this file exists to prevent.
///
/// Letter spacing is deliberately zero in every text role. Arabic is a
/// first-class language here and Flutter turns off letter joining as soon as
/// `letterSpacing` is non-zero, which breaks the cursive connection inside a
/// word. Latin tracking is added per role through `BestType.tracking`.
ThemeData bestTheme(Brightness brightness) =>
    bestThemeForPreset(BestThemePreset.midnightCobalt, brightness);

ThemeData bestThemeForPreset(BestThemePreset preset, Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final (
    Color primaryDark,
    Color primaryLight,
    Color secondaryDark,
    Color secondaryLight,
    Color bgDark,
    Color raisedDark,
    Color elevDark,
    Color liftDark,
    Color lineDark,
    Color bgLight,
    Color raisedLight,
    Color sunkenLight,
    Color lineLight,
  ) = switch (preset) {
    BestThemePreset.midnightCobalt => (
      BestColors.cobalt,
      BestColors.cobaltDeep,
      BestColors.teal,
      const Color(0xFF0F766E),
      BestColors.slate,
      BestColors.slateRaised,
      BestColors.slateElevated,
      BestColors.slateLift,
      BestColors.slateLine,
      const Color(0xFFF6F8FC),
      const Color(0xFFFFFFFF),
      const Color(0xFFEAF0F8),
      const Color(0xFFD6E0EE),
    ),
    BestThemePreset.inkEmber => (
      BestColors.ember,
      BestColors.emberDeep,
      BestColors.amber,
      const Color(0xFFA75E1C),
      BestColors.ink,
      BestColors.inkRaised,
      BestColors.inkElevated,
      BestColors.inkLift,
      BestColors.inkLine,
      BestColors.paper,
      BestColors.paperRaised,
      BestColors.paperSunken,
      BestColors.paperLine,
    ),
    BestThemePreset.obsidianAmoled => (
      BestColors.cobaltSoft,
      BestColors.cobaltDeep,
      BestColors.teal,
      const Color(0xFF0F766E),
      BestColors.amoled,
      const Color(0xFF0A0A0E),
      const Color(0xFF13131A),
      const Color(0xFF1D1D26),
      const Color(0xFF272733),
      const Color(0xFFFBF9F5),
      const Color(0xFFFFFFFF),
      const Color(0xFFEFEAE0),
      const Color(0xFFE0D7C9),
    ),
    BestThemePreset.paperInk => (
      const Color(0xFFDD6B4A),
      const Color(0xFFAA3F25),
      const Color(0xFFD99E52),
      const Color(0xFF8C5A1E),
      const Color(0xFF171411),
      const Color(0xFF201C17),
      const Color(0xFF28221C),
      const Color(0xFF332B23),
      const Color(0xFF42382E),
      const Color(0xFFFBF7EE),
      const Color(0xFFFFFDF8),
      const Color(0xFFEFE7D6),
      const Color(0xFFE1D5BF),
    ),
    BestThemePreset.softMist => (
      const Color(0xFF6FA6FF),
      const Color(0xFF2F66CC),
      BestColors.teal,
      const Color(0xFF0F766E),
      const Color(0xFF11151E),
      const Color(0xFF171D29),
      const Color(0xFF1F2736),
      const Color(0xFF293347),
      const Color(0xFF333F56),
      const Color(0xFFF3F6FA),
      const Color(0xFFFFFFFF),
      const Color(0xFFE4EAF2),
      const Color(0xFFD4DCE8),
    ),
  };

  final isWarmPreset =
      preset == BestThemePreset.inkEmber || preset == BestThemePreset.paperInk;
  final action = isDark ? primaryDark : primaryLight;
  final secondary = isDark ? secondaryDark : secondaryLight;
  final onAction = action.computeLuminance() > 0.36
      ? BestColors.slateDeep
      : Colors.white;
  final onSecondary = secondary.computeLuminance() > 0.36
      ? BestColors.slateDeep
      : Colors.white;
  final surfaceColor = isDark ? bgDark : bgLight;
  final lowestSurface = isDark
      ? (preset == BestThemePreset.obsidianAmoled
            ? BestColors.amoled
            : Color.lerp(bgDark, Colors.black, 0.35)!)
      : raisedLight;
  final onSurface = isDark
      ? (isWarmPreset ? const Color(0xFFF5EFE4) : const Color(0xFFEFF3FA))
      : (isWarmPreset ? const Color(0xFF191410) : const Color(0xFF101520));
  final onSurfaceVariant = isDark
      ? (isWarmPreset ? const Color(0xFFA79C8F) : const Color(0xFF94A1B5))
      : (isWarmPreset ? const Color(0xFF6B5F51) : const Color(0xFF546176));

  final scheme = ColorScheme.fromSeed(seedColor: action, brightness: brightness)
      .copyWith(
        primary: action,
        onPrimary: onAction,
        primaryContainer: action.withValues(alpha: isDark ? 0.20 : 0.13),
        onPrimaryContainer: isDark ? primaryDark : primaryLight,
        secondary: secondary,
        onSecondary: onSecondary,
        secondaryContainer: secondary.withValues(alpha: 0.16),
        onSecondaryContainer: isDark ? secondaryDark : secondaryLight,
        tertiary: isWarmPreset ? BestColors.jade : BestColors.violet,
        onTertiary: BestColors.slateDeep,
        tertiaryContainer: (isWarmPreset ? BestColors.jade : BestColors.violet)
            .withValues(alpha: 0.16),
        onTertiaryContainer: isDark
            ? (isWarmPreset ? const Color(0xFF8CE7C7) : const Color(0xFFC4B5FD))
            : (isWarmPreset
                  ? const Color(0xFF075E45)
                  : const Color(0xFF5B21B6)),
        surface: surfaceColor,
        onSurface: onSurface,
        onSurfaceVariant: onSurfaceVariant,
        surfaceContainerLowest: lowestSurface,
        surfaceContainerLow: isDark ? raisedDark : raisedLight,
        surfaceContainer: isDark ? elevDark : bgLight,
        surfaceContainerHigh: isDark ? liftDark : sunkenLight,
        surfaceContainerHighest: isDark ? liftDark : sunkenLight,
        outline: isDark
            ? (isWarmPreset ? const Color(0xFF574C5C) : const Color(0xFF475569))
            : (isWarmPreset
                  ? const Color(0xFFB2A28C)
                  : const Color(0xFF94A3B8)),
        outlineVariant: isDark ? lineDark : lineLight,
        error: BestColors.danger,
        onError: BestColors.slateDeep,
        errorContainer: BestColors.danger.withValues(alpha: 0.16),
        onErrorContainer: isDark
            ? const Color(0xFFFFB4AC)
            : const Color(0xFF8C1D16),
        inverseSurface: onSurface,
        onInverseSurface: surfaceColor,
      );

  final base = ThemeData(
    colorScheme: scheme,
    brightness: brightness,
    useMaterial3: true,
    // InkSparkle compiles a fragment shader on first splash. That shader is
    // missing in headless widget tests and some older devices, so the app uses
    // the classic ripple: same feedback, no runtime shader dependency.
    splashFactory: InkRipple.splashFactory,
    fontFamily: BestFonts.text,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
  );

  final text = base.textTheme
      .apply(
        fontFamily: BestFonts.text,
        fontFamilyFallback: const ['Noto Sans Arabic', 'Noto Naskh Arabic'],
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface,
      )
      .copyWith(
        // Display roles speak in Amiri: a masthead, not a button.
        displayLarge: base.textTheme.displayLarge?.copyWith(
          fontFamily: BestFonts.display,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          height: 1.04,
        ),
        displayMedium: base.textTheme.displayMedium?.copyWith(
          fontFamily: BestFonts.display,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          height: 1.08,
        ),
        displaySmall: base.textTheme.displaySmall?.copyWith(
          fontFamily: BestFonts.display,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          height: 1.12,
        ),
        headlineLarge: base.textTheme.headlineLarge?.copyWith(
          fontFamily: BestFonts.display,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          height: 1.12,
        ),
        headlineMedium: base.textTheme.headlineMedium?.copyWith(
          fontFamily: BestFonts.display,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          height: 1.14,
        ),
        headlineSmall: base.textTheme.headlineSmall?.copyWith(
          fontFamily: BestFonts.display,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          height: 1.16,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontFamily: BestFonts.text,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          height: 1.18,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          height: 1.25,
        ),
        titleSmall: base.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          height: 1.3,
        ),
        // Material 3 ships positive tracking on body text (0.25-0.5). That is
        // fine for Latin and visibly separates joined Arabic letters.
        bodyLarge: base.textTheme.bodyLarge?.copyWith(
          letterSpacing: 0,
          height: 1.6,
        ),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(
          letterSpacing: 0,
          height: 1.55,
        ),
        bodySmall: base.textTheme.bodySmall?.copyWith(
          letterSpacing: 0,
          height: 1.5,
        ),
        labelLarge: base.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        ),
        labelMedium: base.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
        labelSmall: base.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
      );

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      foregroundColor: scheme.onSurface,
      titleTextStyle: text.titleLarge,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
        statusBarBrightness: brightness == Brightness.dark
            ? Brightness.dark
            : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarContrastEnforced: false,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primary.withValues(alpha: 0.16),
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BestRadius.pill),
      ),
      height: 70,
      elevation: 0,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>((
        Set<WidgetState> states,
      ) {
        final selected = states.contains(WidgetState.selected);
        return text.labelSmall?.copyWith(
          fontSize: 10,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
          color: selected ? scheme.primary : scheme.onSurfaceVariant,
          letterSpacing: 0,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith<IconThemeData?>((
        Set<WidgetState> states,
      ) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 23,
          color: selected ? scheme.primary : scheme.onSurfaceVariant,
        );
      }),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLow,
      hintStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: BestSpace.lg,
        vertical: BestSpace.md + 2,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(BestRadius.md),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(BestRadius.md),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(BestRadius.md),
        borderSide: BorderSide(color: scheme.primary, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(BestRadius.md),
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(BestRadius.md),
        borderSide: BorderSide(color: scheme.error, width: 1.4),
      ),
      prefixIconColor: scheme.onSurfaceVariant,
      suffixIconColor: scheme.onSurfaceVariant,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: BestSpace.xl),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BestRadius.md),
        ),
        textStyle: text.labelLarge?.copyWith(fontSize: 14),
        iconSize: 18,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 50),
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BestRadius.md),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.primary,
        minimumSize: const Size(0, 48),
        textStyle: text.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        // A 48 dp target even when the icon is 20: the app is used one-handed
        // on a bus, and a 32 dp hit box is a miss.
        minimumSize: const Size(BestLayout.minTouch, BestLayout.minTouch),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BestRadius.md),
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: BestSpace.md),
        textStyle: text.labelMedium,
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BestRadius.sm),
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: scheme.surfaceContainer,
      selectedColor: scheme.primaryContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BestRadius.sm),
      ),
      side: WidgetStateBorderSide.resolveWith((Set<WidgetState> states) {
        return BorderSide(
          color: states.contains(WidgetState.selected)
              ? scheme.primary.withValues(alpha: 0.55)
              : scheme.outlineVariant,
        );
      }),
      labelStyle: text.labelMedium,
      padding: const EdgeInsets.symmetric(horizontal: BestSpace.md),
      labelPadding: const EdgeInsets.symmetric(horizontal: BestSpace.xs),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BestRadius.lg),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: 1,
      space: 1,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: scheme.surfaceContainerLow,
      showDragHandle: true,
      dragHandleColor: scheme.outline,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(BestRadius.sheet),
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BestRadius.lg),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: text.bodyMedium?.copyWith(
        color: scheme.onInverseSurface,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BestRadius.md),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.surfaceContainerHighest,
      circularTrackColor: scheme.surfaceContainerHighest,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: scheme.onSurfaceVariant,
      textColor: scheme.onSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BestRadius.sm),
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    scrollbarTheme: ScrollbarThemeData(
      radius: const Radius.circular(BestRadius.pill),
      thickness: const WidgetStatePropertyAll<double>(3),
      thumbColor: WidgetStatePropertyAll<Color>(
        scheme.onSurfaceVariant.withValues(alpha: 0.38),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      textStyle: text.labelMedium?.copyWith(color: scheme.onInverseSurface),
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(BestRadius.sm),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith<Color?>(
        (Set<WidgetState> states) =>
            states.contains(WidgetState.selected) ? Colors.white : null,
      ),
      trackColor: WidgetStateProperty.resolveWith<Color?>(
        (Set<WidgetState> states) =>
            states.contains(WidgetState.selected) ? scheme.primary : null,
      ),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.surfaceContainerHighest,
      thumbColor: scheme.primary,
      overlayColor: scheme.primary.withValues(alpha: 0.14),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BestRadius.md),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      textStyle: text.bodyMedium,
    ),
    expansionTileTheme: ExpansionTileThemeData(
      shape: const Border(),
      collapsedShape: const Border(),
      iconColor: scheme.primary,
      collapsedIconColor: scheme.onSurfaceVariant,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: scheme.primary,
      selectionColor: scheme.primary.withValues(alpha: 0.28),
      selectionHandleColor: scheme.primary,
    ),
  );
}
