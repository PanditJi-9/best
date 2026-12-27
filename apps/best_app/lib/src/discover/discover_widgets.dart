import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../actions.dart';
import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../meta/meta_models.dart';
import '../meta/meta_providers.dart';
import '../meta/meta_widgets.dart';
import '../navigation.dart';
import '../providers.dart';
import 'discover_controllers.dart';
import 'discover_models.dart';

class DiscoverFilterSheetResult {
  const DiscoverFilterSheetResult({required this.filter, this.query});

  final DiscoverFilter filter;
  final String? query;
}

Future<DiscoverFilterSheetResult?> showDiscoverFilterSheet(
  BuildContext context, {
  required DiscoverFilter initial,
  required String query,
  required bool metaMode,
  required List<DiscoverSourceOption> sources,
}) {
  return showModalBottomSheet<DiscoverFilterSheetResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _DiscoverFilterSheet(
      initial: initial,
      query: query,
      metaMode: metaMode,
      sources: sources,
    ),
  );
}

class _DiscoverFilterSheet extends ConsumerStatefulWidget {
  const _DiscoverFilterSheet({
    required this.initial,
    required this.query,
    required this.metaMode,
    required this.sources,
  });

  final DiscoverFilter initial;
  final String query;
  final bool metaMode;
  final List<DiscoverSourceOption> sources;

  @override
  ConsumerState<_DiscoverFilterSheet> createState() =>
      _DiscoverFilterSheetState();
}

class _DiscoverFilterSheetState extends ConsumerState<_DiscoverFilterSheet> {
  late final TextEditingController _author;
  late final TextEditingController _year;
  late final TextEditingController _genre;
  final TextEditingController _name = TextEditingController();
  late String _kind;
  late String _source;
  late String _status;

  @override
  void initState() {
    super.initState();
    _author = TextEditingController(text: widget.initial.author);
    _year = TextEditingController(
      text: widget.initial.year == null ? '' : '${widget.initial.year}',
    );
    _genre = TextEditingController(text: widget.initial.genre);
    _kind = widget.initial.kind;
    _source = widget.initial.source;
    _status = widget.initial.status;
  }

  @override
  void dispose() {
    _author.dispose();
    _year.dispose();
    _genre.dispose();
    _name.dispose();
    super.dispose();
  }

  DiscoverFilter _filter() => DiscoverFilter(
    author: _author.text.trim(),
    year: int.tryParse(_year.text.trim()),
    kind: _kind,
    source: _source,
    status: _status,
    genre: _genre.text.trim(),
  );

  void _apply() => Navigator.of(
    context,
  ).pop(DiscoverFilterSheetResult(filter: _filter(), query: widget.query));

  void _save() {
    final l10n = AppLocalizations.of(context);
    final filter = _filter();
    final name = _name.text.trim().isEmpty
        ? (widget.query.trim().isNotEmpty
              ? widget.query.trim()
              : l10n.discoverSavedSearches)
        : _name.text.trim();
    ref
        .read(savedSearchesProvider.notifier)
        .save(name: name, query: widget.query, filter: filter);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.discoverSavedSearchSaved)),
    );
    setState(() => _name.clear());
  }

  String _kindLabel(AppLocalizations l10n, String kind) => switch (kind) {
    'anime' => l10n.kindAnime,
    'manga' => l10n.kindManga,
    'manhwa' => l10n.kindManhwa,
    'manhua' => l10n.kindManhua,
    _ => l10n.discoverFilterAny,
  };

  String _statusLabel(AppLocalizations l10n, String status) => switch (status) {
    'ongoing' => l10n.statusOngoing,
    'completed' => l10n.statusCompleted,
    'upcoming' => l10n.statusUpcoming,
    'hiatus' => l10n.discoverStatusHiatus,
    'cancelled' => l10n.statusCancelled,
    _ => l10n.discoverFilterAny,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final saved = ref.watch(savedSearchesProvider);
    final kinds = widget.metaMode
        ? const ['anime', 'manga', 'manhwa', 'manhua']
        : const ['manga', 'manhwa', 'manhua', 'webtoon', 'anime', 'drama', 'film'];
    final statuses = const ['', 'ongoing', 'completed', 'upcoming', 'hiatus', 'cancelled'];
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.82,
        minChildSize: 0.45,
        maxChildSize: 0.95,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          children: [
            Row(
              children: [
                const Icon(Icons.tune_rounded, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.discoverFilterTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.cancel),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _author,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: l10n.discoverFilterAuthor,
                prefixIcon: const Icon(Icons.person_outline_rounded, size: 19),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _year,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: l10n.discoverFilterYear,
                prefixIcon: const Icon(
                  Icons.calendar_today_rounded,
                  size: 18,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _genre,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: l10n.discoverFilterGenre,
                prefixIcon: const Icon(
                  Icons.local_offer_outlined,
                  size: 18,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.discoverFilterKind,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final kind in <String>['', ...kinds])
                  ChoiceChip(
                    label: Text(
                      _kindLabel(l10n, kind),
                      style: const TextStyle(fontSize: 11),
                    ),
                    selected: _kind == kind,
                    onSelected: (_) => setState(() => _kind = kind),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              l10n.discoverFilterSource,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: Text(
                    l10n.discoverFilterAny,
                    style: const TextStyle(fontSize: 11),
                  ),
                  selected: _source.isEmpty,
                  onSelected: (_) => setState(() => _source = ''),
                ),
                if (widget.metaMode)
                  for (final source in const [
                    MetaSource.anilist,
                    MetaSource.myAnimeList,
                    MetaSource.hwa,
                  ])
                    ChoiceChip(
                      label: Text(
                        source.shortLabel,
                        style: const TextStyle(fontSize: 11),
                      ),
                      selected: _source == source.name,
                      onSelected: (_) =>
                          setState(() => _source = source.name),
                    )
                else
                  for (final source in widget.sources)
                    ChoiceChip(
                      label: Text(
                        source.name,
                        style: const TextStyle(fontSize: 11),
                      ),
                      selected: _source == source.id,
                      onSelected: (_) => setState(() => _source = source.id),
                    ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              l10n.discoverFilterStatus,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final status in statuses)
                  ChoiceChip(
                    label: Text(
                      _statusLabel(l10n, status),
                      style: const TextStyle(fontSize: 11),
                    ),
                    selected: _status == status,
                    onSelected: (_) => setState(() => _status = status),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() {
                      _author.clear();
                      _year.clear();
                      _genre.clear();
                      _kind = '';
                      _source = '';
                      _status = '';
                    }),
                    icon: const Icon(Icons.clear_all_rounded, size: 18),
                    label: Text(
                      l10n.discoverFilterClear,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _apply,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(
                      l10n.discoverFilterApply,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              l10n.discoverSaveSearch,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _name,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _save(),
                    decoration: InputDecoration(
                      labelText: l10n.discoverSearchName,
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 48,
                  child: FilledButton.tonalIcon(
                    onPressed: _save,
                    icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                    label: Text(
                      l10n.save,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              l10n.discoverSavedSearches,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            if (saved.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  l10n.discoverNoSavedSearches,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (final item in saved)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.bookmark_rounded, size: 20),
                  title: Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontSize: 13),
                  ),
                  subtitle: Text(
                    [
                      if (item.query.trim().isNotEmpty) item.query.trim(),
                      if (item.filter.isActive)
                        '${item.filter.activeCount} ${l10n.discoverFilters}',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall,
                  ),
                  trailing: IconButton(
                    tooltip: l10n.delete,
                    onPressed: () {
                      ref
                          .read(savedSearchesProvider.notifier)
                          .remove(item.id);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(l10n.discoverSavedSearchDeleted),
                        ),
                      );
                    },
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  ),
                  onTap: () => Navigator.of(context).pop(
                    DiscoverFilterSheetResult(
                      filter: item.filter,
                      query: item.query,
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Compact trigger that opens the M31 filter/saved-search sheet.
class DiscoverFilterButton extends StatelessWidget {
  const DiscoverFilterButton({
    super.key,
    required this.filter,
    required this.onApply,
    this.metaMode = false,
    this.query = '',
    this.sources = const [],
    this.buttonKey,
  });

  final DiscoverFilter filter;
  final ValueChanged<DiscoverFilterSheetResult> onApply;
  final bool metaMode;
  final String query;
  final List<DiscoverSourceOption> sources;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Tooltip(
      message: l10n.discoverFilters,
      child: OutlinedButton.icon(
        key: buttonKey,
        onPressed: () async {
          final result = await showDiscoverFilterSheet(
            context,
            initial: filter,
            query: query,
            metaMode: metaMode,
            sources: sources,
          );
          if (result != null) onApply(result);
        },
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          visualDensity: VisualDensity.compact,
        ),
        icon: const Icon(Icons.tune_rounded, size: 17),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.discoverFilterBy,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (filter.activeCount > 0) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary,
                  borderRadius: BorderRadius.circular(BestRadius.pill),
                ),
                child: Text(
                  '${filter.activeCount}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onPrimary,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> showBlockedWordsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => const _BlockedWordsSheet(),
  );
}

class BlockedWordsButton extends StatelessWidget {
  const BlockedWordsButton({super.key, this.iconOnly = false});

  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Consumer(
      builder: (context, ref, _) {
        final words = ref.watch(blockedWordsProvider);
        if (iconOnly) {
          return IconButton(
            tooltip: l10n.discoverBlocked,
            onPressed: () => showBlockedWordsSheet(context),
            icon: Badge(
              isLabelVisible: words.isNotEmpty,
              label: Text('${words.length}'),
              child: const Icon(Icons.block_rounded, size: 21),
            ),
          );
        }
        return OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          onPressed: () => showBlockedWordsSheet(context),
          icon: Badge(
            isLabelVisible: words.isNotEmpty,
            label: Text('${words.length}'),
            child: const Icon(Icons.block_rounded, size: 17),
          ),
          label: Text(
            l10n.discoverBlocked,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      },
    );
  }
}

class _BlockedWordsSheet extends ConsumerStatefulWidget {
  const _BlockedWordsSheet();

  @override
  ConsumerState<_BlockedWordsSheet> createState() => _BlockedWordsSheetState();
}

class _BlockedWordsSheetState extends ConsumerState<_BlockedWordsSheet> {
  final TextEditingController _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _add() {
    final value = _input.text.trim();
    if (value.isEmpty) return;
    ref.read(blockedWordsProvider.notifier).add(value);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final words = ref.watch(blockedWordsProvider);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.block_rounded, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.discoverBlocked,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.done),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              l10n.discoverBlockedBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _add(),
                    decoration: InputDecoration(
                      hintText: l10n.discoverBlockedHint,
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    onPressed: _add,
                    child: Text(l10n.discoverBlockedAdd),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (words.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  l10n.discoverBlockedEmpty,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else ...[
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final word in words)
                    InputChip(
                      label: Text(word, style: const TextStyle(fontSize: 11)),
                      onDeleted: () =>
                          ref.read(blockedWordsProvider.notifier).remove(word),
                      deleteButtonTooltipMessage:
                          MaterialLocalizations.of(context).deleteButtonTooltip,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () =>
                    ref.read(blockedWordsProvider.notifier).clear(),
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: Text(l10n.discoverBlockedClear),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

void openWatchLater(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const WatchLaterScreen()),
  );
}

class WatchLaterIconButton extends ConsumerWidget {
  const WatchLaterIconButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final entries = ref.watch(watchLaterProvider);
    return IconButton(
      key: const ValueKey('watch-later-open'),
      tooltip: l10n.discoverWatchLater,
      onPressed: () => openWatchLater(context),
      icon: Badge(
        isLabelVisible: entries.isNotEmpty,
        label: Text('${entries.length}'),
        child: const Icon(Icons.watch_later_outlined, size: 22),
      ),
    );
  }
}

/// Toggle used on the meta detail page and on Meta/Media rows.
class WatchLaterToggleButton extends ConsumerWidget {
  const WatchLaterToggleButton({
    super.key,
    this.meta,
    this.media,
    this.expanded = false,
  });

  final MetaWork? meta;
  final Media? media;
  final bool expanded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final entries = ref.watch(watchLaterProvider);
    final work = meta;
    final item = media;
    final saved = work != null
        ? entries.any(
            (entry) => entry.id == WatchLaterEntry.fromMeta(work, 0).id,
          )
        : item != null &&
              entries.any(
                (entry) => entry.id == WatchLaterEntry.fromMedia(item, 0).id,
              );
    void toggle() {
      final notifier = ref.read(watchLaterProvider.notifier);
      final added = work != null
          ? notifier.toggleMeta(work)
          : item != null && notifier.toggleMedia(item);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added ? l10n.discoverWatchLaterAdded : l10n.discoverWatchLaterRemoved,
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }

    if (expanded) {
      return OutlinedButton.icon(
        key: const ValueKey('watch-later-toggle'),
        onPressed: toggle,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(BestRadius.sm),
          ),
        ),
        icon: Icon(
          saved ? Icons.watch_later_rounded : Icons.watch_later_outlined,
          size: 16,
        ),
        label: Text(
          saved ? l10n.discoverWatchLaterRemove : l10n.discoverWatchLaterAdd,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11),
        ),
      );
    }
    return IconButton(
      tooltip: saved
          ? l10n.discoverWatchLaterRemove
          : l10n.discoverWatchLaterAdd,
      onPressed: toggle,
      icon: Icon(
        saved ? Icons.watch_later_rounded : Icons.watch_later_outlined,
        size: 21,
      ),
    );
  }
}

/// M36: Watch later lives on its own screen, separate from the library.
class WatchLaterScreen extends ConsumerWidget {
  const WatchLaterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final raw = ref.watch(watchLaterProvider);
    final blocked = ref.watch(blockedWordsProvider);
    final entries = [
      for (final entry in raw)
        if (!(entry.meta != null && isBlockedMeta(entry.meta!, blocked)))
          entry,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.discoverWatchLater),
        actions: [
          if (raw.isNotEmpty)
            IconButton(
              tooltip: l10n.discoverFilterClear,
              onPressed: () {
                final notifier = ref.read(watchLaterProvider.notifier);
                for (final entry in raw) {
                  notifier.remove(entry.id);
                }
              },
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
        ],
      ),
      body: entries.isEmpty
          ? Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: EmptyState(
                  icon: Icons.watch_later_outlined,
                  title: l10n.discoverWatchLaterEmpty,
                  body: l10n.discoverWatchLaterEmptyBody,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              itemCount: entries.length,
              separatorBuilder: (context, index) => Divider(
                height: 1,
                color: theme.colorScheme.outlineVariant,
              ),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final work = entry.meta;
                final media = entry.media;
                final title = work != null
                    ? work.displayTitle
                    : (media?.displayTitle ?? '');
                final cover = work != null ? work.coverUrl : media?.coverUrl;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(vertical: 4),
                  leading: SizedBox(
                    width: 44,
                    height: 62,
                    child: BestCover(
                      title: title,
                      url: cover,
                      radius: BestRadius.sm,
                    ),
                  ),
                  title: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontSize: 13),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: work != null
                        ? Wrap(
                            spacing: 6,
                            runSpacing: 3,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              MetaSourceChip(source: work.source, compact: true),
                              if (work.year != null)
                                Text(
                                  '${work.year}',
                                  style: theme.textTheme.labelSmall,
                                ),
                            ],
                          )
                        : Text(
                            media == null
                                ? ''
                                : [
                                    kindLabel(l10n, media.kind),
                                    if (media.year != null) '${media.year}',
                                  ].join(' · '),
                            style: theme.textTheme.labelSmall,
                          ),
                  ),
                  trailing: IconButton(
                    tooltip: l10n.discoverWatchLaterRemove,
                    onPressed: () =>
                        ref.read(watchLaterProvider.notifier).remove(entry.id),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                  onTap: () {
                    if (work != null) {
                      context.push(Routes.metaWork(work.source, work.id));
                    } else if (media != null) {
                      openSeries(context, ref, media);
                    }
                  },
                );
              },
            ),
    );
  }
}

void openCreatorWorks(BuildContext context, String name) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => CreatorWorksScreen(name: name)),
  );
}

/// M33: works by one author or studio, with a persisted follow toggle.
class CreatorWorksScreen extends ConsumerStatefulWidget {
  const CreatorWorksScreen({super.key, required this.name});

  final String name;

  @override
  ConsumerState<CreatorWorksScreen> createState() => _CreatorWorksScreenState();
}

class _CreatorWorksScreenState extends ConsumerState<CreatorWorksScreen> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final follows = ref.watch(followedCreatorsProvider);
    final blocked = ref.watch(blockedWordsProvider);
    final name = widget.name;
    final followed = follows.any(
      (entry) => entry.toLowerCase() == name.trim().toLowerCase(),
    );
    final search = ref.watch(metaSearchProvider(name));
    final shelf = ref.watch(allLibraryProvider);
    final library = shelf.value ?? const <LibraryEntry>[];
    final metaWorks = <MetaWork>[];
    final seen = <String>{};
    for (final work in [
      ...?search.value?.anime,
      ...?search.value?.manhwa,
    ]) {
      if (!workMatchesCreator(work, name)) continue;
      if (isBlockedMeta(work, blocked)) continue;
      if (seen.add('${work.source.name}:${work.id}')) metaWorks.add(work);
    }
    final shelfMatches = <LibraryEntry>[];
    for (final entry in library) {
      final author = entry.media.author?.trim().toLowerCase() ?? '';
      if (author.isEmpty) continue;
      final needle = name.trim().toLowerCase();
      if (author == needle ||
          author.contains(needle) ||
          needle.contains(author)) {
        if (!isBlockedMedia(entry.media, blocked)) shelfMatches.add(entry);
      }
    }
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.discoverCreatorWorks,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: Center(
              child: followed
                  ? FilledButton.tonalIcon(
                      key: const ValueKey('creator-follow'),
                      onPressed: () {
                        ref
                            .read(followedCreatorsProvider.notifier)
                            .toggle(name);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n.discoverCreatorUnfollowed)),
                        );
                      },
                      icon: const Icon(Icons.check_rounded, size: 16),
                      label: Text(l10n.discoverCreatorFollowing),
                    )
                  : FilledButton.icon(
                      key: const ValueKey('creator-follow'),
                      onPressed: () {
                        ref
                            .read(followedCreatorsProvider.notifier)
                            .toggle(name);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n.discoverCreatorFollowDone)),
                        );
                      },
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                      label: Text(l10n.discoverCreatorFollow),
                    ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(metaSearchProvider(name));
          ref.invalidate(allLibraryProvider);
          try {
            await ref.read(metaSearchProvider(name).future);
          } catch (_) {
            // Rendered inline below.
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            if (metaWorks.isEmpty &&
                shelfMatches.isEmpty &&
                (search.isLoading || shelf.isLoading))
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Column(
                  children: [
                    LinearProgressIndicator(),
                    SizedBox(height: 10),
                    _CreatorSearching(),
                  ],
                ),
              )
            else if (metaWorks.isEmpty && shelfMatches.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: EmptyState(
                  icon: Icons.person_search_outlined,
                  title: l10n.discoverCreatorWorksEmpty,
                  body: name,
                  action: search.hasError
                      ? OutlinedButton.icon(
                          onPressed: () =>
                              ref.invalidate(metaSearchProvider(name)),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: Text(l10n.retry),
                        )
                      : null,
                ),
              )
            else ...[
              if (shelfMatches.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
                  child: Text(l10n.searchOnShelf, style: BestType.sectionTitle(context)),
                ),
                for (final entry in shelfMatches)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: SizedBox(
                      width: 42,
                      height: 60,
                      child: BestCover(
                        title: entry.media.displayTitle,
                        url: entry.media.coverUrl,
                        radius: BestRadius.sm,
                      ),
                    ),
                    title: Text(
                      entry.media.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(kindLabel(l10n, entry.media.kind)),
                    onTap: () => openSeries(context, ref, entry.media),
                  ),
              ],
              if (metaWorks.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                  child: Text(l10n.searchInCatalogues, style: BestType.sectionTitle(context)),
                ),
                for (final work in metaWorks)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Material(
                      color: theme.colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(BestRadius.md),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => context.push(
                          Routes.metaWork(work.source, work.id),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 52,
                                height: 74,
                                child: BestCover(
                                  title: work.displayTitle,
                                  url: work.coverUrl,
                                  radius: BestRadius.sm,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      work.displayTitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 3,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        MetaSourceChip(
                                          source: work.source,
                                          compact: true,
                                        ),
                                        MetaScore(
                                          score: work.score,
                                          source: work.scoreSource,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.chevron_right_rounded, size: 18),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _CreatorSearching extends StatelessWidget {
  const _CreatorSearching();

  @override
  Widget build(BuildContext context) {
    return Text(
      AppLocalizations.of(context).discoverCreatorSearching,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall,
    );
  }
}

void openTagExplorer(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const TagExplorerScreen()),
  );
}

/// M34: genres and tags with real counts from the loaded catalogues and shelf.
class TagExplorerScreen extends ConsumerWidget {
  const TagExplorerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final home = ref.watch(metaHomeProvider);
    final manhwa = ref.watch(metaManhwaProvider);
    final shelf = ref.watch(allLibraryProvider);
    final blocked = ref.watch(blockedWordsProvider);
    final works = <MetaWork>[];
    final seen = <String>{};
    void add(MetaWork work) {
      if (isBlockedMeta(work, blocked)) return;
      if (seen.add('${work.source.name}:${work.id}')) works.add(work);
    }

    final value = home.value;
    if (value != null) {
      for (final work in [
        ...value.trending,
        ...value.airing,
        ...value.topAniList,
        ...value.topMal,
        ...value.topManhwa,
      ]) {
        add(work);
      }
    }
    final manhwaValue = manhwa.value;
    if (manhwaValue != null) {
      for (final work in manhwaValue) {
        add(work);
      }
    }
    final counts = <String, int>{};
    final genres = <String>{};
    void count(String raw, {required bool genre}) {
      final tag = raw.trim();
      if (tag.isEmpty) return;
      final key = tag.toLowerCase();
      if (isBlockedText(tag, blocked)) return;
      counts[key] = (counts[key] ?? 0) + 1;
      if (genre) genres.add(key);
    }

    for (final work in works) {
      for (final genre in work.genres) {
        count(genre, genre: true);
      }
      for (final tag in work.tags) {
        count(tag.name, genre: false);
      }
    }
    final entries = (shelf.value ?? const <LibraryEntry>[]);
    for (final entry in entries) {
      final media = entry.media;
      if (isBlockedMedia(media, blocked)) continue;
      for (final genre in media.genres) {
        count(genre, genre: true);
      }
      for (final tag in media.tags) {
        count(tag, genre: false);
      }
    }
    final display = <({String label, int count, bool genre})>[];
    final original = <String, String>{};
    for (final work in works) {
      for (final genre in work.genres) {
        original.putIfAbsent(genre.toLowerCase(), () => genre);
      }
      for (final tag in work.tags) {
        original.putIfAbsent(tag.name.toLowerCase(), () => tag.name);
      }
    }
    for (final entry in entries) {
      for (final genre in entry.media.genres) {
        original.putIfAbsent(genre.toLowerCase(), () => genre);
      }
      for (final tag in entry.media.tags) {
        original.putIfAbsent(tag.toLowerCase(), () => tag);
      }
    }
    counts.forEach((key, countValue) {
      display.add(
        (
          label: original[key] ?? key,
          count: countValue,
          genre: genres.contains(key),
        ),
      );
    });
    display.sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      if (byCount != 0) return byCount;
      return a.label.toLowerCase().compareTo(b.label.toLowerCase());
    });
    final loading =
        (home.isLoading && value == null) ||
        (shelf.isLoading && shelf.value == null);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.discoverTagExplorerTitle)),
      body: loading && display.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : display.isEmpty
          ? Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: EmptyState(
                  icon: Icons.local_offer_outlined,
                  title: l10n.discoverTagExplorerEmpty,
                  body: l10n.discoverTagExplorerBody,
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(metaHomeProvider);
                ref.invalidate(metaManhwaProvider);
                ref.invalidate(allLibraryProvider);
                try {
                  await ref.read(metaHomeProvider.future);
                } catch (_) {
                  // Rendered inline.
                }
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                children: [
                  Text(
                    l10n.discoverTagExplorerBody,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (final item in display)
                        ActionChip(
                          avatar: Icon(
                            item.genre
                                ? Icons.theater_comedy_outlined
                                : Icons.tag_rounded,
                            size: 14,
                            color: item.genre
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          label: Text(
                            '${item.label} · ${item.count}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          onPressed: () =>
                              context.push(Routes.metaSearchFor(item.label)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}

/// M33: horizontal strip of followed creators for the Database front page.
class FollowingCreatorsStrip extends ConsumerWidget {
  const FollowingCreatorsStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final follows = ref.watch(followedCreatorsProvider);
    if (follows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 0, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.people_alt_outlined,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  l10n.discoverFollowingTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 42,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(right: 20),
              itemCount: follows.length,
              separatorBuilder: (context, index) => const SizedBox(width: 7),
              itemBuilder: (context, index) => ActionChip(
                avatar: const Icon(Icons.person_rounded, size: 15),
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    follows[index],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                onPressed: () => openCreatorWorks(context, follows[index]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// M37: community scores for the same title from every catalogue that has one.
class RatingCompareSection extends ConsumerWidget {
  const RatingCompareSection({super.key, required this.work});

  final MetaWork work;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final key = MetaKey(work.source, work.id);
    final async = ref.watch(ratingComparisonProvider(key));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.discoverCompareRatings,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.retry,
              visualDensity: VisualDensity.compact,
              onPressed: () => ref.invalidate(ratingComparisonProvider(key)),
              icon: const Icon(Icons.refresh_rounded, size: 18),
            ),
          ],
        ),
        Text(
          l10n.discoverCompareBody,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 8),
        async.when(
          loading: () => Row(
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.discoverCompareLoading,
                  style: theme.textTheme.labelSmall,
                ),
              ),
            ],
          ),
          error: (error, stack) => Text(
            l10n.discoverCompareFailed,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          data: (rows) {
            if (rows.isEmpty) {
              return Text(
                l10n.discoverCompareEmpty,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              );
            }
            return Column(
              children: [
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: theme.colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(BestRadius.sm),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: row.source == work.source && row.id == work.id
                            ? null
                            : () => context.push(
                                Routes.metaWork(row.source, row.id),
                              ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              MetaSourceChip(source: row.source, compact: true),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  row.source == work.source &&
                                          row.id == work.id
                                      ? l10n.discoverCompareCurrent
                                      : row.displayTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              MetaScore(score: row.score),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// M35: recommendations derived from shared tags, genres and creators.
class MoreLikeThisSection extends ConsumerWidget {
  const MoreLikeThisSection({super.key, required this.work});

  final MetaWork work;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final home = ref.watch(metaHomeProvider).value;
    final manhwa = ref.watch(metaManhwaProvider).value ?? const <MetaWork>[];
    final blocked = ref.watch(blockedWordsProvider);
    final pool = <String, MetaWork>{};
    final recommended = <String>{};
    void add(MetaWork item, {bool fromProvider = false}) {
      if (item.source == work.source && item.id == work.id) return;
      if (isBlockedMeta(item, blocked)) return;
      final key = '${item.source.name}:${item.id}';
      if (fromProvider) recommended.add(key);
      pool.putIfAbsent(key, () => item);
    }

    for (final item in work.recommendations) {
      add(item, fromProvider: true);
    }
    if (home != null) {
      for (final item in [
        ...home.trending,
        ...home.airing,
        ...home.topAniList,
        ...home.topMal,
        ...home.topManhwa,
      ]) {
        add(item);
      }
    }
    for (final item in manhwa) {
      add(item);
    }
    final ranked = <(int, MetaWork)>[];
    pool.forEach((key, item) {
      final score = metaSimilarityScore(work, item);
      if (score <= 0 && !recommended.contains(key)) return;
      ranked.add((recommended.contains(key) ? score + 1000 : score, item));
    });
    ranked.sort((a, b) {
      final byScore = b.$1.compareTo(a.$1);
      if (byScore != 0) return byScore;
      final aScore = a.$2.score ?? 0;
      final bScore = b.$2.score ?? 0;
      return bScore.compareTo(aScore);
    });
    final suggestions = ranked.take(12).map((entry) => entry.$2).toList();
    if (suggestions.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 2),
          child: Text(
            l10n.discoverMoreLikeThis,
            style: BestType.sectionTitle(context),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
          child: Text(
            l10n.discoverMoreLikeThisBody,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        SizedBox(
          height: 228,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: suggestions.length,
            separatorBuilder: (context, index) => const SizedBox(width: 11),
            itemBuilder: (context, index) {
              final item = suggestions[index];
              return MetaPosterCard(
                work: item,
                width: 118,
                onTap: () =>
                    context.push(Routes.metaWork(item.source, item.id)),
              );
            },
          ),
        ),
      ],
    );
  }
}
