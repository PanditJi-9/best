import 'package:best_domain/best_domain.dart';

/// How soon the next chapter is expected, for the release badge.
enum SeriesReleaseWindow { none, today, tomorrow }

/// Best-effort release estimate.
///
/// Sources rarely publish an explicit schedule to the app, so this reads the
/// two things they *do* send: a future-dated chapter (some sources list the
/// next chapter ahead of time) and the cadence of the most recent releases.
/// Nothing is shown unless the estimate lands on today or tomorrow.
SeriesReleaseWindow estimateNextReleaseWindow(
  Iterable<MediaUnit> units, {
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final stamps = <int>[];
  for (final unit in units) {
    if (unit.publishedAt > 0) stamps.add(unit.publishedAt);
  }
  if (stamps.isEmpty) return SeriesReleaseWindow.none;
  stamps.sort();
  final nowMs = clock.millisecondsSinceEpoch;

  // A chapter the source already dated in the future is the schedule itself.
  for (final stamp in stamps) {
    if (stamp > nowMs) {
      return _windowFor(stamp, clock);
    }
  }

  // Otherwise extrapolate from recent cadence: need at least two dated
  // chapters and a latest release fresh enough to still be running.
  if (stamps.length < 2) return SeriesReleaseWindow.none;
  const dayMs = Duration.millisecondsPerDay;
  final last = stamps.last;
  if (nowMs - last > 60 * dayMs) return SeriesReleaseWindow.none;
  final recent = stamps.length > 6
      ? stamps.sublist(stamps.length - 6)
      : stamps;
  final gaps = <int>[];
  for (var i = 1; i < recent.length; i++) {
    final gap = recent[i] - recent[i - 1];
    if (gap >= const Duration(hours: 6).inMilliseconds &&
        gap <= 45 * dayMs) {
      gaps.add(gap);
    }
  }
  if (gaps.isEmpty) return SeriesReleaseWindow.none;
  gaps.sort();
  final median = gaps[gaps.length ~/ 2];
  final expected = last + median;
  if (expected <= nowMs) return SeriesReleaseWindow.none;
  return _windowFor(expected, clock);
}

SeriesReleaseWindow _windowFor(int epochMs, DateTime now) {
  final target = DateTime.fromMillisecondsSinceEpoch(epochMs);
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(target.year, target.month, target.day);
  final diff = day.difference(today).inDays;
  if (diff == 0) return SeriesReleaseWindow.today;
  if (diff == 1) return SeriesReleaseWindow.tomorrow;
  return SeriesReleaseWindow.none;
}
