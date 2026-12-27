import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import 'stats_goals.dart';

/// M91: one reading goal with a live progress bar and a gentle celebration
/// when the target is reached. The editor lives inline so it works in a narrow
/// card without a keyboard covering the screen.
class ReadingGoalCard extends ConsumerStatefulWidget {
  const ReadingGoalCard({super.key, required this.activity, required this.now});

  final List<DailyActivity> activity;
  final DateTime now;

  @override
  ConsumerState<ReadingGoalCard> createState() => _ReadingGoalCardState();
}

class _ReadingGoalCardState extends ConsumerState<ReadingGoalCard> {
  bool _editing = false;
  GoalPeriod _draftPeriod = GoalPeriod.daily;
  GoalMetric _draftMetric = GoalMetric.minutes;
  int _draftTarget = 30;

  void _beginEdit(ReadingGoal? current) {
    final goal = current ?? const ReadingGoal();
    setState(() {
      _editing = true;
      _draftPeriod = goal.period;
      _draftMetric = goal.metric;
      _draftTarget = goal.target;
    });
  }

  int get _step => _draftMetric == GoalMetric.minutes ? 5 : 1;

  void _bumpTarget(int delta) {
    final next = (_draftTarget + delta).clamp(1, 100000).toInt();
    setState(() => _draftTarget = next);
  }

  Future<void> _save() async {
    final goal = ReadingGoal(
      period: _draftPeriod,
      metric: _draftMetric,
      target: _draftTarget.clamp(1, 100000).toInt(),
    );
    await ref.read(readingGoalProvider.notifier).save(goal);
    if (!mounted) return;
    setState(() => _editing = false);
  }

  String _periodLabel(AppLocalizations l10n, GoalPeriod period) =>
      period == GoalPeriod.daily ? l10n.statsGoalDaily : l10n.statsGoalWeekly;

  String _metricLabel(AppLocalizations l10n, GoalMetric metric) =>
      metric == GoalMetric.minutes ? l10n.statsGoalMinutes : l10n.statsGoalPages;

  String _unitLabel(AppLocalizations l10n, GoalMetric metric) =>
      metric == GoalMetric.minutes
      ? l10n.statsGoalUnitMinutes
      : l10n.statsGoalUnitPages;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final goal = ref.watch(readingGoalProvider);
    final progress = goal == null
        ? null
        : evaluateGoal(goal, widget.activity, widget.now);
    final achieved = progress?.achieved ?? false;

    return Container(
      key: const ValueKey('stats-goal-card'),
      padding: const EdgeInsets.all(BestSpace.lg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(
          color: achieved
              ? BestColors.jade.withValues(alpha: 0.6)
              : theme.colorScheme.outlineVariant,
        ),
        color: theme.colorScheme.surfaceContainerLow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                achieved
                    ? Icons.emoji_events_rounded
                    : Icons.flag_outlined,
                size: 20,
                color: achieved ? BestColors.jade : theme.colorScheme.primary,
              ),
              const SizedBox(width: BestSpace.sm),
              Expanded(
                child: Text(
                  l10n.statsGoalsTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('stats-goal-edit'),
                onPressed: () => _beginEdit(goal),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: BestSpace.sm),
                ),
                child: Text(l10n.statsGoalEdit),
              ),
            ],
          ),
          if (goal == null || progress == null)
            Padding(
              padding: const EdgeInsets.only(top: BestSpace.xs),
              child: Text(
                l10n.statsGoalEmpty,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            )
          else ...[
            const SizedBox(height: BestSpace.xs),
            Text(
              '${_periodLabel(l10n, goal.period)} · '
              '${progress.target} ${_unitLabel(l10n, goal.metric)}',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: BestSpace.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${progress.current} ${l10n.statsGoalOf} '
                    '${progress.target} ${_unitLabel(l10n, goal.metric)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontFamily: BestFontFamily.mono,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: BestSpace.sm),
                Text(
                  '${(progress.fraction * 100).round()}%',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: achieved
                        ? BestColors.jade
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: BestSpace.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(BestRadius.pill),
              child: BestProgressRule(
                value: progress.fraction,
                height: 6,
                colors: achieved ? const [BestColors.jade, BestColors.jade] : null,
              ),
            ),
            const SizedBox(height: BestSpace.sm),
            if (achieved)
              Row(
                children: [
                  const Icon(
                    Icons.celebration_rounded,
                    size: 16,
                    color: BestColors.jade,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.statsGoalAchieved,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: BestColors.jade,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              )
            else
              Text(
                '${l10n.statsGoalRemaining}: ${progress.remaining} '
                '${_unitLabel(l10n, goal.metric)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
          if (_editing) ...[
            const SizedBox(height: BestSpace.md),
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            const SizedBox(height: BestSpace.md),
            Text(
              l10n.statsGoalTarget,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: BestSpace.xs),
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.xs,
              children: [
                for (final period in GoalPeriod.values)
                  ChoiceChip(
                    key: ValueKey('stats-goal-period-${period.name}'),
                    label: Text(_periodLabel(l10n, period)),
                    selected: _draftPeriod == period,
                    onSelected: (_) => setState(() => _draftPeriod = period),
                  ),
                for (final metric in GoalMetric.values)
                  ChoiceChip(
                    key: ValueKey('stats-goal-metric-${metric.name}'),
                    label: Text(_metricLabel(l10n, metric)),
                    selected: _draftMetric == metric,
                    onSelected: (_) => setState(() {
                      if (_draftMetric != metric) {
                        _draftMetric = metric;
                        _draftTarget = metric == GoalMetric.minutes
                            ? 30
                            : 20;
                      }
                    }),
                  ),
              ],
            ),
            const SizedBox(height: BestSpace.md),
            Row(
              children: [
                SizedBox(
                  width: 48,
                  height: 48,
                  child: IconButton(
                    key: const ValueKey('stats-goal-decrease'),
                    onPressed: () => _bumpTarget(-_step),
                    icon: const Icon(Icons.remove_rounded),
                    tooltip: l10n.statsGoalTarget,
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      '$_draftTarget ${_unitLabel(l10n, _draftMetric)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFamily: BestFontFamily.mono,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 48,
                  height: 48,
                  child: IconButton(
                    key: const ValueKey('stats-goal-increase'),
                    onPressed: () => _bumpTarget(_step),
                    icon: const Icon(Icons.add_rounded),
                    tooltip: l10n.statsGoalTarget,
                  ),
                ),
              ],
            ),
            const SizedBox(height: BestSpace.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => setState(() => _editing = false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    child: Text(l10n.cancel),
                  ),
                ),
                const SizedBox(width: BestSpace.sm),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('stats-goal-save'),
                    onPressed: _save,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    child: Text(l10n.statsGoalSave),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
