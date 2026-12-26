import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// The numbers a reader actually looks at: how many days in a row, how much
/// this week, and the lifetime totals. Everything is local; there is no upload
/// and no comparison with anyone else.
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final stats = ref.watch(readingStatsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.statsTitle)),
      body: stats.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => EmptyState(
          icon: Icons.insights_outlined,
          title: l10n.statsEmptyTitle,
          body: '$error',
        ),
        data: (stats) {
          if (stats.pages == 0 && stats.minutes == 0) {
            return EmptyState(
              icon: Icons.insights_outlined,
              title: l10n.statsEmptyTitle,
              body: l10n.statsEmptyBody,
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              _StreakCard(stats: stats),
              const SizedBox(height: 14),
              _WeekCard(stats: stats),
              const SizedBox(height: 14),
              _ReadingHeatmapCard(stats: stats),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      icon: Icons.menu_book_outlined,
                      value: '${stats.pages}',
                      label: l10n.statsPagesLabel,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StatTile(
                      icon: Icons.timelapse_outlined,
                      value: '${stats.minutes}',
                      label: l10n.statsMinutesLabel,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      icon: Icons.done_all_outlined,
                      value: '${stats.completedUnits}',
                      label: l10n.statsFinishedLabel,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StatTile(
                      icon: Icons.collections_bookmark_outlined,
                      value: '${stats.works}',
                      label: l10n.statsWorks,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 28-day GitHub-style activity heatmap merged from Clean-Room Phase 7.
/// Tapping a cell selects it and shows that day's date and page count.
class _ReadingHeatmapCard extends StatefulWidget {
  const _ReadingHeatmapCard({required this.stats});
  final ReadingStats stats;

  @override
  State<_ReadingHeatmapCard> createState() => _ReadingHeatmapCardState();
}

class _ReadingHeatmapCardState extends State<_ReadingHeatmapCard> {
  int _selectedIndex = 27;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final dayFormat = DateFormat.yMMMd(locale);
    final stats = widget.stats;
    final peak = stats.weekPeak <= 0 ? 1 : stats.weekPeak;
    // Build a 28-day view using real recent local daily rows (never fake data).
    final Map<String, int> byDay = <String, int>{
      for (final DailyActivity d in stats.week) d.day: d.pages,
    };
    final now = DateTime.now();
    final days = List<({DateTime date, int pages})>.generate(28, (int i) {
      final dt = now.subtract(Duration(days: 27 - i));
      final key =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      return (date: dt, pages: byDay[key] ?? 0);
    });
    final selected = days[_selectedIndex];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.statsHeatmapTitle,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 2,
            runSpacing: 2,
            children: [
              for (int i = 0; i < days.length; i++)
                _HeatmapCell(
                  pages: days[i].pages,
                  peak: peak,
                  selected: i == _selectedIndex,
                  dateLabel: dayFormat.format(days[i].date),
                  pagesLabel: l10n.pages(days[i].pages),
                  onTap: () => setState(() => _selectedIndex = i),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              '${dayFormat.format(selected.date)} · '
              '${l10n.pages(selected.pages)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeatmapCell extends StatelessWidget {
  const _HeatmapCell({
    required this.pages,
    required this.peak,
    required this.selected,
    required this.dateLabel,
    required this.pagesLabel,
    required this.onTap,
  });

  final int pages;
  final int peak;
  final bool selected;
  final String dateLabel;
  final String pagesLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semanticsLabel = '$dateLabel, $pagesLabel';
    final fill = pages <= 0
        ? theme.colorScheme.surfaceContainerHighest
        : theme.colorScheme.primary.withValues(
            alpha: (0.25 + (pages / peak) * 0.75).clamp(0.25, 1.0),
          );
    final borderColor = selected
        ? theme.colorScheme.onSurface
        : pages > 0
        ? theme.colorScheme.primary.withValues(alpha: 0.45)
        : theme.colorScheme.outlineVariant.withValues(alpha: 0.5);

    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      child: Tooltip(
        message: semanticsLabel,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 32,
            height: 32,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: borderColor,
                    width: selected ? 2 : 0.7,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StreakCard extends StatelessWidget {
  const _StreakCard({required this.stats});

  final ReadingStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final active = stats.streakDays > 0;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            BestColors.jade.withValues(alpha: active ? 0.22 : 0.08),
            theme.colorScheme.surfaceContainerLow,
          ],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.statsStreakTitle.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: BestType.tracking(context, 1.4),
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.streakDays(stats.streakDays),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                    letterSpacing: BestType.tracking(context, -0.6),
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  active ? l10n.statsSubtitle : l10n.streakEmpty,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: BestColors.jade.withValues(alpha: active ? 0.9 : 0.25),
            ),
            child: Icon(
              Icons.local_fire_department_rounded,
              color: active
                  ? BestColors.ink
                  : theme.colorScheme.onSurfaceVariant,
              size: 30,
            ),
          ),
        ],
      ),
    );
  }
}

/// Seven bars, oldest first. Bars are scaled to the busiest day of the week so
/// a reader with three pages a day still sees shape instead of a flat line.
class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.stats});

  final ReadingStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final format = DateFormat.E(locale);
    final todayKey = ReadingStats.dayKey(DateTime.now());

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        color: theme.colorScheme.surfaceContainerLow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.statsWeek,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            l10n.statsWeekSummary(stats.weekPages, stats.weekMinutes),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 104,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final day in stats.week)
                  Expanded(
                    child: _DayBar(
                      day: day,
                      peak: stats.weekPeak,
                      isToday: day.day == todayKey,
                      label: _weekday(format, day.day),
                      pagesLabel: l10n.statsPagesLabel,
                      minutesLabel: l10n.statsMinutesLabel,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _weekday(DateFormat format, String day) {
    final date = DateTime.tryParse(day);
    return date == null ? '' : format.format(date);
  }
}

class _DayBar extends StatelessWidget {
  const _DayBar({
    required this.day,
    required this.peak,
    required this.isToday,
    required this.label,
    required this.pagesLabel,
    required this.minutesLabel,
  });

  final DailyActivity day;
  final int peak;
  final bool isToday;
  final String label;
  final String pagesLabel;
  final String minutesLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final load = day.pages + day.minutes;
    final fraction = (load / peak).clamp(0.0, 1.0);

    return Semantics(
      label: '${day.pages} $pagesLabel, ${day.minutes} $minutesLabel',
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                width: 16,
                height: load == 0 ? 4 : 8 + fraction * 60,
                decoration: BoxDecoration(
                  color: load == 0
                      ? theme.colorScheme.outlineVariant
                      : (isToday
                            ? BestColors.jade
                            : BestColors.jade.withValues(alpha: 0.55)),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 10.5,
              color: isToday
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurfaceVariant,
              fontWeight: isToday ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        color: theme.colorScheme.surfaceContainerLow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: BestColors.jade),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // Live numbers use the mono face so digits never reflow while the
            // value changes. Ported from Yokai's metric readout.
            style: theme.textTheme.titleLarge?.copyWith(
              fontFamily: BestFontFamily.mono,
              fontWeight: FontWeight.w900,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 2,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
