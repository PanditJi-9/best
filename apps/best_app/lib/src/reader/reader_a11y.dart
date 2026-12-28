import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import '../widgets/reader_settings_sheet.dart';
import 'reader_extras.dart';

/// Device-local accessibility preferences for the reader surface.
///
/// These stay outside the work profile so a larger HUD, a focus band or a
/// stronger haptic follows the person across every manga they open.
abstract final class ReaderA11yStore {
  static const String hudLingerKey = 'reader_a11y_hud_linger_v1';
  static const String hudScaleKey = 'reader_a11y_hud_scale_v1';
  static const String focusMaskKey = 'reader_a11y_focus_mask_v1';
  static const String focusHeightKey = 'reader_a11y_focus_height_v1';
  static const String focusOpacityKey = 'reader_a11y_focus_opacity_v1';
  static const String focusColorKey = 'reader_a11y_focus_color_v1';
  static const String hapticStrengthKey = 'reader_a11y_haptic_strength_v1';

  static const String lingerShort = 'short';
  static const String lingerNormal = 'normal';
  static const String lingerLong = 'long';
  static const String lingerVeryLong = 'veryLong';

  static const String hapticLight = 'light';
  static const String hapticMedium = 'medium';
  static const String hapticStrong = 'strong';

  static const String maskBlack = 'black';
  static const String maskCharcoal = 'charcoal';
  static const String maskSepia = 'sepia';
  static const String maskNavy = 'navy';

  static const double defaultFocusHeight = 0.5;
  static const double defaultFocusOpacity = 0.55;
  static const double defaultHudScale = 1.0;

  static const List<double> hudScales = [0.9, 1.0, 1.15, 1.3];
  static const List<double> focusHeights = [0.35, 0.45, 0.55, 0.65, 0.75];
  static const List<double> focusOpacities = [0.35, 0.45, 0.55, 0.70];
  static const List<String> maskColors = [
    maskBlack,
    maskCharcoal,
    maskSepia,
    maskNavy,
  ];

  static String lingerName(SharedPreferences? prefs) {
    final raw = prefs?.getString(hudLingerKey) ?? lingerNormal;
    return switch (raw) {
      lingerShort || lingerLong || lingerVeryLong => raw,
      _ => lingerNormal,
    };
  }

  static Duration hudLinger(SharedPreferences? prefs) {
    return switch (lingerName(prefs)) {
      lingerShort => const Duration(milliseconds: 1200),
      lingerLong => const Duration(milliseconds: 4000),
      lingerVeryLong => const Duration(milliseconds: 6000),
      _ => const Duration(milliseconds: 2400),
    };
  }

  static double hudScale(SharedPreferences? prefs) {
    final value = prefs?.getDouble(hudScaleKey) ?? defaultHudScale;
    return value.clamp(0.85, 1.4).toDouble();
  }

  static bool focusEnabled(SharedPreferences? prefs) =>
      prefs?.getBool(focusMaskKey) ?? false;

  static double focusHeight(SharedPreferences? prefs) {
    final value = prefs?.getDouble(focusHeightKey) ?? defaultFocusHeight;
    return value.clamp(0.25, 0.8).toDouble();
  }

  static double focusOpacity(SharedPreferences? prefs) {
    final value = prefs?.getDouble(focusOpacityKey) ?? defaultFocusOpacity;
    return value.clamp(0.2, 0.85).toDouble();
  }

  static String focusColorName(SharedPreferences? prefs) {
    final raw = prefs?.getString(focusColorKey) ?? maskBlack;
    return maskColors.contains(raw) ? raw : maskBlack;
  }

  static Color focusColor(SharedPreferences? prefs) =>
      focusColorForName(focusColorName(prefs));

  static Color focusColorForName(String name) => switch (name) {
    maskNavy => const Color(0xFF0A1A33),
    maskSepia => const Color(0xFF3A2A1C),
    maskCharcoal => const Color(0xFF161A20),
    _ => Colors.black,
  };

  static String hapticStrength(SharedPreferences? prefs) {
    final raw = prefs?.getString(hapticStrengthKey) ?? hapticMedium;
    return switch (raw) {
      hapticLight || hapticStrong => raw,
      _ => hapticMedium,
    };
  }

  static Future<void> reset(SharedPreferences? prefs) async {
    if (prefs == null) return;
    await prefs.remove(hudLingerKey);
    await prefs.remove(hudScaleKey);
    await prefs.remove(focusMaskKey);
    await prefs.remove(focusHeightKey);
    await prefs.remove(focusOpacityKey);
    await prefs.remove(focusColorKey);
    await prefs.remove(hapticStrengthKey);
  }
}

/// Dims everything outside a centred reading band.
///
/// Purely visual and non-interactive: taps, zoom, scrolling and bubbles keep
/// working because the overlay ignores pointers.
class ReaderFocusMask extends StatelessWidget {
  const ReaderFocusMask({
    super.key,
    required this.bandFraction,
    required this.opacity,
    required this.color,
  });

  final double bandFraction;
  final double opacity;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final fraction = bandFraction.clamp(0.2, 0.85).toDouble();
    final alpha = opacity.clamp(0.0, 1.0).toDouble();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : 0.0;
          final outer = (height * (1 - fraction) / 2)
              .clamp(0.0, double.infinity)
              .toDouble();
          if (outer <= 0) return const SizedBox.shrink();
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: outer,
                child: ColoredBox(color: color.withValues(alpha: alpha)),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: outer,
                child: ColoredBox(color: color.withValues(alpha: alpha)),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Reader-only accessibility lab: HUD timing and scale, focus band, haptic
/// strength, translated-bubble legibility and the aids that make long
/// sessions comfortable on any device.
class ReaderA11ySheet extends ConsumerStatefulWidget {
  const ReaderA11ySheet({super.key, required this.media, this.onChanged});

  final Media media;
  final VoidCallback? onChanged;

  @override
  ConsumerState<ReaderA11ySheet> createState() => _ReaderA11ySheetState();
}

class _ReaderA11ySheetState extends ConsumerState<ReaderA11ySheet> {
  SharedPreferences? get _prefs => ref.read(preferencesProvider);

  ReaderSettingsController get _controller =>
      ref.read(readerSettingsControllerProvider(widget.media.id));

  bool _boolPref(String key, bool fallback) =>
      _prefs?.getBool(key) ?? fallback;

  double _doublePref(String key, double fallback) =>
      _prefs?.getDouble(key) ?? fallback;

  void _putBool(String key, bool value) {
    unawaited(_prefs?.setBool(key, value));
  }

  void _putString(String key, String value) {
    unawaited(_prefs?.setString(key, value));
  }

  void _putDouble(String key, double value) {
    unawaited(_prefs?.setDouble(key, value));
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    widget.onChanged?.call();
  }

  void _togglePref(String key, bool value) {
    _putBool(key, value);
    _refresh();
  }

  void _setStringPref(String key, String value) {
    _putString(key, value);
    _refresh();
  }

  void _setDoublePref(String key, double value) {
    _putDouble(key, value);
    _refresh();
  }

  void _applyFocusPreset({
    required bool enabled,
    required double band,
    required double opacity,
    required String color,
  }) {
    _putBool(ReaderA11yStore.focusMaskKey, enabled);
    _putDouble(ReaderA11yStore.focusHeightKey, band);
    _putDouble(ReaderA11yStore.focusOpacityKey, opacity);
    _putString(ReaderA11yStore.focusColorKey, color);
    _refresh();
  }

  Future<void> _reset() async {
    await ReaderA11yStore.reset(_prefs);
    _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context).readerA11yResetDone),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _copySummary() async {
    final l10n = AppLocalizations.of(context);
    final text = _summary(l10n);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.readerA11yCopied),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _onOff(AppLocalizations l10n, bool value) =>
      value ? l10n.readerControlOn : l10n.readerControlOff;

  String _lingerLabel(AppLocalizations l10n, String name) => switch (name) {
    ReaderA11yStore.lingerShort => l10n.readerA11yLingerShort,
    ReaderA11yStore.lingerLong => l10n.readerA11yLingerLong,
    ReaderA11yStore.lingerVeryLong => l10n.readerA11yLingerVeryLong,
    _ => l10n.readerA11yLingerNormal,
  };

  String _scaleLabel(AppLocalizations l10n, double scale) {
    if ((scale - 1.3).abs() < 0.03) return l10n.readerA11yExtraLarge;
    if ((scale - 1.15).abs() < 0.03) return l10n.readerControlLarge;
    if ((scale - 0.9).abs() < 0.03) return l10n.readerA11yCompact;
    return l10n.readerControlMedium;
  }

  String _hapticLabel(AppLocalizations l10n, String strength) =>
      switch (strength) {
        ReaderA11yStore.hapticLight => l10n.readerA11yHapticLight,
        ReaderA11yStore.hapticStrong => l10n.readerA11yHapticStrong,
        _ => l10n.readerControlMedium,
      };

  String _maskLabel(AppLocalizations l10n, String name) => switch (name) {
    ReaderA11yStore.maskNavy => l10n.readerA11yMaskNavy,
    ReaderA11yStore.maskSepia => l10n.readerBackgroundSepia,
    ReaderA11yStore.maskCharcoal => l10n.readerBackgroundCharcoal,
    _ => l10n.readerBackgroundBlack,
  };

  String _summary(AppLocalizations l10n) {
    final prefs = _prefs;
    final settings = ref.read(readerSettingsForProvider(widget.media.id));
    return [
      l10n.readerA11yTitle,
      '${l10n.readerA11yHudLinger}: '
          '${_lingerLabel(l10n, ReaderA11yStore.lingerName(prefs))}',
      '${l10n.readerA11yHudScale}: '
          '${_scaleLabel(l10n, ReaderA11yStore.hudScale(prefs))}',
      '${l10n.readerA11yFocus}: '
          '${_onOff(l10n, ReaderA11yStore.focusEnabled(prefs))}',
      '${l10n.readerA11yFocusHeight}: '
          '${(ReaderA11yStore.focusHeight(prefs) * 100).round()}%',
      '${l10n.readerA11yFocusOpacity}: '
          '${(ReaderA11yStore.focusOpacity(prefs) * 100).round()}%',
      '${l10n.readerA11yFocusColor}: '
          '${_maskLabel(l10n, ReaderA11yStore.focusColorName(prefs))}',
      '${l10n.readerA11yHaptic}: '
          '${_hapticLabel(l10n, ReaderA11yStore.hapticStrength(prefs))}',
      '${l10n.readerControlHudVisible}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.hudVisible, true))}',
      '${l10n.readerControlHudProgress}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.hudProgress, true))}',
      '${l10n.readerControlImmersiveProgress}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.immersiveProgress, true))}',
      '${l10n.readerPageTurnHaptic}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.pageTurnHaptic, true))}',
      '${l10n.readerPageTurnImmediate}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.pageTurnImmediate, false))}',
      '${l10n.readerVolumeKeys}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.volumeKeys, false))}',
      '${l10n.readerKeepAwake}: '
          '${_onOff(l10n, settings.readerKeepAwake)}',
      '${l10n.readerAutoAdvance}: '
          '${_onOff(l10n, settings.readerAutoAdvance)}',
      '${l10n.readerPreload}: ${_onOff(l10n, settings.readerPreload)}',
      '${l10n.readerDataSaver}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.dataSaver, false))}',
      '${l10n.readerControlOcrPrefetch}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.ocrPrefetch, true))}',
      '${l10n.readerTapZones}: '
          '${_onOff(l10n, settings.readerTapZones)}',
      '${l10n.readerControlOcr}: '
          '${_onOff(l10n, settings.ocrTranslationEnabled)}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = ref.watch(readerSettingsForProvider(widget.media.id));
    final prefs = _prefs;
    final height = (MediaQuery.sizeOf(context).height * 0.86)
        .clamp(320.0, 780.0)
        .toDouble();

    final linger = ReaderA11yStore.lingerName(prefs);
    final hudScale = ReaderA11yStore.hudScale(prefs);
    final focusEnabled = ReaderA11yStore.focusEnabled(prefs);
    final focusHeight = ReaderA11yStore.focusHeight(prefs);
    final focusOpacity = ReaderA11yStore.focusOpacity(prefs);
    final focusColor = ReaderA11yStore.focusColorName(prefs);
    final haptic = ReaderA11yStore.hapticStrength(prefs);
    final hudVisible = _boolPref(ReaderPrefKeys.hudVisible, true);
    final hudProgress = _boolPref(ReaderPrefKeys.hudProgress, true);
    final immersiveProgress = _boolPref(
      ReaderPrefKeys.immersiveProgress,
      true,
    );
    final zoomIndicator = _boolPref(ReaderPrefKeys.zoomIndicator, true);
    final pageImmediate = _boolPref(
      ReaderPrefKeys.pageTurnImmediate,
      false,
    );
    final pageHaptic = _boolPref(ReaderPrefKeys.pageTurnHaptic, true);
    final volumeKeys = _boolPref(ReaderPrefKeys.volumeKeys, false);
    final dataSaver = _boolPref(ReaderPrefKeys.dataSaver, false);
    final ocrPrefetch = _boolPref(ReaderPrefKeys.ocrPrefetch, true);
    final bubbleScale = _doublePref(
      ReaderPrefKeys.bubbleTextScale,
      ReaderPrefKeys.bubbleScaleMedium,
    );
    final bubbleOpacity = _doublePref(
      ReaderPrefKeys.bubbleOpacity,
      ReaderPrefKeys.bubbleOpacityHigh,
    );
    final smartWebtoon = ReaderExtrasStore.prefBool(
      prefs,
      ReaderExtrasStore.smartWebtoonKey,
      fallback: false,
    );
    final cropEnabled = ReaderExtrasStore.prefBool(
      prefs,
      ReaderExtrasStore.cropEnabledKey,
      fallback: false,
    );
    final autoCrop = ReaderExtrasStore.prefBool(
      prefs,
      ReaderExtrasStore.autoCropKey,
      fallback: false,
    );
    final currentTitle = widget.media.displayTitle;

    final overview = <Widget>[
      _section(theme, l10n.readerA11yTitle),
      Text(
        l10n.readerA11ySubtitle,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: BestSpace.sm),
      _statGrid([
        _stat(
          theme,
          key: const ValueKey('reader-a11y-status-hud'),
          label: l10n.readerA11yStatusHud,
          value: _scaleLabel(l10n, hudScale),
        ),
        _stat(
          theme,
          label: l10n.readerA11yHudLinger,
          value: _lingerLabel(l10n, linger),
        ),
        _stat(
          theme,
          key: const ValueKey('reader-a11y-status-focus'),
          label: l10n.readerA11yStatusFocus,
          value: _onOff(l10n, focusEnabled),
        ),
        _stat(
          theme,
          key: const ValueKey('reader-a11y-status-mask'),
          label: l10n.readerA11yStatusMask,
          value: '${(focusHeight * 100).round()}% · '
              '${(focusOpacity * 100).round()}%',
        ),
        _stat(
          theme,
          key: const ValueKey('reader-a11y-status-haptic'),
          label: l10n.readerA11yStatusHaptic,
          value: _hapticLabel(l10n, haptic),
        ),
        _stat(
          theme,
          label: l10n.readerA11yFocusColor,
          value: _maskLabel(l10n, focusColor),
        ),
      ]),
      const SizedBox(height: BestSpace.sm),
      _subLabel(theme, l10n.readerA11yPreview),
      ClipRRect(
        borderRadius: BorderRadius.circular(BestRadius.md),
        child: SizedBox(
          key: const ValueKey('reader-a11y-focus-preview'),
          height: 92,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color(0xFFF1EADD)),
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    l10n.readerComfortPreviewText,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF1A1714),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (focusEnabled)
                ReaderFocusMask(
                  bandFraction: focusHeight,
                  opacity: focusOpacity,
                  color: ReaderA11yStore.focusColorForName(focusColor),
                ),
            ],
          ),
        ),
      ),
    ];

    final hud = <Widget>[
      _section(theme, l10n.readerA11yHudSection),
      _subLabel(theme, l10n.readerA11yHudLinger),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [
            ReaderA11yStore.lingerShort,
            ReaderA11yStore.lingerNormal,
            ReaderA11yStore.lingerLong,
            ReaderA11yStore.lingerVeryLong,
          ])
            _choice(
              key: ValueKey('reader-a11y-linger-$option'),
              label: _lingerLabel(l10n, option),
              selected: linger == option,
              onSelected: () => _setStringPref(
                ReaderA11yStore.hudLingerKey,
                option,
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerA11yHudScale),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderA11yStore.hudScales)
            _choice(
              key: ValueKey('reader-a11y-scale-${option.toStringAsFixed(2)}'),
              label: _scaleLabel(l10n, option),
              selected: (hudScale - option).abs() < 0.03,
              onSelected: () => _setDoublePref(
                ReaderA11yStore.hudScaleKey,
                option,
              ),
            ),
        ],
      ),
      const SizedBox(height: BestSpace.xs),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-hud-visible'),
        title: l10n.readerControlHudVisible,
        value: hudVisible,
        onChanged: (value) => _togglePref(ReaderPrefKeys.hudVisible, value),
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-hud-progress'),
        title: l10n.readerControlHudProgress,
        value: hudProgress,
        onChanged: (value) => _togglePref(ReaderPrefKeys.hudProgress, value),
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-immersive'),
        title: l10n.readerControlImmersiveProgress,
        value: immersiveProgress,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.immersiveProgress, value),
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-zoom-badge'),
        title: l10n.readerControlZoomIndicator,
        value: zoomIndicator,
        onChanged: (value) => _togglePref(ReaderPrefKeys.zoomIndicator, value),
      ),
    ];

    final focus = <Widget>[
      _section(theme, l10n.readerA11yFocus),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-focus'),
        title: l10n.readerA11yFocusEnable,
        value: focusEnabled,
        onChanged: (value) => _togglePref(ReaderA11yStore.focusMaskKey, value),
      ),
      _subLabel(theme, l10n.readerA11yFocusPresets),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-a11y-preset-book'),
            label: l10n.readerA11yFocusBook,
            selected:
                focusEnabled &&
                (focusHeight - 0.45).abs() < 0.02 &&
                (focusOpacity - 0.45).abs() < 0.02 &&
                focusColor == ReaderA11yStore.maskSepia,
            onSelected: () => _applyFocusPreset(
              enabled: true,
              band: 0.45,
              opacity: 0.45,
              color: ReaderA11yStore.maskSepia,
            ),
          ),
          _choice(
            key: const ValueKey('reader-a11y-preset-webtoon'),
            label: l10n.readerA11yFocusWebtoon,
            selected:
                focusEnabled &&
                (focusHeight - 0.65).abs() < 0.02 &&
                (focusOpacity - 0.45).abs() < 0.02 &&
                focusColor == ReaderA11yStore.maskCharcoal,
            onSelected: () => _applyFocusPreset(
              enabled: true,
              band: 0.65,
              opacity: 0.45,
              color: ReaderA11yStore.maskCharcoal,
            ),
          ),
          _choice(
            key: const ValueKey('reader-a11y-preset-night'),
            label: l10n.readerA11yFocusNight,
            selected:
                focusEnabled &&
                (focusHeight - 0.55).abs() < 0.02 &&
                (focusOpacity - 0.70).abs() < 0.02 &&
                focusColor == ReaderA11yStore.maskNavy,
            onSelected: () => _applyFocusPreset(
              enabled: true,
              band: 0.55,
              opacity: 0.70,
              color: ReaderA11yStore.maskNavy,
            ),
          ),
          _choice(
            key: const ValueKey('reader-a11y-preset-off'),
            label: l10n.readerA11yFocusOff,
            selected: !focusEnabled,
            onSelected: () => _applyFocusPreset(
              enabled: false,
              band: focusHeight,
              opacity: focusOpacity,
              color: focusColor,
            ),
          ),
        ],
      ),
      _subLabel(theme, l10n.readerA11yFocusHeight),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderA11yStore.focusHeights)
            _choice(
              key: ValueKey('reader-a11y-height-${(option * 100).round()}'),
              label: '${(option * 100).round()}%',
              selected: (focusHeight - option).abs() < 0.02,
              onSelected: () => _setDoublePref(
                ReaderA11yStore.focusHeightKey,
                option,
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerA11yFocusOpacity),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderA11yStore.focusOpacities)
            _choice(
              key: ValueKey('reader-a11y-opacity-${(option * 100).round()}'),
              label: '${(option * 100).round()}%',
              selected: (focusOpacity - option).abs() < 0.02,
              onSelected: () => _setDoublePref(
                ReaderA11yStore.focusOpacityKey,
                option,
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerA11yFocusColor),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderA11yStore.maskColors)
            _choice(
              key: ValueKey('reader-a11y-color-$option'),
              label: _maskLabel(l10n, option),
              selected: focusColor == option,
              onSelected: () => _setStringPref(
                ReaderA11yStore.focusColorKey,
                option,
              ),
            ),
        ],
      ),
    ];

    final feedback = <Widget>[
      _section(theme, l10n.readerA11yFeedback),
      _subLabel(theme, l10n.readerA11yHaptic),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [
            ReaderA11yStore.hapticLight,
            ReaderA11yStore.hapticMedium,
            ReaderA11yStore.hapticStrong,
          ])
            _choice(
              key: ValueKey('reader-a11y-haptic-$option'),
              label: _hapticLabel(l10n, option),
              selected: haptic == option,
              onSelected: () => _setStringPref(
                ReaderA11yStore.hapticStrengthKey,
                option,
              ),
            ),
        ],
      ),
      const SizedBox(height: BestSpace.xs),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-haptic'),
        title: l10n.readerPageTurnHaptic,
        value: pageHaptic,
        onChanged: (value) => _togglePref(ReaderPrefKeys.pageTurnHaptic, value),
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-instant'),
        title: l10n.readerPageTurnImmediate,
        value: pageImmediate,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.pageTurnImmediate, value),
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-volume-keys'),
        title: l10n.readerVolumeKeys,
        value: volumeKeys,
        onChanged: (value) => _togglePref(ReaderPrefKeys.volumeKeys, value),
      ),
    ];

    final bubbles = <Widget>[
      _section(theme, l10n.readerA11yBubbles),
      _subLabel(theme, l10n.readerBubbleTextSize),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-a11y-bubble-small'),
            label: l10n.readerControlSmall,
            selected:
                (bubbleScale - ReaderPrefKeys.bubbleScaleSmall).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleTextScale,
              ReaderPrefKeys.bubbleScaleSmall,
            ),
          ),
          _choice(
            key: const ValueKey('reader-a11y-bubble-medium'),
            label: l10n.readerControlMedium,
            selected:
                (bubbleScale - ReaderPrefKeys.bubbleScaleMedium).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleTextScale,
              ReaderPrefKeys.bubbleScaleMedium,
            ),
          ),
          _choice(
            key: const ValueKey('reader-a11y-bubble-large'),
            label: l10n.readerControlLarge,
            selected:
                (bubbleScale - ReaderPrefKeys.bubbleScaleLarge).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleTextScale,
              ReaderPrefKeys.bubbleScaleLarge,
            ),
          ),
        ],
      ),
      _subLabel(theme, l10n.readerBubbleOpacity),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-a11y-bubble-opacity-low'),
            label: l10n.readerControlLow,
            selected:
                (bubbleOpacity - ReaderPrefKeys.bubbleOpacityLow).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleOpacity,
              ReaderPrefKeys.bubbleOpacityLow,
            ),
          ),
          _choice(
            key: const ValueKey('reader-a11y-bubble-opacity-medium'),
            label: l10n.readerControlMedium,
            selected:
                (bubbleOpacity - ReaderPrefKeys.bubbleOpacityMedium).abs() <
                0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleOpacity,
              ReaderPrefKeys.bubbleOpacityMedium,
            ),
          ),
          _choice(
            key: const ValueKey('reader-a11y-bubble-opacity-high'),
            label: l10n.readerA11yHigh,
            selected:
                (bubbleOpacity - ReaderPrefKeys.bubbleOpacityHigh).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleOpacity,
              ReaderPrefKeys.bubbleOpacityHigh,
            ),
          ),
        ],
      ),
    ];

    final aids = <Widget>[
      _section(theme, l10n.readerControlAids),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-keep-awake'),
        title: l10n.readerKeepAwake,
        value: settings.readerKeepAwake,
        onChanged: (value) {
          _controller.setReaderKeepAwake(value);
          _refresh();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-auto-advance'),
        title: l10n.readerAutoAdvance,
        value: settings.readerAutoAdvance,
        onChanged: (value) {
          ref.read(settingsProvider.notifier).setReaderAutoAdvance(value);
          _refresh();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-preload'),
        title: l10n.readerPreload,
        value: settings.readerPreload,
        onChanged: (value) {
          _controller.setReaderPreload(value);
          _refresh();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-data-saver'),
        title: l10n.readerDataSaver,
        value: dataSaver,
        onChanged: (value) => _togglePref(ReaderPrefKeys.dataSaver, value),
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-ocr-prefetch'),
        title: l10n.readerControlOcrPrefetch,
        value: ocrPrefetch,
        onChanged: (value) => _togglePref(ReaderPrefKeys.ocrPrefetch, value),
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-ocr'),
        title: l10n.readerControlOcr,
        value: settings.ocrTranslationEnabled,
        onChanged: (value) {
          _controller.setOcrTranslationEnabled(value);
          _refresh();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-smart-webtoon'),
        title: l10n.readerSmartWebtoon,
        value: smartWebtoon,
        onChanged: (value) =>
            _togglePref(ReaderExtrasStore.smartWebtoonKey, value),
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-crop'),
        title: l10n.readerCropEnable,
        value: cropEnabled,
        onChanged: (value) =>
            _togglePref(ReaderExtrasStore.cropEnabledKey, value),
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-auto-crop'),
        title: l10n.readerCropAuto,
        value: autoCrop,
        onChanged: (value) =>
            _togglePref(ReaderExtrasStore.autoCropKey, value),
      ),
      _switchTile(
        key: const ValueKey('reader-a11y-toggle-tap-zones'),
        title: l10n.readerTapZones,
        value: settings.readerTapZones,
        onChanged: (value) {
          _controller.setReaderTapZones(value);
          _refresh();
        },
      ),
      _subLabel(theme, l10n.readerTapZoneSize),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [
            ReaderTapZoneSize.small,
            ReaderTapZoneSize.medium,
            ReaderTapZoneSize.large,
          ])
            _choice(
              key: ValueKey('reader-a11y-tap-zone-${option.name}'),
              label: switch (option) {
                ReaderTapZoneSize.small => l10n.readerControlSmall,
                ReaderTapZoneSize.large => l10n.readerControlLarge,
                ReaderTapZoneSize.medium => l10n.readerControlMedium,
              },
              selected: settings.readerTapZoneSize == option,
              onSelected: () {
                _controller.setReaderTapZoneSize(option);
                _refresh();
              },
            ),
        ],
      ),
    ];

    final actions = <Widget>[
      _section(theme, l10n.readerA11yActions),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-a11y-copy'),
          icon: Icons.copy_rounded,
          label: l10n.readerA11yCopy,
          onPressed: () => unawaited(_copySummary()),
        ),
        _actionButton(
          key: const ValueKey('reader-a11y-reset'),
          icon: Icons.restart_alt_rounded,
          label: l10n.readerA11yReset,
          onPressed: () => unawaited(_reset()),
        ),
      ]),
    ];

    return SafeArea(
      key: const ValueKey('reader-a11y-sheet'),
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                BestSpace.xl,
                BestSpace.sm,
                BestSpace.sm,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.readerA11yTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          currentTitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('reader-a11y-close'),
                    tooltip: l10n.readerControlClose,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  BestSpace.xl,
                  BestSpace.xs,
                  BestSpace.xl,
                  BestSpace.xl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ...overview,
                    ...hud,
                    ...focus,
                    ...feedback,
                    ...bubbles,
                    ...aids,
                    ...actions,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.lg, bottom: BestSpace.sm),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _subLabel(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.xs, bottom: BestSpace.xs),
      child: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _stat(
    ThemeData theme, {
    Key? key,
    required String label,
    required String value,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.all(BestSpace.sm),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(BestRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _statGrid(List<Widget> cards) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = BestSpace.sm;
        final width = ((constraints.maxWidth - gap) / 2).clamp(120.0, 360.0);
        return Wrap(
          spacing: gap,
          runSpacing: BestSpace.xs,
          children: [
            for (final card in cards) SizedBox(width: width, child: card),
          ],
        );
      },
    );
  }

  Widget _actionButton({
    Key? key,
    IconData? icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16),
            const SizedBox(width: BestSpace.xs),
          ],
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Widget _buttonGrid(List<Widget> buttons) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = BestSpace.sm;
        final width = ((constraints.maxWidth - gap) / 2).clamp(120.0, 360.0);
        return Wrap(
          spacing: gap,
          runSpacing: BestSpace.xs,
          children: [
            for (final button in buttons) SizedBox(width: width, child: button),
          ],
        );
      },
    );
  }

  Widget _choice({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    return ChoiceChip(
      key: key,
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onSelected(),
    );
  }

  Widget _switchTile({
    required Key key,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile.adaptive(
      key: key,
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: onChanged,
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}
