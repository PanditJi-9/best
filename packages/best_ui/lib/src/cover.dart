import 'package:flutter/material.dart';

import 'bidi.dart';
import 'tokens.dart';

/// A cover that never shows a broken image icon.
///
/// While the artwork loads, the slot shows a quiet editorial folio fallback.
/// When the first frame arrives the image fades in. When a source has no cover,
/// or the network fails, the fallback displays the title cleanly over a
/// tasteful tonal surface harmonized with the active theme instead of a giant
/// single letter.
///
/// Pass optional [headers] (e.g. `Referer`, `User-Agent`) so hotlink-protected
/// manga/anime sources load reliably.
///
/// Decoding is capped to the size the slot is actually painted at, so a
/// 1200 px source never costs full-resolution memory inside a 120 px tile.
class BestCover extends StatelessWidget {
  const BestCover({
    super.key,
    required this.title,
    this.url,
    this.headers,
    this.radius = BestRadius.md,
    this.heroTag,
  });

  final String title;
  final String? url;

  /// Optional HTTP headers forwarded to [Image.network] (e.g. `Referer`).
  final Map<String, String>? headers;
  final double radius;

  /// Optional [Hero] tag wrapping the cover when non-null and non-empty.
  final String? heroTag;

  /// Never decode a cover wider than this, however large the slot is.
  static const int _maxDecodeWidth = 1080;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = _CoverFallback(title: title);
    final hasUrl = url != null && url!.isNotEmpty;

    Widget content;
    if (!hasUrl) {
      content = fallback;
    } else {
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
      final fade = BestMotionPolicy.of(context, BestMotion.slow);
      content = LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final width = constraints.maxWidth;
          final int? cacheWidth = width.isFinite && width > 0
              ? (width * dpr).round().clamp(64, _maxDecodeWidth).toInt()
              : null;
          return Image.network(
            url!,
            headers: headers,
            fit: BoxFit.cover,
            cacheWidth: cacheWidth,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            frameBuilder:
                (
                  BuildContext context,
                  Widget child,
                  int? frame,
                  bool wasSynchronouslyLoaded,
                ) {
                  if (wasSynchronouslyLoaded) return child;
                  return AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: fade,
                    curve: BestMotion.curve,
                    child: child,
                  );
                },
            errorBuilder: (
              BuildContext context,
              Object error,
              StackTrace? stack,
            ) => const SizedBox.shrink(),
          );
        },
      );
    }

    final result = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: Stack(
          fit: StackFit.expand,
          children: [fallback, if (hasUrl) content],
        ),
      ),
    );

    if (heroTag != null && heroTag!.isNotEmpty) {
      return Hero(tag: heroTag!, child: result);
    }
    return result;
  }
}

/// Editorial typographic folio fallback displayed when a cover is missing or
/// still loading. Adapts cleanly to tiny list thumbnails and full posters.
class _CoverFallback extends StatelessWidget {
  const _CoverFallback({required this.title});

  final String title;

  // Quiet mineral/ink tints mixed softly onto the active theme surface.
  static const List<Color> _tints = <Color>[
    Color(0xFF3B82F6),
    Color(0xFF2DD4BF),
    Color(0xFF8B5CF6),
    Color(0xFFE8A45C),
    Color(0xFF64748B),
    Color(0xFFF25B4C),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final trimmed = title.trim();
    final index = (trimmed.hashCode & 0x7fffffff) % _tints.length;
    final tint = _tints[index];

    final topColor =
        Color.lerp(scheme.surfaceContainerHigh, tint, 0.22) ??
        scheme.surfaceContainerHigh;
    final bottomColor =
        Color.lerp(scheme.surfaceContainerLowest, tint, 0.08) ??
        scheme.surfaceContainerLowest;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[topColor, bottomColor],
        ),
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 120.0;
          final isTiny = width < 68;
          final pad = isTiny ? 5.0 : 10.0;
          final fontSize = isTiny ? 8.0 : (width * 0.102).clamp(10.0, 14.0);

          return Stack(
            fit: StackFit.expand,
            children: [
              // Subtle ambient corner sheen for depth without visual noise.
              PositionedDirectional(
                top: -width * 0.22,
                end: -width * 0.22,
                child: Container(
                  width: width * 0.72,
                  height: width * 0.72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: <Color>[
                        tint.withValues(alpha: 0.22),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
              // Subtle inset folio border.
              Padding(
                padding: EdgeInsets.all(isTiny ? 3 : 6),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(isTiny ? 4 : 7),
                    border: Border.all(
                      color: scheme.onSurface.withValues(alpha: 0.07),
                      width: 0.75,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.all(pad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: isTiny
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.spaceBetween,
                  children: [
                    if (!isTiny)
                      Row(
                        children: [
                          Icon(
                            Icons.auto_stories_rounded,
                            size: 13,
                            color: tint.withValues(alpha: 0.72),
                          ),
                          const Spacer(),
                          Container(
                            width: 14,
                            height: 2,
                            decoration: BoxDecoration(
                              color: tint.withValues(alpha: 0.62),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ],
                      )
                    else
                      Center(
                        child: Icon(
                          Icons.auto_stories_rounded,
                          size: 14,
                          color: tint.withValues(alpha: 0.58),
                        ),
                      ),
                    if (isTiny && trimmed.isNotEmpty) const SizedBox(height: 3),
                    if (trimmed.isNotEmpty)
                      Flexible(
                        child: Align(
                          alignment: isTiny
                              ? Alignment.center
                              : AlignmentDirectional.bottomStart,
                          child: Text(
                            trimmed,
                            maxLines: isTiny ? 2 : 3,
                            overflow: TextOverflow.ellipsis,
                            textAlign: isTiny
                                ? TextAlign.center
                                : TextAlign.start,
                            textDirection: autoTextDirection(
                              trimmed,
                              Directionality.of(context),
                            ),
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontFamily: BestFontFamily.heading,
                              fontSize: fontSize,
                              fontWeight: FontWeight.w700,
                              height: 1.24,
                              letterSpacing: 0,
                              color: scheme.onSurface.withValues(alpha: 0.88),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
