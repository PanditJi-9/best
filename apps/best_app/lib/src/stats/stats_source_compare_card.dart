import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../actions.dart';
import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import 'stats_analytics.dart';

/// M99: works that are stored under more than one source, compared by saved
/// progress. Local-only: it never searches other sources for a match.
class StatsSourceCompareCard extends ConsumerWidget {
  const StatsSourceCompareCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final groupsAsync = ref.watch(statsSourceComparisonProvider);
    final registry = ref.watch(sourceRegistryProvider);

    return Container(
      key: const ValueKey('stats-source-compare-card'),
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
                Icons.swap_horiz_rounded,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: BestSpace.sm),
              Expanded(
                child: Text(
                  l10n.statsSourcesCompareTitle,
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
            l10n.statsSourcesCompareNote,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 10.5,
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: BestSpace.sm),
          groupsAsync.when(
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
            data: (groups) {
              if (groups.isEmpty) {
                return Text(
                  l10n.statsSourcesCompareEmpty,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.45,
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final group in groups)
                    _SourceGroup(
                      key: ValueKey(
                        'stats-source-group-${group.leader.media.id}',
                      ),
                      group: group,
                      registry: registry,
                      onOpen: (entry) =>
                          openSeries(context, ref, entry.media),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SourceGroup extends StatelessWidget {
  const _SourceGroup({
    super.key,
    required this.group,
    required this.registry,
    required this.onOpen,
  });

  final SourceComparisonGroup group;
  final SourceRegistry registry;
  final void Function(SourceProgressEntry entry) onOpen;

  String _name(String sourceId) {
    final name = registry.byId(sourceId)?.name.trim() ?? '';
    return name.isEmpty ? sourceId : name;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: BestSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            group.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: BestSpace.xs),
          for (final entry in group.entries)
            _SourceEntryRow(
              key: ValueKey('stats-source-compare-${entry.media.id}'),
              entry: entry,
              group: group,
              name: _name(entry.sourceId),
              onOpen: () => onOpen(entry),
            ),
        ],
      ),
    );
  }
}

class _SourceEntryRow extends StatelessWidget {
  const _SourceEntryRow({
    super.key,
    required this.entry,
    required this.group,
    required this.name,
    required this.onOpen,
  });

  final SourceProgressEntry entry;
  final SourceComparisonGroup group;
  final String name;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final leader = entry.media.id == group.leader.media.id;
    final behind =
        group.hasGap &&
        (entry.completedUnits < group.leader.completedUnits ||
            entry.fraction + 0.0001 < group.leader.fraction);
    final percent = (entry.fraction * 100).round();
    return Container(
      margin: const EdgeInsets.only(bottom: BestSpace.xs),
      padding: const EdgeInsetsDirectional.fromSTEB(
        BestSpace.sm,
        BestSpace.sm,
        BestSpace.xs,
        BestSpace.sm,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(BestRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (group.hasGap && leader)
                const Padding(
                  padding: EdgeInsets.only(left: BestSpace.xs),
                  child: Icon(
                    Icons.arrow_circle_up_rounded,
                    size: 16,
                    color: BestColors.jade,
                  ),
                ),
              if (behind)
                Tooltip(
                  message: l10n.statsSourcesCompareAlert,
                  child: Semantics(
                    label: l10n.statsSourcesCompareAlert,
                    child: Padding(
                      padding: const EdgeInsets.only(left: BestSpace.xs),
                      child: Icon(
                        Icons.warning_amber_rounded,
                        size: 16,
                        color: BestColors.brass,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          BestProgressRule(
            value: entry.fraction,
            height: 5,
            colors: leader
                ? const [BestColors.jade, BestColors.jade]
                : null,
          ),
          const SizedBox(height: BestSpace.xs),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$percent% · ${entry.completedUnits}/'
                      '${entry.totalUnits} ${l10n.statsSourcesCompareProgress}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: BestFontFamily.mono,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (group.hasGap && leader)
                      Text(
                        l10n.statsSourcesCompareAhead,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: BestColors.jade,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: BestSpace.xs),
              TextButton(
                key: ValueKey('stats-source-compare-switch-${entry.media.id}'),
                onPressed: onOpen,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: BestSpace.sm,
                  ),
                ),
                child: Text(l10n.statsSourcesCompareSwitch),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
