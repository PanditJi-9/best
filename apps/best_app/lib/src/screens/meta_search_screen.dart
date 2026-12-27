import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../actions.dart';
import '../discover/discover_controllers.dart';
import '../discover/discover_models.dart';
import '../discover/discover_widgets.dart';
import '../labels.dart';
import '../l10n/generated/app_localizations.dart';
import '../meta/meta_labels.dart';
import '../meta/meta_models.dart';
import '../meta/meta_providers.dart';
import '../meta/meta_widgets.dart';
import '../navigation.dart';
import '../providers.dart';

/// One field for everything Best knows about a title.
///
/// It reads your own shelf first, because the work you already follow is the
/// likeliest answer, then the three catalogues that publish titles, then hands
/// the same words to your installed sources. The query is debounced, because
/// each provider is somebody else's server. Results keep their provider's name
/// and colour; an AniList entry and a MAL entry for the same anime are never
/// stacked twice.
class MetaSearchScreen extends ConsumerStatefulWidget {
  const MetaSearchScreen({super.key, this.initialQuery});

  /// Lets a genre or a shared link land directly on its results instead of an
  /// empty field the person has to retype.
  final String? initialQuery;

  @override
  ConsumerState<MetaSearchScreen> createState() => _MetaSearchScreenState();
}

class _MetaSearchScreenState extends ConsumerState<MetaSearchScreen> {
  static const List<String> _examples = [
    'Frieren',
    'Solo Leveling',
    'One Piece',
    'Vagabond',
  ];

  static const String _prefsQueryKey = 'meta_search_last_query_v1';
  static const String _prefsScrollKey = 'meta_search_scroll_offset_v1';

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ScrollController _scroll = ScrollController();
  SharedPreferences? _prefs;
  Timer? _debounce;
  String _query = '';
  DiscoverFilter _filter = const DiscoverFilter();

  /// Incremented every time the committed query changes. A debounced timer or
  /// an older search captured under a previous value is ignored.
  int _generation = 0;

  double? _pendingScrollOffset;
  bool _scrollRestored = true;
  bool _restoreScheduled = false;

  @override
  void initState() {
    super.initState();
    _prefs = ref.read(preferencesProvider);
    _scroll.addListener(_saveScroll);
    final initial = widget.initialQuery?.trim() ?? '';
    var start = initial;
    if (start.isEmpty) {
      final saved = _prefs?.getString(_prefsQueryKey)?.trim() ?? '';
      if (saved.length >= 2) {
        start = saved;
        final offset = _prefs?.getDouble(_prefsScrollKey);
        if (offset != null && offset > 0) {
          _pendingScrollOffset = offset;
          _scrollRestored = false;
        }
      }
    }
    if (start.isNotEmpty) {
      _query = start;
      _controller.text = start;
      _controller.selection = TextSelection.collapsed(offset: start.length);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _saveScroll();
    _scroll.removeListener(_saveScroll);
    _scroll.dispose();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _saveScroll() {
    if (_scroll.hasClients) {
      unawaited(_prefs?.setDouble(_prefsScrollKey, _scroll.offset));
    }
  }

  void _resetScroll() {
    _pendingScrollOffset = null;
    _scrollRestored = true;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _applyQuery(String next) {
    if (!mounted) return;
    _generation++;
    setState(() => _query = next);
    unawaited(_prefs?.setString(_prefsQueryKey, next));
    unawaited(_prefs?.setDouble(_prefsScrollKey, 0.0));
    _resetScroll();
  }

  void _onChanged(String value) {
    if (!mounted) return;
    setState(() {});
    _debounce?.cancel();
    final generation = _generation;
    _debounce = Timer(const Duration(milliseconds: 260), () {
      if (!mounted || generation != _generation) return;
      final next = value.trim();
      if (next == _query) return;
      _applyQuery(next);
    });
  }

  void _submit(String value) {
    _debounce?.cancel();
    final next = value.trim();
    if (next.length >= 2) {
      ref.read(metaSearchHistoryProvider.notifier).remember(next);
    }
    if (next == _query) return;
    _applyQuery(next);
  }

  void _useExample(String value) {
    _controller.text = value;
    _controller.selection = TextSelection.collapsed(offset: value.length);
    _submit(value);
  }

  void _scheduleScrollRestore() {
    if (_scrollRestored || _restoreScheduled) return;
    _restoreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreScheduled = false;
      if (!mounted || _scrollRestored || !_scroll.hasClients) return;
      _scrollRestored = true;
      final target = _pendingScrollOffset;
      _pendingScrollOffset = null;
      if (target == null || target <= 0) return;
      final max = _scroll.position.maxScrollExtent;
      _scroll.jumpTo(target.clamp(0.0, max).toDouble());
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final ready = _query.length >= 2;
    final async = ready ? ref.watch(metaSearchProvider(_query)) : null;
    // The shelf answers from the local database, so it is watched even while
    // the catalogues are still on the wire.
    final shelf = ready ? ref.watch(librarySearchProvider(_query)) : null;
    if (ready && async != null && async.hasValue) {
      _scheduleScrollRestore();
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.searchEverything),
        titleSpacing: 0,
        surfaceTintColor: Colors.transparent,
        actions: const [BlockedWordsButton(iconOnly: true)],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: TextField(
              controller: _controller,
              focusNode: _focus,
              textInputAction: TextInputAction.search,
              onChanged: _onChanged,
              onSubmitted: _submit,
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13.5),
              decoration: InputDecoration(
                hintText: l10n.metaSearchHint,
                hintStyle: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).deleteButtonTooltip,
                        onPressed: () {
                          _controller.clear();
                          _debounce?.cancel();
                          _applyQuery('');
                          _focus.requestFocus();
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerLow,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(BestRadius.md),
                  borderSide: BorderSide(
                    color: theme.colorScheme.outlineVariant,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(BestRadius.md),
                  borderSide: BorderSide(
                    color: theme.colorScheme.outlineVariant,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(BestRadius.md),
                  borderSide: BorderSide(
                    color: theme.colorScheme.primary,
                    width: 1.4,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                DiscoverFilterButton(
                  buttonKey: const ValueKey('meta-filter'),
                  filter: _filter,
                  metaMode: true,
                  query: _query,
                  onApply: (result) {
                    setState(() => _filter = result.filter);
                    final q = result.query?.trim() ?? '';
                    if (q.isNotEmpty && q != _query.trim()) {
                      _controller.text = q;
                      _controller.selection = TextSelection.collapsed(
                        offset: q.length,
                      );
                      _applyQuery(q);
                      if (q.length >= 2) {
                        ref.read(metaSearchHistoryProvider.notifier).remember(q);
                      }
                    }
                  },
                ),
                if (_filter.isActive) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.discoverFiltersActive,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (ready)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () {
                    _focus.unfocus();
                    context.push(Routes.browseQuery(_query));
                  },
                  icon: const Icon(Icons.travel_explore_rounded, size: 20),
                  label: Text(
                    l10n.searchInSources(_query),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          Expanded(
            child: !ready
                ? _SearchStart(
                    l10n: l10n,
                    examples: _examples,
                    history: ref.watch(metaSearchHistoryProvider),
                    onExample: _useExample,
                    onClearHistory: () =>
                        ref.read(metaSearchHistoryProvider.notifier).clear(),
                    onRemoveHistory: (query) => ref
                        .read(metaSearchHistoryProvider.notifier)
                        .remove(query),
                  )
                : _SearchResults(
                    catalogues: async!,
                    shelf: shelf!,
                    query: _query,
                    filter: _filter,
                    blocked: ref.watch(blockedWordsProvider),
                    controller: _scroll,
                    l10n: l10n,
                    onRetry: () =>
                        ref.read(metaRefreshProvider.notifier).bump(),
                    onRetryShelf: () =>
                        ref.invalidate(librarySearchProvider(_query)),
                    onOpen: (work) {
                      _saveScroll();
                      context.push(Routes.metaWork(work.source, work.id));
                    },
                    onOpenShelf: (entry) {
                      _saveScroll();
                      openSeries(context, ref, entry.media);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _SearchStart extends StatelessWidget {
  const _SearchStart({
    required this.l10n,
    required this.examples,
    required this.history,
    required this.onExample,
    required this.onClearHistory,
    required this.onRemoveHistory,
  });

  final AppLocalizations l10n;
  final List<String> examples;
  final List<String> history;
  final ValueChanged<String> onExample;
  final VoidCallback onClearHistory;
  final ValueChanged<String> onRemoveHistory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
      children: [
        Icon(
          Icons.travel_explore_rounded,
          size: 52,
          color: theme.colorScheme.primary.withValues(alpha: 0.55),
        ),
        const SizedBox(height: 16),
        Text(
          l10n.searchEverythingBody,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          l10n.metaSearchStartBody,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontSize: 11.5,
            height: 1.5,
          ),
        ),
        if (history.isNotEmpty) ...[
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.searchRecent,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: onClearHistory,
                child: Text(l10n.searchRecentClear),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final query in history)
                InputChip(
                  key: ValueKey('recent-search-$query'),
                  avatar: const Icon(Icons.history_rounded, size: 15),
                  onPressed: () => onExample(query),
                  onDeleted: () => onRemoveHistory(query),
                  deleteButtonTooltipMessage: MaterialLocalizations.of(
                    context,
                  ).deleteButtonTooltip,
                  label: Text(query, style: const TextStyle(fontSize: 11)),
                  visualDensity: VisualDensity.compact,
                  side: BorderSide(color: theme.colorScheme.outlineVariant),
                  backgroundColor: theme.colorScheme.surfaceContainerLow,
                ),
            ],
          ),
        ],
        const SizedBox(height: 22),
        Text(
          l10n.metaTryExamples,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontSize: 10.5,
            letterSpacing: BestType.tracking(context, 0.4),
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 9),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final example in examples)
              ActionChip(
                onPressed: () => onExample(example),
                label: Text(example, style: const TextStyle(fontSize: 11)),
                visualDensity: VisualDensity.compact,
                side: BorderSide(color: theme.colorScheme.outlineVariant),
                backgroundColor: theme.colorScheme.surfaceContainerLow,
              ),
          ],
        ),
        const SizedBox(height: 26),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final source in const [
              MetaSource.anilist,
              MetaSource.myAnimeList,
              MetaSource.hwa,
            ]) ...[
              MetaSourceChip(source: source, compact: true),
              const SizedBox(width: 5),
            ],
          ],
        ),
      ],
    );
  }
}

class _SearchResults extends StatelessWidget {
  const _SearchResults({
    required this.catalogues,
    required this.shelf,
    required this.query,
    required this.filter,
    required this.blocked,
    required this.controller,
    required this.l10n,
    required this.onRetry,
    required this.onRetryShelf,
    required this.onOpen,
    required this.onOpenShelf,
  });

  final AsyncValue<MetaSearchResults> catalogues;
  final AsyncValue<List<LibraryEntry>> shelf;
  final String query;
  final DiscoverFilter filter;
  final List<String> blocked;
  final ScrollController controller;
  final AppLocalizations l10n;
  final VoidCallback onRetry;
  final VoidCallback onRetryShelf;
  final ValueChanged<MetaWork> onOpen;
  final ValueChanged<LibraryEntry> onOpenShelf;

  @override
  Widget build(BuildContext context) {
    final raw = catalogues.value;
    // Ignore a late answer that belongs to an earlier query.
    final results =
        raw != null &&
            raw.query.trim().toLowerCase() == query.trim().toLowerCase()
        ? raw
        : null;
    final stale = results == null && !catalogues.hasError;
    final entries = [
      for (final entry in shelf.value ?? const <LibraryEntry>[])
        if (mediaMatchesFilter(entry.media, filter, blocked)) entry,
    ];
    final anime = results == null
        ? const <MetaWork>[]
        : applyMetaFilter(results.anime, filter, blocked);
    final manhwa = results == null
        ? const <MetaWork>[]
        : applyMetaFilter(results.manhwa, filter, blocked);
    final bySource = <MetaSource, List<MetaWork>>{};
    for (final work in anime) {
      bySource.putIfAbsent(work.source, () => <MetaWork>[]).add(work);
    }
    for (final work in manhwa) {
      bySource.putIfAbsent(work.source, () => <MetaWork>[]).add(work);
    }
    final sectionSources = <MetaSource>[
      MetaSource.anilist,
      MetaSource.myAnimeList,
      MetaSource.hwa,
      for (final source in MetaSource.values)
        if (!const [
          MetaSource.anilist,
          MetaSource.myAnimeList,
          MetaSource.hwa,
        ].contains(source) &&
            (bySource[source]?.isNotEmpty ?? false))
          source,
    ].where((source) => bySource[source]?.isNotEmpty ?? false).toList();
    return RefreshIndicator(
      onRefresh: () async {
        onRetry();
        onRetryShelf();
      },
      child: ListView(
        key: const PageStorageKey('meta-search-results'),
        controller: controller,
        // Keep the first rows built while an offset deep in the list is
        // restored, so the page returns to the same place without a flash.
        scrollCacheExtent: const ScrollCacheExtent.pixels(1000),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          if (shelf.isLoading) const LinearProgressIndicator(),
          if (shelf.hasError)
            _SearchError(
              title: l10n.searchOnShelf,
              l10n: l10n,
              message: shelf.error.toString(),
              onRetry: onRetryShelf,
            ),
          if (entries.isNotEmpty) ...[
            _ResultSectionHeader(
              title: l10n.searchOnShelf,
              count: entries.length,
            ),
            for (final entry in entries)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: WorkCard(
                  density: WorkCardDensity.row,
                  title: entry.media.displayTitle,
                  coverUrl: entry.media.coverUrl,
                  subtitle:
                      '${entry.completedUnits}/${entry.totalUnits} · '
                      '${kindLabel(l10n, entry.media.kind)}',
                  onTap: () => onOpenShelf(entry),
                ),
              ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 8),
            child: Text(
              l10n.searchInCatalogues,
              style: BestType.sectionTitle(context),
            ),
          ),
          _SourceProgressRow(
            results: results,
            loading: catalogues.isLoading || stale,
            errored: catalogues.hasError,
            l10n: l10n,
          ),
          if (catalogues.isLoading || stale)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              child: LinearProgressIndicator(),
            ),
          if (catalogues.hasError)
            _SearchError(
              l10n: l10n,
              message: catalogues.error.toString(),
              onRetry: onRetry,
            ),
          if (results != null) ...[
            MetaSourceNotice(
              failures: results.failures,
              retryLabel: l10n.retry,
              onRetry: onRetry,
            ),
            for (final source in sectionSources) ...[
              _ResultSectionHeader(
                source: source,
                title: switch (source) {
                  MetaSource.anilist => l10n.metaAnimeResults,
                  MetaSource.hwa => l10n.metaManhwaResults,
                  _ => source.label,
                },
                count: bySource[source]!.length,
              ),
              for (final work in bySource[source]!)
                _ResultRow(work: work, onTap: () => onOpen(work)),
            ],
            if (anime.isEmpty &&
                manhwa.isEmpty &&
                entries.isEmpty &&
                !catalogues.isLoading)
              Padding(
                padding: const EdgeInsets.all(18),
                child: EmptyState(
                  icon: Icons.search_off_rounded,
                  title: l10n.metaNoResults,
                  body: l10n.metaNoResultsBody,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _SourceProgressRow extends StatelessWidget {
  const _SourceProgressRow({
    required this.results,
    required this.loading,
    required this.errored,
    required this.l10n,
  });

  final MetaSearchResults? results;
  final bool loading;
  final bool errored;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const sources = [
      MetaSource.anilist,
      MetaSource.myAnimeList,
      MetaSource.hwa,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
      child: Wrap(
        spacing: 7,
        runSpacing: 6,
        children: [
          for (final source in sources)
            Builder(
              builder: (context) {
                final failed =
                    (results?.failures.containsKey(source) ?? false) ||
                    (errored && results == null);
                final done = results != null && !failed;
                final label = failed
                    ? l10n.discoverSourceFailed
                    : done
                    ? l10n.discoverSourceDone
                    : l10n.discoverSourceLoading;
                final color = failed
                    ? theme.colorScheme.error
                    : done
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant;
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(BestRadius.pill),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MetaSourceDot(source: source),
                      const SizedBox(width: 4),
                      Text(
                        source.shortLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 5),
                      if (!done && !failed)
                        const Padding(
                          padding: EdgeInsetsDirectional.only(end: 4),
                          child: SizedBox(
                            width: 9,
                            height: 9,
                            child: CircularProgressIndicator(strokeWidth: 1.5),
                          ),
                        ),
                      Text(
                        label,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 9.5,
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _ResultSectionHeader extends StatelessWidget {
  const _ResultSectionHeader({
    this.source,
    required this.title,
    required this.count,
  });

  final MetaSource? source;
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
      child: Row(
        children: [
          if (source != null) ...[
            MetaSourceDot(source: source!),
            const SizedBox(width: 7),
          ],
          Flexible(
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 10.5,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.work, required this.onTap});

  final MetaWork work;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final facts = <String>[];
    final format = metaFormatLabel(work.format);
    if (format.isNotEmpty) facts.add(format);
    if (work.episodes != null) {
      facts.add('${work.episodes} ${l10n.metaEpShort}');
    }
    if (work.chapters != null) {
      facts.add('${work.chapters} ${l10n.metaChShort}');
    }
    if (work.year != null) facts.add('${work.year}');
    if (facts.isEmpty && work.genres.isNotEmpty) {
      facts.add(work.genres.take(2).join(' · '));
    }

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 52,
              height: 78,
              child: BestCover(
                title: work.displayTitle,
                url: work.coverUrl,
                radius: BestRadius.sm,
              ),
            ),
            const SizedBox(width: 11),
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
                      height: 1.25,
                    ),
                  ),
                  if (work.nativeTitle != null &&
                      work.nativeTitle!.trim().isNotEmpty &&
                      work.nativeTitle != work.displayTitle) ...[
                    const SizedBox(height: 1),
                    Text(
                      work.nativeTitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 10,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    facts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 7,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      MetaSourceChip(source: work.source, compact: true),
                      MetaScore(score: work.score, source: work.scoreSource),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Padding(
              padding: const EdgeInsets.only(top: 26),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchError extends StatelessWidget {
  const _SearchError({
    this.title,
    required this.l10n,
    required this.message,
    required this.onRetry,
  });

  final AppLocalizations l10n;
  final String? title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: EmptyState(
          icon: Icons.cloud_off_rounded,
          title: title ?? l10n.metaError,
          body: message,
          action: FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(l10n.retry),
          ),
        ),
      ),
    );
  }
}
