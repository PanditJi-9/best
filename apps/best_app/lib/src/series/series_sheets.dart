import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../navigation.dart';
import '../providers.dart';

/// Ask for the quick note of one chapter. Returns `null` when dismissed,
/// an empty string when the note should be removed, or the new text.
Future<String?> showChapterNoteDialog(
  BuildContext context, {
  required String chapterTitle,
  required String initial,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ChapterNoteDialog(
      chapterTitle: chapterTitle,
      initial: initial,
    ),
  );
}

class _ChapterNoteDialog extends StatefulWidget {
  const _ChapterNoteDialog({
    required this.chapterTitle,
    required this.initial,
  });

  final String chapterTitle;
  final String initial;

  @override
  State<_ChapterNoteDialog> createState() => _ChapterNoteDialogState();
}

class _ChapterNoteDialogState extends State<_ChapterNoteDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _close(String? value) {
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(l10n.seriesNoteTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.chapterTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: BestSpace.sm),
          TextField(
            key: const ValueKey('series-note-field'),
            controller: _controller,
            autofocus: true,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(hintText: l10n.seriesNoteHint),
            onSubmitted: (value) => _close(value.trim()),
          ),
        ],
      ),
      actions: [
        if (widget.initial.trim().isNotEmpty)
          TextButton(
            key: const ValueKey('series-note-delete'),
            onPressed: () => _close(''),
            child: Text(l10n.seriesNoteDelete),
          ),
        TextButton(
          onPressed: () => _close(null),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('series-note-save'),
          onPressed: () => _close(_controller.text.trim()),
          child: Text(l10n.seriesNoteSave),
        ),
      ],
    );
  }
}

/// Preview + confirmation for resetting the reading progress of a chosen set
/// of chapters. Returns whether downloads should be removed too, or `null`
/// when the person backed out.
class SeriesResetChoice {
  const SeriesResetChoice({required this.removeDownloads});

  final bool removeDownloads;
}

Future<SeriesResetChoice?> showSeriesResetPreview(
  BuildContext context, {
  required List<MediaUnit> units,
  required int downloadable,
}) async {
  final l10n = AppLocalizations.of(context);
  var removeDownloads = false;
  final result = await showDialog<SeriesResetChoice>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(l10n.seriesResetTitle),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.seriesResetBody),
                  const SizedBox(height: BestSpace.md),
                  for (final unit in units.take(12))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Icon(
                            Icons.remove_circle_outline_rounded,
                            size: 15,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              unitTitle(l10n, unit),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (units.length > 12)
                    Text(
                      '${l10n.chapters} ${units.length}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  if (downloadable > 0) ...[
                    const SizedBox(height: BestSpace.sm),
                    CheckboxListTile(
                      key: const ValueKey('series-reset-downloads'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: removeDownloads,
                      onChanged: (value) => setDialogState(
                        () => removeDownloads = value ?? false,
                      ),
                      title: Text(l10n.seriesResetWithDownloads),
                    ),
                    if (removeDownloads)
                      Text(
                        l10n.seriesResetDownloadsNote,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const ValueKey('series-reset-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(
                SeriesResetChoice(removeDownloads: removeDownloads),
              ),
              child: Text(l10n.seriesResetConfirm),
            ),
          ],
        ),
      );
    },
  );
  return result;
}

/// The link that opens a work (or one chapter of it) inside Best. A source
/// that already gives an absolute web address keeps it; otherwise the app's
/// own route is wrapped in the `best://` scheme.
String seriesShareLink(Media media, {MediaUnit? unit}) {
  final raw = media.ref.url.trim();
  final absolute = raw.startsWith('http://') || raw.startsWith('https://');
  if (absolute) {
    if (unit == null) return raw;
    return '$raw#${Uri.encodeComponent(unit.url)}';
  }
  final route =
      unit == null ? Routes.seriesOf(media) : Routes.readerOf(media, unit);
  return 'best://${route.startsWith('/') ? route.substring(1) : route}';
}

Future<void> showSeriesShareSheet(
  BuildContext context, {
  required Media media,
  required List<MediaUnit> units,
  MediaUnit? initialUnit,
}) {
  final messenger = ScaffoldMessenger.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => _SeriesShareSheet(
      media: media,
      units: units,
      initialUnit: initialUnit,
      messenger: messenger,
    ),
  );
}

class _SeriesShareSheet extends StatefulWidget {
  const _SeriesShareSheet({
    required this.media,
    required this.units,
    required this.initialUnit,
    required this.messenger,
  });

  final Media media;
  final List<MediaUnit> units;
  final MediaUnit? initialUnit;
  final ScaffoldMessengerState messenger;

  @override
  State<_SeriesShareSheet> createState() => _SeriesShareSheetState();
}

class _SeriesShareSheetState extends State<_SeriesShareSheet> {
  static const String _wholeWork = '__whole_work__';
  MediaUnit? _unit;

  @override
  void initState() {
    super.initState();
    _unit = widget.initialUnit;
  }

  /// The picker may be seeded with a chapter that is no longer in the list.
  MediaUnit? get _selected {
    final unit = _unit;
    if (unit == null) return null;
    for (final candidate in widget.units) {
      if (candidate.id == unit.id) return candidate;
    }
    return null;
  }

  Future<void> _copy(AppLocalizations l10n) async {
    final link = seriesShareLink(widget.media, unit: _selected);
    await Clipboard.setData(ClipboardData(text: link));
    widget.messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.seriesLinkCopied)));
  }

  Future<void> _share(AppLocalizations l10n) async {
    final selected = _selected;
    final link = seriesShareLink(widget.media, unit: selected);
    final title = selected == null
        ? widget.media.displayTitle
        : '${widget.media.displayTitle} · ${unitTitle(l10n, selected)}';
    try {
      await SharePlus.instance.share(
        ShareParams(text: '$title\n$link', subject: title),
      );
    } catch (_) {
      widget.messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.seriesShareFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final validUnit = _selected;
    final link = seriesShareLink(widget.media, unit: validUnit);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.seriesShareTitle,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFamily: BestFontFamily.heading,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.seriesShareBody,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: BestSpace.md),
              DropdownButtonFormField<String>(
                key: const ValueKey('series-share-target'),
                initialValue: validUnit?.id ?? _wholeWork,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.seriesShareChapter,
                  isDense: true,
                ),
                items: [
                  DropdownMenuItem<String>(
                    value: _wholeWork,
                    child: Text(
                      l10n.seriesShareWork,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  for (final chapter in widget.units)
                    DropdownMenuItem<String>(
                      value: chapter.id,
                      child: Text(
                        unitTitle(l10n, chapter),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() {
                  if (value == null || value == _wholeWork) {
                    _unit = null;
                    return;
                  }
                  for (final chapter in widget.units) {
                    if (chapter.id == value) {
                      _unit = chapter;
                      return;
                    }
                  }
                  _unit = null;
                }),
              ),
              const SizedBox(height: BestSpace.md),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(BestSpace.md),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(BestRadius.md),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: SelectableText(
                  link,
                  key: const ValueKey('series-share-link'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: BestFontFamily.mono,
                  ),
                ),
              ),
              const SizedBox(height: BestSpace.md),
              Wrap(
                spacing: BestSpace.sm,
                runSpacing: BestSpace.sm,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('series-share-copy'),
                    onPressed: () => _copy(l10n),
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: Text(l10n.seriesCopyLink),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('series-share-send'),
                    onPressed: () => _share(l10n),
                    icon: const Icon(Icons.ios_share_rounded, size: 18),
                    label: Text(l10n.seriesShareLink),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showSeriesCompareSheet(
  BuildContext context, {
  required Media media,
  required List<MediaUnit> currentUnits,
  required Map<String, UnitProgress> progress,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SeriesCompareSheet(
      media: media,
      currentUnits: currentUnits,
      progress: progress,
    ),
  );
}

class _CompareRow {
  _CompareRow({required this.media, this.units, this.failed = false});

  final Media media;
  final List<MediaUnit>? units;
  final bool failed;
}

class _SeriesCompareSheet extends ConsumerStatefulWidget {
  const _SeriesCompareSheet({
    required this.media,
    required this.currentUnits,
    required this.progress,
  });

  final Media media;
  final List<MediaUnit> currentUnits;
  final Map<String, UnitProgress> progress;

  @override
  ConsumerState<_SeriesCompareSheet> createState() =>
      _SeriesCompareSheetState();
}

class _SeriesCompareSheetState extends ConsumerState<_SeriesCompareSheet> {
  List<_CompareRow>? _rows;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final current = widget.media;
    List<Media> found = const [];
    try {
      found = await ref.read(
        migrationSearchProvider(
          (sourceId: '*', query: current.displayTitle),
        ).future,
      );
    } catch (_) {
      found = const [];
    }
    if (!mounted) return;
    final registry = ref.read(sourceRegistryProvider);
    final candidates = found
        .where((candidate) =>
            candidate.id != current.id &&
            candidate.ref.sourceId != current.ref.sourceId)
        .take(6)
        .toList(growable: false);
    final rows = <_CompareRow>[];
    for (final candidate in candidates) {
      final source = registry.byId(candidate.ref.sourceId);
      if (source == null) {
        rows.add(_CompareRow(media: candidate, failed: true));
        continue;
      }
      try {
        final units = await source
            .units(candidate)
            .timeout(const Duration(seconds: 12));
        rows.add(_CompareRow(media: candidate, units: List.of(units)));
      } catch (_) {
        rows.add(_CompareRow(media: candidate, failed: true));
      }
      if (!mounted) return;
    }
    setState(() => _rows = rows);
  }

  Future<void> _switchTo(_CompareRow row, AppLocalizations l10n) async {
    final units = row.units;
    if (units == null || _busyId != null) return;
    setState(() => _busyId = row.media.id);
    final repository = ref.read(repositoryProvider);
    final target = row.media;
    final plan = MigrationPlan.between(widget.currentUnits, units);
    try {
      await repository.saveMedia(target);
      await repository.saveUnits(units);
      await repository.migrateMedia(
        fromMediaId: widget.media.id,
        target: target,
        carriedProgress: plan.carryProgress(widget.progress),
        removeOldFromLibrary: false,
      );
      ref.invalidate(libraryProvider);
      ref.invalidate(allLibraryProvider);
      ref.invalidate(continueProvider);
      ref.invalidate(
        seriesProvider((sourceId: target.ref.sourceId, url: target.ref.url)),
      );
      if (!mounted) return;
      final router = GoRouter.of(context);
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.seriesCompareSwitched)));
      router.pushReplacement(Routes.seriesOf(target));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busyId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.seriesCompareFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final registry = ref.watch(sourceRegistryProvider);
    final rows = _rows;
    final currentCount = widget.currentUnits.length;
    final currentName =
        registry.byId(widget.media.ref.sourceId)?.name ??
            widget.media.ref.sourceId;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.seriesCompareSources,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontFamily: BestFontFamily.heading,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.seriesCompareBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: BestSpace.md),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(
                  alpha: BestAlpha.toneContainer,
                ),
                borderRadius: BorderRadius.circular(BestRadius.md),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.bookmark_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          currentName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          l10n.seriesCompareCurrent,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${l10n.chapters} $currentCount',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: BestSpace.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: rows == null
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : rows.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            l10n.seriesCompareEmpty,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: rows.length,
                          separatorBuilder: (context, index) =>
                              const SizedBox(height: BestSpace.xs),
                          itemBuilder: (context, index) {
                            final row = rows[index];
                            final count = row.units?.length;
                            final sourceName =
                                registry.byId(row.media.ref.sourceId)?.name ??
                                    row.media.ref.sourceId;
                            final delta = count == null
                                ? null
                                : count - currentCount;
                            final deltaLabel = delta == null
                                ? null
                                : delta > 0
                                    ? '+$delta ${l10n.seriesCompareMore}'
                                    : delta < 0
                                        ? '${-delta} ${l10n.seriesCompareFewer}'
                                        : l10n.seriesCompareSame;
                            final busy = _busyId == row.media.id;
                            return Container(
                              key: ValueKey('series-compare-${row.media.id}'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerLow,
                                borderRadius:
                                    BorderRadius.circular(BestRadius.md),
                                border: Border.all(
                                  color: theme.colorScheme.outlineVariant,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          sourceName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          row.failed
                                              ? l10n.seriesCompareFailed
                                              : '${l10n.chapters} '
                                                  '${count ?? 0}'
                                                  '${deltaLabel == null ? '' : ' · $deltaLabel'}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                            color: row.failed
                                                ? theme.colorScheme.error
                                                : theme.colorScheme
                                                    .onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  if (row.failed)
                                    Icon(
                                      Icons.cloud_off_outlined,
                                      size: 18,
                                      color: theme.colorScheme.error,
                                    )
                                  else if (busy)
                                    const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                      ),
                                    )
                                  else
                                    FilledButton.tonal(
                                      key: ValueKey(
                                        'series-compare-switch-${row.media.id}',
                                      ),
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(48, 40),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                        ),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      onPressed: _busyId == null
                                          ? () => _switchTo(row, l10n)
                                          : null,
                                      child: Text(l10n.seriesCompareSwitch),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
