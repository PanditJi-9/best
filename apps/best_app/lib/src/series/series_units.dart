import 'package:best_domain/best_domain.dart';

import '../l10n/generated/app_localizations.dart';

/// What kind of extra a chapter really is, guessed from its title only when the
/// source did not number it in the main run. Main chapters stay main even when
/// their title happens to contain a word like "extra".
enum SeriesUnitGroup { main, side, specials, summaries }

final RegExp _summaryPattern = RegExp(
  r'(?:^|\b)(?:summary|summaries|recap|recaps)(?:\b|$)|ملخص|ملخصات',
  caseSensitive: false,
);
final RegExp _sidePattern = RegExp(
  r'(?:^|\b)(?:side[\s\-_]?stor(?:y|ies)|spin[\s\-_]?off|spinoff|gaiden|after[\s\-_]?story)(?:\b|$)|قصة\s*جانبية|قصص\s*جانبية|قصة\s*فرعية|قصص\s*فرعية|جانبية',
  caseSensitive: false,
);
final RegExp _specialPattern = RegExp(
  r'(?:^|\b)(?:specials?|extras?|bonus|omake|one[\s\-_]?shot|oneshot|interlude|prologue|epilogue)(?:\b|$)|فصول?\s*خاصة|فصل\s*خاص|إضاف[يية]+|اضاف[يية]+|إضافية|اضافية|مكافأة',
  caseSensitive: false,
);
final RegExp _mainPattern = RegExp(
  r'^(?:chapter|chap\.?|ch\.?|episode|ep\.?|الفصل|فصل|الحلقة|الحلقه|حلقة|حلقه)\s*#?\s*[0-9٠-٩]+(?:[.\-][0-9٠-٩]+)?\s*$',
  caseSensitive: false,
);

SeriesUnitGroup seriesUnitGroupOf(MediaUnit unit) {
  final title = unit.title.trim();
  if (title.isEmpty) return SeriesUnitGroup.main;
  // A plainly numbered chapter is always part of the main run.
  if (_mainPattern.hasMatch(title)) return SeriesUnitGroup.main;
  if (_summaryPattern.hasMatch(title)) return SeriesUnitGroup.summaries;
  if (_sidePattern.hasMatch(title)) return SeriesUnitGroup.side;
  if (_specialPattern.hasMatch(title)) return SeriesUnitGroup.specials;
  return SeriesUnitGroup.main;
}

String seriesUnitGroupLabel(AppLocalizations l10n, SeriesUnitGroup group) =>
    switch (group) {
      SeriesUnitGroup.main => l10n.seriesGroupMain,
      SeriesUnitGroup.side => l10n.seriesGroupSide,
      SeriesUnitGroup.specials => l10n.seriesGroupSpecials,
      SeriesUnitGroup.summaries => l10n.seriesGroupSummaries,
    };

/// Whether the list holds anything besides ordinary chapters, so a single
/// ungrouped run of main chapters never grows a redundant heading.
bool seriesHasExtraGroups(Iterable<MediaUnit> units) =>
    units.any((unit) => seriesUnitGroupOf(unit) != SeriesUnitGroup.main);

/// Reorders [units] so each group is contiguous: main run first, then side
/// stories, specials and summaries. Order inside a group is kept untouched, so
/// the chosen sort still applies.
List<MediaUnit> seriesGroupOrder(List<MediaUnit> units) {
  if (!seriesHasExtraGroups(units)) return units;
  final buckets = <SeriesUnitGroup, List<MediaUnit>>{
    for (final group in SeriesUnitGroup.values) group: <MediaUnit>[],
  };
  for (final unit in units) {
    buckets[seriesUnitGroupOf(unit)]!.add(unit);
  }
  return List<MediaUnit>.unmodifiable([
    for (final group in SeriesUnitGroup.values) ...buckets[group]!,
  ]);
}

/// The chapter list's quick filters. The first four mirror the shared
/// [UnitFilter]; `read` and `missing` are series-page additions (a chapter
/// already finished, and one that has no finished offline copy).
enum SeriesUnitFilter { all, unread, read, inProgress, downloaded, missing }

SeriesUnitFilter? seriesFilterFromName(String? name) {
  for (final value in SeriesUnitFilter.values) {
    if (value.name == name) return value;
  }
  return null;
}

/// Applies the series-page filter/search/sort on top of the domain's own
/// presentation filter. Reading order is never changed for navigation.
List<MediaUnit> seriesVisibleUnits(
  Iterable<MediaUnit> units, {
  String query = '',
  SeriesUnitFilter filter = SeriesUnitFilter.all,
  UnitSort sort = UnitSort.oldest,
  Map<String, UnitProgress> progress = const {},
  Map<String, DownloadTask> downloads = const {},
}) {
  final base = switch (filter) {
    SeriesUnitFilter.read || SeriesUnitFilter.missing => UnitFilter.all,
    SeriesUnitFilter.all => UnitFilter.all,
    SeriesUnitFilter.unread => UnitFilter.unread,
    SeriesUnitFilter.inProgress => UnitFilter.inProgress,
    SeriesUnitFilter.downloaded => UnitFilter.downloaded,
  };
  final visible = UnitNavigation.visible(
    units,
    query: query,
    filter: base,
    sort: sort,
    progress: progress,
    downloads: downloads,
  );
  switch (filter) {
    case SeriesUnitFilter.read:
      return List<MediaUnit>.unmodifiable(
        visible.where((unit) => progress[unit.id]?.completed ?? false),
      );
    case SeriesUnitFilter.missing:
      return List<MediaUnit>.unmodifiable(
        visible.where((unit) => !(downloads[unit.id]?.isFinished ?? false)),
      );
    default:
      return visible;
  }
}

/// First chapter in reading order the person has not finished yet — the target
/// of "continue from where you stopped". `null` when everything is finished.
MediaUnit? seriesFirstUnread(
  Iterable<MediaUnit> units,
  Map<String, UnitProgress> progress,
) {
  for (final unit in UnitNavigation.readingOrder(units)) {
    if (!(progress[unit.id]?.completed ?? false)) return unit;
  }
  return null;
}
