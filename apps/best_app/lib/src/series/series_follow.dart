import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';

/// The person's own relationship with a series: am I still reading it, did I
/// pause it, finish it or walk away? Independent of [ReadingState]/progress:
/// finishing every chapter never flips this by itself.
enum SeriesFollowStatus { reading, paused, completed, dropped }

String seriesFollowLabel(AppLocalizations l10n, SeriesFollowStatus status) =>
    switch (status) {
      SeriesFollowStatus.reading => l10n.seriesFollowReading,
      SeriesFollowStatus.paused => l10n.seriesFollowPaused,
      SeriesFollowStatus.completed => l10n.seriesFollowCompleted,
      SeriesFollowStatus.dropped => l10n.seriesFollowDropped,
    };

SeriesFollowStatus? parseSeriesFollowStatus(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  for (final value in SeriesFollowStatus.values) {
    if (value.name == raw) return value;
  }
  return null;
}

/// Small, device-local home for the extras a series page remembers: follow
/// status, quick chapter notes, release reminder and how many chapters the
/// person has already seen.
///
/// Everything is namespaced by the work id so a work moved to another source
/// starts clean instead of inheriting another work's notes.
class SeriesExtras {
  const SeriesExtras(this.prefs);

  final SharedPreferences? prefs;

  static String followKey(String mediaId) => 'series_follow_v1:$mediaId';
  static String notesKey(String mediaId) => 'series_notes_v1:$mediaId';
  static String reminderKey(String mediaId) => 'series_remind_v1:$mediaId';
  static String seenKey(String mediaId) => 'series_seen_v1:$mediaId';

  SeriesFollowStatus? followStatus(String mediaId) =>
      parseSeriesFollowStatus(prefs?.getString(followKey(mediaId)));

  Future<void> setFollowStatus(String mediaId, SeriesFollowStatus? status) async {
    final store = prefs;
    if (store == null) return;
    if (status == null) {
      await store.remove(followKey(mediaId));
    } else {
      await store.setString(followKey(mediaId), status.name);
    }
  }

  /// Chapter notes keyed by unit id. Stored as one JSON object per work so a
  /// rebuild reads the whole set once instead of probing every chapter.
  Map<String, String> notes(String mediaId) {
    final raw = prefs?.getString(notesKey(mediaId));
    if (raw == null || raw.isEmpty) return <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return <String, String>{};
      final result = <String, String>{};
      decoded.forEach((key, value) {
        if (value is String && value.trim().isNotEmpty) {
          result[key] = value;
        }
      });
      return result;
    } catch (_) {
      return <String, String>{};
    }
  }

  Future<void> setNote(String mediaId, String unitId, String note) async {
    final store = prefs;
    if (store == null) return;
    final next = notes(mediaId);
    final clean = note.trim();
    if (clean.isEmpty) {
      next.remove(unitId);
    } else {
      next[unitId] = clean;
    }
    if (next.isEmpty) {
      await store.remove(notesKey(mediaId));
    } else {
      await store.setString(notesKey(mediaId), jsonEncode(next));
    }
  }

  bool reminder(String mediaId) => prefs?.getBool(reminderKey(mediaId)) ?? false;

  Future<void> setReminder(String mediaId, bool enabled) async {
    final store = prefs;
    if (store == null) return;
    if (enabled) {
      await store.setBool(reminderKey(mediaId), true);
    } else {
      await store.remove(reminderKey(mediaId));
      await store.remove(seenKey(mediaId));
    }
  }

  /// How many chapters the person had seen when the reminder was armed or last
  /// acknowledged. `null` means nothing was recorded yet.
  int? seenCount(String mediaId) => prefs?.getInt(seenKey(mediaId));

  Future<void> setSeenCount(String mediaId, int count) async {
    final store = prefs;
    if (store == null) return;
    await store.setInt(seenKey(mediaId), count);
  }
}
