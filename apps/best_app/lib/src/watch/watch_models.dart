import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A saved moment in an episode: a timestamp with an optional comment.
class WatchBookmark {
  const WatchBookmark({required this.seconds, this.note = ''});

  final int seconds;
  final String note;

  Map<String, Object?> toJson() => {'t': seconds, 'n': note};

  static WatchBookmark? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final t = raw['t'];
    final n = raw['n'];
    if (t is! num) return null;
    final seconds = t.round();
    if (seconds < 0) return null;
    return WatchBookmark(
      seconds: seconds,
      note: n is String ? n.trim() : '',
    );
  }
}

/// A manual chapter/marker on the timeline.
class WatchMarker {
  const WatchMarker({required this.seconds, this.label = ''});

  final int seconds;
  final String label;

  Map<String, Object?> toJson() => {'t': seconds, 'l': label};

  static WatchMarker? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final t = raw['t'];
    final l = raw['l'];
    if (t is! num) return null;
    final seconds = t.round();
    if (seconds < 0) return null;
    return WatchMarker(seconds: seconds, label: l is String ? l.trim() : '');
  }
}

/// Per-work/unit skip points, stored in seconds. `null` means "not set".
class WatchSkipPoints {
  const WatchSkipPoints({this.introStart, this.introEnd, this.outroStart});

  final int? introStart;
  final int? introEnd;
  final int? outroStart;

  bool get isEmpty =>
      introStart == null && introEnd == null && outroStart == null;

  WatchSkipPoints copyWith({
    int? introStart,
    int? introEnd,
    int? outroStart,
    bool clearIntroStart = false,
    bool clearIntroEnd = false,
    bool clearOutroStart = false,
  }) {
    return WatchSkipPoints(
      introStart: clearIntroStart ? null : (introStart ?? this.introStart),
      introEnd: clearIntroEnd ? null : (introEnd ?? this.introEnd),
      outroStart: clearOutroStart ? null : (outroStart ?? this.outroStart),
    );
  }

  Map<String, Object?> toJson() => {
        'is': introStart,
        'ie': introEnd,
        'os': outroStart,
      };

  static WatchSkipPoints fromJson(Object? raw) {
    if (raw is! Map) return const WatchSkipPoints();
    int? read(Object? value) {
      if (value is! num) return null;
      final n = value.round();
      return n < 0 ? null : n;
    }

    return WatchSkipPoints(
      introStart: read(raw['is']),
      introEnd: read(raw['ie']),
      outroStart: read(raw['os']),
    );
  }
}

/// Player gesture preferences. Defaults keep the established double-tap seek
/// and leave the swipe gestures off until a person turns them on.
class WatchGestureSettings {
  const WatchGestureSettings({
    this.doubleTapSeek = true,
    this.swipeSeek = false,
    this.swipeBrightness = false,
    this.sensitivity = 1.0,
  });

  final bool doubleTapSeek;
  final bool swipeSeek;
  final bool swipeBrightness;

  /// 0.5 (precise) to 2.0 (fast); 1.0 is normal.
  final double sensitivity;

  WatchGestureSettings copyWith({
    bool? doubleTapSeek,
    bool? swipeSeek,
    bool? swipeBrightness,
    double? sensitivity,
  }) {
    return WatchGestureSettings(
      doubleTapSeek: doubleTapSeek ?? this.doubleTapSeek,
      swipeSeek: swipeSeek ?? this.swipeSeek,
      swipeBrightness: swipeBrightness ?? this.swipeBrightness,
      sensitivity: (sensitivity ?? this.sensitivity).clamp(0.5, 2.0),
    );
  }
}

/// Quality preference ids. `auto` defers to the stream.
abstract final class WatchQuality {
  static const String auto = 'auto';
  static const List<String> values = ['auto', '1080', '720', '480', '360'];
}

/// Reads and writes the player's small persisted state. Every write is
/// best-effort: a missing store only means the session is not remembered.
abstract final class WatchStore {
  static const String qualityKey = 'watch_quality_pref';
  static const String statsKey = 'watch_stats_overlay';
  static const String gestureDoubleTapKey = 'watch_gesture_double_tap';
  static const String gestureSwipeSeekKey = 'watch_gesture_swipe_seek';
  static const String gestureSwipeBrightnessKey =
      'watch_gesture_swipe_brightness';
  static const String gestureSensitivityKey = 'watch_gesture_sensitivity';

  static String bookmarksKey(String unitId) => 'watch_bookmarks_$unitId';
  static String markersKey(String unitId) => 'watch_markers_$unitId';
  static String skipPointsKey(String unitId) => 'watch_skip_points_$unitId';
  static String skipAutoKey(String unitId) => 'watch_skip_auto_$unitId';

  static List<WatchBookmark> readBookmarks(
    SharedPreferences? prefs,
    String unitId,
  ) {
    final raw = _decodeList(prefs, bookmarksKey(unitId));
    final bySeconds = <int, WatchBookmark>{};
    for (final item
        in raw.map(WatchBookmark.fromJson).whereType<WatchBookmark>()) {
      bySeconds[item.seconds] = item;
    }
    return bySeconds.values.toList()
      ..sort((a, b) => a.seconds.compareTo(b.seconds));
  }

  static Future<void> writeBookmarks(
    SharedPreferences? prefs,
    String unitId,
    List<WatchBookmark> bookmarks,
  ) async {
    await _encodeList(
      prefs,
      bookmarksKey(unitId),
      bookmarks.map((b) => b.toJson()).toList(),
    );
  }

  static List<WatchMarker> readMarkers(SharedPreferences? prefs, String unitId) {
    final raw = _decodeList(prefs, markersKey(unitId));
    final bySeconds = <int, WatchMarker>{};
    for (final item
        in raw.map(WatchMarker.fromJson).whereType<WatchMarker>()) {
      bySeconds[item.seconds] = item;
    }
    return bySeconds.values.toList()
      ..sort((a, b) => a.seconds.compareTo(b.seconds));
  }

  static Future<void> writeMarkers(
    SharedPreferences? prefs,
    String unitId,
    List<WatchMarker> markers,
  ) async {
    await _encodeList(
      prefs,
      markersKey(unitId),
      markers.map((m) => m.toJson()).toList(),
    );
  }

  static WatchSkipPoints readSkipPoints(
    SharedPreferences? prefs,
    String unitId,
  ) {
    final encoded = prefs?.getString(skipPointsKey(unitId));
    if (encoded == null || encoded.isEmpty) return const WatchSkipPoints();
    try {
      return WatchSkipPoints.fromJson(jsonDecode(encoded));
    } catch (_) {
      return const WatchSkipPoints();
    }
  }

  static Future<void> writeSkipPoints(
    SharedPreferences? prefs,
    String unitId,
    WatchSkipPoints points,
  ) async {
    await prefs?.setString(skipPointsKey(unitId), jsonEncode(points.toJson()));
  }

  static bool readSkipAuto(SharedPreferences? prefs, String unitId) =>
      prefs?.getBool(skipAutoKey(unitId)) ?? false;

  static Future<void> writeSkipAuto(
    SharedPreferences? prefs,
    String unitId,
    bool enabled,
  ) async {
    await prefs?.setBool(skipAutoKey(unitId), enabled);
  }

  static String readQuality(SharedPreferences? prefs) {
    final stored = prefs?.getString(qualityKey);
    if (stored != null && WatchQuality.values.contains(stored)) return stored;
    return WatchQuality.auto;
  }

  static WatchGestureSettings readGestures(SharedPreferences? prefs) {
    const defaults = WatchGestureSettings();
    return WatchGestureSettings(
      doubleTapSeek:
          prefs?.getBool(gestureDoubleTapKey) ?? defaults.doubleTapSeek,
      swipeSeek: prefs?.getBool(gestureSwipeSeekKey) ?? defaults.swipeSeek,
      swipeBrightness:
          prefs?.getBool(gestureSwipeBrightnessKey) ?? defaults.swipeBrightness,
      sensitivity: ((prefs?.getDouble(gestureSensitivityKey) ?? defaults.sensitivity)
              .clamp(0.5, 2.0))
          .toDouble(),
    );
  }

  static List<Object?> _decodeList(SharedPreferences? prefs, String key) {
    final encoded = prefs?.getString(key);
    if (encoded == null || encoded.isEmpty) return const [];
    try {
      final decoded = jsonDecode(encoded);
      return decoded is List ? decoded : const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> _encodeList(
    SharedPreferences? prefs,
    String key,
    List<Object?> items,
  ) async {
    await prefs?.setString(key, jsonEncode(items));
  }
}
