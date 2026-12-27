import 'dart:convert';

import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';

/// Which parts of a backup document a restore should touch.
class BackupRestoreSelection {
  const BackupRestoreSelection({
    this.library = true,
    this.progress = true,
    this.reader = true,
    this.categories = true,
    this.sources = true,
    this.settings = false,
  });

  final bool library;
  final bool progress;
  final bool reader;
  final bool categories;
  final bool sources;
  final bool settings;

  bool get isEmpty =>
      !library &&
      !progress &&
      !reader &&
      !categories &&
      !sources &&
      !settings;

  BackupRestoreSelection copyWith({
    bool? library,
    bool? progress,
    bool? reader,
    bool? categories,
    bool? sources,
    bool? settings,
  }) {
    return BackupRestoreSelection(
      library: library ?? this.library,
      progress: progress ?? this.progress,
      reader: reader ?? this.reader,
      categories: categories ?? this.categories,
      sources: sources ?? this.sources,
      settings: settings ?? this.settings,
    );
  }

  /// Drops the sections a person did not pick before they reach the repository.
  BackupDocument filter(BackupDocument document) {
    final snapshot = document.snapshot;
    final keepSnapshot = library || progress;
    return BackupDocument(
      snapshot: LibrarySnapshot(
        media: library ? snapshot.media : const [],
        units: library ? snapshot.units : const [],
        progress: progress ? snapshot.progress : const [],
        activity: keepSnapshot ? snapshot.activity : const [],
        exportedAt: snapshot.exportedAt,
      ),
      sources: sources ? document.sources : const [],
      categories: categories ? document.categories : const [],
      reader: reader ? document.reader : const ReaderStateSnapshot(),
    );
  }
}

/// Reads the optional `appSettings` section embedded by [embedAppSettings].
Map<String, Object?>? appSettingsFromBackup(String raw) {
  try {
    final decoded = jsonDecode(raw.trim());
    if (decoded is! Map<String, Object?>) return null;
    final value = decoded['appSettings'];
    if (value is Map<String, Object?>) return value;
    if (value is Map<Object?, Object?>) {
      final result = <String, Object?>{};
      for (final entry in value.entries) {
        final key = entry.key;
        if (key is String) result[key] = entry.value;
      }
      return result;
    }
    return null;
  } catch (_) {
    return null;
  }
}

/// Adds an `appSettings` object next to the standard library backup fields.
/// Older readers ignore unknown keys, so the document stays compatible.
String embedAppSettings(String raw, Map<String, Object?> appSettings) {
  final decoded = jsonDecode(raw.trim());
  if (decoded is! Map<String, Object?>) return raw;
  decoded['appSettings'] = appSettings;
  return const JsonEncoder.withIndent('  ').convert(decoded);
}
