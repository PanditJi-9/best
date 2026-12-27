import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'cover.dart';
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
  });

  final String title;
  final String? url;
  final Map<String, String>? headers;
  final double blur;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduced = BestMotionPolicy.reduced(context);
    final effectiveBlur = reduced ? 0.0 : blur.clamp(0.0, 24.0);
    final cover = BestCover(
      title: title,
      url: url,
      headers: headers,
      radius: 0,
    );

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: reduced ? opacity * 0.55 : opacity,
            child: effectiveBlur > 0
                ? ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: effectiveBlur,
                      sigmaY: effectiveBlur,
                    ),
                    child: cover,
                  )
                : cover,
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
