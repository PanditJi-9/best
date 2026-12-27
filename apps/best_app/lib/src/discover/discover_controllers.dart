import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:best_domain/best_domain.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../meta/meta_models.dart';
import '../meta/meta_providers.dart';
import '../meta/meta_repository.dart';
import '../providers.dart';
import 'discover_models.dart';

/// Persisted blocked words shared by Search, Browse, Database and the lists.
class BlockedWordsController extends Notifier<List<String>> {
  static const String _key = 'discover_blocked_v1';

  @override
  List<String> build() {
    final stored = ref.watch(preferencesProvider)?.getStringList(_key) ?? const [];
    final seen = <String>{};
    final next = <String>[];
    for (final raw in stored) {
      final word = raw.trim().toLowerCase();
      if (word.isEmpty || !seen.add(word)) continue;
      next.add(word);
    }
    return List.unmodifiable(next);
  }

  void add(String raw) {
    final word = raw.trim().toLowerCase();
    if (word.isEmpty || state.contains(word)) return;
    final next = <String>[...state, word];
    unawaited(ref.read(preferencesProvider)?.setStringList(_key, next));
    state = List.unmodifiable(next);
  }

  void remove(String raw) {
    final word = raw.trim().toLowerCase();
    if (!state.contains(word)) return;
    final next = state.where((entry) => entry != word).toList();
    unawaited(ref.read(preferencesProvider)?.setStringList(_key, next));
    state = List.unmodifiable(next);
  }

  void clear() {
    unawaited(ref.read(preferencesProvider)?.setStringList(_key, const []));
    state = const <String>[];
  }
}

final blockedWordsProvider =
    NotifierProvider<BlockedWordsController, List<String>>(
      BlockedWordsController.new,
    );

/// Persisted M31 saved searches, newest first.
class SavedSearchesController extends Notifier<List<SavedDiscoverSearch>> {
  static const String _key = 'discover_saved_searches_v1';
  static const int _limit = 24;

  @override
  List<SavedDiscoverSearch> build() {
    final raw = ref.watch(preferencesProvider)?.getString(_key);
    if (raw == null || raw.isEmpty) return const <SavedDiscoverSearch>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <SavedDiscoverSearch>[];
      final items = <SavedDiscoverSearch>[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final search = SavedDiscoverSearch.fromJson(
          Map<String, dynamic>.from(entry),
        );
        if (search.id.isNotEmpty) items.add(search);
      }
      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return List.unmodifiable(items);
    } catch (_) {
      return const <SavedDiscoverSearch>[];
    }
  }

  SavedDiscoverSearch save({
    required String name,
    required String query,
    required DiscoverFilter filter,
    int nowMs = 0,
  }) {
    final stamp = nowMs > 0 ? nowMs : DateTime.now().millisecondsSinceEpoch;
    final cleanName = name.trim().isEmpty ? query.trim() : name.trim();
    final existing = state.where(
      (item) =>
          item.name.toLowerCase() == cleanName.toLowerCase() &&
          item.query.trim().toLowerCase() == query.trim().toLowerCase() &&
          _sameFilter(item.filter, filter),
    );
    final id = existing.isNotEmpty
        ? existing.first.id
        : 'search-$stamp-${state.length}';
    final created = SavedDiscoverSearch(
      id: id,
      name: cleanName.isEmpty ? '…' : cleanName,
      query: query.trim(),
      filter: filter,
      createdAt: stamp,
    );
    final next = <SavedDiscoverSearch>[
      created,
      ...state.where((item) => item.id != id),
    ];
    if (next.length > _limit) next.removeRange(_limit, next.length);
    _persist(next);
    return created;
  }

  void remove(String id) {
    final next = state.where((item) => item.id != id).toList();
    if (next.length == state.length) return;
    _persist(next);
  }

  void _persist(List<SavedDiscoverSearch> next) {
    final encoded = jsonEncode([for (final item in next) item.toJson()]);
    unawaited(ref.read(preferencesProvider)?.setString(_key, encoded));
    state = List.unmodifiable(next);
  }

  static bool _sameFilter(DiscoverFilter a, DiscoverFilter b) =>
      a.author.trim().toLowerCase() == b.author.trim().toLowerCase() &&
      a.year == b.year &&
      a.kind == b.kind &&
      a.source == b.source &&
      a.status == b.status &&
      a.genre.trim().toLowerCase() == b.genre.trim().toLowerCase();
}

final savedSearchesProvider =
    NotifierProvider<SavedSearchesController, List<SavedDiscoverSearch>>(
      SavedSearchesController.new,
    );

/// Persisted M36 Watch later list, kept separate from the library.
class WatchLaterController extends Notifier<List<WatchLaterEntry>> {
  static const String _key = 'discover_watch_later_v1';
  static const int _limit = 80;

  @override
  List<WatchLaterEntry> build() {
    final raw = ref.watch(preferencesProvider)?.getString(_key);
    if (raw == null || raw.isEmpty) return const <WatchLaterEntry>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <WatchLaterEntry>[];
      final items = <WatchLaterEntry>[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final parsed = WatchLaterEntry.fromJson(
          Map<String, dynamic>.from(entry),
        );
        if (parsed != null) items.add(parsed);
      }
      items.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      return List.unmodifiable(items);
    } catch (_) {
      return const <WatchLaterEntry>[];
    }
  }

  bool hasMeta(MetaWork work) => state.any(
    (entry) => entry.id == WatchLaterEntry.fromMeta(work, 0).id,
  );

  bool hasMedia(Media media) => state.any(
    (entry) => entry.id == WatchLaterEntry.fromMedia(media, 0).id,
  );

  bool toggleMeta(MetaWork work) {
    final id = WatchLaterEntry.fromMeta(work, 0).id;
    if (state.any((entry) => entry.id == id)) {
      remove(id);
      return false;
    }
    final next = <WatchLaterEntry>[
      WatchLaterEntry.fromMeta(
        work,
        DateTime.now().millisecondsSinceEpoch,
      ),
      ...state,
    ];
    _persist(next);
    return true;
  }

  bool toggleMedia(Media media) {
    final id = WatchLaterEntry.fromMedia(media, 0).id;
    if (state.any((entry) => entry.id == id)) {
      remove(id);
      return false;
    }
    final next = <WatchLaterEntry>[
      WatchLaterEntry.fromMedia(
        media,
        DateTime.now().millisecondsSinceEpoch,
      ),
      ...state,
    ];
    _persist(next);
    return true;
  }

  void remove(String id) {
    final next = state.where((entry) => entry.id != id).toList();
    if (next.length == state.length) return;
    _persist(next);
  }

  void _persist(List<WatchLaterEntry> next) {
    final limited = next.length > _limit ? next.sublist(0, _limit) : next;
    final encoded = jsonEncode([for (final item in limited) item.toJson()]);
    unawaited(ref.read(preferencesProvider)?.setString(_key, encoded));
    state = List.unmodifiable(limited);
  }
}

final watchLaterProvider =
    NotifierProvider<WatchLaterController, List<WatchLaterEntry>>(
      WatchLaterController.new,
    );

/// Authors/studios the person follows, keyed by trimmed display name.
class FollowedCreatorsController extends Notifier<List<String>> {
  static const String _key = 'discover_follows_v1';
  static const int _limit = 60;

  @override
  List<String> build() {
    final stored = ref.watch(preferencesProvider)?.getStringList(_key) ?? const [];
    final seen = <String>{};
    final next = <String>[];
    for (final raw in stored) {
      final name = raw.trim();
      if (name.length < 2 || !seen.add(name.toLowerCase())) continue;
      next.add(name);
    }
    return List.unmodifiable(next);
  }

  bool isFollowing(String name) {
    final needle = name.trim().toLowerCase();
    return state.any((entry) => entry.toLowerCase() == needle);
  }

  bool toggle(String raw) {
    final name = raw.trim();
    if (name.length < 2) return false;
    final needle = name.toLowerCase();
    final exists = state.any((entry) => entry.toLowerCase() == needle);
    final next = exists
        ? state.where((entry) => entry.toLowerCase() != needle).toList()
        : <String>[name, ...state].take(_limit).toList();
    unawaited(ref.read(preferencesProvider)?.setStringList(_key, next));
    state = List.unmodifiable(next);
    return !exists;
  }
}

final followedCreatorsProvider =
    NotifierProvider<FollowedCreatorsController, List<String>>(
      FollowedCreatorsController.new,
    );

/// Deterministic-free pick used by "Surprise me"; returns null on an empty list.
T? pickRandomItem<T>(List<T> items, [math.Random? random]) {
  if (items.isEmpty) return null;
  return items[(random ?? math.Random()).nextInt(items.length)];
}

bool workMatchesFilter(
  MetaWork work,
  DiscoverFilter filter,
  List<String> blocked,
) {
  if (isBlockedMeta(work, blocked)) return false;
  return filter.matchesMeta(work);
}

bool mediaMatchesFilter(
  Media media,
  DiscoverFilter filter,
  List<String> blocked,
) {
  if (isBlockedMedia(media, blocked)) return false;
  return filter.matchesMedia(media);
}

List<MetaWork> applyMetaFilter(
  Iterable<MetaWork> works,
  DiscoverFilter filter,
  List<String> blocked,
) {
  return [
    for (final work in works)
      if (workMatchesFilter(work, filter, blocked)) work,
  ];
}

List<Media> applyMediaFilter(
  Iterable<Media> works,
  DiscoverFilter filter,
  List<String> blocked,
) {
  return [
    for (final work in works)
      if (mediaMatchesFilter(work, filter, blocked)) work,
  ];
}

String normalizeTitleKey(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]+'), '');

/// M37 helper: searches the other catalogue for the same title and returns
/// every work that publishes a community score, best score first.
Future<List<MetaWork>> loadRatingComparison(
  MetaRepository repository,
  MetaWork work,
) async {
  final query = work.title.trim().isNotEmpty ? work.title.trim() : work.displayTitle.trim();
  final rows = <String, MetaWork>{};
  void add(MetaWork item) {
    if (item.score == null) return;
    final key = '${item.source.name}:${item.id}';
    rows[key] = item;
  }

  add(work);
  if (query.length >= 2) {
    try {
      final results = await repository.search(query);
      final target = normalizeTitleKey(query);
      final currentTitle = normalizeTitleKey(work.displayTitle);
      for (final item in <MetaWork>[...results.anime, ...results.manhwa]) {
        final candidate = normalizeTitleKey(item.displayTitle);
        final titleMatch = target.isNotEmpty &&
            (candidate == target ||
                candidate.contains(target) ||
                target.contains(candidate) ||
                (currentTitle.isNotEmpty &&
                    (candidate == currentTitle ||
                        candidate.contains(currentTitle) ||
                        currentTitle.contains(candidate))));
        if (titleMatch) add(item);
      }
    } catch (_) {
      // The current work's own score is still shown when the search fails.
    }
  }
  final list = rows.values.toList();
  list.sort((a, b) {
    final byScore = (b.score ?? 0).compareTo(a.score ?? 0);
    if (byScore != 0) return byScore;
    return a.source.name.compareTo(b.source.name);
  });
  return list;
}

/// M34 counts shared by the Database tag explorer and deductions.
List<({String tag, int count, bool genre})> collectTagCounts(
  Iterable<MetaWork> works,
) {
  final genres = <String, int>{};
  final tags = <String, int>{};
  for (final work in works) {
    final seenGenres = <String>{};
    for (final genre in work.genres) {
      final key = genre.trim();
      if (key.isEmpty || !seenGenres.add(key.toLowerCase())) continue;
      genres[key] = (genres[key] ?? 0) + 1;
    }
    final seenTags = <String>{};
    for (final tag in work.tags) {
      final key = tag.name.trim();
      if (key.isEmpty || !seenTags.add(key.toLowerCase())) continue;
      tags[key] = (tags[key] ?? 0) + 1;
    }
  }
  final combined = <({String tag, int count, bool genre})>[
    for (final entry in genres.entries)
      (tag: entry.key, count: entry.value, genre: true),
    for (final entry in tags.entries)
      (tag: entry.key, count: entry.value, genre: false),
  ];
  combined.sort((a, b) {
    final byCount = b.count.compareTo(a.count);
    if (byCount != 0) return byCount;
    return a.tag.toLowerCase().compareTo(b.tag.toLowerCase());
  });
  return combined;
}

/// M37: compares the current work's score with matching works on the other
/// catalogues. Kept in a provider so revisiting the detail page is instant.
final ratingComparisonProvider =
    FutureProvider.autoDispose.family<List<MetaWork>, MetaKey>((ref, key) async {
      final work = await ref.watch(metaDetailProvider(key).future);
      return loadRatingComparison(ref.read(metaRepositoryProvider), work);
    });
