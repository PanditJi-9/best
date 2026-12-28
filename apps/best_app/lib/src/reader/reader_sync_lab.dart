import 'dart:async';
import 'dart:convert';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// Result of importing a reader sync bundle. `error` is null on success.
class ReaderSyncImportResult {
  const ReaderSyncImportResult({
    this.added = 0,
    this.updated = 0,
    this.skipped = 0,
    this.error,
  });

  final int added;
  final int updated;
  final int skipped;
  final String? error;

  int get applied => added + updated;
}

/// Lightweight summary of a bundle string without touching storage.
class ReaderBundleSummary {
  const ReaderBundleSummary({
    this.error,
    this.exportedAt = 0,
    this.keyCount = 0,
    this.approxBytes = 0,
    this.checksumPresent = false,
    this.checksumValid = false,
  });

  final String? error;
  final int exportedAt;
  final int keyCount;
  final int approxBytes;
  final bool checksumPresent;
  final bool checksumValid;

  bool get valid => error == null;
}

/// Persisted reader-only sync lab settings under `reader_sync_lab_*` plus
/// pure export/import, checksum and backup helpers.
abstract final class ReaderSyncLabStore {
  static const String prefix = 'reader_sync_lab_';
  static const String readerPrefix = 'reader_';
  static const String bundleFormat = 'best_reader_sync';
  static const int bundleVersion = 1;
  static const String redactedMarker = '[redacted]';

  static const String errorInvalidJson = 'invalid-json';
  static const String errorInvalidFormat = 'invalid-format';
  static const String errorUnsupportedVersion = 'unsupported-version';
  static const String errorChecksumMismatch = 'checksum-mismatch';
  static const String errorStorageUnavailable = 'storage-unavailable';

  static const String cadenceKey = 'reader_sync_lab_cadence_v1';
  static const String retentionKey = 'reader_sync_lab_backup_retention_v1';
  static const String includeSettingsKey =
      'reader_sync_lab_include_settings_v1';
  static const String includePresetsKey = 'reader_sync_lab_include_presets_v1';
  static const String includeNotesKey = 'reader_sync_lab_include_notes_v1';
  static const String includeBookmarksKey =
      'reader_sync_lab_include_bookmarks_v1';
  static const String includeHistoryKey = 'reader_sync_lab_include_history_v1';
  static const String includeGoalsKey = 'reader_sync_lab_include_goals_v1';
  static const String includeLabsKey = 'reader_sync_lab_include_labs_v1';
  static const String conflictPolicyKey =
      'reader_sync_lab_conflict_policy_v1';
  static const String redactTitlesKey = 'reader_sync_lab_redact_titles_v1';
  static const String redactNotesKey = 'reader_sync_lab_redact_notes_v1';
  static const String compactKey = 'reader_sync_lab_compact_v1';
  static const String prettyKey = 'reader_sync_lab_pretty_v1';
  static const String checksumKey = 'reader_sync_lab_checksum_v1';
  static const String historyDaysKey = 'reader_sync_lab_history_days_v1';
  static const String statsScopeKey = 'reader_sync_lab_stats_scope_v1';
  static const String sessionLimitKey = 'reader_sync_lab_session_limit_v1';
  static const String autoTrimKey = 'reader_sync_lab_auto_trim_v1';
  static const String shareToggleKey = 'reader_sync_lab_share_toggle_v1';
  static const String lastLabelKey = 'reader_sync_lab_last_label_v1';
  static const String backupsKey = 'reader_sync_lab_backups_v1';
  static const String statsKey = 'reader_sync_lab_stats_v1';

  static const List<String> cadenceOptions = <String>[
    'off',
    'launch',
    'daily',
    'weekly',
  ];
  static const String cadenceOff = 'off';
  static const List<int> retentionOptions = <int>[3, 5, 10];
  static const List<String> conflictOptions = <String>[
    'overwrite',
    'keep_local',
    'merge_newest',
  ];
  static const String conflictOverwrite = 'overwrite';
  static const String conflictKeepLocal = 'keep_local';
  static const String conflictMergeNewest = 'merge_newest';
  static const List<int> historyRetentionOptions = <int>[
    7,
    30,
    90,
    180,
    365,
    0,
  ];
  static const List<String> statsScopeOptions = <String>[
    'work',
    'device',
    'both',
  ];
  static const List<int> sessionLimitOptions = <int>[20, 50, 100];

  static const String defaultCadence = cadenceOff;
  static const int defaultRetention = 5;
  static const String defaultConflict = conflictOverwrite;
  static const int defaultHistoryDays = 90;
  static const String defaultStatsScope = 'device';
  static const int defaultSessionLimit = 50;

  static String _readChoice(
    SharedPreferences? prefs,
    String key,
    List<String> options,
    String fallback,
  ) {
    final raw = prefs?.getString(key);
    if (raw == null || !options.contains(raw)) return fallback;
    return raw;
  }

  static int _readIntChoice(
    SharedPreferences? prefs,
    String key,
    List<int> options,
    int fallback,
  ) {
    final raw = prefs?.getInt(key);
    if (raw == null || !options.contains(raw)) return fallback;
    return raw;
  }

  static String backupCadence(SharedPreferences? prefs) =>
      _readChoice(prefs, cadenceKey, cadenceOptions, defaultCadence);

  static int backupRetention(SharedPreferences? prefs) =>
      _readIntChoice(prefs, retentionKey, retentionOptions, defaultRetention);

  static bool includeSettings(SharedPreferences? prefs) =>
      prefs?.getBool(includeSettingsKey) ?? true;

  static bool includePresets(SharedPreferences? prefs) =>
      prefs?.getBool(includePresetsKey) ?? true;

  static bool includeNotes(SharedPreferences? prefs) =>
      prefs?.getBool(includeNotesKey) ?? true;

  static bool includeBookmarks(SharedPreferences? prefs) =>
      prefs?.getBool(includeBookmarksKey) ?? true;

  static bool includeHistory(SharedPreferences? prefs) =>
      prefs?.getBool(includeHistoryKey) ?? true;

  static bool includeGoals(SharedPreferences? prefs) =>
      prefs?.getBool(includeGoalsKey) ?? true;

  static bool includeLabs(SharedPreferences? prefs) =>
      prefs?.getBool(includeLabsKey) ?? true;

  static String conflictPolicy(SharedPreferences? prefs) => _readChoice(
    prefs,
    conflictPolicyKey,
    conflictOptions,
    defaultConflict,
  );

  static bool redactTitles(SharedPreferences? prefs) =>
      prefs?.getBool(redactTitlesKey) ?? false;

  static bool redactNotes(SharedPreferences? prefs) =>
      prefs?.getBool(redactNotesKey) ?? false;

  static bool compactExport(SharedPreferences? prefs) =>
      prefs?.getBool(compactKey) ?? false;

  static bool prettyJson(SharedPreferences? prefs) =>
      prefs?.getBool(prettyKey) ?? true;

  static bool checksumVerify(SharedPreferences? prefs) =>
      prefs?.getBool(checksumKey) ?? true;

  static int statsRetentionDays(SharedPreferences? prefs) => _readIntChoice(
    prefs,
    historyDaysKey,
    historyRetentionOptions,
    defaultHistoryDays,
  );

  static String statsScope(SharedPreferences? prefs) =>
      _readChoice(prefs, statsScopeKey, statsScopeOptions, defaultStatsScope);

  static int sessionLogLimit(SharedPreferences? prefs) => _readIntChoice(
    prefs,
    sessionLimitKey,
    sessionLimitOptions,
    defaultSessionLimit,
  );

  static bool autoTrimHistory(SharedPreferences? prefs) =>
      prefs?.getBool(autoTrimKey) ?? true;

  static bool shareExportTarget(SharedPreferences? prefs) =>
      prefs?.getBool(shareToggleKey) ?? false;

  static String lastBackupLabel(SharedPreferences? prefs) =>
      prefs?.getString(lastLabelKey) ?? '';

  static Future<void> _setBool(
    SharedPreferences? prefs,
    String key,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(key, value);
  }

  static Future<void> setBackupCadence(SharedPreferences? prefs, String value) async {
    if (prefs == null || !cadenceOptions.contains(value)) return;
    await prefs.setString(cadenceKey, value);
  }

  static Future<void> setBackupRetention(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !retentionOptions.contains(value)) return;
    await prefs.setInt(retentionKey, value);
  }

  static Future<void> setIncludeSettings(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, includeSettingsKey, value);

  static Future<void> setIncludePresets(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, includePresetsKey, value);

  static Future<void> setIncludeNotes(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, includeNotesKey, value);

  static Future<void> setIncludeBookmarks(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, includeBookmarksKey, value);

  static Future<void> setIncludeHistory(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, includeHistoryKey, value);

  static Future<void> setIncludeGoals(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, includeGoalsKey, value);

  static Future<void> setIncludeLabs(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, includeLabsKey, value);

  static Future<void> setConflictPolicy(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null || !conflictOptions.contains(value)) return;
    await prefs.setString(conflictPolicyKey, value);
  }

  static Future<void> setRedactTitles(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, redactTitlesKey, value);

  static Future<void> setRedactNotes(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, redactNotesKey, value);

  static Future<void> setCompactExport(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, compactKey, value);

  static Future<void> setPrettyJson(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, prettyKey, value);

  static Future<void> setChecksumVerify(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, checksumKey, value);

  static Future<void> setStatsRetentionDays(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !historyRetentionOptions.contains(value)) return;
    await prefs.setInt(historyDaysKey, value);
  }

  static Future<void> setStatsScope(SharedPreferences? prefs, String value) async {
    if (prefs == null || !statsScopeOptions.contains(value)) return;
    await prefs.setString(statsScopeKey, value);
  }

  static Future<void> setSessionLogLimit(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !sessionLimitOptions.contains(value)) return;
    await prefs.setInt(sessionLimitKey, value);
  }

  static Future<void> setAutoTrimHistory(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, autoTrimKey, value);

  static Future<void> setShareExportTarget(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, shareToggleKey, value);

  static Future<void> setLastBackupLabel(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(lastLabelKey, value);
  }

  static bool _isLabKey(String key) => key.contains('_lab_');

  static bool _isGoalKey(String key) => key.contains('goal');

  static bool _isBookmarkKey(String key) =>
      key.startsWith('reader_bookmarks') || key.startsWith('reader_bookmark_');

  static bool _isNoteCategoryKey(String key) =>
      key.startsWith('reader_notes') ||
      key.startsWith('reader_note_') ||
      key.startsWith('reader_annotations') ||
      key.startsWith('reader_highlights') ||
      key.startsWith('reader_recents') ||
      key.startsWith('reader_positions') ||
      key.startsWith('reader_comments');

  static bool _isPresetKey(String key) =>
      key.contains('preset') || key.contains('profile');

  static bool _isHistoryCategoryKey(String key) =>
      key.startsWith('reader_history') ||
      key.startsWith('reader_daily_') ||
      key.startsWith('reader_session_') ||
      key.startsWith('reader_streak');

  static bool _isTitleKey(String key) => key.contains('title');

  static bool _isNoteKey(String key) =>
      key.contains('note') ||
      key.contains('annotation') ||
      key.contains('highlight') ||
      key.contains('comment');

  static String _categoryOf(String key) {
    if (_isLabKey(key)) return 'labs';
    if (_isGoalKey(key)) return 'goals';
    if (_isBookmarkKey(key)) return 'bookmarks';
    if (_isNoteCategoryKey(key)) return 'notes';
    if (_isPresetKey(key)) return 'presets';
    if (_isHistoryCategoryKey(key)) return 'history';
    return 'settings';
  }

  static bool _includeCategory(SharedPreferences? prefs, String category) {
    switch (category) {
      case 'labs':
        return includeLabs(prefs);
      case 'goals':
        return includeGoals(prefs);
      case 'bookmarks':
        return includeBookmarks(prefs);
      case 'notes':
        return includeNotes(prefs);
      case 'presets':
        return includePresets(prefs);
      case 'history':
        return includeHistory(prefs);
      default:
        return includeSettings(prefs);
    }
  }

  static bool _isExportableKey(String key) =>
      key.length > readerPrefix.length &&
      key.startsWith(readerPrefix) &&
      !key.contains(' ') &&
      key != backupsKey &&
      key != statsKey;

  /// Sorted reader-owned keys included by the current include toggles.
  static List<String> filterReaderKeys(SharedPreferences? prefs) {
    if (prefs == null) return const <String>[];
    final keys = prefs
        .getKeys()
        .where(
          (String key) => _isExportableKey(key) && _includeCategory(prefs, _categoryOf(key)),
        )
        .toList()
      ..sort();
    return keys;
  }

  static bool _isJsonSafe(Object? value, [int depth = 0]) {
    if (depth > 8) return false;
    if (value == null ||
        value is String ||
        value is bool ||
        value is int ||
        value is double) {
      return true;
    }
    if (value is List<Object?>) {
      return value.every((Object? item) => _isJsonSafe(item, depth + 1));
    }
    if (value is Map<String, Object?>) {
      return value.entries.every(
        (MapEntry<String, Object?> entry) => _isJsonSafe(entry.value, depth + 1),
      );
    }
    return false;
  }

  /// Deterministic FNV-1a 32-bit checksum as 8 lowercase hex digits.
  static String checksum(String input) {
    var hash = 0x811c9dc5;
    for (final int byte in utf8.encode(input)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static Map<String, Object> _buildData(SharedPreferences? prefs) {
    final data = <String, Object>{};
    final redactTitlesOn = redactTitles(prefs);
    final redactNotesOn = redactNotes(prefs);
    for (final key in filterReaderKeys(prefs)) {
      final Object? raw = prefs?.get(key);
      if (raw is! String && raw is! bool && raw is! int && raw is! double) {
        continue;
      }
      if (raw is String &&
          ((redactTitlesOn && _isTitleKey(key)) ||
              (redactNotesOn && _isNoteKey(key)))) {
        data[key] = redactedMarker;
        continue;
      }
      if (raw is String) {
        data[key] = raw;
      } else if (raw is bool) {
        data[key] = raw;
      } else if (raw is int) {
        data[key] = raw;
      } else if (raw is double) {
        data[key] = raw;
      }
    }
    return data;
  }

  /// Serializes the selected reader keys into a versioned JSON envelope.
  static String? exportBundle(SharedPreferences? prefs, {DateTime? now}) {
    if (prefs == null) return null;
    final data = _buildData(prefs);
    final envelope = <String, Object>{
      'format': bundleFormat,
      'version': bundleVersion,
      'exportedAt': (now ?? DateTime.now()).millisecondsSinceEpoch,
    };
    if (checksumVerify(prefs)) {
      envelope['checksum'] = checksum(jsonEncode(data));
    }
    envelope['data'] = data;
    if (compactExport(prefs)) return jsonEncode(envelope);
    if (prettyJson(prefs)) {
      return const JsonEncoder.withIndent('  ').convert(envelope);
    }
    return jsonEncode(envelope);
  }

  /// Validates and summarizes a bundle string. Never throws.
  static ReaderBundleSummary previewBundle(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return const ReaderBundleSummary(error: errorInvalidJson);
    }
    if (decoded is! Map<String, Object?>) {
      return const ReaderBundleSummary(error: errorInvalidFormat);
    }
    if (decoded['format'] != bundleFormat) {
      return const ReaderBundleSummary(error: errorInvalidFormat);
    }
    final Object? version = decoded['version'];
    if (version is! int) {
      return const ReaderBundleSummary(error: errorInvalidFormat);
    }
    if (version != bundleVersion) {
      return const ReaderBundleSummary(error: errorUnsupportedVersion);
    }
    final Object? rawData = decoded['data'];
    if (rawData is! Map<String, Object?>) {
      return const ReaderBundleSummary(error: errorInvalidFormat);
    }
    final Object? exportedAtRaw = decoded['exportedAt'];
    final exportedAt = exportedAtRaw is int ? exportedAtRaw : 0;
    var keyCount = 0;
    var approxBytes = 0;
    for (final MapEntry<String, Object?> entry in rawData.entries) {
      if (!_isExportableKey(entry.key) || !_isJsonSafe(entry.value)) continue;
      keyCount++;
      approxBytes += utf8.encode(jsonEncode(<String, Object?>{entry.key: entry.value})).length;
    }
    final Object? expected = decoded['checksum'];
    final checksumPresent = expected is String;
    final checksumValid =
        expected is String && expected == checksum(jsonEncode(rawData));
    return ReaderBundleSummary(
      exportedAt: exportedAt,
      keyCount: keyCount,
      approxBytes: approxBytes,
      checksumPresent: checksumPresent,
      checksumValid: checksumValid,
    );
  }

  static bool _writeValue(SharedPreferences prefs, String key, Object? value) {
    if (value is String) {
      unawaited(prefs.setString(key, value));
      return true;
    }
    if (value is bool) {
      unawaited(prefs.setBool(key, value));
      return true;
    }
    if (value is int) {
      unawaited(prefs.setInt(key, value));
      return true;
    }
    if (value is double) {
      unawaited(prefs.setDouble(key, value));
      return true;
    }
    if (value is List<Object?> || value is Map<String, Object?>) {
      unawaited(prefs.setString(key, jsonEncode(value)));
      return true;
    }
    return false;
  }

  /// Applies a bundle to [prefs]. Never throws; non-reader keys are skipped.
  static ReaderSyncImportResult importBundle(
    SharedPreferences? prefs,
    String raw, {
    bool overwrite = true,
  }) {
    if (prefs == null) {
      return const ReaderSyncImportResult(error: errorStorageUnavailable);
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return const ReaderSyncImportResult(error: errorInvalidJson);
    }
    if (decoded is! Map<String, Object?>) {
      return const ReaderSyncImportResult(error: errorInvalidFormat);
    }
    if (decoded['format'] != bundleFormat) {
      return const ReaderSyncImportResult(error: errorInvalidFormat);
    }
    final Object? version = decoded['version'];
    if (version is! int) {
      return const ReaderSyncImportResult(error: errorInvalidFormat);
    }
    if (version != bundleVersion) {
      return const ReaderSyncImportResult(error: errorUnsupportedVersion);
    }
    final Object? rawData = decoded['data'];
    if (rawData is! Map<String, Object?>) {
      return const ReaderSyncImportResult(error: errorInvalidFormat);
    }
    if (checksumVerify(prefs)) {
      final Object? expected = decoded['checksum'];
      if (expected is String && expected != checksum(jsonEncode(rawData))) {
        return const ReaderSyncImportResult(error: errorChecksumMismatch);
      }
    }
    final policy = overwrite ? conflictPolicy(prefs) : conflictKeepLocal;
    var added = 0;
    var updated = 0;
    var skipped = 0;
    for (final MapEntry<String, Object?> entry in rawData.entries) {
      final key = entry.key;
      final value = entry.value;
      if (!_isExportableKey(key) || !_isJsonSafe(value)) {
        skipped++;
        continue;
      }
      final existed = prefs.containsKey(key);
      if (existed) {
        if (policy == conflictKeepLocal) {
          skipped++;
          continue;
        }
        if (policy == conflictMergeNewest) {
          final Object? existing = prefs.get(key);
          final keepLocal =
              existing is! String || value is! String || value.length < existing.length;
          if (keepLocal) {
            skipped++;
            continue;
          }
        }
      }
      if (!_writeValue(prefs, key, value)) {
        skipped++;
        continue;
      }
      if (existed) {
        updated++;
      } else {
        added++;
      }
    }
    return ReaderSyncImportResult(
      added: added,
      updated: updated,
      skipped: skipped,
    );
  }

  /// Local backup snapshots stored as a JSON list, newest first.
  static List<Map<String, Object?>> backups(SharedPreferences? prefs) {
    const empty = <Map<String, Object?>>[];
    final raw = prefs?.getString(backupsKey);
    if (raw == null || raw.isEmpty) return empty;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return empty;
    }
    if (decoded is! List<Object?>) return empty;
    return decoded
        .whereType<Map<String, Object?>>()
        .toList(growable: false);
  }

  /// Stores a local snapshot of the bundle, trimmed to the retention count.
  static Future<bool> saveBackup(
    SharedPreferences? prefs, {
    DateTime? now,
  }) async {
    if (prefs == null) return false;
    final bundle = exportBundle(prefs, now: now);
    if (bundle == null) return false;
    final entries = backups(prefs)
        .map((Map<String, Object?> entry) => Map<String, Object?>.from(entry))
        .toList();
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    entries.insert(0, <String, Object?>{
      'at': at,
      'keys': filterReaderKeys(prefs).length,
      'bytes': utf8.encode(bundle).length,
      'checksum': checksum(bundle),
    });
    final limit = backupRetention(prefs);
    final trimmed = entries.length > limit
        ? entries.sublist(0, limit)
        : entries;
    await prefs.setString(backupsKey, jsonEncode(trimmed));
    await bumpStats(prefs, backupsAdded: 1);
    return true;
  }

  static Map<String, int> stats(SharedPreferences? prefs) {
    const empty = <String, int>{'exports': 0, 'imports': 0, 'backups': 0};
    final raw = prefs?.getString(statsKey);
    if (raw == null || raw.isEmpty) return empty;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return empty;
    }
    if (decoded is! Map<String, Object?>) return empty;
    final map = decoded;
    int read(String key) {
      final Object? value = map[key];
      return value is int && value >= 0 ? value : 0;
    }

    return <String, int>{
      'exports': read('exports'),
      'imports': read('imports'),
      'backups': read('backups'),
    };
  }

  static Future<void> bumpStats(
    SharedPreferences? prefs, {
    int exports = 0,
    int imports = 0,
    int backupsAdded = 0,
  }) async {
    if (prefs == null) return;
    final current = stats(prefs);
    await prefs.setString(
      statsKey,
      jsonEncode(<String, int>{
        'exports': (current['exports'] ?? 0) + exports,
        'imports': (current['imports'] ?? 0) + imports,
        'backups': (current['backups'] ?? 0) + backupsAdded,
      }),
    );
  }

  /// Removes every `reader_sync_lab_*` key, leaving other data untouched.
  static Future<int> resetAll(SharedPreferences? prefs) async {
    if (prefs == null) return 0;
    final keys = prefs
        .getKeys()
        .where((String key) => key.startsWith(prefix))
        .toList();
    var removed = 0;
    for (final key in keys) {
      if (await prefs.remove(key)) removed++;
    }
    return removed;
  }

  static Future<bool> clearBackups(SharedPreferences? prefs) async {
    if (prefs == null) return false;
    return prefs.remove(backupsKey);
  }

  static Future<bool> resetStats(SharedPreferences? prefs) async {
    if (prefs == null) return false;
    return prefs.remove(statsKey);
  }
}

/// Compact preview of the current bundle size, key count and sync status.
class ReaderSyncLabPreview extends StatelessWidget {
  const ReaderSyncLabPreview({super.key, required this.prefs});

  final SharedPreferences? prefs;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final keys = ReaderSyncLabStore.filterReaderKeys(prefs);
    final bundle = ReaderSyncLabStore.exportBundle(prefs);
    final bytes = bundle == null ? 0 : utf8.encode(bundle).length;
    final backupCount = ReaderSyncLabStore.backups(prefs).length;
    final stats = ReaderSyncLabStore.stats(prefs);
    final status = bundle == null
        ? l10n.readerSyncLabImportStorageUnavailable
        : keys.isEmpty
        ? l10n.readerSyncLabPreviewEmpty
        : l10n.readerSyncLabPreviewReady;
    final smallStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    String line(String label, String value) => '$label: $value';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(BestSpace.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(BestRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.readerSyncLabPreviewTitle,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: BestSpace.xs),
          Text(
            line(l10n.readerSyncLabPreviewKeys, '${keys.length}'),
            style: smallStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            line(l10n.readerSyncLabPreviewSize, '$bytes B'),
            style: smallStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            line(l10n.readerSyncLabPreviewStatus, status),
            style: smallStyle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            line(
              l10n.readerSyncLabPreviewBackups,
              '$backupCount · ${l10n.readerSyncLabPreviewExports} '
                  '${stats['exports'] ?? 0} · ${l10n.readerSyncLabPreviewImports} '
                  '${stats['imports'] ?? 0}',
            ),
            style: smallStyle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// Reader sync lab sheet: bundle export/import, backup cadence and retention.
class ReaderSyncLabSheet extends ConsumerStatefulWidget {
  const ReaderSyncLabSheet({
    super.key,
    required this.media,
    this.onChanged,
    this.clock,
  });

  final Media media;
  final VoidCallback? onChanged;
  final DateTime Function()? clock;

  @override
  ConsumerState<ReaderSyncLabSheet> createState() => _ReaderSyncLabSheetState();
}

class _ReaderSyncLabSheetState extends ConsumerState<ReaderSyncLabSheet> {
  final TextEditingController _exportController = TextEditingController();
  final TextEditingController _importController = TextEditingController();
  final TextEditingController _labelController = TextEditingController();
  String _exportText = '';
  String? _status;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _labelController.text = ReaderSyncLabStore.lastBackupLabel(
      ref.read(preferencesProvider),
    );
  }

  @override
  void dispose() {
    _exportController.dispose();
    _importController.dispose();
    _labelController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    widget.onChanged?.call();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  String _errorText(AppLocalizations l10n, String error) {
    return switch (error) {
      ReaderSyncLabStore.errorInvalidJson => l10n.readerSyncLabImportInvalidJson,
      ReaderSyncLabStore.errorUnsupportedVersion =>
        l10n.readerSyncLabImportUnsupportedVersion,
      ReaderSyncLabStore.errorChecksumMismatch =>
        l10n.readerSyncLabImportChecksumMismatch,
      ReaderSyncLabStore.errorStorageUnavailable =>
        l10n.readerSyncLabImportStorageUnavailable,
      _ => l10n.readerSyncLabImportInvalidFormat,
    };
  }

  String _resultText(AppLocalizations l10n, ReaderSyncImportResult result) {
    final error = result.error;
    if (error != null) return _errorText(l10n, error);
    return '${l10n.readerSyncLabImportSuccess} · '
        '${l10n.readerSyncLabAdded} ${result.added} · '
        '${l10n.readerSyncLabUpdated} ${result.updated} · '
        '${l10n.readerSyncLabSkipped} ${result.skipped}';
  }

  Future<void> _run(Future<void> Function() action) async {
    await action();
    _refresh();
  }

  Future<void> _export() async {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.read(preferencesProvider);
    final bundle = ReaderSyncLabStore.exportBundle(prefs, now: _now());
    if (bundle == null) {
      _snack(l10n.readerSyncLabImportStorageUnavailable);
      return;
    }
    setState(() {
      _exportText = bundle;
      _exportController.text = bundle;
    });
    await ReaderSyncLabStore.bumpStats(prefs, exports: 1);
    _refresh();
  }

  Future<void> _copy() async {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.read(preferencesProvider);
    final bundle = _exportText.isNotEmpty
        ? _exportText
        : ReaderSyncLabStore.exportBundle(prefs, now: _now());
    if (bundle == null) {
      _snack(l10n.readerSyncLabImportStorageUnavailable);
      return;
    }
    await Clipboard.setData(ClipboardData(text: bundle));
    if (!mounted) return;
    setState(() {
      _exportText = bundle;
      _exportController.text = bundle;
    });
    _snack(l10n.readerSyncLabCopied);
  }

  void _import() {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.read(preferencesProvider);
    final result = ReaderSyncLabStore.importBundle(
      prefs,
      _importController.text,
    );
    if (result.applied > 0) {
      unawaited(ReaderSyncLabStore.bumpStats(prefs, imports: 1));
    }
    final message = _resultText(l10n, result);
    setState(() {
      _status = message;
    });
    if (result.applied > 0) {
      widget.onChanged?.call();
    }
    _snack(result.error == null ? l10n.readerSyncLabImportSuccess : message);
  }

  Future<void> _backupNow() async {
    final l10n = AppLocalizations.of(context);
    final saved = await ReaderSyncLabStore.saveBackup(
      ref.read(preferencesProvider),
      now: _now(),
    );
    if (!mounted) return;
    _refresh();
    _snack(saved ? l10n.readerSyncLabBackupSaved : l10n.readerSyncLabImportStorageUnavailable);
  }

  Future<void> _clearBackups() async {
    final l10n = AppLocalizations.of(context);
    await ReaderSyncLabStore.clearBackups(ref.read(preferencesProvider));
    _refresh();
    _snack(l10n.readerSyncLabBackupsCleared);
  }

  Future<void> _resetStats() async {
    final l10n = AppLocalizations.of(context);
    await ReaderSyncLabStore.resetStats(ref.read(preferencesProvider));
    _refresh();
    _snack(l10n.readerSyncLabStatsReset);
  }

  Future<void> _resetAll() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.readerSyncLabConfirmTitle),
        content: Text(l10n.readerSyncLabConfirmBody),
        actions: [
          TextButton(
            key: const ValueKey('reader-sync-confirm-cancel'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.readerSyncLabConfirmCancel),
          ),
          FilledButton(
            key: const ValueKey('reader-sync-confirm-reset'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.readerSyncLabConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ReaderSyncLabStore.resetAll(ref.read(preferencesProvider));
    if (!mounted) return;
    setState(() {
      _exportText = '';
      _exportController.clear();
      _labelController.clear();
    });
    _refresh();
    _snack(l10n.readerSyncLabResetDone);
  }

  Future<void> _setToggle(String key, bool value) async {
    final prefs = ref.read(preferencesProvider);
    switch (key) {
      case 'settings':
        await ReaderSyncLabStore.setIncludeSettings(prefs, value);
        break;
      case 'presets':
        await ReaderSyncLabStore.setIncludePresets(prefs, value);
        break;
      case 'notes':
        await ReaderSyncLabStore.setIncludeNotes(prefs, value);
        break;
      case 'bookmarks':
        await ReaderSyncLabStore.setIncludeBookmarks(prefs, value);
        break;
      case 'history':
        await ReaderSyncLabStore.setIncludeHistory(prefs, value);
        break;
      case 'goals':
        await ReaderSyncLabStore.setIncludeGoals(prefs, value);
        break;
      case 'labs':
        await ReaderSyncLabStore.setIncludeLabs(prefs, value);
        break;
      case 'redact-titles':
        await ReaderSyncLabStore.setRedactTitles(prefs, value);
        break;
      case 'redact-notes':
        await ReaderSyncLabStore.setRedactNotes(prefs, value);
        break;
      case 'compact':
        await ReaderSyncLabStore.setCompactExport(prefs, value);
        break;
      case 'pretty':
        await ReaderSyncLabStore.setPrettyJson(prefs, value);
        break;
      case 'checksum':
        await ReaderSyncLabStore.setChecksumVerify(prefs, value);
        break;
      case 'auto-trim':
        await ReaderSyncLabStore.setAutoTrimHistory(prefs, value);
        break;
      case 'share':
        await ReaderSyncLabStore.setShareExportTarget(prefs, value);
        break;
      default:
        return;
    }
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = ref.watch(preferencesProvider);
    final height = (MediaQuery.sizeOf(context).height * 0.92)
        .clamp(360.0, 860.0)
        .toDouble();
    final status = _status ?? l10n.readerSyncLabImportReady;
    final cadence = ReaderSyncLabStore.backupCadence(prefs);
    final retention = ReaderSyncLabStore.backupRetention(prefs);
    final policy = ReaderSyncLabStore.conflictPolicy(prefs);
    final historyDays = ReaderSyncLabStore.statsRetentionDays(prefs);
    final scope = ReaderSyncLabStore.statsScope(prefs);
    final sessionLimit = ReaderSyncLabStore.sessionLogLimit(prefs);
    final backupCount = ReaderSyncLabStore.backups(prefs).length;

    String cadenceLabel(String value) => switch (value) {
      'launch' => l10n.readerSyncLabCadenceLaunch,
      'daily' => l10n.readerSyncLabCadenceDaily,
      'weekly' => l10n.readerSyncLabCadenceWeekly,
      _ => l10n.readerSyncLabCadenceOff,
    };
    String conflictLabel(String value) => switch (value) {
      ReaderSyncLabStore.conflictKeepLocal => l10n.readerSyncLabConflictKeepLocal,
      ReaderSyncLabStore.conflictMergeNewest =>
        l10n.readerSyncLabConflictMergeNewest,
      _ => l10n.readerSyncLabConflictOverwrite,
    };
    String scopeLabel(String value) => switch (value) {
      'work' => l10n.readerSyncLabScopeWork,
      'both' => l10n.readerSyncLabScopeBoth,
      _ => l10n.readerSyncLabScopeDevice,
    };
    String historyLabel(int days) => days <= 0
        ? l10n.readerSyncLabForever
        : '$days ${l10n.readerSyncLabDays}';

    return SafeArea(
      key: const ValueKey('reader-sync-sheet'),
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                BestSpace.xl,
                BestSpace.sm,
                BestSpace.sm,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.readerSyncLabTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.media.displayTitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('reader-sync-close'),
                    tooltip: l10n.readerSyncLabClose,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  BestSpace.xl,
                  BestSpace.sm,
                  BestSpace.xl,
                  BestSpace.xl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.readerSyncLabSubtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: BestSpace.md),
                    ReaderSyncLabPreview(
                      key: const ValueKey('reader-sync-preview'),
                      prefs: prefs,
                    ),
                    _section(theme, l10n.readerSyncLabBundleSection),
                    Text(
                      l10n.readerSyncLabBundleHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: BestSpace.sm),
                    TextField(
                      key: const ValueKey('reader-sync-export-field'),
                      controller: _exportController,
                      readOnly: true,
                      minLines: 2,
                      maxLines: 3,
                      style: theme.textTheme.bodySmall,
                      decoration: InputDecoration(
                        labelText: l10n.readerSyncLabExportField,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: BestSpace.sm),
                    Wrap(
                      spacing: BestSpace.sm,
                      runSpacing: BestSpace.xs,
                      children: [
                        FilledButton.icon(
                          key: const ValueKey('reader-sync-export'),
                          onPressed: () => unawaited(_export()),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          icon: const Icon(Icons.upload_rounded, size: 18),
                          label: Text(
                            l10n.readerSyncLabExport,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('reader-sync-copy'),
                          onPressed: () => unawaited(_copy()),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: Text(
                            l10n.readerSyncLabCopy,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: BestSpace.md),
                    TextField(
                      key: const ValueKey('reader-sync-import-field'),
                      controller: _importController,
                      minLines: 2,
                      maxLines: 4,
                      style: theme.textTheme.bodySmall,
                      decoration: InputDecoration(
                        labelText: l10n.readerSyncLabImportField,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: BestSpace.sm),
                    Wrap(
                      spacing: BestSpace.sm,
                      runSpacing: BestSpace.xs,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('reader-sync-import'),
                          onPressed: _import,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: Text(
                            l10n.readerSyncLabImport,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: BestSpace.xs),
                    Text(
                      status,
                      key: const ValueKey('reader-sync-status'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    _section(theme, l10n.readerSyncLabCadenceSection),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderSyncLabStore.cadenceOptions)
                          _choice(
                            key: ValueKey('reader-sync-cadence-$option'),
                            label: cadenceLabel(option),
                            selected: cadence == option,
                            onSelected: () => unawaited(
                              _run(
                                () => ReaderSyncLabStore.setBackupCadence(
                                  ref.read(preferencesProvider),
                                  option,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    _section(theme, l10n.readerSyncLabRetentionSection),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderSyncLabStore.retentionOptions)
                          _choice(
                            key: ValueKey('reader-sync-retention-$option'),
                            label: '$option ${l10n.readerSyncLabBackupsUnit}',
                            selected: retention == option,
                            onSelected: () => unawaited(
                              _run(
                                () => ReaderSyncLabStore.setBackupRetention(
                                  ref.read(preferencesProvider),
                                  option,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    _section(theme, l10n.readerSyncLabIncludeSection),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-settings'),
                      title: l10n.readerSyncLabIncludeSettings,
                      value: ReaderSyncLabStore.includeSettings(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('settings', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-presets'),
                      title: l10n.readerSyncLabIncludePresets,
                      value: ReaderSyncLabStore.includePresets(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('presets', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-notes'),
                      title: l10n.readerSyncLabIncludeNotes,
                      value: ReaderSyncLabStore.includeNotes(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('notes', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-bookmarks'),
                      title: l10n.readerSyncLabIncludeBookmarks,
                      value: ReaderSyncLabStore.includeBookmarks(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('bookmarks', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-history'),
                      title: l10n.readerSyncLabIncludeHistory,
                      value: ReaderSyncLabStore.includeHistory(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('history', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-goals'),
                      title: l10n.readerSyncLabIncludeGoals,
                      value: ReaderSyncLabStore.includeGoals(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('goals', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-labs'),
                      title: l10n.readerSyncLabIncludeLabs,
                      value: ReaderSyncLabStore.includeLabs(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('labs', value)),
                    ),
                    _section(theme, l10n.readerSyncLabConflictSection),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderSyncLabStore.conflictOptions)
                          _choice(
                            key: ValueKey('reader-sync-conflict-$option'),
                            label: conflictLabel(option),
                            selected: policy == option,
                            onSelected: () => unawaited(
                              _run(
                                () => ReaderSyncLabStore.setConflictPolicy(
                                  ref.read(preferencesProvider),
                                  option,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    _section(theme, l10n.readerSyncLabFormatSection),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-redact-titles'),
                      title: l10n.readerSyncLabRedactTitles,
                      value: ReaderSyncLabStore.redactTitles(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('redact-titles', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-redact-notes'),
                      title: l10n.readerSyncLabRedactNotes,
                      value: ReaderSyncLabStore.redactNotes(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('redact-notes', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-compact'),
                      title: l10n.readerSyncLabCompact,
                      value: ReaderSyncLabStore.compactExport(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('compact', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-pretty'),
                      title: l10n.readerSyncLabPretty,
                      value: ReaderSyncLabStore.prettyJson(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('pretty', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-checksum'),
                      title: l10n.readerSyncLabChecksum,
                      value: ReaderSyncLabStore.checksumVerify(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('checksum', value)),
                    ),
                    _section(theme, l10n.readerSyncLabHistorySection),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderSyncLabStore.historyRetentionOptions)
                          _choice(
                            key: ValueKey('reader-sync-history-$option'),
                            label: historyLabel(option),
                            selected: historyDays == option,
                            onSelected: () => unawaited(
                              _run(
                                () => ReaderSyncLabStore.setStatsRetentionDays(
                                  ref.read(preferencesProvider),
                                  option,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-auto-trim'),
                      title: l10n.readerSyncLabAutoTrim,
                      value: ReaderSyncLabStore.autoTrimHistory(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('auto-trim', value)),
                    ),
                    _section(theme, l10n.readerSyncLabStatsSection),
                    Text(
                      l10n.readerSyncLabStatsScope,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: BestSpace.xs),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderSyncLabStore.statsScopeOptions)
                          _choice(
                            key: ValueKey('reader-sync-scope-$option'),
                            label: scopeLabel(option),
                            selected: scope == option,
                            onSelected: () => unawaited(
                              _run(
                                () => ReaderSyncLabStore.setStatsScope(
                                  ref.read(preferencesProvider),
                                  option,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: BestSpace.sm),
                    Text(
                      l10n.readerSyncLabSessionLimit,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: BestSpace.xs),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderSyncLabStore.sessionLimitOptions)
                          _choice(
                            key: ValueKey('reader-sync-limit-$option'),
                            label: '$option ${l10n.readerSyncLabSessionsUnit}',
                            selected: sessionLimit == option,
                            onSelected: () => unawaited(
                              _run(
                                () => ReaderSyncLabStore.setSessionLogLimit(
                                  ref.read(preferencesProvider),
                                  option,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: BestSpace.sm),
                    TextField(
                      key: const ValueKey('reader-sync-last-label'),
                      controller: _labelController,
                      maxLength: 48,
                      decoration: InputDecoration(
                        labelText: l10n.readerSyncLabLastBackup,
                        hintText: l10n.readerSyncLabLastBackupHint,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (value) => unawaited(
                        ReaderSyncLabStore.setLastBackupLabel(
                          ref.read(preferencesProvider),
                          value,
                        ),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-sync-toggle-share'),
                      title: l10n.readerSyncLabShareTarget,
                      subtitle: l10n.readerSyncLabShareHint,
                      value: ReaderSyncLabStore.shareExportTarget(prefs),
                      onChanged: (value) =>
                          unawaited(_setToggle('share', value)),
                    ),
                    _section(theme, l10n.readerSyncLabActionsSection),
                    Text(
                      '${l10n.readerSyncLabPreviewBackups}: $backupCount',
                      key: const ValueKey('reader-sync-backup-count'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: BestSpace.sm),
                    Wrap(
                      spacing: BestSpace.sm,
                      runSpacing: BestSpace.xs,
                      children: [
                        _actionButton(
                          key: const ValueKey('reader-sync-backup-now'),
                          icon: Icons.save_rounded,
                          label: l10n.readerSyncLabBackupNow,
                          onPressed: () => unawaited(_backupNow()),
                        ),
                        _actionButton(
                          key: const ValueKey('reader-sync-clear-backups'),
                          icon: Icons.delete_sweep_rounded,
                          label: l10n.readerSyncLabClearBackups,
                          onPressed: () => unawaited(_clearBackups()),
                        ),
                        _actionButton(
                          key: const ValueKey('reader-sync-reset-stats'),
                          icon: Icons.bar_chart_rounded,
                          label: l10n.readerSyncLabResetStats,
                          onPressed: () => unawaited(_resetStats()),
                        ),
                        _actionButton(
                          key: const ValueKey('reader-sync-reset'),
                          icon: Icons.restart_alt_rounded,
                          label: l10n.readerSyncLabReset,
                          onPressed: () => unawaited(_resetAll()),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.lg, bottom: BestSpace.sm),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _choice({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    return ChoiceChip(
      key: key,
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onSelected(),
    );
  }

  Widget _switchTile({
    required Key key,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile.adaptive(
      key: key,
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: onChanged,
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
    );
  }

  Widget _actionButton({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: BestSpace.xs),
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}
