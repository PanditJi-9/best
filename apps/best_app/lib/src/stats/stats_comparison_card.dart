import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import 'stats_analytics.dart';

/// M92: this month against the previous month, with honest deltas. A month in
/// progress is compared with the whole month before it, so the delta is a
/// trend, never a promise.
class PeriodComparisonCard extends ConsumerWidget {
  const PeriodComparisonCard({super.key, required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final activityAsync = ref.watch(statsActivityProvider);
    final downloadsAsync = ref.watch(downloadsProvider);
    final activity = activityAsync.value;
    final loading =
        (activityAsync.isLoading && activity == null) ||
        (downloadsAsync.isLoading && downloadsAsync.value == null);

    return Container(
      key: const ValueKey('stats-compare-card'),
      padding: const EdgeInsets.all(BestSpace.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.compare_arrows_rounded,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: BestSpace.sm),
              Expanded(
                child: Text(
                  l10n.statsCompareTitle,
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
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            _body(context, ref, l10n, theme, activity ?? const []),
        ],
      ),
    );
  }

  Widget _body(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    ThemeData theme,
    List<dynamic> rawActivity,
  ) {
    final activity = rawActivity.cast<dynamic>();
    final downloads = ref.watch(downloadsProvider).value ?? const [];
    final comparison = comparePeriods(
      activity: activity.cast(),
      downloads: downloads,
      now: now,
    );
    if (!comparison.hasHistory) {
      return Text(
        l10n.statsCompareEmpty,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.45,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ComparisonRow(
          label: l10n.statsComparePages,
          current: comparison.current.pages,
          previous: comparison.previous.pages,
          percent: comparison.pagePercent,
        ),
        _ComparisonRow(
          label: l10n.statsCompareMinutes,
          current: comparison.current.minutes,
          previous: comparison.previous.minutes,
          percent: comparison.minutePercent,
        ),
        _ComparisonRow(
          label: l10n.statsCompareUnits,
          current: comparison.current.units,
          previous: comparison.previous.units,
          percent: comparison.unitPercent,
        ),
        _ComparisonRow(
          label: l10n.statsCompareDownloads,
          current: comparison.current.downloads,
          previous: comparison.previous.downloads,
          percent: comparison.downloadPercent,
        ),
      ],
    );
  }
}

class _ComparisonRow extends StatelessWidget {
  const _ComparisonRow({
    required this.label,
    required this.current,
    required this.previous,
    required this.percent,
  });

  final String label;
  final int current;
  final int previous;
  final double? percent;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final delta = current - previous;
    final same = delta == 0;
    final deltaText = same
        ? l10n.statsCompareSame
        : percent == null
        ? '${delta > 0 ? '+' : '−'}${delta.abs()}'
        : '${delta > 0 ? '+' : '−'}${percent!.abs().round()}%';
    final deltaColor = same
        ? theme.colorScheme.outline
        : delta > 0
        ? BestColors.jade
        : theme.colorScheme.error;

    return Padding(
      padding: const EdgeInsets.only(bottom: BestSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${l10n.statsCompareCurrent}: $current · '
                  '${l10n.statsComparePrevious}: $previous',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: BestSpace.sm),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: deltaColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(BestRadius.pill),
              border: Border.all(color: deltaColor.withValues(alpha: 0.4)),
            ),
            child: Text(
              deltaText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: deltaColor,
                fontWeight: FontWeight.w800,
                fontFamily: BestFontFamily.mono,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
