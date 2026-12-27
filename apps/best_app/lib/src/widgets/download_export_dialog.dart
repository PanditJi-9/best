import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../download/download_archive.dart';
import '../labels.dart';
import '../l10n/generated/app_localizations.dart';

/// Packs the finished chapters of one work into a CBZ archive, then offers the
/// system share sheet or a copyable path. The export runs in this dialog, so
/// closing it early cancels nothing else in the app.
Future<void> showDownloadExportDialog(
  BuildContext context, {
  required List<DownloadTask> tasks,
  required String title,
}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DownloadExportDialog(tasks: tasks, title: title),
    );

class _DownloadExportDialog extends StatefulWidget {
  const _DownloadExportDialog({required this.tasks, required this.title});

  final List<DownloadTask> tasks;
  final String title;

  @override
  State<_DownloadExportDialog> createState() => _DownloadExportDialogState();
}

class _DownloadExportDialogState extends State<_DownloadExportDialog> {
  DownloadArchiveResult? _result;
  Object? _error;
  bool _empty = false;
  bool _sharing = false;
  bool _shareFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      final result = await exportDownloadedChaptersToCbz(
        tasks: widget.tasks,
        title: widget.title,
      );
      if (!mounted) return;
      setState(() => _result = result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _empty = error is DownloadArchiveException && error.empty;
      });
    }
  }

  Future<void> _share() async {
    final result = _result;
    if (result == null || _sharing) return;
    setState(() {
      _sharing = true;
      _shareFailed = false;
    });
    try {
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(ShareParams(
        files: [XFile(result.path, mimeType: 'application/vnd.comicbook+zip')],
        title: widget.title,
        subject: widget.title,
        sharePositionOrigin:
            box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
    } catch (_) {
      if (mounted) setState(() => _shareFailed = true);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final result = _result;
    final loading = result == null && _error == null;

    return AlertDialog(
      key: const ValueKey('download-export-dialog'),
      title: Text(l10n.downloadExportTitle),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              if (loading) ...[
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
                        l10n.downloadExportPreparing,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ] else if (result != null) ...[
                Row(
                  children: [
                    const Icon(Icons.check_circle_outline_rounded,
                        color: BestColors.jade, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.downloadExportDone,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${l10n.downloadExport} · ${l10n.downloadExportPages} '
                  '${result.pages} · ${formatBytes(result.bytes)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  result.fileName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.downloadExportSaved,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                SelectableText(
                  result.path,
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  l10n.downloadExportNote,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                if (_shareFailed) ...[
                  const SizedBox(height: 8),
                  Text(
                    l10n.downloadExportShareFailed,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ] else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.error_outline_rounded,
                        color: theme.colorScheme.error, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _empty
                            ? l10n.downloadExportEmpty
                            : l10n.downloadExportFailed,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (result != null)
          FilledButton.icon(
            key: const ValueKey('download-export-share'),
            onPressed: _sharing ? null : _share,
            icon: const Icon(Icons.ios_share_rounded, size: 18),
            label: Text(l10n.downloadExportShare),
          ),
        TextButton(
          key: const ValueKey('download-export-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(result != null ? l10n.done : l10n.cancel),
        ),
      ],
    );
  }
}
