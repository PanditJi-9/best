import 'package:flutter/material.dart';

import 'bidi.dart';
import 'cover.dart';
import 'focus_ring.dart';
import 'press_scale.dart';
import 'progress_rule.dart';
import 'rating.dart';
import 'tokens.dart';

/// The shape of a work, at the two densities the app actually uses.
///
/// Home, Library, Search and Downloads all show the same object — a work you
/// can open — so they show it with the same card. The poster density is for a
/// rail or a grid; the row density is for a list that carries an action.
enum WorkCardDensity { poster, row }

/// One card language for every surface.
///
/// It takes already-localised strings, so the package never needs to know
/// which language the app is in. `progress` is 0..1 and hides the rule when it
/// is zero: an untouched work is not "0% read".
class WorkCard extends StatelessWidget {
  const WorkCard({
    super.key,
    required this.title,
    this.subtitle,
    this.coverUrl,
    this.coverHeaders,
    this.badge,
    this.rating,
    this.progress = 0,
    this.progressLabel,
    this.density = WorkCardDensity.poster,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.maxTitleLines = 2,
    this.footnote,
    this.selected = false,
    this.heroTag,
    this.dimmed = false,
    this.statusDotColor,
  });

  final String title;
  final String? subtitle;
  final String? coverUrl;
  final Map<String, String>? coverHeaders;

  /// A short label printed on the cover: the kind of work, or "New".
  final String? badge;

  /// The source's own score, when it publishes one.
  final double? rating;

  /// A quieter third line under the subtitle, e.g. "MangaDex · EN".
  final String? footnote;

  /// Selection mode: a stronger border and a check mark, no second card shape.
  final bool selected;

  final double progress;

  /// The one-line state under a row card, e.g. "Page 4 of 10".
  final String? progressLabel;

  final WorkCardDensity density;

  /// Replaces the chevron on a row card. The row stays one target: a caller
  /// that needs two buttons wraps them in a [Row] with 48 dp targets.
  final Widget? trailing;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;
  final int maxTitleLines;

  /// Optional [Hero] tag forwarded to [BestCover].
  final String? heroTag;

  /// Applies subtle `0.65` opacity for read/completed items.
  final bool dimmed;

  /// Optional `6 px` status dot rendered beside the title.
  final Color? statusDotColor;

  @override
  Widget build(BuildContext context) {
    final child = density == WorkCardDensity.poster
        ? _Poster(
            title: title,
            subtitle: subtitle,
            coverUrl: coverUrl,
            coverHeaders: coverHeaders,
            badge: badge,
            rating: rating,
            footnote: footnote,
            selected: selected,
            progress: progress,
            maxTitleLines: maxTitleLines,
            heroTag: heroTag,
            statusDotColor: statusDotColor,
            onTap: onTap,
            onLongPress: onLongPress,
          )
        : _Row(
            title: title,
            subtitle: subtitle,
            coverUrl: coverUrl,
            coverHeaders: coverHeaders,
            badge: badge,
            footnote: footnote,
            selected: selected,
            progress: progress,
            progressLabel: progressLabel,
            trailing: trailing,
            maxTitleLines: maxTitleLines,
            heroTag: heroTag,
            statusDotColor: statusDotColor,
            onTap: onTap,
            onLongPress: onLongPress,
          );
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      child: BestFocusRing(
        borderRadius: BorderRadius.circular(BestRadius.md),
        child: dimmed ? Opacity(opacity: 0.65, child: child) : child,
      ),
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({
    required this.title,
    required this.subtitle,
    required this.coverUrl,
    this.coverHeaders,
    required this.badge,
    required this.rating,
    required this.footnote,
    required this.selected,
    required this.progress,
    required this.maxTitleLines,
    this.heroTag,
    this.statusDotColor,
    required this.onTap,
    required this.onLongPress,
  });

  final String title;
  final String? subtitle;
  final String? coverUrl;
  final Map<String, String>? coverHeaders;
  final String? badge;
  final double? rating;
  final String? footnote;
  final bool selected;
  final double progress;
  final int maxTitleLines;
  final String? heroTag;
  final Color? statusDotColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isAmoled = isDark && theme.colorScheme.surface == BestColors.amoled;
    return BestTapScale(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(BestRadius.md),
      child: Column(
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
                    borderRadius: BorderRadius.circular(BestRadius.md),
                    border: Border.all(
                      color: selected
                          ? theme.colorScheme.primary
                          : (isAmoled
                                ? BestColors.amoledRim
                                : theme.colorScheme.outlineVariant),
                      width: selected ? 2 : (isAmoled ? 0.7 : 1),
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
                if (isDark && !selected)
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
                if (rating != null || progress > 0)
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
                if (selected)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.22,
                        ),
                        borderRadius: BorderRadius.circular(BestRadius.md),
                      ),
                      child: Center(
                        child: Icon(
                          Icons.check_circle_rounded,
                          size: 30,
                          color: theme.colorScheme.onPrimary,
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
                      alignment: AlignmentDirectional.topStart,
                      child: CoverBadge(label: badge!),
                    ),
                  ),
                if (rating != null)
                  PositionedDirectional(
                    bottom: BestSpace.sm,
                    start: BestSpace.sm,
                    child: RatingBadge(score: rating!, compact: true),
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
                        track: Colors.black.withValues(alpha: 0.45),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: BestSpace.sm),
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
                    maxLines: maxTitleLines,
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
          if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textDirection: autoTextDirection(
                subtitle!,
                Directionality.of(context),
              ),
              style: BestType.meta(context),
            ),
          ],
          if (footnote != null && footnote!.trim().isNotEmpty) ...[
            const SizedBox(height: 1),
            Text(
              footnote!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textDirection: autoTextDirection(
                footnote!,
                Directionality.of(context),
              ),
              style: BestType.meta(context).copyWith(
                fontSize: 10.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    required this.subtitle,
    required this.coverUrl,
    this.coverHeaders,
    required this.badge,
    required this.footnote,
    required this.selected,
    required this.progress,
    required this.progressLabel,
    required this.trailing,
    required this.maxTitleLines,
    this.heroTag,
    this.statusDotColor,
    required this.onTap,
    required this.onLongPress,
  });

  final String title;
  final String? subtitle;
  final String? coverUrl;
  final Map<String, String>? coverHeaders;
  final String? badge;
  final String? footnote;
  final bool selected;
  final double progress;
  final String? progressLabel;
  final Widget? trailing;
  final int maxTitleLines;
  final String? heroTag;
  final Color? statusDotColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isAmoled = isDark && theme.colorScheme.surface == BestColors.amoled;
    return Material(
      color: selected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35)
          : theme.colorScheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BestRadius.md),
        side: BorderSide(
          color: selected
              ? theme.colorScheme.primary
              : (isAmoled
                    ? BestColors.amoledRim
                    : theme.colorScheme.outlineVariant),
          width: selected ? 1.8 : (isAmoled ? 0.7 : 1),
        ),
      ),
      child: Stack(
        children: [
          InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                BestSpace.md,
                BestSpace.md,
                trailing == null ? BestSpace.xs : BestSpace.xxs,
                BestSpace.md,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 52,
                    height: 76,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        BestCover(
                          title: title,
                          url: coverUrl,
                          headers: coverHeaders,
                          radius: BestRadius.sm,
                          heroTag: heroTag,
                        ),
                        if (badge != null && badge!.trim().isNotEmpty)
                          PositionedDirectional(
                            top: 3,
                            start: 3,
                            end: 3,
                            child: Align(
                              alignment: AlignmentDirectional.topStart,
                              child: CoverBadge(label: badge!, dense: true),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: BestSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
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
                                maxLines: maxTitleLines,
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
                        if (subtitle != null &&
                            subtitle!.trim().isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: autoTextDirection(
                              subtitle!,
                              Directionality.of(context),
                            ),
                            style: BestType.meta(context),
                          ),
                        ],
                        if (footnote != null &&
                            footnote!.trim().isNotEmpty) ...[
                          const SizedBox(height: 1),
                          Text(
                            footnote!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: autoTextDirection(
                              footnote!,
                              Directionality.of(context),
                            ),
                            style: BestType.meta(context).copyWith(
                              fontSize: 10.5,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (progress > 0) ...[
                          const SizedBox(height: BestSpace.sm),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                              BestRadius.pill,
                            ),
                            child: BestProgressRule(value: progress),
                          ),
                          if (progressLabel != null) ...[
                            const SizedBox(height: BestSpace.xs + 1),
                            Text(
                              progressLabel!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: BestType.meta(context)
                                  .copyWith(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: BestSpace.xxs),
                    trailing!,
                  ] else if (selected)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: BestSpace.xs,
                      ),
                      child: Icon(
                        Icons.check_circle_rounded,
                        size: 22,
                        color: theme.colorScheme.primary,
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: BestSpace.xs,
                      ),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (isDark && !selected)
            const PositionedDirectional(
              top: 0,
              start: 0,
              end: 0,
              height: 0.6,
              child: IgnorePointer(
                child: ColoredBox(color: BestColors.specularRim),
              ),
            ),
        ],
      ),
    );
  }
}

/// A small printed label over a cover. One shape for "Manhwa", "New" and the
/// guide's own badge.
class CoverBadge extends StatelessWidget {
  const CoverBadge({super.key, required this.label, this.dense = false});

  final String label;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.primary,
        borderRadius: BorderRadius.circular(BestRadius.xs),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: dense ? 4 : 7,
          vertical: dense ? 1.5 : 3,
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onPrimary,
            fontWeight: FontWeight.w700,
            fontSize: dense ? 9 : 10.5,
            height: 1.1,
            letterSpacing: 0,
          ),
        ),
      ),
    );
  }
}
