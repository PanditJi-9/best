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

/// Result of importing a reader-local backup. `error` is null on success.
class ReaderDataImportResult {
  const ReaderDataImportResult({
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

/// Counts and approximate size of reader-owned SharedPreferences entries.
class ReaderStorageSummary {
  const ReaderStorageSummary({
    required this.totalKeys,
    required this.approxBytes,
    required this.prefs,
    required this.profiles,
    required this.notes,
    required this.history,
    required this.comfortA11y,
    required this.presets,
  });

  final int totalKeys;
  final int approxBytes;
  final int prefs;
  final int profiles;
  final int notes;
  final int history;
  final int comfortA11y;
  final int presets;
}

enum _ReaderCategory { prefs, profiles, notes, history, comfortA11y, presets }

/// Reader-only data lab: export, import, summarize and selectively clear the
/// `reader_*` SharedPreferences entries without touching the rest of the app.
abstract final class ReaderDataLabStore {
  static const String prefix = 'reader_';
  static const int exportVersion = 1;

  static const String errorInvalidJson = 'invalid-json';
  static const String errorInvalidFormat = 'invalid-format';
  static const String errorUnsupportedVersion = 'unsupported-version';
  static const String errorStorageUnavailable = 'storage-unavailable';

  static List<String> _sortedReaderKeys(SharedPreferences? prefs) {
    if (prefs == null) return const <String>[];
    final keys = prefs.getKeys().where((key) => key.startsWith(prefix)).toList()
      ..sort();
    return keys;
  }

  static bool _isPrimitive(Object? value) =>
      value is String || value is bool || value is int || value is double;

  static bool _isNotesKey(String key) =>
      key.startsWith('reader_notes_') ||
      key.startsWith('reader_bookmarks') ||
      key.startsWith('reader_recents_') ||
      key.startsWith('reader_positions');

  static bool _isHistoryKey(String key) =>
      key.startsWith('reader_history') ||
      key.startsWith('reader_daily_') ||
      key.startsWith('reader_session_');

  static bool _isPresetKey(String key) =>
      key.startsWith('reader_comfort_presets') ||
      key.startsWith('reader_filter_profiles');

  static bool _isProfileKey(String key) => key.startsWith('reader_profiles');

  static bool _isComfortA11yKey(String key) =>
      key.startsWith('reader_a11y_') ||
      key.startsWith('reader_comfort') ||
      key.startsWith('reader_bubble_') ||
      key.startsWith('reader_hud_') ||
      key.startsWith('reader_immersive_') ||
      key.startsWith('reader_zoom_');

  static _ReaderCategory _categoryOf(String key) {
    if (_isPresetKey(key)) return _ReaderCategory.presets;
    if (_isProfileKey(key)) return _ReaderCategory.profiles;
    if (_isNotesKey(key)) return _ReaderCategory.notes;
    if (_isHistoryKey(key)) return _ReaderCategory.history;
    if (_isComfortA11yKey(key)) return _ReaderCategory.comfortA11y;
    return _ReaderCategory.prefs;
  }

  /// Deterministic JSON backup of primitive reader-owned preferences.
  static String exportJson(SharedPreferences? prefs) {
    final values = <String, Object>{};
    for (final key in _sortedReaderKeys(prefs)) {
      final value = prefs?.get(key);
      if (value is String) {
        values[key] = value;
      } else if (value is bool) {
        values[key] = value;
      } else if (value is int) {
        values[key] = value;
      } else if (value is double) {
        values[key] = value;
      }
    }
    return jsonEncode(<String, Object>{
      'version': exportVersion,
      'keys': values,
    });
  }

  /// Applies reader-owned keys from a versioned JSON backup. Never throws.
  static ReaderDataImportResult importJson(
    SharedPreferences? prefs,
    String text,
  ) {
    if (prefs == null) {
      return const ReaderDataImportResult(error: errorStorageUnavailable);
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      return const ReaderDataImportResult(error: errorInvalidJson);
    }
    if (decoded is! Map<String, dynamic>) {
      return const ReaderDataImportResult(error: errorInvalidFormat);
    }
    final Object? version = decoded['version'];
    if (version is! int) {
      return const ReaderDataImportResult(error: errorInvalidFormat);
    }
    if (version != exportVersion) {
      return const ReaderDataImportResult(error: errorUnsupportedVersion);
    }
    final Object? rawKeys = decoded['keys'];
    if (rawKeys is! Map<String, dynamic>) {
      return const ReaderDataImportResult(error: errorInvalidFormat);
    }
    var added = 0;
    var updated = 0;
    var skipped = 0;
    for (final MapEntry<String, dynamic> entry in rawKeys.entries) {
      final key = entry.key;
      final Object? value = entry.value;
      if (key.isEmpty || !key.startsWith(prefix)) {
        skipped++;
        continue;
      }
      if (value is! String &&
          value is! bool &&
          value is! int &&
          value is! double) {
        skipped++;
        continue;
      }
      final existed = prefs.containsKey(key);
      if (value is String) {
        unawaited(prefs.setString(key, value));
      } else if (value is bool) {
        unawaited(prefs.setBool(key, value));
      } else if (value is int) {
        unawaited(prefs.setInt(key, value));
      } else if (value is double) {
        unawaited(prefs.setDouble(key, value));
      }
      if (existed) {
        updated++;
      } else {
        added++;
      }
    }
    return ReaderDataImportResult(added: added, updated: updated, skipped: skipped);
  }

  /// Reader key count, approximate encoded size and per-category counts.
  static ReaderStorageSummary storageSummary(SharedPreferences? prefs) {
    var approxBytes = 0;
    var prefsCount = 0;
    var profiles = 0;
    var notes = 0;
    var history = 0;
    var comfortA11y = 0;
    var presets = 0;
    final keys = _sortedReaderKeys(prefs);
    for (final key in keys) {
      switch (_categoryOf(key)) {
        case _ReaderCategory.prefs:
          prefsCount++;
        case _ReaderCategory.profiles:
          profiles++;
        case _ReaderCategory.notes:
          notes++;
        case _ReaderCategory.history:
          history++;
        case _ReaderCategory.comfortA11y:
          comfortA11y++;
        case _ReaderCategory.presets:
          presets++;
      }
      final value = prefs?.get(key);
      if (_isPrimitive(value)) {
        approxBytes += utf8
            .encode(jsonEncode(<String, Object?>{key: value}))
            .length;
      }
    }
    return ReaderStorageSummary(
      totalKeys: keys.length,
      approxBytes: approxBytes,
      prefs: prefsCount,
      profiles: profiles,
      notes: notes,
      history: history,
      comfortA11y: comfortA11y,
      presets: presets,
    );
  }

  static Future<int> _removeWhere(
    SharedPreferences? prefs,
    bool Function(String) test,
  ) async {
    if (prefs == null) return 0;
    final keys = prefs
        .getKeys()
        .where((key) => key.startsWith(prefix) && test(key))
        .toList();
    var removed = 0;
    for (final key in keys) {
      if (await prefs.remove(key)) removed++;
    }
    return removed;
  }

  /// Removes reading history, daily goals/insights and session counters.
  static Future<int> clearHistory(SharedPreferences? prefs) =>
      _removeWhere(prefs, _isHistoryKey);

  /// Removes notes, bookmarks, recents and saved positions.
  static Future<int> clearNotes(SharedPreferences? prefs) =>
      _removeWhere(prefs, _isNotesKey);

  /// Removes comfort presets and filter profiles.
  static Future<int> clearPresets(SharedPreferences? prefs) =>
      _removeWhere(prefs, _isPresetKey);

  /// Removes every accessibility preference (`reader_a11y_*`).
  static Future<int> clearA11y(SharedPreferences? prefs) =>
      _removeWhere(prefs, (key) => key.startsWith('reader_a11y_'));

  /// Resets all reader-local data; non-reader keys are untouched.
  static Future<int> clearAllReader(SharedPreferences? prefs) =>
      _removeWhere(prefs, (_) => true);
}

/// Sheet UI for backing up, importing and clearing reader-local data.
class ReaderDataLabSheet extends ConsumerStatefulWidget {
  const ReaderDataLabSheet({
    super.key,
    required this.media,
    this.onChanged,
  });

  final Media media;
  final VoidCallback? onChanged;

  @override
  ConsumerState<ReaderDataLabSheet> createState() => _ReaderDataLabSheetState();
}

class _ReaderDataLabSheetState extends ConsumerState<ReaderDataLabSheet> {
  final TextEditingController _importController = TextEditingController();
  String? _status;
  String _exportText = '';

  @override
  void dispose() {
    _importController.dispose();
    super.dispose();
  }

  String _statusText(AppLocalizations l10n, ReaderDataImportResult result) {
    final error = result.error;
    if (error == null) return l10n.readerDataLabImportSuccess;
    return switch (error) {
      ReaderDataLabStore.errorInvalidJson => l10n.readerDataLabImportInvalidJson,
      ReaderDataLabStore.errorUnsupportedVersion =>
        l10n.readerDataLabImportUnsupportedVersion,
      ReaderDataLabStore.errorStorageUnavailable =>
        l10n.readerDataLabImportStorageUnavailable,
      _ => l10n.readerDataLabImportInvalidFormat,
    };
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _copyJson() async {
    final json = ReaderDataLabStore.exportJson(ref.read(preferencesProvider));
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    setState(() {
      _exportText = json;
    });
    _snack(AppLocalizations.of(context).readerDataLabCopied);
  }

  void _importJson() {
    final l10n = AppLocalizations.of(context);
    final result = ReaderDataLabStore.importJson(
      ref.read(preferencesProvider),
      _importController.text,
    );
    setState(() {
      _status = _statusText(l10n, result);
      _exportText = '';
    });
    if (result.applied > 0) {
      widget.onChanged?.call();
    }
    if (result.error == null) {
      _snack(l10n.readerDataLabImportSuccess);
    } else {
      _snack(_statusText(l10n, result));
    }
  }

  Future<void> _confirmClear({
    required String title,
    required String body,
    required Future<int> Function(SharedPreferences? prefs) action,
  }) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            key: const ValueKey('reader-data-confirm-cancel'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.readerDataLabConfirmCancel),
          ),
          FilledButton(
            key: const ValueKey('reader-data-confirm-clear'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.readerDataLabConfirmClear),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await action(ref.read(preferencesProvider));
    if (!mounted) return;
    setState(() {
      _exportText = '';
    });
    widget.onChanged?.call();
    _snack(AppLocalizations.of(context).readerDataLabClearDone);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = ref.read(preferencesProvider);
    final summary = ReaderDataLabStore.storageSummary(prefs);
    final height = (MediaQuery.sizeOf(context).height * 0.92)
        .clamp(360.0, 860.0)
        .toDouble();
    final status = _status ?? l10n.readerDataLabImportReady;

    return SafeArea(
      key: const ValueKey('reader-data-sheet'),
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
                          l10n.readerDataLabTitle,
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
                    key: const ValueKey('reader-data-close'),
                    tooltip: l10n.readerDataLabClose,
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
                      l10n.readerDataLabSubtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: BestSpace.md),
                    Container(
                      key: const ValueKey('reader-data-summary'),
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
                            l10n.readerDataLabSummaryTitle,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: BestSpace.sm),
                          _summaryLine(
                            theme,
                            l10n.readerDataLabKeyCount,
                            '${summary.totalKeys}',
                          ),
                          _summaryLine(
                            theme,
                            l10n.readerDataLabSize,
                            '${summary.approxBytes} B',
                          ),
                          _summaryLine(
                            theme,
                            l10n.readerDataLabCategoryPrefs,
                            '${summary.prefs}',
                          ),
                          _summaryLine(
                            theme,
                            l10n.readerDataLabCategoryProfiles,
                            '${summary.profiles}',
                          ),
                          _summaryLine(
                            theme,
                            l10n.readerDataLabCategoryNotes,
                            '${summary.notes}',
                          ),
                          _summaryLine(
                            theme,
                            l10n.readerDataLabCategoryHistory,
                            '${summary.history}',
                          ),
                          _summaryLine(
                            theme,
                            l10n.readerDataLabCategoryComfort,
                            '${summary.comfortA11y}',
                          ),
                          _summaryLine(
                            theme,
                            l10n.readerDataLabCategoryPresets,
                            '${summary.presets}',
                          ),
                        ],
                      ),
                    ),
                    _section(theme, l10n.readerDataLabBackupSection),
                    Text(
                      l10n.readerDataLabBackupHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: BestSpace.sm),
                    _actionButton(
                      key: const ValueKey('reader-data-export'),
                      icon: Icons.upload_file_rounded,
                      label: l10n.readerDataLabExport,
                      onPressed: () => unawaited(_copyJson()),
                    ),
                    const SizedBox(height: BestSpace.xs),
                    _actionButton(
                      key: const ValueKey('reader-data-copy'),
                      icon: Icons.copy_rounded,
                      label: l10n.readerDataLabCopy,
                      onPressed: () => unawaited(_copyJson()),
                    ),
                    if (_exportText.isNotEmpty) ...[
                      const SizedBox(height: BestSpace.xs),
                      SelectableText(
                        _exportText,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    _section(theme, l10n.readerDataLabImportSection),
                    Text(
                      l10n.readerDataLabImportHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: BestSpace.sm),
                    TextField(
                      key: const ValueKey('reader-data-import-field'),
                      controller: _importController,
                      minLines: 2,
                      maxLines: 5,
                      style: theme.textTheme.bodySmall,
                      decoration: InputDecoration(
                        labelText: l10n.readerDataLabImportLabel,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(BestRadius.sm),
                        ),
                      ),
                    ),
                    const SizedBox(height: BestSpace.sm),
                    _actionButton(
                      key: const ValueKey('reader-data-import'),
                      icon: Icons.download_rounded,
                      label: l10n.readerDataLabImport,
                      onPressed: _importJson,
                    ),
                    const SizedBox(height: BestSpace.xs),
                    Text(
                      status,
                      key: const ValueKey('reader-data-import-status'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    _section(theme, l10n.readerDataLabClearSection),
                    Text(
                      l10n.readerDataLabClearHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: BestSpace.sm),
                    _clearButton(
                      theme,
                      key: const ValueKey('reader-data-clear-history'),
                      icon: Icons.history_rounded,
                      label: l10n.readerDataLabClearHistory,
                      onPressed: () => unawaited(
                        _confirmClear(
                          title: l10n.readerDataLabConfirmClearTitle,
                          body: l10n.readerDataLabClearDialogBody,
                          action: ReaderDataLabStore.clearHistory,
                        ),
                      ),
                    ),
                    const SizedBox(height: BestSpace.xs),
                    _clearButton(
                      theme,
                      key: const ValueKey('reader-data-clear-notes'),
                      icon: Icons.sticky_note_2_outlined,
                      label: l10n.readerDataLabClearNotes,
                      onPressed: () => unawaited(
                        _confirmClear(
                          title: l10n.readerDataLabConfirmClearTitle,
                          body: l10n.readerDataLabClearDialogBody,
                          action: ReaderDataLabStore.clearNotes,
                        ),
                      ),
                    ),
                    const SizedBox(height: BestSpace.xs),
                    _clearButton(
                      theme,
                      key: const ValueKey('reader-data-clear-presets'),
                      icon: Icons.tune_rounded,
                      label: l10n.readerDataLabClearPresets,
                      onPressed: () => unawaited(
                        _confirmClear(
                          title: l10n.readerDataLabConfirmClearTitle,
                          body: l10n.readerDataLabClearDialogBody,
                          action: ReaderDataLabStore.clearPresets,
                        ),
                      ),
                    ),
                    const SizedBox(height: BestSpace.xs),
                    _clearButton(
                      theme,
                      key: const ValueKey('reader-data-clear-a11y'),
                      icon: Icons.accessibility_new_rounded,
                      label: l10n.readerDataLabClearA11y,
                      onPressed: () => unawaited(
                        _confirmClear(
                          title: l10n.readerDataLabConfirmClearTitle,
                          body: l10n.readerDataLabClearDialogBody,
                          action: ReaderDataLabStore.clearA11y,
                        ),
                      ),
                    ),
                    const SizedBox(height: BestSpace.xs),
                    _clearButton(
                      theme,
                      key: const ValueKey('reader-data-clear-all'),
                      icon: Icons.delete_forever_rounded,
                      label: l10n.readerDataLabClearAll,
                      onPressed: () => unawaited(
                        _confirmClear(
                          title: l10n.readerDataLabResetAllTitle,
                          body: l10n.readerDataLabResetAllBody,
                          action: ReaderDataLabStore.clearAllReader,
                        ),
                      ),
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

  Widget _summaryLine(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: BestSpace.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: BestSpace.sm),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.lg, bottom: BestSpace.xs),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _actionButton({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        key: key,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(
            horizontal: BestSpace.md,
            vertical: BestSpace.sm,
          ),
          alignment: AlignmentDirectional.centerStart,
        ),
        onPressed: onPressed,
        child: Row(
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: BestSpace.sm),
            Expanded(
              child: Text(label, softWrap: true, maxLines: 2),
            ),
          ],
        ),
      ),
    );
  }

  Widget _clearButton(
    ThemeData theme, {
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        key: key,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(
            horizontal: BestSpace.md,
            vertical: BestSpace.sm,
          ),
          alignment: AlignmentDirectional.centerStart,
          foregroundColor: theme.colorScheme.error,
          side: BorderSide(color: theme.colorScheme.error),
        ),
        onPressed: onPressed,
        child: Row(
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: BestSpace.sm),
            Expanded(
              child: Text(label, softWrap: true, maxLines: 2),
            ),
          ],
        ),
      ),
    );
  }
}
