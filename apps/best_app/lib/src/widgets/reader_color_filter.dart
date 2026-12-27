import 'dart:async';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import '../reader/filter_profiles.dart';

/// Reader colour filter modes, ported from Yokai / Komikku's ColorFilterPage.
///
/// These filters apply as a [ColorFiltered] or [BackdropFilter] overlay on top
/// of the manga page content to protect the reader's eyes and enhance the
/// reading experience.
enum ReaderColorFilterMode {
  /// No filter applied.
  none,

  /// Convert pages to greyscale — classic manga look on coloured scans.
  greyscale,

  /// Invert all colours — a quick night mode for white-background pages.
  invert,

  /// Custom RGBA colour overlay for warm tints that reduce blue light.
  custom,

  /// Warm archival sepia overlay.
  sepia,

  /// Deep AMOLED dimmed reading tint.
  amoledNight,

  /// Circadian dim-red night overlay.
  dimRed,

  /// High-contrast monochrome E-Ink presentation.
  eInk,
}

/// Settings for the reader colour filter system.
class ReaderColorFilter {
  const ReaderColorFilter({
    this.mode = ReaderColorFilterMode.none,
    this.customColor = const Color(0x33FF8800),
    this.customBrightnessOffset = 0,
    this.tintIntensity = 0.35,
    this.contrast = 1.0,
    this.warmth = 0.0,
  });

  final ReaderColorFilterMode mode;

  /// The tint colour when [mode] is [ReaderColorFilterMode.custom].
  /// Default is a warm amber at ~20% opacity.
  final Color customColor;

  /// Brightness offset from -75 to 100. Negative values overlay a dimming
  /// scrim for reading in the dark; 0 is system brightness.
  final int customBrightnessOffset;

  /// Strength of optical tint modes (0.10–0.85).
  final double tintIntensity;

  /// Per-filter contrast multiplier (0.6–1.6); 1.0 is neutral.
  final double contrast;

  /// Per-filter warmth shift (-1 cold .. 1 warm); 0.0 is neutral.
  final double warmth;

  ReaderColorFilter copyWith({
    ReaderColorFilterMode? mode,
    Color? customColor,
    int? customBrightnessOffset,
    double? tintIntensity,
    double? contrast,
    double? warmth,
  }) {
    return ReaderColorFilter(
      mode: mode ?? this.mode,
      customColor: customColor ?? this.customColor,
      customBrightnessOffset:
          customBrightnessOffset ?? this.customBrightnessOffset,
      tintIntensity: tintIntensity ?? this.tintIntensity,
      contrast: contrast ?? this.contrast,
      warmth: warmth ?? this.warmth,
    );
  }
}

/// Contrast + warmth matrix. Returns neutral values untouched so existing
/// filter behaviour (and its golden-like widget expectations) stays identical.
List<double> _toneMatrix(double contrast, double warmth) {
  final c = contrast.clamp(0.6, 1.6).toDouble();
  final shift = warmth.clamp(-1.0, 1.0) * 34.0;
  final t = 128.0 * (1.0 - c);
  return <double>[
    c, 0, 0, 0, t + shift, //
    0, c, 0, 0, t, //
    0, 0, c, 0, t - shift, //
    0, 0, 0, 1, 0, //
  ];
}

/// Wraps a child with the active reader colour filter.
///
/// When [filter.mode] is [ReaderColorFilterMode.none], the child is returned
/// unmodified. This is designed to wrap each page in the reader so the filter
/// applies per-page, not on the whole scaffold.
class ReaderColorFilterOverlay extends StatelessWidget {
  const ReaderColorFilterOverlay({
    super.key,
    required this.filter,
    required this.child,
  });

  final ReaderColorFilter filter;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget result = child;

    // Optical tone first, so the tint modes stay consistent on top of it.
    if ((filter.contrast - 1.0).abs() > 0.001 || filter.warmth.abs() > 0.001) {
      result = ColorFiltered(
        colorFilter: ColorFilter.matrix(
          _toneMatrix(filter.contrast, filter.warmth),
        ),
        child: result,
      );
    }

    // Apply brightness dimmer first (negative offset = dim).
    if (filter.customBrightnessOffset < 0) {
      final dimAlpha = (filter.customBrightnessOffset.abs() / 100.0).clamp(
        0.0,
        0.75,
      );
      result = Stack(
        children: [
          result,
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: dimAlpha),
              ),
            ),
          ),
        ],
      );
    }

    final double alpha = filter.tintIntensity.clamp(0.10, 0.85);
    // Apply the colour filter mode.
    return switch (filter.mode) {
      ReaderColorFilterMode.none => result,
      ReaderColorFilterMode.greyscale ||
      ReaderColorFilterMode.eInk => ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.2126, 0.7152, 0.0722, 0, 0, //
          0.2126, 0.7152, 0.0722, 0, 0, //
          0.2126, 0.7152, 0.0722, 0, 0, //
          0, 0, 0, 1, 0, //
        ]),
        child: result,
      ),
      ReaderColorFilterMode.invert => ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          -1, 0, 0, 0, 255, //
          0, -1, 0, 0, 255, //
          0, 0, -1, 0, 255, //
          0, 0, 0, 1, 0, //
        ]),
        child: result,
      ),
      ReaderColorFilterMode.custom => Stack(
        children: [
          result,
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: filter.customColor.withValues(alpha: alpha * 0.48),
              ),
            ),
          ),
        ],
      ),
      ReaderColorFilterMode.sepia => Stack(
        children: [
          result,
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: const Color(0xFF8D6E63).withValues(alpha: alpha * 0.48),
              ),
            ),
          ),
        ],
      ),
      ReaderColorFilterMode.amoledNight => Stack(
        children: [
          result,
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: alpha * 0.62),
              ),
            ),
          ),
        ],
      ),
      ReaderColorFilterMode.dimRed => Stack(
        children: [
          result,
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: const Color(0xFF6A1B1A).withValues(alpha: alpha * 0.55),
              ),
            ),
          ),
        ],
      ),
    };
  }
}

/// Bottom sheet for configuring reader colour filters.
///
/// Provides quick toggles for greyscale, invert, warm-light and brightness
/// dimming. Ported from Yokai / Komikku's ColorFilterPage concept.
class ReaderColorFilterSheet extends ConsumerStatefulWidget {
  const ReaderColorFilterSheet({
    super.key,
    required this.filter,
    required this.onChanged,
  });

  final ReaderColorFilter filter;
  final ValueChanged<ReaderColorFilter> onChanged;

  @override
  ConsumerState<ReaderColorFilterSheet> createState() =>
      _ReaderColorFilterSheetState();
}

class _ReaderColorFilterSheetState
    extends ConsumerState<ReaderColorFilterSheet> {
  late ReaderColorFilter _filter;
  Map<String, ReaderFilterProfile> _profiles = const {};
  double _splitFraction = 0.5;

  @override
  void initState() {
    super.initState();
    _profiles = ReaderFilterProfiles.load(ref.read(preferencesProvider));
    final stored = _profiles[widget.filter.mode.name];
    _filter = stored == null
        ? widget.filter
        : widget.filter.copyWith(
            tintIntensity: stored.intensity.clamp(0.10, 0.85).toDouble(),
            contrast: stored.contrast.clamp(0.6, 1.6).toDouble(),
            warmth: stored.warmth.clamp(-1.0, 1.0).toDouble(),
            customBrightnessOffset: stored.brightness,
          );
  }

  void _persist(ReaderColorFilter filter) {
    final profile = ReaderFilterProfile(
      intensity: filter.tintIntensity,
      contrast: filter.contrast,
      warmth: filter.warmth,
      brightness: filter.customBrightnessOffset,
    );
    _profiles = <String, ReaderFilterProfile>{
      ..._profiles,
      filter.mode.name: profile,
    };
    unawaited(
      ReaderFilterProfiles.save(
        ref.read(preferencesProvider),
        filter.mode.name,
        profile,
      ),
    );
  }

  void _update(ReaderColorFilter next) {
    setState(() => _filter = next);
    _persist(next);
    widget.onChanged(next);
  }

  void _selectMode(ReaderColorFilterMode mode) {
    if (_filter.mode == mode) return;
    _persist(_filter);
    final stored = _profiles[mode.name];
    final next = _filter.copyWith(
      mode: mode,
      tintIntensity: stored?.intensity.clamp(0.10, 0.85).toDouble() ??
          _filter.tintIntensity,
      contrast: stored?.contrast.clamp(0.6, 1.6).toDouble() ??
          _filter.contrast,
      warmth: stored?.warmth.clamp(-1.0, 1.0).toDouble() ?? _filter.warmth,
      customBrightnessOffset:
          stored?.brightness ?? _filter.customBrightnessOffset,
    );
    setState(() => _filter = next);
    _persist(next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          BestSpace.xl,
          BestSpace.lg,
          BestSpace.xl,
          BestSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Title
            Text(
              l10n.readerColorFilter,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontFamily: BestFontFamily.heading,
              ),
            ),
            const SizedBox(height: BestSpace.md),

            // Live draggable Before/After optical comfort split preview.
            ClipRRect(
              borderRadius: BorderRadius.circular(BestRadius.md),
              child: SizedBox(
                height: 76,
                width: double.infinity,
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints box) {
                    final bool isAr =
                        Localizations.localeOf(context).languageCode == 'ar';
                    final Widget mockPage = DecoratedBox(
                      decoration: const BoxDecoration(color: Color(0xFFEEE8DC)),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.black26),
                          ),
                          child: Text(
                            isAr
                                ? 'معاينة حيّة للراحة البصرية'
                                : 'Live optical preview',
                            style: const TextStyle(
                              color: Color(0xFF1A1714),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    );
                    return GestureDetector(
                      onHorizontalDragUpdate: (DragUpdateDetails d) {
                        setState(() {
                          _splitFraction = (d.localPosition.dx / box.maxWidth)
                              .clamp(0.10, 0.90);
                        });
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          mockPage,
                          ClipRect(
                            clipper: _FilterSplitClipper(_splitFraction),
                            child: ReaderColorFilterOverlay(
                              filter: _filter,
                              child: mockPage,
                            ),
                          ),
                          Positioned(
                            left: box.maxWidth * _splitFraction - 1.5,
                            top: 0,
                            bottom: 0,
                            child: Container(width: 3, color: BestColors.amber),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: BestSpace.md),

            // Mode chips
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.sm,
              children: [
                _filterChip(
                  l10n.readerFilterNone,
                  Icons.filter_none_rounded,
                  ReaderColorFilterMode.none,
                ),
                _filterChip(
                  l10n.readerFilterWarm,
                  Icons.wb_sunny_rounded,
                  ReaderColorFilterMode.custom,
                ),
                _filterChip(
                  Localizations.localeOf(context).languageCode == 'ar'
                      ? 'سيبيا'
                      : 'Sepia',
                  Icons.auto_stories_outlined,
                  ReaderColorFilterMode.sepia,
                ),
                _filterChip(
                  'AMOLED',
                  Icons.nights_stay_outlined,
                  ReaderColorFilterMode.amoledNight,
                ),
                _filterChip(
                  Localizations.localeOf(context).languageCode == 'ar'
                      ? 'أحمر خافت'
                      : 'Dim Red',
                  Icons.bedtime_outlined,
                  ReaderColorFilterMode.dimRed,
                ),
                _filterChip(
                  l10n.readerFilterGreyscale,
                  Icons.gradient_rounded,
                  ReaderColorFilterMode.greyscale,
                ),
                _filterChip(
                  l10n.readerFilterInvert,
                  Icons.invert_colors_rounded,
                  ReaderColorFilterMode.invert,
                ),
              ],
            ),
            const SizedBox(height: BestSpace.sm),
            Text(
              l10n.readerFilterProfileHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: BestSpace.md),
            if (_filter.mode == ReaderColorFilterMode.custom ||
                _filter.mode == ReaderColorFilterMode.sepia ||
                _filter.mode == ReaderColorFilterMode.amoledNight ||
                _filter.mode == ReaderColorFilterMode.dimRed) ...[
              Text(
                '${l10n.readerFilterIntensity} · '
                '${(_filter.tintIntensity * 100).round()}%',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              Row(
                children: [
                  const Icon(Icons.opacity_rounded, size: 18),
                  Expanded(
                    child: Slider(
                      value: _filter.tintIntensity.clamp(0.10, 0.85),
                      min: 0.10,
                      max: 0.85,
                      onChanged: (double v) =>
                          _update(_filter.copyWith(tintIntensity: v)),
                    ),
                  ),
                ],
              ),
            ],
            Text(
              '${l10n.readerFilterContrast} · '
              '${_filter.contrast.toStringAsFixed(2)}×',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Row(
              children: [
                const Icon(Icons.contrast_rounded, size: 18),
                Expanded(
                  child: Slider(
                    key: const ValueKey('reader-filter-contrast'),
                    value: _filter.contrast.clamp(0.6, 1.6),
                    min: 0.6,
                    max: 1.6,
                    divisions: 20,
                    onChanged: (double v) =>
                        _update(_filter.copyWith(contrast: v)),
                  ),
                ),
              ],
            ),
            Text(
              l10n.readerFilterWarmth,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Row(
              children: [
                const Icon(Icons.wb_twilight_rounded, size: 18),
                Expanded(
                  child: Slider(
                    key: const ValueKey('reader-filter-warmth'),
                    value: _filter.warmth.clamp(-1.0, 1.0),
                    min: -1,
                    max: 1,
                    divisions: 20,
                    onChanged: (double v) =>
                        _update(_filter.copyWith(warmth: v)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: BestSpace.md),

            // Brightness slider
            Text(
              l10n.readerBrightness,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: BestSpace.sm),
            Row(
              children: [
                const Icon(Icons.brightness_low_rounded, size: 18),
                Expanded(
                  child: Slider(
                    value: _filter.customBrightnessOffset.toDouble(),
                    min: -75,
                    max: 0,
                    divisions: 75,
                    onChanged: (double v) => _update(
                      _filter.copyWith(customBrightnessOffset: v.round()),
                    ),
                  ),
                ),
                const Icon(Icons.brightness_high_rounded, size: 18),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(String label, IconData icon, ReaderColorFilterMode mode) {
    final selected = _filter.mode == mode;
    final scheme = Theme.of(context).colorScheme;
    return FilterChip(
      selected: selected,
      showCheckmark: false,
      avatar: Icon(icon, size: 16),
      label: Text(label),
      labelStyle: TextStyle(
        fontFamily: BestFontFamily.heading,
        fontSize: 12,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
      ),
      selectedColor: scheme.primary.withValues(alpha: 0.16),
      side: BorderSide(
        color: selected
            ? scheme.primary.withValues(alpha: BestAlpha.borderStrong)
            : scheme.outlineVariant,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BestRadius.pill),
      ),
      onSelected: (bool _) => _selectMode(mode),
    );
  }
}

class _FilterSplitClipper extends CustomClipper<Rect> {
  const _FilterSplitClipper(this.fraction);
  final double fraction;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(size.width * fraction, 0, size.width, size.height);

  @override
  bool shouldReclip(_FilterSplitClipper oldClipper) =>
      oldClipper.fraction != fraction;
}
