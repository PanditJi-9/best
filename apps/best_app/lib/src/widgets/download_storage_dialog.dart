import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../download/download_storage.dart';
import '../labels.dart';
import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// Previews temp files, unreferenced download folders and old downloads, then
/// deletes only the categories the person checks after a confirmation.
Future<void> showDownloadStorageDialog(BuildContext context) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const DownloadStorageDialog(),
    );

class DownloadStorageDialog extends ConsumerStatefulWidget {
  const DownloadStorageDialog({super.key});

  @override
  ConsumerState<DownloadStorageDialog> createState() =>
      _DownloadStorageDialogState();
}

class _DownloadStorageDialogState extends ConsumerState<DownloadStorageDialog> {
  StorageCleanupReport? _report;
  bool _scanning = true;
  bool _deleting = false;
  bool _temp = false;
  bool _orphans = false;
  bool _old = false;
  String? _message;
  bool _messageError = false;

  @override
  void initState() {
    super.initState();
    unawaited(_scan());
  }

  Future<void> _scan() async {
    if (!mounted) return;
    setState(() {
      _scanning = true;
    });
    try {
      final repository = ref.read(repositoryProvider);
      final tasks = await repository.downloads();
      final root = ref.read(downloadRootProvider);
      final report = await scanDownloadStorage(
        downloadRoot: root,
        tasks: tasks,
      );
      if (!mounted) return;
      setState(() {
        _report = report;
        _scanning = false;
        if (report.tempItems == 0) _temp = false;
        if (report.orphanFolders.isEmpty) _orphans = false;
        if (report.oldTasks.isEmpty) _old = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _message = AppLocalizations.of(context).downloadStorageFailed;
        _messageError = true;
      });
    }
  }

  int get _selectedBytes {
    final report = _report;
    if (report == null) return 0;
    return (_temp ? report.tempBytes : 0) +
        (_orphans ? report.orphanBytes : 0) +
        (_old ? report.oldBytes : 0);
  }

  int get _selectedItems {
    final report = _report;
    if (report == null) return 0;
    return (_temp ? report.tempItems : 0) +
        (_orphans ? report.orphanFolders.length : 0) +
        (_old ? report.oldTasks.length : 0);
  }

  Future<void> _confirmAndDelete() async {
    final report = _report;
    if (report == null || _selectedItems == 0 || _deleting) return;
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.downloadStorageConfirmTitle),
        content: Text(l10n.downloadStorageConfirmBody),
        actions: [
          TextButton(
            key: const ValueKey('downloads-storage-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('downloads-storage-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _delete(report);
  }

  Future<void> _delete(StorageCleanupReport report) async {
    if (_deleting) return;
    setState(() {
      _deleting = true;
      _message = null;
      _messageError = false;
    });
    try {
      final manager = ref.read(downloadManagerProvider);
      final root = ref.read(downloadRootProvider);
      final outcome = await deleteSelectedStorage(
        report: report,
        temp: _temp,
        orphans: _orphans,
        old: _old,
        downloadRoot: root,
        manager: manager,
      );
      if (!mounted) return;
      if (_old && report.oldTasks.isNotEmpty) {
        ref.invalidate(downloadsProvider);
      }
      final l10n = AppLocalizations.of(context);
      setState(() {
        _message = outcome.failures > 0
            ? l10n.downloadStorageFailed
            : l10n.downloadStorageDone;
        _messageError = outcome.failures > 0;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _message = AppLocalizations.of(context).downloadStorageFailed;
          _messageError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
    if (mounted) await _scan();
  }

  Widget _option({
    required Key key,
    required bool value,
    required bool enabled,
    required String title,
    required String detail,
    required ValueChanged<bool> onChanged,
  }) {
    final theme = Theme.of(context);
    return CheckboxListTile(
      key: key,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: value && enabled,
      onChanged: _deleting || !enabled ? null : (next) => onChanged(next ?? false),
      title: Text(title, style: theme.textTheme.bodyMedium),
      subtitle: Text(
        detail,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.35,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final report = _report;
    final busy = _scanning || _deleting;
    final canDelete = !busy && report != null && _selectedItems > 0;

    return AlertDialog(
      key: const ValueKey('downloads-storage-dialog'),
      title: Text(l10n.downloadStorageTitle),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.downloadStorageBody,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 10),
              if (_scanning && report == null)
                Row(
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        l10n.downloadStorageScanning,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                )
              else if (report != null) ...[
                if (report.isEmpty && !_scanning)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      l10n.downloadStorageNothing,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                _option(
                  key: const ValueKey('downloads-storage-temp'),
                  value: _temp,
                  enabled: report.tempItems > 0 && !_scanning,
                  title: l10n.downloadStorageTemp,
                  detail: '${report.tempItems} · '
                      '${formatBytes(report.tempBytes)}',
                  onChanged: (value) => setState(() => _temp = value),
                ),
                _option(
                  key: const ValueKey('downloads-storage-orphans'),
                  value: _orphans,
                  enabled: report.orphanFolders.isNotEmpty && !_scanning,
                  title: l10n.downloadStorageOrphans,
                  detail: '${report.orphanFolders.length} · '
                      '${formatBytes(report.orphanBytes)}',
                  onChanged: (value) => setState(() => _orphans = value),
                ),
                _option(
                  key: const ValueKey('downloads-storage-old'),
                  value: _old,
                  enabled: report.oldTasks.isNotEmpty && !_scanning,
                  title: l10n.downloadStorageOld,
                  detail: '${report.oldTasks.length} · '
                      '${formatBytes(report.oldBytes)}\n'
                      '${l10n.downloadStorageOldDetail}',
                  onChanged: (value) => setState(() => _old = value),
                ),
                if (_deleting)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            l10n.downloadStorageScanning,
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _message!,
                    key: const ValueKey('downloads-storage-message'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _messageError
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('downloads-storage-rescan'),
          onPressed: busy ? null : _scan,
          child: Text(l10n.downloadStorageRescan),
        ),
        FilledButton(
          key: const ValueKey('downloads-storage-delete'),
          onPressed: canDelete ? _confirmAndDelete : null,
          child: Text(
            _selectedItems > 0
                ? '${l10n.downloadStorageDelete} (${formatBytes(_selectedBytes)})'
                : l10n.downloadStorageDelete,
          ),
        ),
        TextButton(
          key: const ValueKey('downloads-storage-close'),
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.done),
        ),
      ],
    );
  }
}
