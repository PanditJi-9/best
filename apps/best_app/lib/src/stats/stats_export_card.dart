import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import 'reading_sessions.dart';
import 'stats_analytics.dart';
import 'stats_export.dart';
import 'stats_goals.dart';

/// M94: export the local numbers as JSON or CSV, or share a rendered summary
/// card. The preview is the exact widget captured for the image, so what the
/// share sheet sends is what the reader sees.
class StatsExportCard extends ConsumerStatefulWidget {
  const StatsExportCard({super.key, required this.now});

  final DateTime now;

  @override
  ConsumerState<StatsExportCard> createState() => _StatsExportCardState();
}

class _StatsExportCardState extends ConsumerState<StatsExportCard> {
  final GlobalKey _cardKey = GlobalKey();
  bool _busy = false;

  Rect? _shareOrigin() {
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      return box.localToGlobal(Offset.zero) & box.size;
    }
    return null;
  }

  Future<void> _run(Future<void> Function(AppLocalizations l10n) action) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      await action(l10n);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(l10n.statsExportDone)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(l10n.statsExportFailed)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<({
    ReadingStats stats,
    List<DailyActivity> activity,
    List<LibraryEntry> entries,
    List<DownloadTask> downloads,
    VideoStatsSnapshot video,
    ReadingGoal? goal,
    GoalProgress? goalProgress,
    PeriodComparison comparison,
    LibraryBreakdown breakdown,
    List<ReadingSession> sessions,
  })?> _snapshot() async {
    final stats = await ref.read(readingStatsProvider.future);
    if (!mounted) return null;
    final activity = await ref.read(statsActivityProvider.future);
    if (!mounted) return null;
    final entries = await ref.read(allLibraryProvider.future);
    if (!mounted) return null;
    final downloads = await ref.read(downloadsProvider.future);
    if (!mounted) return null;
    final video = await ref.read(statsVideoStatsProvider.future);
    if (!mounted) return null;
    final goal = ref.read(readingGoalProvider);
    final goalProgress = goal == null
        ? null
        : evaluateGoal(goal, activity, widget.now);
    final sessions = ref.read(readingSessionsProvider).sessions;
    return (
      stats: stats,
      activity: activity,
      entries: entries,
      downloads: downloads,
      video: video,
      goal: goal,
      goalProgress: goalProgress,
      comparison: comparePeriods(
        activity: activity,
        downloads: downloads,
        now: widget.now,
      ),
      breakdown: buildBreakdown(entries),
      sessions: sessions,
    );
  }

  Future<void> _exportJson(AppLocalizations l10n) async {
    final data = await _snapshot();
    if (data == null) return;
    final content = encodeStatsJson(
      stats: data.stats,
      breakdown: data.breakdown,
      goal: data.goal,
      goalProgress: data.goalProgress,
      comparison: data.comparison,
      video: data.video,
      sessions: data.sessions,
    );
    await shareStatsFile(
      fileName: 'best-stats-${widget.now.millisecondsSinceEpoch}.json',
      content: content,
      mimeType: 'application/json',
      title: l10n.statsExportShareTitle,
      origin: _shareOrigin(),
    );
  }

  Future<void> _exportCsv(AppLocalizations l10n) async {
    final data = await _snapshot();
    if (data == null) return;
    final content = encodeStatsCsv(
      stats: data.stats,
      breakdown: data.breakdown,
      goal: data.goal,
      goalProgress: data.goalProgress,
      comparison: data.comparison,
      video: data.video,
      sessions: data.sessions,
    );
    await shareStatsFile(
      fileName: 'best-stats-${widget.now.millisecondsSinceEpoch}.csv',
      content: content,
      mimeType: 'text/csv',
      title: l10n.statsExportShareTitle,
      origin: _shareOrigin(),
    );
  }

  Future<void> _shareImage(AppLocalizations l10n) async {
    final bytes = await captureBoundaryPng(_cardKey);
    if (bytes == null) throw StateError('Summary card is not painted yet');
    await shareStatsPng(
      bytes: bytes,
      fileName: 'best-stats-${widget.now.millisecondsSinceEpoch}.png',
      title: l10n.statsExportShareTitle,
      origin: _shareOrigin(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stats = ref.watch(readingStatsProvider).value;
    final activity = ref.watch(statsActivityProvider).value;
    final goal = ref.watch(readingGoalProvider);

    return Container(
      key: const ValueKey('stats-export-card'),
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
                Icons.ios_share_rounded,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: BestSpace.sm),
              Expanded(
                child: Text(
                  l10n.statsExportTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: BestSpace.xs),
          Text(
            l10n.statsExportBody,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
          const SizedBox(height: BestSpace.md),
          RepaintBoundary(
            key: _cardKey,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(BestSpace.lg),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(BestRadius.md),
                border: Border.all(color: theme.colorScheme.outlineVariant),
                gradient: LinearGradient(
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                  colors: [
                    BestColors.jade.withValues(alpha: 0.14),
                    theme.colorScheme.surface,
                  ],
                ),
              ),
              child: stats == null
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : _SummaryPreview(
                      stats: stats,
                      activity: activity ?? const <DailyActivity>[],
                      goal: goal,
                      now: widget.now,
                    ),
            ),
          ),
          const SizedBox(height: BestSpace.md),
          Wrap(
            spacing: BestSpace.sm,
            runSpacing: BestSpace.sm,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('stats-export-json'),
                onPressed: _busy ? null : () => _run(_exportJson),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.data_object_rounded, size: 18),
                label: Text(l10n.statsExportJson),
              ),
              OutlinedButton.icon(
                key: const ValueKey('stats-export-csv'),
                onPressed: _busy ? null : () => _run(_exportCsv),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.table_chart_outlined, size: 18),
                label: Text(l10n.statsExportCsv),
              ),
              FilledButton.icon(
                key: const ValueKey('stats-export-image'),
                onPressed: _busy ? null : () => _run(_shareImage),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.image_outlined, size: 18),
                label: Text(l10n.statsExportImage),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SummaryPreview extends StatelessWidget {
  const _SummaryPreview({
    required this.stats,
    required this.activity,
    required this.goal,
    required this.now,
  });

  final ReadingStats stats;
  final List<DailyActivity> activity;
  final ReadingGoal? goal;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final currentGoal = goal;
    final goalProgress = currentGoal == null
        ? null
        : evaluateGoal(currentGoal, activity, now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.statsExportCardTitle,
          style: theme.textTheme.labelSmall?.copyWith(
            letterSpacing: BestType.tracking(context, 1.2),
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          l10n.streakDays(stats.streakDays),
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w900,
            height: 1.05,
          ),
        ),
        const SizedBox(height: BestSpace.sm),
        Wrap(
          spacing: BestSpace.sm,
          runSpacing: 6,
          children: [
            _PreviewChip(value: '${stats.pages}', label: l10n.statsPagesLabel),
            _PreviewChip(
              value: '${stats.minutes}',
              label: l10n.statsMinutesLabel,
            ),
            _PreviewChip(
              value: '${stats.completedUnits}',
              label: l10n.statsFinishedLabel,
            ),
            _PreviewChip(value: '${stats.works}', label: l10n.statsWorks),
          ],
        ),
        if (goalProgress != null) ...[
          const SizedBox(height: BestSpace.sm),
          Text(
            '${l10n.statsGoalsTitle}: ${goalProgress.current}/'
            '${goalProgress.target} ${goalProgress.goal.metric == GoalMetric.minutes ? l10n.statsGoalUnitMinutes : l10n.statsGoalUnitPages}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: goalProgress.achieved
                  ? BestColors.jade
                  : theme.colorScheme.onSurface,
            ),
          ),
        ],
        const SizedBox(height: BestSpace.sm),
        Text(
          l10n.statsExportCardFooter,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 10.5,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _PreviewChip extends StatelessWidget {
  const _PreviewChip({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(BestRadius.pill),
      ),
      child: Text(
        '$value $label',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
          fontFamily: BestFontFamily.mono,
        ),
      ),
    );
  }
}
