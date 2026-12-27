import 'package:best_domain/best_domain.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

/// The activity window the analytics cards read. It is longer than the
/// heatmap's 28 days so a monthly comparison always has both months.
final FutureProvider<List<DailyActivity>> statsActivityProvider =
    FutureProvider<List<DailyActivity>>((ref) async {
      ref.watch(libraryChangesProvider);
      return ref.watch(repositoryProvider).activity(days: 90);
    });

/// Totals for one category of activity over one month.
class PeriodTotals {
  const PeriodTotals({
    this.pages = 0,
    this.minutes = 0,
    this.units = 0,
    this.downloads = 0,
  });

  final int pages;
  final int minutes;
  final int units;
  final int downloads;

  bool get isEmpty => pages == 0 && minutes == 0 && units == 0 && downloads == 0;
}

class PeriodComparison {
  const PeriodComparison({required this.current, required this.previous});

  final PeriodTotals current;
  final PeriodTotals previous;

  bool get hasHistory => !current.isEmpty || !previous.isEmpty;

  int get pageDelta => current.pages - previous.pages;
  int get minuteDelta => current.minutes - previous.minutes;
  int get unitDelta => current.units - previous.units;
  int get downloadDelta => current.downloads - previous.downloads;

  /// `null` when the previous month was empty: a percentage of zero is not a
  /// meaningful ratio, so the UI shows the raw delta instead.
  double? get pagePercent => _percent(current.pages, previous.pages);
  double? get minutePercent => _percent(current.minutes, previous.minutes);
  double? get unitPercent => _percent(current.units, previous.units);
  double? get downloadPercent => _percent(current.downloads, previous.downloads);

  static double? _percent(int current, int previous) {
    if (previous <= 0) return null;
    return ((current - previous) / previous) * 100;
  }
}

/// This calendar month against the one before, for activity and completed
/// downloads. Partial months compare honestly with whole months, so a delta is
/// a trend, not a promise.
PeriodComparison comparePeriods({
  required List<DailyActivity> activity,
  required List<DownloadTask> downloads,
  required DateTime now,
}) {
  final currentStart = DateTime(now.year, now.month, 1);
  final nextStart = DateTime(now.year, now.month + 1, 1);
  final previousStart = DateTime(now.year, now.month - 1, 1);
  final currentKey = ReadingStats.dayKey(currentStart);
  final nextKey = ReadingStats.dayKey(nextStart);
  final previousKey = ReadingStats.dayKey(previousStart);

  PeriodTotals totals(String startKey, String endKey, int startMs, int endMs) {
    var pages = 0;
    var minutes = 0;
    var units = 0;
    for (final day in activity) {
      if (day.day.compareTo(startKey) < 0 || day.day.compareTo(endKey) >= 0) {
        continue;
      }
      pages += day.pages;
      minutes += day.minutes;
      units += day.units;
    }
    var monthDownloads = 0;
    for (final task in downloads) {
      if (task.status != DownloadStatus.done) continue;
      if (task.updatedAt >= startMs && task.updatedAt < endMs) {
        monthDownloads++;
      }
    }
    return PeriodTotals(
      pages: pages,
      minutes: minutes,
      units: units,
      downloads: monthDownloads,
    );
  }

  return PeriodComparison(
    current: totals(
      currentKey,
      nextKey,
      currentStart.millisecondsSinceEpoch,
      nextStart.millisecondsSinceEpoch,
    ),
    previous: totals(
      previousKey,
      currentKey,
      previousStart.millisecondsSinceEpoch,
      currentStart.millisecondsSinceEpoch,
    ),
  );
}

class SourceStat {
  const SourceStat({
    required this.sourceId,
    required this.works,
    required this.units,
    required this.completedUnits,
  });

  final String sourceId;
  final int works;
  final int units;
  final int completedUnits;

  double get fraction {
    if (units <= 0) return 0;
    return (completedUnits / units).clamp(0.0, 1.0).toDouble();
  }
}

class KindStat {
  const KindStat({
    required this.kind,
    required this.works,
    required this.units,
    required this.completedUnits,
  });

  final MediaKind kind;
  final int works;
  final int units;
  final int completedUnits;

  double get fraction {
    if (units <= 0) return 0;
    return (completedUnits / units).clamp(0.0, 1.0).toDouble();
  }
}

class CategoryStat {
  const CategoryStat({
    required this.tag,
    required this.works,
    required this.units,
    required this.completedUnits,
  });

  /// Empty string is the uncategorized bucket.
  final String tag;
  final int works;
  final int units;
  final int completedUnits;

  double get fraction {
    if (units <= 0) return 0;
    return (completedUnits / units).clamp(0.0, 1.0).toDouble();
  }
}

class LibraryBreakdown {
  const LibraryBreakdown({
    this.sources = const <SourceStat>[],
    this.kinds = const <KindStat>[],
    this.categories = const <CategoryStat>[],
  });

  final List<SourceStat> sources;
  final List<KindStat> kinds;
  final List<CategoryStat> categories;

  bool get isEmpty => sources.isEmpty && kinds.isEmpty && categories.isEmpty;
}

class _Bucket {
  int works = 0;
  int units = 0;
  int completed = 0;

  void add(LibraryEntry entry) {
    works++;
    units += entry.totalUnits;
    completed += entry.completedUnits;
  }
}

/// Groups shelf entries by source, kind and category. Counts are real shelf
/// rows and stored units; no estimate is invented for a source that has not
/// reported chapters yet.
LibraryBreakdown buildBreakdown(Iterable<LibraryEntry> entries) {
  final sourceBuckets = <String, _Bucket>{};
  final kindBuckets = <MediaKind, _Bucket>{};
  final categoryBuckets = <String, _Bucket>{};
  var count = 0;
  for (final entry in entries) {
    count++;
    sourceBuckets
        .putIfAbsent(entry.media.ref.sourceId, _Bucket.new)
        .add(entry);
    kindBuckets.putIfAbsent(entry.media.kind, _Bucket.new).add(entry);
    final tags = <String>{
      for (final tag in entry.media.tags)
        if (tag.trim().isNotEmpty) tag.trim(),
    };
    if (tags.isEmpty) {
      categoryBuckets.putIfAbsent('', _Bucket.new).add(entry);
    } else {
      for (final tag in tags) {
        categoryBuckets.putIfAbsent(tag, _Bucket.new).add(entry);
      }
    }
  }
  if (count == 0) return const LibraryBreakdown();

  int byWorks(_Bucket? a, _Bucket? b) {
    final works = (b?.works ?? 0).compareTo(a?.works ?? 0);
    if (works != 0) return works;
    return (b?.completed ?? 0).compareTo(a?.completed ?? 0);
  }

  final sources = sourceBuckets.entries.toList()
    ..sort((a, b) {
      final works = byWorks(a.value, b.value);
      if (works != 0) return works;
      return a.key.compareTo(b.key);
    });
  final categories = categoryBuckets.entries.toList()
    ..sort((a, b) {
      final works = byWorks(a.value, b.value);
      if (works != 0) return works;
      return a.key.compareTo(b.key);
    });
  final kinds = kindBuckets.entries.toList()
    ..sort((a, b) {
      final works = byWorks(a.value, b.value);
      if (works != 0) return works;
      return a.key.index.compareTo(b.key.index);
    });

  return LibraryBreakdown(
    sources: List<SourceStat>.unmodifiable([
      for (final item in sources)
        SourceStat(
          sourceId: item.key,
          works: item.value.works,
          units: item.value.units,
          completedUnits: item.value.completed,
        ),
    ]),
    kinds: List<KindStat>.unmodifiable([
      for (final item in kinds)
        KindStat(
          kind: item.key,
          works: item.value.works,
          units: item.value.units,
          completedUnits: item.value.completed,
        ),
    ]),
    categories: List<CategoryStat>.unmodifiable([
      for (final item in categories)
        CategoryStat(
          tag: item.key,
          works: item.value.works,
          units: item.value.units,
          completedUnits: item.value.completed,
        ),
    ]),
  );
}

/// What the player actually stored for episodes. Positions are the player's
/// saved second marks, not wall-clock stopwatch time.
class VideoStatsSnapshot {
  const VideoStatsSnapshot({
    this.watchedSeconds = 0,
    this.startedEpisodes = 0,
    this.completedEpisodes = 0,
    this.averageProgress = 0,
    this.averageSpeed = 1,
    this.seekStepSeconds = 10,
  });

  final int watchedSeconds;
  final int startedEpisodes;
  final int completedEpisodes;
  final double averageProgress;
  final double averageSpeed;
  final int seekStepSeconds;

  /// Skip ratio needs player seek telemetry the current player does not write,
  /// so it is deliberately absent instead of faked.
  double? get skipRatio => null;

  bool get hasData => startedEpisodes > 0;

  int get watchedMinutes => watchedSeconds ~/ 60;
}

final FutureProvider<VideoStatsSnapshot> statsVideoStatsProvider =
    FutureProvider<VideoStatsSnapshot>((ref) async {
      ref.watch(libraryChangesProvider);
      final repository = ref.watch(repositoryProvider);
      final preferences = ref.watch(preferencesProvider);
      final units = await repository.allUnits();
      final progressRows = await repository.allProgress();
      final progressByUnit = <String, UnitProgress>{
        for (final row in progressRows) row.unitId: row,
      };
      var started = 0;
      var completed = 0;
      var seconds = 0;
      var fractionSum = 0.0;
      var fractionCount = 0;
      for (final unit in units) {
        if (unit.kind != UnitKind.episode) continue;
        final progress = progressByUnit[unit.id];
        if (progress == null) continue;
        final hasStarted =
            progress.started ||
            progress.completed ||
            progress.position > 0 ||
            progress.total > 0;
        if (!hasStarted) continue;
        started++;
        if (progress.completed) completed++;
        final position = progress.total > 0
            ? progress.position.clamp(0, progress.total).toInt()
            : progress.position;
        seconds += position > 0 ? position : 0;
        fractionSum += progress.fraction;
        fractionCount++;
      }
      final storedSpeed = preferences?.getDouble('watch_playback_speed') ?? 1;
      final speed = storedSpeed > 0 ? storedSpeed : 1.0;
      final seekStep = preferences?.getInt('watch_seek_step') ?? 10;
      return VideoStatsSnapshot(
        watchedSeconds: seconds,
        startedEpisodes: started,
        completedEpisodes: completed,
        averageProgress: fractionCount == 0 ? 0 : fractionSum / fractionCount,
        averageSpeed: speed,
        seekStepSeconds: seekStep,
      );
    });

enum AttentionKind { newChapters, stalled }

/// One row in the "needs attention" panel. Higher [score] is shown first.
class AttentionItem {
  const AttentionItem({
    required this.media,
    required this.kind,
    required this.score,
    required this.unread,
    this.newChapters = 0,
    this.daysIdle = 0,
    this.nextUnit,
  });

  final Media media;
  final AttentionKind kind;
  final int score;
  final int unread;
  final int newChapters;
  final int daysIdle;
  final MediaUnit? nextUnit;
}

int daysSinceEpoch(int epochMillis, DateTime now) {
  if (epochMillis <= 0) return 0;
  final date = DateTime.fromMillisecondsSinceEpoch(epochMillis);
  final todayUtc = DateTime.utc(now.year, now.month, now.day);
  final dateUtc = DateTime.utc(date.year, date.month, date.day);
  final days = todayUtc.difference(dateUtc).inDays;
  return days < 0 ? 0 : days;
}

/// New unread chapters win over idle works; idle works score by how long they
/// have sat plus how much is waiting. Read-only: nothing is changed on the
/// shelf by looking at this panel.
final FutureProvider<List<AttentionItem>> statsAttentionProvider =
    FutureProvider<List<AttentionItem>>((ref) async {
      ref.watch(libraryChangesProvider);
      final repository = ref.watch(repositoryProvider);
      final entries = await repository.library();
      final updates = await repository.libraryUpdates(limit: 100);
      final now = DateTime.now();
      final updatesByMedia = <String, List<LibraryUpdate>>{};
      for (final update in updates) {
        updatesByMedia.putIfAbsent(update.media.id, () => []).add(update);
      }
      final items = <AttentionItem>[];
      for (final entry in entries) {
        final media = entry.media;
        final fresh = updatesByMedia[media.id];
        if (fresh != null && fresh.isNotEmpty) {
          final newest = fresh.first.firstSeenAt;
          final age = daysSinceEpoch(newest, now);
          final score =
              100 +
              (fresh.length > 20 ? 20 : fresh.length) * 4 +
              (age <= 7 ? 20 : 0) +
              (entry.unreadUnits > 0 ? 5 : 0);
          items.add(
            AttentionItem(
              media: media,
              kind: AttentionKind.newChapters,
              score: score,
              unread: entry.unreadUnits,
              newChapters: fresh.length,
              daysIdle: age,
              nextUnit: fresh.first.unit,
            ),
          );
          continue;
        }
        if (entry.unreadUnits <= 0) continue;
        final lastActivity = entry.lastProgress?.updatedAt ?? media.lastOpenedAt;
        final stamp = lastActivity > 0 ? lastActivity : media.addedAt;
        if (stamp <= 0) continue;
        final idle = daysSinceEpoch(stamp, now);
        if (idle < 14) continue;
        final unreadBonus = entry.unreadUnits > 60 ? 60 : entry.unreadUnits;
        final stateBonus = media.state == ReadingState.reading ? 15 : 0;
        items.add(
          AttentionItem(
            media: media,
            kind: AttentionKind.stalled,
            score: idle + unreadBonus + stateBonus,
            unread: entry.unreadUnits,
            daysIdle: idle,
          ),
        );
      }
      items.sort((a, b) {
        final score = b.score.compareTo(a.score);
        if (score != 0) return score;
        return a.media.displayTitle.compareTo(b.media.displayTitle);
      });
      return List<AttentionItem>.unmodifiable(items.take(8));
    });

/// Normalizes a display title so the same work stored from two sources can be
/// compared even when spacing or case differs.
String normalizeWorkTitle(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

class SourceProgressEntry {
  const SourceProgressEntry({
    required this.media,
    required this.totalUnits,
    required this.completedUnits,
    required this.started,
    required this.fraction,
    required this.updatedAt,
  });

  final Media media;
  final int totalUnits;
  final int completedUnits;
  final bool started;
  final double fraction;
  final int updatedAt;

  String get sourceId => media.ref.sourceId;
}

class SourceComparisonGroup {
  const SourceComparisonGroup({
    required this.title,
    required this.entries,
    required this.hasGap,
  });

  final String title;
  final List<SourceProgressEntry> entries;

  /// True when the leading source is genuinely further along than another.
  final bool hasGap;

  SourceProgressEntry get leader => entries.first;

  SourceProgressEntry? get trailing => entries.length < 2 ? null : entries.last;
}

/// Finds works stored under more than one source (same normalized title) and
/// compares their saved progress. This is local-only: it never searches remote
/// sources for duplicates.
final FutureProvider<List<SourceComparisonGroup>>
statsSourceComparisonProvider =
    FutureProvider<List<SourceComparisonGroup>>((ref) async {
      ref.watch(libraryChangesProvider);
      final repository = ref.watch(repositoryProvider);
      final mediaList = await repository.allMedia();
      final units = await repository.allUnits();
      final progressRows = await repository.allProgress();
      final progressByUnit = <String, UnitProgress>{
        for (final row in progressRows) row.unitId: row,
      };
      final unitsByMedia = <String, List<MediaUnit>>{};
      for (final unit in units) {
        unitsByMedia.putIfAbsent(unit.mediaId, () => []).add(unit);
      }
      final byTitle = <String, List<Media>>{};
      for (final media in mediaList) {
        final key = normalizeWorkTitle(media.displayTitle);
        if (key.isEmpty) continue;
        byTitle.putIfAbsent(key, () => []).add(media);
      }
      final groups = <SourceComparisonGroup>[];
      for (final group in byTitle.values) {
        final sourceIds = <String>{for (final m in group) m.ref.sourceId};
        if (sourceIds.length < 2) continue;
        final entries = <SourceProgressEntry>[];
        for (final media in group) {
          final list = unitsByMedia[media.id] ?? const <MediaUnit>[];
          var completed = 0;
          var started = false;
          var latest = 0;
          for (final unit in list) {
            final progress = progressByUnit[unit.id];
            if (progress == null) continue;
            if (progress.completed) completed++;
            if (progress.started ||
                progress.completed ||
                progress.position > 0) {
              started = true;
              if (progress.updatedAt > latest) latest = progress.updatedAt;
            }
          }
          final total = list.length;
          final fraction = total > 0
              ? (completed / total).clamp(0.0, 1.0).toDouble()
              : (started ? 1.0 : 0.0);
          entries.add(
            SourceProgressEntry(
              media: media,
              totalUnits: total,
              completedUnits: completed,
              started: started,
              fraction: fraction,
              updatedAt: latest,
            ),
          );
        }
        entries.sort((a, b) {
          final fraction = b.fraction.compareTo(a.fraction);
          if (fraction != 0) return fraction;
          final completed = b.completedUnits.compareTo(a.completedUnits);
          if (completed != 0) return completed;
          final updated = b.updatedAt.compareTo(a.updatedAt);
          if (updated != 0) return updated;
          return a.sourceId.compareTo(b.sourceId);
        });
        final leader = entries.first;
        final hasGap = entries.skip(1).any(
          (entry) =>
              entry.completedUnits < leader.completedUnits ||
              entry.fraction + 0.0001 < leader.fraction,
        );
        final hasUnitGap = entries.any(
          (entry) => entry.totalUnits != leader.totalUnits,
        );
        if (!hasGap && !hasUnitGap) continue;
        groups.add(
          SourceComparisonGroup(
            title: leader.media.displayTitle,
            entries: List<SourceProgressEntry>.unmodifiable(entries),
            hasGap: hasGap,
          ),
        );
      }
      groups.sort((a, b) {
        if (a.hasGap != b.hasGap) return a.hasGap ? -1 : 1;
        final leader = b.leader.completedUnits.compareTo(a.leader.completedUnits);
        if (leader != 0) return leader;
        return a.title.compareTo(b.title);
      });
      return List<SourceComparisonGroup>.unmodifiable(groups.take(5));
    });
