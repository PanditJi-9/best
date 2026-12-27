import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../providers.dart';
import 'stats_analytics.dart';

/// M93: the shelf broken down by source, kind and category. Bars show each
/// group's share of works; the caption says how much of those works is done.
class StatsBreakdownCard extends ConsumerWidget {
  const StatsBreakdownCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final entriesAsync = ref.watch(allLibraryProvider);
    final entries = entriesAsync.value;
    final registry = ref.watch(sourceRegistryProvider);

    return Container(
      key: const ValueKey('stats-breakdown-card'),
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
                Icons.stacked_bar_chart_rounded,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: BestSpace.sm),
              Expanded(
                child: Text(
                  l10n.statsBreakdownTitle,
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
          if (entries == null && entriesAsync.isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            _content(context, l10n, theme, entries ?? const <LibraryEntry>[], registry),
        ],
      ),
    );
  }

  Widget _content(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    List<LibraryEntry> entries,
    SourceRegistry registry,
  ) {
    final breakdown = buildBreakdown(entries);
    if (breakdown.isEmpty) {
      return Text(
        l10n.statsBreakdownEmpty,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.45,
        ),
      );
    }
    String sourceName(String id) {
      final name = registry.byId(id)?.name.trim() ?? '';
      return name.isEmpty ? id : name;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _BreakdownSection(
          title: l10n.statsBreakdownSource,
          sectionKey: 'source',
          items: [
            for (final stat in breakdown.sources.take(5))
              _BreakdownItem(
                keyValue: stat.sourceId,
                label: sourceName(stat.sourceId),
                works: stat.works,
                units: stat.units,
                completedUnits: stat.completedUnits,
              ),
          ],
        ),
        const SizedBox(height: BestSpace.md),
        _BreakdownSection(
          title: l10n.statsBreakdownKind,
          sectionKey: 'kind',
          items: [
            for (final stat in breakdown.kinds.take(5))
              _BreakdownItem(
                keyValue: stat.kind.name,
                label: kindLabel(l10n, stat.kind),
                works: stat.works,
                units: stat.units,
                completedUnits: stat.completedUnits,
              ),
          ],
        ),
        const SizedBox(height: BestSpace.md),
        _BreakdownSection(
          title: l10n.statsBreakdownCategory,
          sectionKey: 'category',
          items: [
            for (var i = 0; i < breakdown.categories.length && i < 5; i++)
              _BreakdownItem(
                keyValue: '${i}_${breakdown.categories[i].tag}',
                label: breakdown.categories[i].tag.isEmpty
                    ? l10n.statsBreakdownUncategorized
                    : breakdown.categories[i].tag,
                works: breakdown.categories[i].works,
                units: breakdown.categories[i].units,
                completedUnits: breakdown.categories[i].completedUnits,
              ),
          ],
        ),
      ],
    );
  }
}

class _BreakdownItem {
  const _BreakdownItem({
    required this.keyValue,
    required this.label,
    required this.works,
    required this.units,
    required this.completedUnits,
  });

  final String keyValue;
  final String label;
  final int works;
  final int units;
  final int completedUnits;
}

class _BreakdownSection extends StatelessWidget {
  const _BreakdownSection({
    required this.title,
    required this.sectionKey,
    required this.items,
  });

  final String title;
  final String sectionKey;
  final List<_BreakdownItem> items;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    if (items.isEmpty) return const SizedBox.shrink();
    var peak = 1;
    for (final item in items) {
      if (item.works > peak) peak = item.works;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: BestSpace.sm),
        for (final item in items)
          Padding(
            key: ValueKey('stats-breakdown-$sectionKey-${item.keyValue}'),
            padding: const EdgeInsets.only(bottom: BestSpace.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: BestSpace.sm),
                    Text(
                      '${item.works} ${l10n.statsBreakdownWorks}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: BestFontFamily.mono,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                BestProgressRule(
                  value: item.works / peak,
                  height: 5,
                  colors: const [BestColors.jade, BestColors.jade],
                ),
                const SizedBox(height: 3),
                Text(
                  '${item.completedUnits}/${item.units} '
                  '${l10n.statsBreakdownCompleted}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
