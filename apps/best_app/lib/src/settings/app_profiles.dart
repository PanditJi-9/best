/// A named settings preset (night reading, work, kids) kept in preferences.
///
/// Library data is never duplicated per profile: only preferences move.
class AppProfile {
  const AppProfile({
    required this.id,
    required this.name,
    this.settings = const <String, Object?>{},
    this.themePreset,
  });

  final String id;

  /// Empty for the built-in default profile, which is displayed with a
  /// localized name.
  final String name;
  final Map<String, Object?> settings;
  final String? themePreset;

  bool get isDefault => id == defaultId;
  static const String defaultId = 'default';

  AppProfile copyWith({
    String? name,
    Map<String, Object?>? settings,
    String? themePreset,
  }) {
    return AppProfile(
      id: id,
      name: name ?? this.name,
      settings: settings ?? this.settings,
      themePreset: themePreset ?? this.themePreset,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        if (settings.isNotEmpty) 'settings': settings,
        if (themePreset != null) 'preset': themePreset,
      };

  static AppProfile? fromJson(Object? raw) {
    if (raw is! Map<String, Object?>) return null;
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final settingsRaw = raw['settings'];
    return AppProfile(
      id: id,
      name: raw['name']?.toString() ?? '',
      settings: settingsRaw is Map<String, Object?>
          ? Map<String, Object?>.unmodifiable(settingsRaw)
          : const <String, Object?>{},
      themePreset: raw['preset']?.toString(),
    );
  }
}
