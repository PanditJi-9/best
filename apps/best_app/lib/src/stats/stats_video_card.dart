import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import 'stats_analytics.dart';

/// M97: what the player actually stored for episodes. Watch minutes come from
/// saved episode positions, completed episodes from completed rows, and the
/// skip ratio is shown as untracked because the player does not record seeks.
class StatsVideoCard extends ConsumerWidget {
  const StatsVideoCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final videoAsync = ref.watch(statsVideoStatsProvider);

    return Container(
      key: const ValueKey('stats-video-card'),
      padding: const EdgeInsets.all(BestSpace.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: videoAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (error, _) => Text(
          '$error',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
        data: (video) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.smart_display_outlined,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: BestSpace.sm),
                Expanded(
                  child: Text(
                    l10n.statsVideoTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: BestSpace.sm),
            if (!video.hasData)
              Text(
                l10n.statsVideoEmpty,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: _VideoMetric(
                      key: const ValueKey('stats-video-minutes'),
                      label: l10n.statsVideoMinutes,
                      value: '${video.watchedMinutes}',
                    ),
                  ),
                  const SizedBox(width: BestSpace.sm),
                  Expanded(
                    child: _VideoMetric(
                      key: const ValueKey('stats-video-completed'),
                      label: l10n.statsVideoCompleted,
                      value: '${video.completedEpisodes}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: BestSpace.sm),
              Row(
                children: [
                  Expanded(
                    child: _VideoMetric(
                      key: const ValueKey('stats-video-started'),
                      label: l10n.statsVideoStarted,
                      value: '${video.startedEpisodes}',
                    ),
                  ),
                  const SizedBox(width: BestSpace.sm),
                  Expanded(
                    child: _VideoMetric(
                      key: const ValueKey('stats-video-speed'),
                      label: l10n.statsVideoAvgSpeed,
                      value: '${video.averageSpeed.toStringAsFixed(1)}×',
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: BestSpace.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.statsVideoSkipRatio,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: BestSpace.sm),
                Text(
                  video.skipRatio == null
                      ? l10n.statsVideoSkipUnknown
                      : '${(video.skipRatio! * 100).round()}%',
                  key: const ValueKey('stats-video-skip'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontFamily: BestFontFamily.mono,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: BestSpace.xs),
            Text(
              l10n.statsVideoNote,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 10.5,
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoMetric extends StatelessWidget {
  const _VideoMetric({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: BestSpace.md,
        vertical: BestSpace.sm,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(BestRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontFamily: BestFontFamily.mono,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 10.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
