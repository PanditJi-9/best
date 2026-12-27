import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A note the reader attached to one page of one chapter.
///
/// Notes are keyed by work so the quick-return list can cross chapters, while
/// the page itself is identified by its chapter (`unitId`) and page index.
class ReaderNote {
  const ReaderNote({
    required this.mediaId,
    required this.unitId,
    required this.unitUrl,
    required this.unitTitle,
    required this.page,
    required this.text,
    required this.updatedAt,
  });

  final String mediaId;
  final String unitId;
  final String unitUrl;
  final String unitTitle;
  final int page;
  final String text;
  final int updatedAt;

  Map<String, Object> toJson() => {
    'mediaId': mediaId,
    'unitId': unitId,
    'unitUrl': unitUrl,
    'unitTitle': unitTitle,
    'page': page,
    'text': text,
    'updatedAt': updatedAt,
  };

  static ReaderNote? fromJson(Object? value) {
    if (value is! Map) return null;
    final map = Map<String, dynamic>.from(value);
    final text = map['text'] as String? ?? '';
    final page = (map['page'] as num?)?.toInt();
    final unitId = map['unitId'] as String?;
    if (text.trim().isEmpty || page == null || page < 0 || unitId == null) {
      return null;
    }
    return ReaderNote(
      mediaId: map['mediaId'] as String? ?? '',
      unitId: unitId,
      unitUrl: map['unitUrl'] as String? ?? '',
      unitTitle: map['unitTitle'] as String? ?? '',
      page: page,
      text: text,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// One of the last positions visited in a work, for one-tap return.
class ReaderRecentPosition {
  const ReaderRecentPosition({
    required this.unitId,
    required this.unitUrl,
    required this.unitTitle,
    required this.page,
    required this.updatedAt,
  });

  final String unitId;
  final String unitUrl;
  final String unitTitle;
  final int page;
  final int updatedAt;

  Map<String, Object> toJson() => {
    'unitId': unitId,
    'unitUrl': unitUrl,
    'unitTitle': unitTitle,
    'page': page,
    'updatedAt': updatedAt,
  };

  static ReaderRecentPosition? fromJson(Object? value) {
    if (value is! Map) return null;
    final map = Map<String, dynamic>.from(value);
    final unitId = map['unitId'] as String?;
    final page = (map['page'] as num?)?.toInt();
    if (unitId == null || page == null || page < 0) return null;
    return ReaderRecentPosition(
      unitId: unitId,
      unitUrl: map['unitUrl'] as String? ?? '',
      unitTitle: map['unitTitle'] as String? ?? '',
      page: page,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Local storage for the reader's notes, quick-return positions and the small
/// reading-aid preferences that are not part of a work profile.
abstract final class ReaderExtrasStore {
  static const String cropEnabledKey = 'reader_crop_enabled_v1';
  static const String cropMarginKey = 'reader_crop_margin_v1';
  static const String autoCropKey = 'reader_auto_crop_v1';
  static const String smartWebtoonKey = 'reader_smart_webtoon_v1';
  static const String sessionMinutesKey = 'reader_session_minutes_v1';
  static const String _pendingJumpKey = 'reader_pending_jump_v1';
  static const int maxRecents = 3;

  static String _notesKey(String mediaId) =>
      'reader_notes_v1_${Uri.encodeComponent(mediaId)}';

  static String _recentsKey(String mediaId) =>
      'reader_recents_v1_${Uri.encodeComponent(mediaId)}';

  static bool prefBool(
    SharedPreferences? prefs,
    String key, {
    required bool fallback,
  }) => prefs?.getBool(key) ?? fallback;

  static double prefDouble(
    SharedPreferences? prefs,
    String key, {
    required double fallback,
  }) => prefs?.getDouble(key) ?? fallback;

  static int prefInt(
    SharedPreferences? prefs,
    String key, {
    required int fallback,
  }) => prefs?.getInt(key) ?? fallback;

  static Future<void> setBool(
    SharedPreferences? prefs,
    String key,
    bool value,
  ) async {
    await prefs?.setBool(key, value);
  }

  static Future<void> setDouble(
    SharedPreferences? prefs,
    String key,
    double value,
  ) async {
    await prefs?.setDouble(key, value);
  }

  static Future<void> setInt(
    SharedPreferences? prefs,
    String key,
    int value,
  ) async {
    await prefs?.setInt(key, value);
  }

  static List<ReaderNote> loadNotes(
    SharedPreferences? prefs,
    String mediaId,
  ) {
    final raw = prefs?.getString(_notesKey(mediaId));
    if (raw == null || raw.isEmpty) return const <ReaderNote>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <ReaderNote>[];
      final notes = decoded
          .map(ReaderNote.fromJson)
          .whereType<ReaderNote>()
          .toList();
      notes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return notes;
    } catch (_) {
      return const <ReaderNote>[];
    }
  }

  static Future<List<ReaderNote>> saveNotes(
    SharedPreferences? prefs,
    String mediaId,
    List<ReaderNote> notes,
  ) async {
    final sorted = [...notes]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    await prefs?.setString(
      _notesKey(mediaId),
      jsonEncode(sorted.map((note) => note.toJson()).toList()),
    );
    return sorted;
  }

  /// Adds or replaces the note for one page and returns the updated work list.
  static Future<List<ReaderNote>> upsertNote(
    SharedPreferences? prefs,
    ReaderNote note,
  ) async {
    final current = loadNotes(prefs, note.mediaId);
    final next = [
      for (final existing in current)
        if (!(existing.unitId == note.unitId && existing.page == note.page))
          existing,
      note,
    ];
    return saveNotes(prefs, note.mediaId, next);
  }

  static Future<List<ReaderNote>> removeNote(
    SharedPreferences? prefs,
    ReaderNote note,
  ) async {
    final current = loadNotes(prefs, note.mediaId);
    final next = [
      for (final existing in current)
        if (!(existing.unitId == note.unitId && existing.page == note.page))
          existing,
    ];
    return saveNotes(prefs, note.mediaId, next);
  }

  static List<ReaderRecentPosition> loadRecents(
    SharedPreferences? prefs,
    String mediaId,
  ) {
    final raw = prefs?.getString(_recentsKey(mediaId));
    if (raw == null || raw.isEmpty) return const <ReaderRecentPosition>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <ReaderRecentPosition>[];
      return decoded
          .map(ReaderRecentPosition.fromJson)
          .whereType<ReaderRecentPosition>()
          .take(maxRecents)
          .toList();
    } catch (_) {
      return const <ReaderRecentPosition>[];
    }
  }

  static Future<List<ReaderRecentPosition>> rememberPosition(
    SharedPreferences? prefs,
    String mediaId,
    ReaderRecentPosition position,
  ) async {
    final current = loadRecents(prefs, mediaId);
    final next = <ReaderRecentPosition>[
      position,
      for (final existing in current)
        if (!(existing.unitId == position.unitId &&
            existing.page == position.page))
          existing,
    ].take(maxRecents).toList();
    await prefs?.setString(
      _recentsKey(mediaId),
      jsonEncode(next.map((entry) => entry.toJson()).toList()),
    );
    return next;
  }

  /// Remembers a page to open after another chapter replaces this reader.
  static Future<void> setPendingJump(
    SharedPreferences? prefs,
    String unitId,
    int page,
  ) async {
    await prefs?.setString(
      _pendingJumpKey,
      jsonEncode({'unitId': unitId, 'page': page}),
    );
  }

  /// Consumes a pending jump for [unitId], returning null when none matches.
  static int? takePendingJump(SharedPreferences? prefs, String unitId) {
    final raw = prefs?.getString(_pendingJumpKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if (decoded['unitId'] != unitId) return null;
      final page = (decoded['page'] as num?)?.toInt();
      unawaited(prefs?.remove(_pendingJumpKey));
      return page != null && page >= 0 ? page : null;
    } catch (_) {
      return null;
    }
  }

  /// `mm:ss` for the session timer readout.
  static String formatClock(int totalSeconds) {
    final safe = totalSeconds < 0 ? 0 : totalSeconds;
    final minutes = safe ~/ 60;
    final seconds = safe % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}
