import 'dart:async';
import 'dart:io';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import '../screens/epub_reader_screen.dart';
import 'archive_repair.dart';
import 'document_models.dart';
import 'document_opener.dart';
import 'document_parsers.dart';
import 'document_store.dart';
import 'document_tabs_screen.dart';
import 'document_widgets.dart';
import 'local_folder.dart';

/// Local bookshelf for EPUB, CBZ and TXT files: cover grid, details view,
/// linked folder auto-import, archive repair and JSON backup/restore.
class LocalBookshelfScreen extends StatefulWidget {
  const LocalBookshelfScreen({super.key});

  @override
  State<LocalBookshelfScreen> createState() => _LocalBookshelfScreenState();
}

class _LocalBookshelfScreenState extends State<LocalBookshelfScreen> {
  DocumentRepository? _repo;
  List<LocalDocument> _docs = const <LocalDocument>[];
  Map<String, DocumentState> _states = const <String, DocumentState>{};
  bool _loading = true;
  bool _scanning = false;
  bool _missingFolder = false;
  Timer? _watchTimer;

  @override
  void initState() {
    super.initState();
    _startWatch();
    unawaited(_load());
  }

  @override
  void dispose() {
    _watchTimer?.cancel();
    super.dispose();
  }

  void _startWatch() {
    _watchTimer?.cancel();
    _watchTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (!mounted || _scanning || _repo == null) return;
      if (_repo!.linkedFolder == null) return;
      unawaited(_scanLinked(silent: true));
    });
  }

  Future<void> _load() async {
    final repo = _repo ?? await DocumentRepository.load();
    if (!mounted) return;
    _repo = repo;
    var missing = false;
    if (repo.linkedFolder != null) {
      final outcome = await syncLinkedFolder(repo);
      missing = outcome.missing;
    }
    if (!mounted) return;
    final states = repo.allStates();
    setState(() {
      _docs = repo.documents;
      _states = states;
      _missingFolder = missing;
      _loading = false;
    });
  }

  Future<void> _scanLinked({bool silent = false}) async {
    final repo = _repo;
    if (repo == null || _scanning) return;
    if (repo.linkedFolder == null) {
      if (!silent && mounted) {
        _snack(AppLocalizations.of(context).docFolderNone);
      }
      return;
    }
    setState(() => _scanning = true);
    final outcome = await syncLinkedFolder(repo);
    if (!mounted) return;
    final states = repo.allStates();
    setState(() {
      _scanning = false;
      _missingFolder = outcome.missing;
      _docs = repo.documents;
      _states = states;
    });
    if (silent) return;
    final l10n = AppLocalizations.of(context);
    if (outcome.missing) {
      _snack(l10n.docFolderMissing);
    } else if (outcome.added > 0) {
      _snack('${l10n.docFolderImported}: ${outcome.added}');
    } else {
      _snack(l10n.docFolderScanned);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickAndOpenFile() async {
    await LocalArchivePicker.pickAndOpen(context);
    if (mounted) unawaited(_load());
  }

  Future<void> _editFolder() async {
    final repo = _repo;
    if (repo == null) return;
    final current = repo.linkedFolder;
    final controller = TextEditingController(text: current?.path ?? '');
    final action = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        final l10n = AppLocalizations.of(dialogContext);
        final theme = Theme.of(dialogContext);
        return StatefulBuilder(
          builder: (BuildContext sheetContext, StateSetter setDialogState) {
            return AlertDialog(
              title: Text(l10n.docFolderLink),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      l10n.docFolderWatchNote,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: BestSpace.md),
                    TextField(
                      key: const ValueKey('doc-folder-path'),
                      controller: controller,
                      decoration: InputDecoration(
                        labelText: l10n.docFolderLinked,
                        hintText: l10n.docFolderPathHint,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: BestSpace.sm),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton.icon(
                        key: const ValueKey('doc-folder-downloads'),
                        onPressed: () async {
                          final path = await defaultDownloadsPath();
                          if (!sheetContext.mounted) return;
                          controller.text = path;
                          setDialogState(() {});
                        },
                        icon: const Icon(Icons.download_outlined, size: 18),
                        label: Text(l10n.docFolderUseDownloads),
                      ),
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                if (current != null)
                  TextButton(
                    key: const ValueKey('doc-folder-unlink'),
                    onPressed: () => Navigator.of(sheetContext).pop('unlink'),
                    child: Text(l10n.docFolderUnlink),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  key: const ValueKey('doc-folder-save'),
                  onPressed: () => Navigator.of(sheetContext).pop('link'),
                  child: Text(l10n.docFolderLink),
                ),
              ],
            );
          },
        );
      },
    );
    if (action == null || !mounted) {
      controller.dispose();
      return;
    }
    if (action == 'unlink') {
      await repo.setLinkedFolder(null);
      controller.dispose();
      if (mounted) unawaited(_load());
      return;
    }
    final path = controller.text.trim();
    controller.dispose();
    if (path.isEmpty || !Directory(path).existsSync()) {
      _snack(AppLocalizations.of(context).docFolderInvalid);
      return;
    }
    await repo.setLinkedFolder(
      LinkedFolder(
        path: path,
        lastScanAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    final outcome = await syncLinkedFolder(repo);
    if (!mounted) return;
    final states = repo.allStates();
    setState(() {
      _docs = repo.documents;
      _states = states;
      _missingFolder = outcome.missing;
    });
    final l10n = AppLocalizations.of(context);
    _snack(
      outcome.added > 0
          ? '${l10n.docFolderSaved} · ${l10n.docFolderImported}: ${outcome.added}'
          : l10n.docFolderSaved,
    );
  }

  Future<void> _openBackup() async {
    final action = await showLibraryBackupMenu(context);
    if (!mounted || action == null) return;
    final repo = _repo;
    if (repo == null) return;
    if (action == 'export') {
      await exportLibraryBackup(context, repo);
      return;
    }
    if (action == 'import') {
      await showLibraryBackupImportDialog(
        context,
        repo: repo,
        onChanged: () {
          if (mounted) unawaited(_load());
        },
      );
    }
  }

  Future<void> _openDoc(LocalDocument doc) async {
    await openDocument(context, doc);
    if (mounted) unawaited(_load());
  }

  Future<void> _openInTabs(LocalDocument doc) async {
    await openDocumentsInTabs(
      context,
      documents: <LocalDocument>[doc],
    );
    if (mounted) unawaited(_load());
  }

  Future<void> _removeDoc(LocalDocument doc) async {
    final repo = _repo;
    if (repo == null) return;
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDocumentConfirmDialog(
      context,
      title: l10n.docRemoveFromShelf,
      body: l10n.docRemoveBody,
      confirmLabel: l10n.docRemoveFromShelf,
    );
    if (!confirmed || !mounted) return;
    await repo.removeDocument(doc.id);
    if (!mounted) return;
    _snack(l10n.docRemoved);
    unawaited(_load());
  }

  Future<void> _repairDoc(LocalDocument doc) async {
    if (doc.kind == LocalDocKind.txt) return;
    final report = repairArchiveSync(path: doc.path, kind: doc.kind);
    if (!mounted) return;
    await showRepairReportDialog(
      context,
      report: report,
      onOpenRepaired: report.outputPath == null
          ? null
          : () {
              if (!mounted) return;
              final outputPath = report.outputPath!;
              unawaited(
                openLocalPath(context, outputPath).then((_) {
                  if (mounted) unawaited(_load());
                }),
              );
            },
    );
    if (mounted) unawaited(_load());
  }

  void _showDetails(LocalDocument doc) {
    final state = _states[doc.id] ?? DocumentState.empty;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        final l10n = AppLocalizations.of(sheetContext);
        final theme = Theme.of(sheetContext);
        final units = doc.totalUnits;
        final unitLabel = doc.kind == LocalDocKind.cbz
            ? l10n.docUnitsPages
            : l10n.docUnitsChapters;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              BestSpace.xl,
              0,
              BestSpace.xl,
              BestSpace.xl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  doc.title,
                  style: theme.textTheme.titleLarge,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (doc.author != null && doc.author!.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: BestSpace.xs),
                    child: Text(
                      doc.author!.trim(),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: BestSpace.md),
                Text(
                  l10n.docDetails,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: BestSpace.sm),
                _detailRow(
                  l10n.docDetailKind,
                  documentKindLabel(l10n, doc.kind),
                ),
                _detailRow(
                  l10n.docDetailSize,
                  _formatBytes(doc.sizeBytes),
                ),
                if (units != null && units > 0)
                  _detailRow(l10n.docDetailUnits, '$units $unitLabel'),
                _detailRow(
                  l10n.docDetailAdded,
                  _formatDate(doc.addedAt),
                ),
                if (doc.lastOpenedAt != null && doc.lastOpenedAt! > 0)
                  _detailRow(
                    l10n.docDetailLastRead,
                    _formatDate(doc.lastOpenedAt!),
                  ),
                _detailRow(
                  l10n.docDetailProgress,
                  _progressLabel(l10n, doc, state),
                ),
                _detailRow(
                  l10n.docBookmarkCount,
                  '${state.bookmarks.length}',
                ),
                _detailRow(l10n.docNoteCount, '${state.notes.length}'),
                const SizedBox(height: BestSpace.xs),
                Text(
                  l10n.docDetailPath,
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: BestSpace.xs),
                SelectableText(
                  doc.path,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: BestSpace.lg),
                Wrap(
                  spacing: BestSpace.sm,
                  runSpacing: BestSpace.sm,
                  children: <Widget>[
                    FilledButton.icon(
                      key: ValueKey<String>('doc-detail-continue-${doc.id}'),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(_openDoc(doc));
                      },
                      icon: const Icon(Icons.menu_book_rounded, size: 18),
                      label: Text(l10n.docContinue),
                    ),
                    OutlinedButton.icon(
                      key: ValueKey<String>('doc-detail-tabs-${doc.id}'),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(_openInTabs(doc));
                      },
                      icon: const Icon(Icons.tab_rounded, size: 18),
                      label: Text(l10n.docTabsOpen),
                    ),
                    if (doc.kind != LocalDocKind.txt)
                      OutlinedButton.icon(
                        key: ValueKey<String>('doc-detail-repair-${doc.id}'),
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          unawaited(_repairDoc(doc));
                        },
                        icon: const Icon(Icons.build_rounded, size: 18),
                        label: Text(l10n.docRepair),
                      ),
                    TextButton.icon(
                      key: ValueKey<String>('doc-detail-remove-${doc.id}'),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(_removeDoc(doc));
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: Text(l10n.docRemoveFromShelf),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _detailRow(String label, String value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: BestSpace.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(value, style: theme.textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '—';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _formatDate(int millis) {
    if (millis <= 0) return '—';
    final date = DateTime.fromMillisecondsSinceEpoch(millis);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)} '
        '${two(date.hour)}:${two(date.minute)}';
  }

  double _progressValue(LocalDocument doc, DocumentState state) {
    if (!state.hasSavedState) return 0;
    final total = doc.totalUnits;
    if (total != null && total > 0) {
      return ((state.position + 1) / total).clamp(0.0, 1.0).toDouble();
    }
    return state.fraction.clamp(0.0, 1.0).toDouble();
  }

  String _progressLabel(
    AppLocalizations l10n,
    LocalDocument doc,
    DocumentState state,
  ) {
    if (!state.hasSavedState) return l10n.docProgressUnread;
    final total = doc.totalUnits;
    if (total != null && total > 0) {
      final unitLabel = doc.kind == LocalDocKind.cbz
          ? l10n.docUnitsPages
          : l10n.docUnitsChapters;
      final current =
          (state.position + 1).clamp(1, total).toString();
      return '$current / $total $unitLabel';
    }
    return '${(state.fraction * 100).clamp(0, 100).round()}%';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.docLocalShelf),
        actions: <Widget>[
          IconButton(
            key: const ValueKey('doc-folder-action'),
            tooltip: l10n.docFolderLink,
            onPressed: () => unawaited(_editFolder()),
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
          IconButton(
            key: const ValueKey('doc-backup-menu'),
            tooltip: l10n.docBackup,
            onPressed: () => unawaited(_openBackup()),
            icon: const Icon(Icons.inventory_2_outlined),
          ),
        ],
      ),
      body: _buildBody(l10n),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_docs.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(BestSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.auto_stories_outlined, size: 56),
              const SizedBox(height: BestSpace.md),
              Text(
                l10n.docLocalShelfEmpty,
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: BestSpace.sm),
              Text(
                l10n.docLocalShelfBody,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: BestSpace.lg),
              Wrap(
                spacing: BestSpace.sm,
                runSpacing: BestSpace.sm,
                alignment: WrapAlignment.center,
                children: <Widget>[
                  FilledButton.icon(
                    key: const ValueKey('doc-open-file'),
                    onPressed: () => unawaited(_pickAndOpenFile()),
                    icon: const Icon(Icons.folder_open_rounded),
                    label: Text(l10n.docOpenFile),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('doc-empty-folder-link'),
                    onPressed: () => unawaited(_editFolder()),
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: Text(l10n.docFolderLink),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _scanLinked(),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: <Widget>[
          SliverToBoxAdapter(child: _buildFolderHeader(l10n)),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              BestSpace.lg,
              BestSpace.sm,
              BestSpace.lg,
              BestSpace.huge,
            ),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 200,
                mainAxisSpacing: BestSpace.md,
                crossAxisSpacing: BestSpace.md,
                childAspectRatio: 0.56,
              ),
              delegate: SliverChildBuilderDelegate(
                (BuildContext _, int index) =>
                    _buildCard(l10n, _docs[index]),
                childCount: _docs.length,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFolderHeader(AppLocalizations l10n) {
    final theme = Theme.of(context);
    final folder = _repo?.linkedFolder;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        BestSpace.lg,
        BestSpace.sm,
        BestSpace.lg,
        BestSpace.sm,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          BestSpace.md,
          BestSpace.sm,
          BestSpace.xs,
          BestSpace.sm,
        ),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(BestRadius.lg),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              folder == null
                  ? Icons.folder_off_outlined
                  : (_missingFolder
                      ? Icons.folder_delete_outlined
                      : Icons.folder_outlined),
              color: _missingFolder
                  ? theme.colorScheme.error
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: BestSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    folder == null ? l10n.docFolderNone : folder.path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                  Text(
                    _missingFolder
                        ? l10n.docFolderMissing
                        : (folder?.path ?? l10n.docFolderWatchNote),
                    maxLines: _missingFolder ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _missingFolder
                          ? theme.colorScheme.error
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (folder != null)
              IconButton(
                key: const ValueKey('doc-folder-scan-now'),
                tooltip: l10n.docFolderScanNow,
                onPressed: _scanning
                    ? null
                    : () => unawaited(_scanLinked()),
                icon: const Icon(Icons.refresh_rounded),
              ),
            IconButton(
              key: const ValueKey('doc-folder-edit'),
              tooltip: folder == null
                  ? l10n.docFolderLink
                  : l10n.docFolderLinked,
              onPressed: () => unawaited(_editFolder()),
              icon: Icon(
                folder == null
                    ? Icons.add_rounded
                    : Icons.edit_outlined,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(AppLocalizations l10n, LocalDocument doc) {
    final theme = Theme.of(context);
    final state = _states[doc.id] ?? DocumentState.empty;
    final progress = _progressValue(doc, state);
    final started = state.hasSavedState;
    final meta = StringBuffer(documentKindLabel(l10n, doc.kind));
    if (state.bookmarks.isNotEmpty) {
      meta.write(' · ${state.bookmarks.length}');
    }
    if (state.notes.isNotEmpty) {
      meta.write(' · ${state.notes.length}');
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        key: ValueKey<String>('doc-card-${doc.id}'),
        onTap: () => unawaited(_openDoc(doc)),
        onLongPress: () => _showDetails(doc),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  _DocumentCover(doc: doc),
                  PositionedDirectional(
                    top: 2,
                    end: 2,
                    child: Material(
                      color: theme.colorScheme.surface.withValues(alpha: 0.78),
                      shape: const CircleBorder(),
                      child: IconButton(
                        key: ValueKey<String>('doc-detail-${doc.id}'),
                        tooltip: l10n.docDetails,
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: () => _showDetails(doc),
                        icon: const Icon(Icons.info_outline_rounded, size: 20),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                BestSpace.sm,
                BestSpace.sm,
                BestSpace.sm,
                BestSpace.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    doc.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: BestSpace.xs),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(BestRadius.pill),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 3,
                      backgroundColor:
                          theme.colorScheme.onSurface.withValues(alpha: 0.10),
                    ),
                  ),
                  const SizedBox(height: BestSpace.xs),
                  Text(
                    started
                        ? meta.toString()
                        : '${meta.toString()} · ${l10n.docProgressUnread}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DocumentCover extends StatelessWidget {
  const _DocumentCover({required this.doc});

  final LocalDocument doc;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bytes = cachedCoverBytesSync(doc.path, doc.kind);
    if (bytes != null && bytes.isNotEmpty) {
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (BuildContext _, Object _, StackTrace? _) =>
            _fallback(context, theme),
      );
    }
    return _fallback(context, theme);
  }

  Widget _fallback(BuildContext context, ThemeData theme) {
    final l10n = AppLocalizations.of(context);
    final isCbz = doc.kind == LocalDocKind.cbz;
    final isTxt = doc.kind == LocalDocKind.txt;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: <Color>[
            theme.colorScheme.primaryContainer,
            theme.colorScheme.secondaryContainer,
          ],
        ),
      ),
      padding: const EdgeInsets.all(BestSpace.md),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(
            isCbz
                ? Icons.photo_library_outlined
                : (isTxt ? Icons.article_outlined : Icons.menu_book_rounded),
            size: 44,
            color: theme.colorScheme.onPrimaryContainer,
          ),
          const SizedBox(height: BestSpace.sm),
          Text(
            documentKindLabel(l10n, doc.kind),
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}
