import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Per-filter optical settings saved separately for every colour-filter mode.
class ReaderFilterProfile {
  const ReaderFilterProfile({
    this.intensity = 0.35,
    this.contrast = 1.0,
    this.warmth = 0.0,
    this.brightness = 0,
  });

  final double intensity;
  final double contrast;
  final double warmth;
  final int brightness;

  ReaderFilterProfile copyWith({
    double? intensity,
    double? contrast,
    double? warmth,
    int? brightness,
  }) {
    return ReaderFilterProfile(
      intensity: intensity ?? this.intensity,
      contrast: contrast ?? this.contrast,
      warmth: warmth ?? this.warmth,
      brightness: brightness ?? this.brightness,
    );
  }

  Map<String, Object> toJson() => {
    'intensity': intensity,
    'contrast': contrast,
    'warmth': warmth,
    'brightness': brightness,
  };

  static ReaderFilterProfile fromJson(Object? value) {
    if (value is! Map) return const ReaderFilterProfile();
    final map = Map<String, dynamic>.from(value);
    double number(String key, double fallback) =>
        (map[key] as num?)?.toDouble() ?? fallback;
    return ReaderFilterProfile(
      intensity: number('intensity', 0.35).clamp(0.10, 0.85),
      contrast: number('contrast', 1.0).clamp(0.6, 1.6),
      warmth: number('warmth', 0.0).clamp(-1.0, 1.0),
      brightness: ((map['brightness'] as num?)?.toInt() ?? 0).clamp(-75, 0),
    );
  }
}

/// Local per-mode filter profiles. Kept beside the colour filter widget so the
/// main settings and work-profile stores stay unchanged.
abstract final class ReaderFilterProfiles {
  static const String key = 'reader_filter_profiles_v1';

  static Map<String, ReaderFilterProfile> load(SharedPreferences? prefs) {
    final raw = prefs?.getString(key);
    if (raw == null || raw.isEmpty) {
      return const <String, ReaderFilterProfile>{};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <String, ReaderFilterProfile>{};
      final result = <String, ReaderFilterProfile>{};
      decoded.forEach((dynamic mode, dynamic value) {
        if (mode is String) {
          result[mode] = ReaderFilterProfile.fromJson(value);
        }
      });
      return result;
    } catch (_) {
      return const <String, ReaderFilterProfile>{};
    }
  }

  static Future<void> save(
    SharedPreferences? prefs,
    String mode,
    ReaderFilterProfile profile,
  ) async {
    final current = Map<String, ReaderFilterProfile>.from(load(prefs));
    current[mode] = profile;
    await prefs?.setString(
      key,
      jsonEncode({
        for (final entry in current.entries) entry.key: entry.value.toJson(),
      }),
    );
  }
}
