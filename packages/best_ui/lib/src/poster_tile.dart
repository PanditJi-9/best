import 'package:flutter/material.dart';

import 'bidi.dart';
import 'cover.dart';
import 'press_scale.dart';
import 'progress_rule.dart';
import 'rating.dart';
import 'tokens.dart';

/// A catalogue poster: the smallest unit of the home grid.
///
/// Three of these fit a phone. The cover is the only loud element; the title is
/// one line and the genre strip is one muted line, so a row of nine works scans
/// as nine posters instead of nine paragraphs.
class PosterTile extends StatelessWidget {
  const PosterTile({
    super.key,
    required this.title,
    this.coverUrl,
    this.coverHeaders,
    this.badge,
    this.genres = const [],
    this.rating,
    this.progress = 0,
    this.onTap,
    this.onLongPress,
    this.inLibrary = false,
    this.showGenres = true,
    this.heroTag,
    this.dimmed = false,
    this.statusDotColor,
  });

  final String title;
  final String? coverUrl;
  final Map<String, String>? coverHeaders;
  final String? badge;
  final List<String> genres;

  /// The source's own score, when it publishes one.
  final double? rating;

  /// 0..1. Zero hides the bar: an untouched work is not "0% read".
  final double progress;
  final VoidCallback? onTap;

  /// Long-press is the shortcut to the shelf: no menu, no detour.
  final VoidCallback? onLongPress;

  /// A small tick when the work is already on the shelf.
  final bool inLibrary;
  final bool showGenres;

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
    final tileContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(
          aspectRatio: 2 / 3,
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(BestRadius.lg),
                  border: Border.all(
                    color: isAmoled
                        ? BestColors.amoledRim
                        : isDark
                        ? Colors.white.withValues(alpha: 0.10)
                        : theme.colorScheme.outlineVariant,
                    width: isAmoled ? 0.7 : 0.9,
                  ),
                  boxShadow: isDark
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.32),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : null,
                ),
                child: BestCover(
                  title: title,
                  url: coverUrl,
                  headers: coverHeaders,
                  radius: BestRadius.lg,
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
                  top: 6,
                  start: 6,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color.lerp(
                                theme.colorScheme.primary,
                                Colors.white,
                                0.10,
                              ) ??
                              theme.colorScheme.primary,
                          theme.colorScheme.primary,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(BestRadius.pill),
                      boxShadow: [
                        BoxShadow(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.42,
                          ),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7.5,
                        vertical: 3,
                      ),
                      child: Text(
                        badge!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 10,
                          height: 1.1,
                          letterSpacing: 0,
                          fontFeatures: BestType.tabularFigures,
                        ),
                      ),
                    ),
                  ),
                ),
              if (rating != null)
                PositionedDirectional(
                  bottom: 6,
                  start: 6,
                  child: RatingBadge(score: rating!, compact: true),
                ),
              if (inLibrary)
                PositionedDirectional(
                  top: 6,
                  end: 6,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface.withValues(alpha: 0.88),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.bookmark_added_rounded,
                      size: 14,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              if (progress > 0)
                PositionedDirectional(
                  start: 0,
                  end: 0,
                  bottom: 0,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(BestRadius.md),
                    ),
                    child: BestProgressRule(
                      value: progress,
                      height: 3.5,
                      track: Colors.black.withValues(alpha: 0.45),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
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
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w700,
                  height: 1.24,
                ),
              ),
            ),
          ],
        ),
        if (showGenres && genres.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            genres.take(3).join(' • '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textDirection: autoTextDirection(
              genres.first,
              Directionality.of(context),
            ),
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 10,
              height: 1.2,
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ],
    );

    return Semantics(
      button: true,
      label: title,
      child: BestTapScale(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(BestRadius.md),
        child: dimmed
            ? Opacity(opacity: 0.65, child: tileContent)
            : tileContent,
      ),
    );
  }
}
