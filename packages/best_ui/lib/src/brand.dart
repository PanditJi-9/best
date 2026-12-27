import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'cover.dart';
import 'theme.dart';
import 'tokens.dart';

/// The Midad (مِداد) seal: a geometric calligraphy ink-nib rising from a
/// folded folio.
///
/// Inherits the active theme's `colorScheme.primary` (subtle tonal depth with
/// `colorScheme.secondary`) so the mark always belongs to the active palette
/// instead of imposing a hardcoded orange stamp. Drawn as vector geometry so
/// it stays razor-sharp at every size and costs the bundle nothing.
class BestMark extends StatelessWidget {
  const BestMark({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final secondaryStop =
        Color.lerp(scheme.primary, scheme.secondary, 0.35) ?? scheme.primary;
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[scheme.primary, secondaryStop],
          ),
          borderRadius: BorderRadius.circular(size * 0.28),
          border: Border.all(
            color: scheme.onPrimary.withValues(alpha: 0.22),
            width: 0.8,
          ),
        ),
        child: CustomPaint(
          painter: _MidadNibPainter(side: size, inkColor: scheme.onPrimary),
        ),
      ),
    );
  }
}

class _MidadNibPainter extends CustomPainter {
  const _MidadNibPainter({required this.side, required this.inkColor});

  final double side;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final strokeW = (size.shortestSide * 0.032).clamp(0.8, 1.6);

    // Subtle inset folio hairline frame.
    final inset = size.shortestSide * 0.11;
    final frame = RRect.fromRectAndRadius(
      Rect.fromLTRB(inset, inset, w - inset, h - inset),
      Radius.circular(size.shortestSide * 0.17),
    );
    canvas.drawRRect(
      frame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW * 0.75
        ..color = inkColor.withValues(alpha: 0.28),
    );

    // Open folio base curve (two subtle book wings).
    final folioPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = strokeW * 1.15
      ..color = inkColor.withValues(alpha: 0.82);

    final folio = Path()
      ..moveTo(w * 0.24, h * 0.70)
      ..quadraticBezierTo(w * 0.37, h * 0.63, w * 0.50, h * 0.71)
      ..quadraticBezierTo(w * 0.63, h * 0.63, w * 0.76, h * 0.70);
    canvas.drawPath(folio, folioPaint);

    // Bespoke calligraphy nib silhouette rising from the folio spine.
    final nib = Path()
      ..moveTo(w * 0.50, h * 0.21) // tip
      ..cubicTo(w * 0.60, h * 0.34, w * 0.69, h * 0.43, w * 0.64, h * 0.56)
      ..lineTo(w * 0.50, h * 0.66)
      ..lineTo(w * 0.36, h * 0.56)
      ..cubicTo(w * 0.31, h * 0.43, w * 0.40, h * 0.34, w * 0.50, h * 0.21)
      ..close();
    canvas.drawPath(nib, Paint()..color = inkColor);

    // Nib ink slit cut out softly to read as an authentic pen nib.
    final slitPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeW * 1.05
      ..color = inkColor.computeLuminance() > 0.5
          ? const Color(0x55000000)
          : const Color(0x55FFFFFF);
    canvas.drawLine(
      Offset(w * 0.50, h * 0.22),
      Offset(w * 0.50, h * 0.46),
      slitPaint,
    );
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.48),
      size.shortestSide * 0.042,
      Paint()
        ..color = inkColor.computeLuminance() > 0.5
            ? const Color(0x66000000)
            : const Color(0x66FFFFFF),
    );
  }

  @override
  bool shouldRepaint(covariant _MidadNibPainter oldDelegate) =>
      oldDelegate.side != side || oldDelegate.inkColor != inkColor;
}

/// Mark plus wordmark. The tagline is optional because the same lockup is used
/// on the home header and in the about card.
class BestWordmark extends StatelessWidget {
  const BestWordmark({
    super.key,
    this.markSize = 34,
    this.tagline,
    this.label = 'Best',
  });

  final double markSize;
  final String? tagline;

  /// Localized product name. Latin "Best" is the default so the package stays
  /// usable without the app's localizations.
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BestMark(size: markSize),
        const SizedBox(width: BestSpace.md),
        // The lockup sits in an `Expanded` on the home header, so it has to be
        // able to give up width: a long tagline or a large system text scale
        // would otherwise overflow the row instead of ellipsizing.
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  letterSpacing: Directionality.of(context) == TextDirection.rtl
                      ? 0
                      : -0.7,
                  height: 0.98,
                ),
              ),
              if (tagline != null) ...[
                const SizedBox(height: 4),
                Text(
                  tagline!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    letterSpacing: BestType.tracking(context, 0.5),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A cover used as atmosphere: blurred, dimmed and scrimmed so the title above
/// it stays readable. Respects [BestMotionPolicy.reduced] by skipping the GPU
/// blur filter, and wraps the artwork in a [RepaintBoundary] to minimize frame
/// cost during scrolling.
class BestBackdrop extends StatelessWidget {
  const BestBackdrop({
    super.key,
    required this.title,
    this.url,
    this.headers,
    this.blur = 20,
    this.opacity = 0.50,
    this.parallaxOffset = 0.0,
  });

  final String title;
  final String? url;
  final Map<String, String>? headers;
  final double blur;
  final double opacity;

  /// Vertical scroll offset applied as subtle parallax translation.
  final double parallaxOffset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduced = BestMotionPolicy.reduced(context);
    final effectiveBlur = reduced ? 0.0 : blur.clamp(0.0, 24.0);
    final effectiveParallax = reduced ? 0.0 : parallaxOffset;
    final cover = BestCover(
      title: title,
      url: url,
      headers: headers,
      radius: 0,
    );

    final artwork = effectiveBlur > 0
        ? ImageFiltered(
            imageFilter: ui.ImageFilter.blur(
              sigmaX: effectiveBlur,
              sigmaY: effectiveBlur,
            ),
            child: cover,
          )
        : cover;

    return RepaintBoundary(
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: reduced ? opacity * 0.55 : opacity,
              child: effectiveParallax != 0
                  ? Transform.translate(
                      offset: Offset(0, effectiveParallax),
                      child: artwork,
                    )
                  : artwork,
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    theme.colorScheme.surface.withValues(alpha: 0.18),
                    theme.colorScheme.surface.withValues(alpha: 0.72),
                    theme.colorScheme.surface,
                  ],
                  stops: const [0, 0.58, 1],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Three numbers on one card. HikariManga uses the same device on its profile
/// and series pages; it reads faster than three separate tiles.
class StatStrip extends StatelessWidget {
  const StatStrip({super.key, required this.stats});

  final List<StatItem> stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: BestSpace.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BestRadius.md),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          for (var index = 0; index < stats.length; index++) ...[
            if (index > 0)
              Container(
                width: 1,
                height: 30,
                color: theme.colorScheme.outlineVariant,
              ),
            Expanded(child: _Stat(item: stats[index])),
          ],
        ],
      ),
    );
  }
}

class StatItem {
  const StatItem({required this.value, required this.label});

  final String value;
  final String label;
}

class _Stat extends StatelessWidget {
  const _Stat({required this.item});

  final StatItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            item.value,
            maxLines: 1,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w900,
              letterSpacing: 0,
              fontFeatures: BestType.tabularFigures,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          item.label,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Lightweight deterministic paper grain overlay with zero asset files.
///
/// Draws subtle dot/fiber micro-texture at ~2.5% opacity inside an
/// [IgnorePointer] and [RepaintBoundary].
class BestPaperGrain extends StatelessWidget {
  const BestPaperGrain({super.key, this.opacity = 0.025, this.child});

  final double opacity;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final grainColor = (isDark ? Colors.white : Colors.black).withValues(
      alpha: opacity.clamp(0.0, 0.12),
    );
    final overlay = IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _PaperGrainPainter(color: grainColor),
          child: const SizedBox.expand(),
        ),
      ),
    );
    if (child == null) return overlay;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child!,
        Positioned.fill(child: overlay),
      ],
    );
  }
}

class _PaperGrainPainter extends CustomPainter {
  const _PaperGrainPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || color.a <= 0) return;
    final rng = math.Random(20261227);
    final dotPaint = Paint()..color = color;
    final fiberPaint = Paint()
      ..color = color
      ..strokeWidth = 0.6
      ..strokeCap = StrokeCap.round;

    final area = size.width * size.height;
    final dotCount = (area / 1800).round().clamp(120, 420);
    for (var i = 0; i < dotCount; i++) {
      final dx = rng.nextDouble() * size.width;
      final dy = rng.nextDouble() * size.height;
      final radius = 0.45 + rng.nextDouble() * 0.55;
      canvas.drawCircle(Offset(dx, dy), radius, dotPaint);
    }

    final fiberCount = (area / 14000).round().clamp(18, 60);
    for (var i = 0; i < fiberCount; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final len = 3.0 + rng.nextDouble() * 6.0;
      final angle = rng.nextDouble() * math.pi;
      canvas.drawLine(
        Offset(x, y),
        Offset(x + math.cos(angle) * len, y + math.sin(angle) * len),
        fiberPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PaperGrainPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Crisp micro-animation that pulses (`1.0 -> 1.18 -> 1.0`) when [active]
/// transitions from `false` to `true`. Instant when reduced motion is enabled.
class BestFavoritePulse extends StatefulWidget {
  const BestFavoritePulse({
    super.key,
    required this.active,
    required this.child,
    this.duration = const Duration(milliseconds: 280),
  });

  final bool active;
  final Widget child;
  final Duration duration;

  @override
  State<BestFavoritePulse> createState() => _BestFavoritePulseState();
}

class _BestFavoritePulseState extends State<BestFavoritePulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _scale = TweenSequence<double>(<TweenSequenceItem<double>>[
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: 1.0,
          end: 1.18,
        ).chain(CurveTween(curve: BestMotion.springCurve)),
        weight: 42,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: 1.18,
          end: 1.0,
        ).chain(CurveTween(curve: BestMotion.curve)),
        weight: 58,
      ),
    ]).animate(_controller);
  }

  @override
  void didUpdateWidget(covariant BestFavoritePulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.active && !oldWidget.active) {
      if (BestMotionPolicy.reduced(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(scale: _scale, child: widget.child);
  }
}

/// Live miniature preview card for any [BestThemePreset].
class BestThemePreviewCard extends StatelessWidget {
  const BestThemePreviewCard({
    super.key,
    required this.preset,
    this.brightness = Brightness.dark,
    this.label,
    this.selected = false,
    this.onTap,
  });

  final BestThemePreset preset;
  final Brightness brightness;
  final String? label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final preview = bestThemeForPreset(preset, brightness);
    final scheme = preview.colorScheme;
    final isDark = brightness == Brightness.dark;
    final isAmoled = isDark && scheme.surface == BestColors.amoled;
    final borderColor = selected
        ? scheme.primary
        : (isAmoled ? BestColors.amoledRim : scheme.outlineVariant);
    final borderWidth = selected ? 1.8 : (isAmoled ? 0.7 : 1.0);

    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(BestRadius.md),
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(BestRadius.md - 1),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Mini cover slot.
                      Container(
                        width: 28,
                        height: 40,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              scheme.primary.withValues(alpha: 0.85),
                              scheme.secondary.withValues(alpha: 0.65),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      // Mini text lines & accent pill.
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              height: 6,
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: scheme.onSurface.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Container(
                              height: 4.5,
                              width: 44,
                              decoration: BoxDecoration(
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: 0.55,
                                ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(height: 9),
                            Container(
                              height: 11,
                              width: 30,
                              decoration: BoxDecoration(
                                color: scheme.primary,
                                borderRadius: BorderRadius.circular(
                                  BestRadius.pill,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Mini bottom bar.
                Container(
                  height: 18,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    border: Border(
                      top: BorderSide(
                        color: isAmoled
                            ? BestColors.amoledRim
                            : scheme.outlineVariant.withValues(alpha: 0.6),
                        width: 0.6,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        width: 14,
                        height: 4,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Container(
                        width: 8,
                        height: 4,
                        decoration: BoxDecoration(
                          color: scheme.onSurfaceVariant.withValues(
                            alpha: 0.45,
                          ),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Container(
                        width: 8,
                        height: 4,
                        decoration: BoxDecoration(
                          color: scheme.onSurfaceVariant.withValues(
                            alpha: 0.45,
                          ),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (isDark && !selected)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 0.6,
                child: IgnorePointer(
                  child: ColoredBox(color: BestColors.specularRim),
                ),
              ),
          ],
        ),
      ),
    );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        card,
        if (label != null && label!.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              if (selected) ...[
                Icon(
                  Icons.check_circle_rounded,
                  size: 13,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Text(
                  label!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );

    if (onTap == null) return content;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BestRadius.md),
        child: content,
      ),
    );
  }
}
