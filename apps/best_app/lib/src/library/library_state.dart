import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'library_models.dart';

/// Personal 1–5 ratings, kept on this device beside the library.
class LibraryRatingsController extends Notifier<Map<String, int>> {
  static const String _key = 'library_personal_ratings_v1';

  @override
  Map<String, int> build() {
    final raw = ref.watch(preferencesProvider)?.getString(_key);
    if (raw == null || raw.isEmpty) return const <String, int>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <String, int>{};
      final result = <String, int>{};
      decoded.forEach((key, value) {
        if (key is! String || value is! num) return;
        final rating = value.toInt();
        if (rating >= 1 && rating <= 5) result[key] = rating;
      });
      return Map.unmodifiable(result);
    } catch (_) {
      return const <String, int>{};
    }
  }

  Future<void> setRating(String mediaId, int? rating) async {
    final next = Map<String, int>.of(state);
    if (rating == null || rating < 1) {
      next.remove(mediaId);
    } else {
      next[mediaId] = rating.clamp(1, 5).toInt();
    }
    await _write(next);
  }

  Future<void> setMany(Map<String, int?> values) async {
    if (values.isEmpty) return;
    final next = Map<String, int>.of(state);
    values.forEach((mediaId, rating) {
      if (rating == null || rating < 1) {
        next.remove(mediaId);
      } else {
        next[mediaId] = rating.clamp(1, 5).toInt();
      }
    });
    await _write(next);
  }

  Future<void> _write(Map<String, int> next) async {
    state = Map.unmodifiable(next);
    await ref.read(preferencesProvider)?.setString(_key, jsonEncode(next));
  }
}

final NotifierProvider<LibraryRatingsController, Map<String, int>>
    libraryPersonalRatingsProvider =
    NotifierProvider<LibraryRatingsController, Map<String, int>>(
      LibraryRatingsController.new,
    );

/// Works pinned above the shelf. The strip can be folded into one row.
class LibraryPinsController extends Notifier<Set<String>> {
  static const String _key = 'library_pins_v1';

  @override
  Set<String> build() {
    final raw =
        ref.watch(preferencesProvider)?.getStringList(_key) ??
        const <String>[];
    return Set.unmodifiable(raw.where((id) => id.trim().isNotEmpty));
  }

  Future<void> setPinned(String mediaId, bool pinned) async {
    final next = Set<String>.of(state);
    if (pinned) {
      next.add(mediaId);
    } else {
      next.remove(mediaId);
    }
    await _write(next);
  }

  Future<void> setMany(Iterable<String> mediaIds, bool pinned) async {
    final next = Set<String>.of(state);
    for (final id in mediaIds) {
      if (pinned) {
        next.add(id);
      } else {
        next.remove(id);
      }
    }
    await _write(next);
  }

  Future<void> _write(Set<String> next) async {
    final list = next.toList()..sort();
    state = Set.unmodifiable(list);
    await ref.read(preferencesProvider)?.setStringList(_key, list);
  }
}

final NotifierProvider<LibraryPinsController, Set<String>>
    libraryPinsProvider =
    NotifierProvider<LibraryPinsController, Set<String>>(
      LibraryPinsController.new,
    );

/// The folded state of the pinned strip, remembered across launches.
class LibraryPinsCollapsedController extends Notifier<bool> {
  static const String _key = 'library.pins_collapsed_v1';

  @override
  bool build() => ref.watch(preferencesProvider)?.getBool(_key) ?? false;

  Future<void> set(bool value) async {
    state = value;
    await ref.read(preferencesProvider)?.setBool(_key, value);
  }

  Future<void> toggle() => set(!state);
}

final NotifierProvider<LibraryPinsCollapsedController, bool>
    libraryPinsCollapsedProvider =
    NotifierProvider<LibraryPinsCollapsedController, bool>(
      LibraryPinsCollapsedController.new,
    );

/// Custom cover choices keyed by stored media id.
class LibraryCoversController extends Notifier<Map<String, CoverConfig>> {
  static const String _key = 'library_custom_covers_v1';

  @override
  Map<String, CoverConfig> build() {
    final raw = ref.watch(preferencesProvider)?.getString(_key);
    if (raw == null || raw.isEmpty) return const <String, CoverConfig>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <String, CoverConfig>{};
      final result = <String, CoverConfig>{};
      decoded.forEach((key, value) {
        if (key is! String) return;
        final config = CoverConfig.fromJson(value);
        if (config != null) result[key] = config;
      });
      return Map.unmodifiable(result);
    } catch (_) {
      return const <String, CoverConfig>{};
    }
  }

  Future<void> setCover(String mediaId, CoverConfig config) async {
    final next = Map<String, CoverConfig>.of(state);
    if (config.hasSource) {
      next[mediaId] = config;
    } else {
      next.remove(mediaId);
    }
    await _write(next);
  }

  Future<void> removeCover(String mediaId) async {
    if (!state.containsKey(mediaId)) return;
    final next = Map<String, CoverConfig>.of(state)..remove(mediaId);
    await _write(next);
  }

  Future<void> _write(Map<String, CoverConfig> next) async {
    state = Map.unmodifiable(next);
    await ref.read(preferencesProvider)?.setString(
      _key,
      jsonEncode({
        for (final entry in next.entries) entry.key: entry.value.toJson(),
      }),
    );
  }
}

final NotifierProvider<LibraryCoversController, Map<String, CoverConfig>>
    libraryCustomCoversProvider =
    NotifierProvider<LibraryCoversController, Map<String, CoverConfig>>(
      LibraryCoversController.new,
    );

/// Saved smart shelves. Their members are evaluated live from the library
/// rules, so nothing needs re-indexing when a work changes.
class LibrarySmartShelvesController extends Notifier<List<SmartShelf>> {
  static const String _key = 'library_smart_shelves_v1';

  @override
  List<SmartShelf> build() {
    final raw = ref.watch(preferencesProvider)?.getString(_key);
    if (raw == null || raw.isEmpty) return const <SmartShelf>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <SmartShelf>[];
      final shelves = <SmartShelf>[];
      for (final item in decoded) {
        final shelf = SmartShelf.fromJson(item);
        if (shelf != null) shelves.add(shelf);
      }
      return List.unmodifiable(shelves);
    } catch (_) {
      return const <SmartShelf>[];
    }
  }

  Future<void> save(SmartShelf shelf) async {
    final next = <SmartShelf>[
      for (final existing in state)
        if (existing.id != shelf.id) existing,
      shelf,
    ];
    await _write(next);
  }

  Future<void> remove(String id) async {
    final next = [
      for (final existing in state)
        if (existing.id != id) existing,
    ];
    if (next.length == state.length) return;
    await _write(next);
  }

  Future<void> _write(List<SmartShelf> next) async {
    state = List.unmodifiable(next);
    await ref.read(preferencesProvider)?.setString(
      _key,
      jsonEncode([for (final shelf in next) shelf.toJson()]),
    );
  }
}

final NotifierProvider<LibrarySmartShelvesController, List<SmartShelf>>
    librarySmartShelvesProvider =
    NotifierProvider<LibrarySmartShelvesController, List<SmartShelf>>(
      LibrarySmartShelvesController.new,
    );

/// The smart shelf currently narrowing the screen, if any. Session-only.
class LibraryActiveSmartShelfController extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? id) => state = id;
}

final NotifierProvider<LibraryActiveSmartShelfController, String?>
    libraryActiveSmartShelfProvider =
    NotifierProvider<LibraryActiveSmartShelfController, String?>(
      LibraryActiveSmartShelfController.new,
    );

/// Category paths the person folded in the category tree.
class LibraryCollapsedCategoriesController extends Notifier<Set<String>> {
  static const String _key = 'library_collapsed_categories_v1';

  @override
  Set<String> build() {
    final raw =
        ref.watch(preferencesProvider)?.getStringList(_key) ??
        const <String>[];
    return Set.unmodifiable(raw.where((path) => path.trim().isNotEmpty));
  }

  Future<void> toggle(String path) async {
    final next = Set<String>.of(state);
    if (!next.remove(path)) next.add(path);
    await _write(next);
  }

  Future<void> expand(String path) async {
    if (!state.contains(path)) return;
    final next = Set<String>.of(state)..remove(path);
    await _write(next);
  }

  Future<void> _write(Set<String> next) async {
    final list = next.toList()..sort();
    state = Set.unmodifiable(list);
    await ref.read(preferencesProvider)?.setStringList(_key, list);
  }
}

final NotifierProvider<LibraryCollapsedCategoriesController, Set<String>>
    libraryCollapsedCategoriesProvider =
    NotifierProvider<LibraryCollapsedCategoriesController, Set<String>>(
      LibraryCollapsedCategoriesController.new,
    );

/// Whether the shelf is ordered by the person's own rating.
class LibraryMyRatingSortController extends Notifier<bool> {
  static const String _key = 'library.sort_my_rating_v1';

  @override
  bool build() => ref.watch(preferencesProvider)?.getBool(_key) ?? false;

  Future<void> set(bool value) async {
    if (state == value) return;
    state = value;
    await ref.read(preferencesProvider)?.setBool(_key, value);
  }
}

final NotifierProvider<LibraryMyRatingSortController, bool>
    libraryMyRatingSortProvider =
    NotifierProvider<LibraryMyRatingSortController, bool>(
      LibraryMyRatingSortController.new,
    );

/// Rating filter: null = any, 0 = unrated, 1–5 = at least that many stars.
class LibraryRatingFilterController extends Notifier<int?> {
  static const String _key = 'library.rating_filter_v1';

  @override
  int? build() {
    final stored = ref.watch(preferencesProvider)?.getInt(_key);
    if (stored == null || stored < 0 || stored > 5) return null;
    return stored;
  }

  Future<void> set(int? value) async {
    final clean = value == null ? null : value.clamp(0, 5).toInt();
    state = clean;
    final prefs = ref.read(preferencesProvider);
    if (prefs == null) return;
    if (clean == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setInt(_key, clean);
    }
  }
}

final NotifierProvider<LibraryRatingFilterController, int?>
    libraryRatingFilterProvider =
    NotifierProvider<LibraryRatingFilterController, int?>(
      LibraryRatingFilterController.new,
    );

/// Automatically group finished works in a foldable section.
class LibraryCollapseCompletedController extends Notifier<bool> {
  static const String _key = 'library.collapse_completed_v1';

  @override
  bool build() => ref.watch(preferencesProvider)?.getBool(_key) ?? true;

  Future<void> set(bool value) async {
    state = value;
    await ref.read(preferencesProvider)?.setBool(_key, value);
  }
}

final NotifierProvider<LibraryCollapseCompletedController, bool>
    libraryCollapseCompletedProvider =
    NotifierProvider<LibraryCollapseCompletedController, bool>(
      LibraryCollapseCompletedController.new,
    );

/// Expansion of the completed group; resets folded each launch.
class LibraryCompletedExpandedController extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
}

final NotifierProvider<LibraryCompletedExpandedController, bool>
    libraryCompletedExpandedProvider =
    NotifierProvider<LibraryCompletedExpandedController, bool>(
      LibraryCompletedExpandedController.new,
    );


/// The third, information-only list mode. Remembered across launches.
class LibraryCompactController extends Notifier<bool> {
  static const String _key = 'library.compact_v1';

  @override
  bool build() => ref.watch(preferencesProvider)?.getBool(_key) ?? false;

  Future<void> set(bool value) async {
    if (state == value) return;
    state = value;
    await ref.read(preferencesProvider)?.setBool(_key, value);
  }
}

final NotifierProvider<LibraryCompactController, bool>
    libraryCompactProvider =
    NotifierProvider<LibraryCompactController, bool>(
      LibraryCompactController.new,
    );
