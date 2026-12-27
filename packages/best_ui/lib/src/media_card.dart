import 'package:flutter/material.dart';

import 'bidi.dart';
import 'cover.dart';
import 'press_scale.dart';
import 'progress_rule.dart';
import 'rating.dart';
import 'tokens.dart';
import 'work_card.dart' show CoverBadge;

/// The shelf card: a poster, a printed kind label, and a title in the app's UI
/// face (the same title style `WorkCard` uses, so a rail of `MediaCard`s and a
/// grid of `WorkCard`s read as one family). It takes already-localized strings
/// so the package never needs to know which language the app is in.
class MediaCard extends StatelessWidget {
  const MediaCard({
    super.key,
    required this.title,
    required this.subtitle,
    this.coverUrl,
    this.coverHeaders,
    this.badge,
    this.progress = 0,
    this.rank,
    this.rating,
    this.onTap,
    this.heroTag,
    this.dimmed = false,
    this.statusDotColor,
  });

  final String title;
  final String subtitle;
  final String? coverUrl;
  final Map<String, String>? coverHeaders;
  final String? badge;

  /// 0..1. A zero value hides the bar entirely; an empty work is not "0% read".
  final double progress;

  /// 1-based position in a ranked rail. Drawn as an outlined brass numeral so
  /// the artwork stays the loudest thing on the card.
  final int? rank;

  /// The source's own score, when it publishes one. Omitted for unrated works.
  final double? rating;
  final VoidCallback? onTap;

  /// Optional [Hero] tag forwarded to [BestCover].
  final String? heroTag;

  /// Applies subtle `0.65` opacity for read/completed items.
  final bool dimmed;

  /// Optional `6 px` status dot rendered beside the title.
  final Color? statusDotColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isAmoled = isDark && theme.colorScheme.surface == BestColors.amoled;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(
          aspectRatio: 2 / 3,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(BestRadius.md),
                  border: Border.all(
                    color: isAmoled
                        ? BestColors.amoledRim
                        : theme.colorScheme.outlineVariant,
                    width: isAmoled ? 0.7 : 1,
                  ),
                ),
                child: BestCover(
                  title: title,
                  url: coverUrl,
                  headers: coverHeaders,
                  radius: BestRadius.md,
                  heroTag: heroTag,
                ),
              ),
              if (isDark)
                const PositionedDirectional(
                  top: 0,
                  start: 0,
                  end: 0,
                  height: 0.6,
                  child: IgnorePointer(
                    child: ClipRRect(
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(BestRadius.md),
                      ),
                      child: ColoredBox(color: BestColors.specularRim),
                    ),
                  ),
                ),
              if (rating != null || rank != null)
                const PositionedDirectional(
                  start: 0,
                  end: 0,
                  bottom: 0,
                  height: 52,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.vertical(
                          bottom: Radius.circular(BestRadius.md),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: BestColors.scrimBottom,
                        ),
                      ),
                    ),
                  ),
                ),
              if (badge != null && badge!.trim().isNotEmpty)
                PositionedDirectional(
                  top: BestSpace.sm,
                  start: BestSpace.sm,
                  end: BestSpace.sm,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: CoverBadge(label: badge!),
                  ),
                ),
              if (rating != null)
                PositionedDirectional(
                  bottom: 6,
                  start: 6,
                  child: RatingBadge(score: rating!, compact: true),
                ),
              if (rank != null)
                PositionedDirectional(
                  bottom: -8,
                  end: 5,
                  child: Text(
                    '$rank',
                    style: TextStyle(
                      fontFamily: BestFonts.display,
                      fontSize: 48,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                      fontFeatures: BestType.tabularFigures,
                      foreground: Paint()
                        ..style = PaintingStyle.stroke
                        ..strokeWidth = 1.4
                        ..color = theme.colorScheme.secondary,
                      shadows: [
                        Shadow(
                          color: Colors.black.withValues(alpha: 0.55),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: BestSpace.sm + 2),
        // A caller can pin the card to a rail height; let the title take
        // the space that is left instead of overflowing the column by a
        // pixel or two at a narrow phone width.
        Flexible(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (statusDotColor != null) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: statusDotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textDirection: autoTextDirection(
                    title,
                    Directionality.of(context),
                  ),
                  style: BestType.cardTitle(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: autoTextDirection(
            subtitle,
            Directionality.of(context),
          ),
          style: BestType.meta(context),
        ),
        if (progress > 0) ...[
          const SizedBox(height: BestSpace.sm),
          BestProgressRule(value: progress, height: 3.5),
        ],
      ],
    );

    return Semantics(
      button: true,
      label: title,
      child: BestTapScale(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BestRadius.md),
        child: dimmed ? Opacity(opacity: 0.65, child: content) : content,
      ),
    );
  }
}
