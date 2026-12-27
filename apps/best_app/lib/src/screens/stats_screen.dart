import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import '../stats/stats_analytics.dart';
import '../stats/stats_attention_card.dart';
import '../stats/stats_breakdown_card.dart';
import '../stats/stats_comparison_card.dart';
import '../stats/stats_export_card.dart';
import '../stats/stats_goals_card.dart';
import '../stats/stats_health_report.dart';
import '../stats/stats_sessions_card.dart';
import '../stats/stats_source_compare_card.dart';
import '../stats/stats_video_card.dart';

/// The local activity log for the heatmap's 28-day window.
///
/// [readingStatsProvider] only carries the last seven days for the week chart;
/// the heatmap needs the full month so older days are not drawn as empty.
final _recentActivityProvider = FutureProvider<List<DailyActivity>>((
  ref,
) async {
  ref.watch(libraryChangesProvider);
  return ref.watch(repositoryProvider).activity(days: 28);
});

/// The numbers a reader actually looks at: how many days in a row, how much
/// this week, and the lifetime totals. Everything is local; there is no upload
/// and no comparison with anyone else.
class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key, this.now});

  /// Injected clock for tests; production uses [DateTime.now].
  final DateTime Function()? now;

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen>
    with WidgetsBindingObserver {
  Timer? _dayTicker;
  DateTime? _shownDay;

  DateTime _clock() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _shownDay = _clock();
    _scheduleDayTick();
  }

  @override
  void dispose() {
    _dayTicker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDay();
  }

  void _scheduleDayTick() {
    _dayTicker?.cancel();
    final now = _clock();
    final nextDay = DateTime(now.year, now.month, now.day + 1);
    var delay = nextDay.difference(now);
    if (delay <= Duration.zero) delay = const Duration(seconds: 1);
    _dayTicker = Timer(delay, _refreshDay);
  }

  void _refreshDay() {
    if (!mounted) return;
    final now = _clock();
    final shown = _shownDay;
    final changed =
        shown == null ||
        shown.year != now.year ||
        shown.month != now.month ||
        shown.day != now.day;
    if (changed) {
      setState(() => _shownDay = now);
      ref.invalidate(readingStatsProvider);
      ref.invalidate(_recentActivityProvider);
    }
    _scheduleDayTick();
  }

  Future<void> _refresh() async {
    ref.invalidate(readingStatsProvider);
    ref.invalidate(_recentActivityProvider);
    ref.invalidate(statsActivityProvider);
    ref.invalidate(statsVideoStatsProvider);
    ref.invalidate(statsAttentionProvider);
    ref.invalidate(statsSourceComparisonProvider);
    ref.invalidate(statsHealthReportProvider);
    try {
      await Future.wait([
        ref.read(readingStatsProvider.future),
        ref.read(_recentActivityProvider.future),
      ]);
    } catch (_) {
      // Rendered inline by the provider's error state.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final stats = ref.watch(readingStatsProvider);
    final activity = ref.watch(_recentActivityProvider);
    final now = _shownDay ?? _clock();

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
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                children: [
                  SizedBox(height: MediaQuery.sizeOf(context).height * 0.12),
                  EmptyState(
                    icon: Icons.insights_outlined,
                    title: l10n.statsEmptyTitle,
                    body: l10n.statsEmptyBody,
                  ),
                  const SizedBox(height: 20),
                  ReadingGoalCard(activity: const <DailyActivity>[], now: now),
                  const SizedBox(height: 14),
                  ReadingSessionsCard(now: _clock),
                ],
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                _ReadingRecapCard(
                  stats: stats,
                  now: now,
                  activity: activity.value,
                ),
                const SizedBox(height: 14),
                _StreakCard(stats: stats),
                const SizedBox(height: 14),
                _WeekCard(stats: stats, now: now),
                const SizedBox(height: 14),
                _ReadingHeatmapCard(
                  stats: stats,
                  now: now,
                  activity: activity.value,
                ),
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
                const SizedBox(height: 14),
                ReadingGoalCard(
                  activity: activity.value ?? stats.week,
                  now: now,
                ),
                const SizedBox(height: 14),
                PeriodComparisonCard(now: now),
                const SizedBox(height: 14),
                const StatsBreakdownCard(),
                const SizedBox(height: 14),
                StatsExportCard(now: now),
                const SizedBox(height: 14),
                ReadingSessionsCard(now: _clock),
                const SizedBox(height: 14),
                const StatsVideoCard(),
                const SizedBox(height: 14),
                const StatsAttentionCard(),
                const SizedBox(height: 14),
                const StatsSourceCompareCard(),
                const SizedBox(height: 14),
                const AppHealthReportCard(),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 28-day GitHub-style activity heatmap. Every day is a 48dp button with a
/// semantic label; tapping a cell selects it and shows that day's pages,
/// minutes and finished units in the detail panel below the grid.
class _ReadingHeatmapCard extends StatefulWidget {
  const _ReadingHeatmapCard({
    required this.stats,
    required this.now,
    this.activity,
  });

  final ReadingStats stats;
  final DateTime now;

  /// Full recent activity; falls back to the seven-day slice when loading.
  final List<DailyActivity>? activity;

  @override
  State<_ReadingHeatmapCard> createState() => _ReadingHeatmapCardState();
}

class _ReadingHeatmapCardState extends State<_ReadingHeatmapCard> {
  static const int _dayCount = 28;
  int _selectedIndex = _dayCount - 1;

  String _daySemantics(
    AppLocalizations l10n,
    DateFormat dayFormat,
    DateTime date,
    DailyActivity activity,
  ) {
    return [
      dayFormat.format(date),
      l10n.pages(activity.pages),
      if (activity.minutes > 0) '${activity.minutes} ${l10n.statsMinutesLabel}',
      if (activity.units > 0) l10n.unitCount(activity.units),
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final dayFormat = DateFormat.yMMMd(locale);
    final source = widget.activity ?? widget.stats.week;
    final byDay = <String, DailyActivity>{
      for (final day in source) day.day: day,
    };
    final today = DateTime(widget.now.year, widget.now.month, widget.now.day);
    final days = List<({DateTime date, DailyActivity activity})>.generate(
      _dayCount,
      (int i) {
        final date = DateTime(
          today.year,
          today.month,
          today.day - (_dayCount - 1 - i),
        );
        final key = ReadingStats.dayKey(date);
        return (date: date, activity: byDay[key] ?? DailyActivity(day: key));
      },
    );
    var peak = 1;
    for (final day in days) {
      final load = day.activity.pages + day.activity.minutes;
      if (load > peak) peak = load;
    }
    final selected = days[_selectedIndex];
    final selectedDay = selected.activity;
    final dateLabel = dayFormat.format(selected.date);
    final detailSemantics =
        '$dateLabel · '
        '${l10n.statsWeekSummary(selectedDay.pages, selectedDay.minutes)} · '
        '${l10n.statsFinishedLabel}: ${selectedDay.units}';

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
            alignment: WrapAlignment.center,
            children: [
              for (int i = 0; i < days.length; i++)
                _HeatmapCell(
                  key: ValueKey(
                    'stats-heatmap-day-${ReadingStats.dayKey(days[i].date)}',
                  ),
                  load: days[i].activity.pages + days[i].activity.minutes,
                  peak: peak,
                  selected: i == _selectedIndex,
                  semanticsLabel: _daySemantics(
                    l10n,
                    dayFormat,
                    days[i].date,
                    days[i].activity,
                  ),
                  onTap: () => setState(() => _selectedIndex = i),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            key: const ValueKey('stats-heatmap-detail'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.5,
              ),
              borderRadius: BorderRadius.circular(BestRadius.md),
            ),
            child: Semantics(
              liveRegion: true,
              container: true,
              label: detailSemantics,
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dateLabel,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _HeatmapMetric(
                          value: '${selectedDay.pages}',
                          label: l10n.statsPagesLabel,
                        ),
                      ),
                      Expanded(
                        child: _HeatmapMetric(
                          value: '${selectedDay.minutes}',
                          label: l10n.statsMinutesLabel,
                        ),
                      ),
                      Expanded(
                        child: _HeatmapMetric(
                          value: '${selectedDay.units}',
                          label: l10n.statsFinishedLabel,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One day of the heatmap. The visible block stays 22dp; the tappable area is
/// a full 48dp so it meets the minimum touch target without shrinking the grid
/// into unreadable specks.
class _HeatmapCell extends StatelessWidget {
  const _HeatmapCell({
    super.key,
    required this.load,
    required this.peak,
    required this.selected,
    required this.semanticsLabel,
    required this.onTap,
  });

  static const double _tapSize = 48;
  static const double _blockSize = 22;

  final int load;
  final int peak;
  final bool selected;
  final String semanticsLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fill = load <= 0
        ? theme.colorScheme.surfaceContainerHighest
        : theme.colorScheme.primary.withValues(
            alpha: (0.25 + (load / peak) * 0.75).clamp(0.25, 1.0),
          );
    final borderColor = selected
        ? theme.colorScheme.onSurface
        : load > 0
        ? theme.colorScheme.primary.withValues(alpha: 0.45)
        : theme.colorScheme.outlineVariant.withValues(alpha: 0.5);

    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: semanticsLabel,
        excludeFromSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: _tapSize,
            height: _tapSize,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: _blockSize,
                height: _blockSize,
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

class _HeatmapMetric extends StatelessWidget {
  const _HeatmapMetric({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontFamily: BestFontFamily.mono,
            fontWeight: FontWeight.w800,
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
    );
  }
}

class _ReadingRecapCard extends StatelessWidget {
  const _ReadingRecapCard({
    required this.stats,
    required this.now,
    this.activity,
  });

  final ReadingStats stats;
  final DateTime now;
  final List<DailyActivity>? activity;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final hours = (stats.minutes / 60).toStringAsFixed(1);
    final source = activity ?? stats.week;
    final byDay = <String, DailyActivity>{
      for (final day in source) day.day: day,
    };
    final today = DateTime(now.year, now.month, now.day);
    final loads = List<int>.generate(28, (int i) {
      final date = DateTime(today.year, today.month, today.day - (27 - i));
      final entry = byDay[ReadingStats.dayKey(date)];
      return (entry?.pages ?? 0) + (entry?.minutes ?? 0);
    });
    final peak = loads.fold<int>(1, (maxVal, v) => v > maxVal ? v : maxVal);
    final activeDays = loads.where((v) => v > 0).length;

    return Container(
      key: const ValueKey('stats-recap-card'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(BestRadius.xl),
        border: Border.all(
          color: theme.brightness == Brightness.dark
              ? BestColors.specularRim
              : theme.colorScheme.outlineVariant,
        ),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            theme.colorScheme.primary.withValues(alpha: 0.22),
            theme.colorScheme.secondary.withValues(alpha: 0.12),
            theme.colorScheme.surfaceContainerLow,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                isAr ? 'ملخص القراءة' : 'Reading Recap',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0,
                  color: theme.colorScheme.primary,
                ),
              ),
              const Spacer(),
              Text(
                '$activeDays/28',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontFamily: BestFontFamily.mono,
                  fontFeatures: BestType.tabularFigures,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$hours h',
                      textDirection: TextDirection.ltr,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontFamily: BestFontFamily.mono,
                        fontWeight: FontWeight.w900,
                        fontFeatures: BestType.tabularFigures,
                        letterSpacing: 0,
                      ),
                    ),
                    Text(
                      isAr ? 'ساعات القراءة' : 'Hours read',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${stats.streakDays}d',
                      textDirection: TextDirection.ltr,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontFamily: BestFontFamily.mono,
                        fontWeight: FontWeight.w900,
                        fontFeatures: BestType.tabularFigures,
                        letterSpacing: 0,
                      ),
                    ),
                    Text(
                      l10n.statsStreakTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (final load in loads)
                Expanded(
                  child: Container(
                    height: 10,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      color: load <= 0
                          ? theme.colorScheme.outlineVariant.withValues(
                              alpha: 0.45,
                            )
                          : theme.colorScheme.primary.withValues(
                              alpha: (0.28 + (load / peak) * 0.72).clamp(
                                0.28,
                                1.0,
                              ),
                            ),
                    ),
                  ),
                ),
            ],
          ),
        ],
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
                  l10n.statsStreakTitle,
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: 0,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.streakDays(stats.streakDays),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0,
                    height: 1.05,
                    fontFeatures: BestType.tabularFigures,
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
  const _WeekCard({required this.stats, required this.now});

  final ReadingStats stats;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final format = DateFormat.E(locale);
    final todayKey = ReadingStats.dayKey(now);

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
