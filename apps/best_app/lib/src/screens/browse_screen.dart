import 'dart:async';
import 'dart:io';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../actions.dart';
import '../discover/discover_controllers.dart';
import '../discover/discover_models.dart';
import '../discover/discover_widgets.dart';
import '../extension_host.dart';
import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../navigation.dart';
import '../providers.dart';
import 'source_settings_sheet.dart';

class BrowseScreen extends ConsumerStatefulWidget {
  const BrowseScreen({
    super.key,
    this.initialSourceId,
    this.initialQuery = '',
    this.initialKind,
  });

  final String? initialSourceId;
  final String initialQuery;

  /// Optional media kind hint (e.g. from Encyclopedia's "Find in sources").
  /// When set to `MediaKind.anime`, only anime sources are shown, with a
  /// one-tap prompt to enable one if none are installed.
  final MediaKind? initialKind;

  @override
  ConsumerState<BrowseScreen> createState() => _BrowseScreenState();
}

enum _BrowseSort { relevance, title, rating, year }

class _BrowseScreenState extends ConsumerState<BrowseScreen> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String _searchTerm = '';
  String? _sourceId;

  MediaKind? _kind;
  _BrowseSort _sort = _BrowseSort.relevance;
  DiscoverFilter _filter = const DiscoverFilter();

  /// Extra pages fetched for a single source. Only shown while [_pagingKey]
  /// still matches the active source and query, so a late page can never leak
  /// into a different search.
  final List<Media> _more = <Media>[];
  int _page = 1;
  bool _hasMore = true;
  bool _loadingMore = false;
  bool _moreFailed = false;
  String? _pagingKey;
  int _pagingGeneration = 0;

  @override
  void initState() {
    super.initState();
    _sourceId = widget.initialSourceId;
    _kind = widget.initialKind;
    if (widget.initialQuery.trim().isNotEmpty) {
      final term = widget.initialQuery.trim();
      _search.text = term;
      _query = term;
      _searchTerm = term;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  String _keyFor(SourceAdapter source, String query) => '${source.id}|$query';

  void _resetPaging({bool filters = true}) {
    _pagingGeneration++;
    _more.clear();
    _page = 1;
    _hasMore = true;
    _loadingMore = false;
    _moreFailed = false;
    _pagingKey = null;
    if (filters) {
      _kind = null;
      _sort = _BrowseSort.relevance;
    }
  }

  /// One normalisation for every search path: the query is always trimmed
  /// before it reaches a provider, and identical terms are not re-committed.
  void _commitTerm(String raw, {bool remember = false}) {
    final term = raw.trim();
    if (remember && term.length >= 2) {
      ref.read(metaSearchHistoryProvider.notifier).remember(term);
    }
    if (term == _searchTerm && raw == _query) return;
    setState(() {
      _query = raw;
      _searchTerm = term;
      _resetPaging();
    });
  }

  void _onSearch(String value) {
    setState(() => _query = value);
    _debounce?.cancel();
    final term = value.trim();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      if (!mounted || term == _searchTerm) return;
      setState(() {
        _searchTerm = term;
        _resetPaging();
      });
    });
  }

  void _onSubmitted(String value) {
    _debounce?.cancel();
    _commitTerm(value, remember: true);
  }

  void _useRecent(String query) {
    final term = query.trim();
    _debounce?.cancel();
    _search.text = term;
    _search.selection = TextSelection.collapsed(offset: term.length);
    setState(() {
      _query = term;
      _searchTerm = term;
      _resetPaging();
    });
  }

  void _clear() {
    _search.clear();
    _debounce?.cancel();
    setState(() {
      _query = '';
      _searchTerm = '';
      _resetPaging();
    });
  }

  Future<void> _loadMore(SourceAdapter source, List<Media> base) async {
    if (_loadingMore || !_hasMore) return;
    final query = _searchTerm;
    final key = _keyFor(source, query);
    if (_pagingKey != null && _pagingKey != key) return;
    final generation = _pagingGeneration;
    final nextPage = _page + 1;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
      _pagingKey = key;
    });
    final started = DateTime.now();
    try {
      final works = query.isEmpty
          ? await source.popular(page: nextPage)
          : await source.search(query, page: nextPage);
      if (mounted) {
        ref
            .read(sourceHealthProvider.notifier)
            .recordSuccess(source.id, DateTime.now().difference(started));
      }
      if (!mounted || generation != _pagingGeneration) return;
      final seen = <String>{
        for (final work in base) work.id,
        for (final work in _more) work.id,
      };
      final fresh = <Media>[];
      for (final work in works) {
        if (seen.add(work.id)) fresh.add(work);
      }
      setState(() {
        _more.addAll(fresh);
        _page = nextPage;
        // A short or repeated page is the end; never ask a source that has
        // started repeating itself.
        _hasMore = works.isNotEmpty && fresh.isNotEmpty;
        _loadingMore = false;
        _pagingKey = key;
      });
    } catch (error) {
      if (mounted) {
        ref.read(sourceHealthProvider.notifier).recordFailure(source.id, error);
      }
      if (!mounted || generation != _pagingGeneration) return;
      setState(() {
        _loadingMore = false;
        _moreFailed = true;
      });
    }
  }

  static List<Media> _sortWorks(List<Media> works, _BrowseSort sort) {
    if (sort == _BrowseSort.relevance || works.length < 2) return works;
    int compareNullableNum(num? a, num? b) {
      if (a == null && b == null) return 0;
      if (a == null) return 1;
      if (b == null) return -1;
      return b.compareTo(a);
    }

    final indexed = <(int, Media)>[
      for (var i = 0; i < works.length; i++) (i, works[i]),
    ];
    indexed.sort((a, b) {
      final first = a.$2;
      final second = b.$2;
      final result = switch (sort) {
        _BrowseSort.title => first.displayTitle.toLowerCase().compareTo(
          second.displayTitle.toLowerCase(),
        ),
        _BrowseSort.rating => compareNullableNum(first.rating, second.rating),
        _BrowseSort.year => compareNullableNum(first.year, second.year),
        _BrowseSort.relevance => 0,
      };
      if (result != 0) return result;
      final byTitle = first.displayTitle.toLowerCase().compareTo(
        second.displayTitle.toLowerCase(),
      );
      if (byTitle != 0 && sort != _BrowseSort.title) return byTitle;
      return a.$1.compareTo(b.$1);
    });
    return [for (final entry in indexed) entry.$2];
  }

  String _sortLabel(AppLocalizations l10n, _BrowseSort sort) => switch (sort) {
    _BrowseSort.relevance => l10n.sort,
    _BrowseSort.title => l10n.sortTitle,
    _BrowseSort.rating => l10n.topRatedTitle,
    _BrowseSort.year => l10n.year,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final registry = ref.watch(sourceRegistryProvider);
    final allSources = registry.all;
    final wantsAnime = widget.initialKind?.isWatching == true;
    final sources = wantsAnime
        ? allSources
              .where((s) => s is ExtensionSourceAdapter && s.info.isAnime)
              .toList(growable: false)
        : allSources;
    final history = ref.watch(metaSearchHistoryProvider);

    if (wantsAnime && sources.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.browseTitle)),
        body: EmptyState(
          icon: Icons.live_tv_rounded,
          title: l10n.browseNoAnimeSourcesTitle,
          body: l10n.browseNoAnimeSourcesBody,
          action: FilledButton.icon(
            onPressed: () => context.push(Routes.sourcesForKind('anime')),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(l10n.browseEnableAnimeSource),
          ),
        ),
      );
    }

    if (sources.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.browseTitle)),
        body: EmptyState(
          icon: Icons.extension_off_outlined,
          title: l10n.nothingHere,
          body: l10n.menuDirectoryBody,
          action: FilledButton.icon(
            onPressed: () => context.push(Routes.sources),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(l10n.directoryTitle),
          ),
        ),
      );
    }

    // `null` means "all sources": the default view is the merged catalogue of
    // everything installed, and typing searches all of it at once.
    final source = _sourceId == null ? null : registry.byId(_sourceId!);
    final AsyncValue<List<Media>> results;
    if (source == null) {
      results = _searchTerm.isEmpty
          ? ref.watch(discoverProvider).whenData((feed) => feed.works)
          : ref.watch(searchAllProvider(_searchTerm));
    } else {
      results = ref.watch(
        browseProvider((sourceId: source.id, query: _searchTerm)),
      );
    }

    Future<void> reload() async {
      if (mounted) setState(() => _resetPaging(filters: false));
      if (source == null) {
        if (_searchTerm.isEmpty) {
          ref.invalidate(discoverProvider);
          try {
            await ref.read(discoverProvider.future);
          } catch (_) {
            // The error state is rendered inline.
          }
        } else {
          ref.invalidate(searchAllProvider(_searchTerm));
          try {
            await ref.read(searchAllProvider(_searchTerm).future);
          } catch (_) {
            // The error state is rendered inline.
          }
        }
        return;
      }
      final key = (sourceId: source.id, query: _searchTerm);
      ref.invalidate(browseProvider(key));
      try {
        await ref.read(browseProvider(key).future);
      } catch (_) {
        // The error state is rendered inline.
      }
    }

    final extension = source is ExtensionSourceAdapter ? source : null;

    Future<void> openSettings() async {
      if (extension == null) return;
      final changed = await showSourceSettings(
        context,
        host: extension.host,
        info: extension.info,
      );
      if (changed) await reload();
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(8, 12, 16, 0),
              child: Row(
                children: [
                  const BackButton(),
                  Expanded(
                    child: PageMasthead(
                      title: l10n.browseTitle,
                      subtitle: l10n.browseSubtitle(sources.length),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const WatchLaterIconButton(),
                          if (extension != null)
                            Semantics(
                              label: l10n.sourceSettings,
                              button: true,
                              child: IconButton(
                                tooltip: l10n.sourceSettings,
                                onPressed: openSettings,
                                icon: const Icon(Icons.tune_rounded),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: sources.length + 2,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return _SourcePill(
                      label: l10n.allSources,
                      selected: source == null,
                      onTap: () => setState(() {
                        _sourceId = null;
                        _resetPaging();
                      }),
                    );
                  }
                  if (index == sources.length + 1) {
                    return ActionChip(
                      avatar: const Icon(Icons.add_rounded, size: 17),
                      label: Text(l10n.directoryTitle),
                      onPressed: () => context.push(Routes.sources),
                    );
                  }
                  final candidate = sources[index - 1];
                  return _SourcePill(
                    label: candidate.name,
                    selected: candidate.id == source?.id,
                    onTap: () => setState(() {
                      _sourceId = candidate.id;
                      _resetPaging();
                    }),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: TextField(
                controller: _search,
                autofocus:
                    widget.initialSourceId == null &&
                    widget.initialQuery.trim().isEmpty,
                textInputAction: TextInputAction.search,
                onChanged: _onSearch,
                onSubmitted: _onSubmitted,
                decoration: InputDecoration(
                  hintText: source == null
                      ? l10n.searchAll
                      : l10n.searchSource(source.name),
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: _clear,
                        ),
                ),
              ),
            ),
            if (_query.trim().isEmpty && history.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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
                          onPressed: () => ref
                              .read(metaSearchHistoryProvider.notifier)
                              .clear(),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: Text(l10n.searchRecentClear),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final query in history)
                          InputChip(
                            key: ValueKey('recent-search-$query'),
                            avatar: const Icon(Icons.history_rounded, size: 15),
                            onPressed: () => _useRecent(query),
                            onDeleted: () => ref
                                .read(metaSearchHistoryProvider.notifier)
                                .remove(query),
                            deleteButtonTooltipMessage:
                                MaterialLocalizations.of(context)
                                    .deleteButtonTooltip,
                            label: Text(
                              query,
                              style: const TextStyle(fontSize: 11),
                            ),
                            visualDensity: VisualDensity.compact,
                            side: BorderSide(
                              color: theme.colorScheme.outlineVariant,
                            ),
                            backgroundColor:
                                theme.colorScheme.surfaceContainerLow,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: results.when(
                loading: () => const CustomScrollView(
                  physics: NeverScrollableScrollPhysics(),
                  slivers: [
                    SliverToBoxAdapter(child: SizedBox(height: 10)),
                    SliverPosterGridSkeleton(),
                  ],
                ),
                error: (error, stack) => EmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: l10n.sourceError,
                  body: extension == null
                      ? _friendlyError(l10n, error)
                      : '${_friendlyError(l10n, error)}\n\n${l10n.sourceSettingsHint}',
                  action: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton.icon(
                        onPressed: reload,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(l10n.retry),
                      ),
                      if (extension != null) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: openSettings,
                          icon: const Icon(Icons.tune_rounded, size: 18),
                          label: Text(l10n.sourceSettings),
                        ),
                      ],
                    ],
                  ),
                ),
                data: (works) {
                  final pagingKey = source == null
                      ? null
                      : _keyFor(source, _searchTerm);
                  final extras = pagingKey != null && _pagingKey == pagingKey
                      ? _more
                      : const <Media>[];
                  final blocked = ref.watch(blockedWordsProvider);
                  final all = applyMediaFilter(
                    <Media>[...works, ...extras],
                    _filter,
                    blocked,
                  );
                  if (all.isEmpty) {
                    final filteredOut = _filter.isActive || blocked.isNotEmpty;
                    return EmptyState(
                      icon: Icons.travel_explore_outlined,
                      eyebrow: (source?.name ?? l10n.sources).toUpperCase(),
                      title: _searchTerm.isNotEmpty
                          ? l10n.searchNoMatch(_searchTerm)
                          : l10n.nothingHere,
                      body: filteredOut && _searchTerm.isEmpty
                          ? l10n.discoverSurpriseEmpty
                          : _searchTerm.isNotEmpty
                          ? l10n.searchNoMatchBody
                          : l10n.nothingHereBody,
                      action: _filter.isActive
                          ? OutlinedButton.icon(
                              onPressed: () => setState(
                                () => _filter = const DiscoverFilter(),
                              ),
                              icon: const Icon(
                                Icons.filter_alt_off_rounded,
                                size: 18,
                              ),
                              label: Text(l10n.discoverFilterClear),
                            )
                          : _searchTerm.isEmpty
                          ? null
                          : OutlinedButton.icon(
                              onPressed: _clear,
                              icon: const Icon(Icons.close_rounded, size: 18),
                              label: Text(l10n.cancel),
                            ),
                    );
                  }
                  final kindCounts = <MediaKind, int>{};
                  for (final media in all) {
                    kindCounts[media.kind] = (kindCounts[media.kind] ?? 0) + 1;
                  }
                  final availableKinds = <MediaKind>[
                    for (final kind in MediaKind.values)
                      if ((kindCounts[kind] ?? 0) > 0) kind,
                  ];
                  final activeKind =
                      _kind != null && kindCounts.containsKey(_kind)
                      ? _kind
                      : null;
                  final filtered = activeKind == null
                      ? all
                      : <Media>[
                          for (final media in all)
                            if (media.kind == activeKind) media,
                        ];
                  final shown = _sortWorks(filtered, _sort);
                  final samePagingKey =
                      pagingKey != null &&
                      (_pagingKey == null || _pagingKey == pagingKey);
                  final canLoadMore =
                      source != null && samePagingKey && _hasMore;

                  Widget? footer;
                  if (source != null) {
                    if (_loadingMore) {
                      footer = const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 22,
                          vertical: 14,
                        ),
                        child: LinearProgressIndicator(),
                      );
                    } else if (_moreFailed) {
                      footer = Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              l10n.sourceErrorBody,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 6),
                            OutlinedButton.icon(
                              key: const ValueKey('browse-load-more-retry'),
                              onPressed: () => _loadMore(source, all),
                              icon: const Icon(Icons.refresh, size: 18),
                              label: Text(l10n.retry),
                            ),
                          ],
                        ),
                      );
                    } else if (canLoadMore) {
                      footer = Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                        child: Center(
                          child: OutlinedButton.icon(
                            key: const ValueKey('browse-load-more'),
                            onPressed: () => _loadMore(source, all),
                            icon: const Icon(
                              Icons.expand_more_rounded,
                              size: 18,
                            ),
                            label: Text(l10n.more),
                          ),
                        ),
                      );
                    }
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 4, 14, 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  l10n.resultCount(shown.length),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    letterSpacing: BestType.tracking(
                                      context,
                                      0.3,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            PopupMenuButton<_BrowseSort>(
                              key: const ValueKey('browse-sort'),
                              tooltip: l10n.sort,
                              initialValue: _sort,
                              onSelected: (value) =>
                                  setState(() => _sort = value),
                              itemBuilder: (context) => [
                                for (final option in _BrowseSort.values)
                                  PopupMenuItem<_BrowseSort>(
                                    value: option,
                                    child: Text(_sortLabel(l10n, option)),
                                  ),
                              ],
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(
                                    BestRadius.pill,
                                  ),
                                  border: Border.all(
                                    color: theme.colorScheme.outlineVariant,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.sort_rounded,
                                      size: 15,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      _sortLabel(l10n, _sort),
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: 40,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 7),
                              child: ChoiceChip(
                                key: const ValueKey('browse-filter-all'),
                                label: Text(
                                  l10n.filterAll,
                                  style: const TextStyle(fontSize: 11),
                                ),
                                selected: activeKind == null,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => setState(() => _kind = null),
                              ),
                            ),
                            for (final kind in availableKinds)
                              Padding(
                                padding: const EdgeInsets.only(right: 7),
                                child: ChoiceChip(
                                  key: ValueKey('browse-filter-${kind.name}'),
                                  label: Text(
                                    '${kindLabel(l10n, kind)} '
                                    '${kindCounts[kind]}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  selected: activeKind == kind,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (selected) => setState(
                                    () => _kind = selected ? kind : null,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: 46,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(20, 2, 20, 2),
                          children: [
                            DiscoverFilterButton(
                              buttonKey: const ValueKey('browse-filter-panel'),
                              filter: _filter,
                              query: _query,
                              sources: [
                                for (final item in sources)
                                  DiscoverSourceOption(item.id, item.name),
                              ],
                              onApply: (result) {
                                setState(() {
                                  _filter = result.filter;
                                  final savedQuery = result.query?.trim() ?? '';
                                  if (savedQuery.isNotEmpty &&
                                      savedQuery != _searchTerm) {
                                    _search.text = savedQuery;
                                    _search.selection = TextSelection.collapsed(
                                      offset: savedQuery.length,
                                    );
                                    _query = savedQuery;
                                    _searchTerm = savedQuery;
                                  }
                                  _resetPaging(filters: false);
                                });
                                final savedQuery = result.query?.trim() ?? '';
                                if (savedQuery.length >= 2) {
                                  ref
                                      .read(metaSearchHistoryProvider.notifier)
                                      .remember(savedQuery);
                                }
                              },
                            ),
                            const SizedBox(width: 8),
                            const BlockedWordsButton(),
                            const SizedBox(width: 8),
                            ActionChip(
                              key: const ValueKey('browse-tag-explorer'),
                              avatar: const Icon(
                                Icons.local_offer_outlined,
                                size: 16,
                              ),
                              label: Text(
                                l10n.discoverTagExplorer,
                                style: const TextStyle(fontSize: 11),
                              ),
                              onPressed: () => openTagExplorer(context),
                            ),
                            const SizedBox(width: 8),
                            ActionChip(
                              key: const ValueKey('browse-surprise'),
                              avatar: const Icon(
                                Icons.casino_outlined,
                                size: 16,
                              ),
                              label: Text(
                                l10n.discoverSurpriseMe,
                                style: const TextStyle(fontSize: 11),
                              ),
                              onPressed: shown.isEmpty
                                  ? null
                                  : () {
                                      final pick = pickRandomItem(shown);
                                      if (pick != null) {
                                        openSeries(context, ref, pick);
                                      }
                                    },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Expanded(
                        child: _BrowseGrid(
                          works: shown,
                          onOpen: (media) => openSeries(context, ref, media),
                          onRefresh: reload,
                          footer: footer,
                        ),
                      ),
                    ],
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

/// Turns a provider failure into one plain, localised sentence: a slow source,
/// a dead connection, or anything else the extension threw.
String _friendlyError(AppLocalizations l10n, Object error) {
  if (error is TimeoutException) return l10n.sourceErrorTimeoutBody;
  if (error is SocketException ||
      error is HttpException ||
      error is HandshakeException) {
    return l10n.sourceErrorNetworkBody;
  }
  final text = error.toString().toLowerCase();
  if (text.contains('socketexception') ||
      text.contains('failed host lookup') ||
      text.contains('clientexception') ||
      text.contains('network is unreachable') ||
      text.contains('timed out')) {
    return l10n.sourceErrorTimeoutBody;
  }
  return l10n.sourceErrorBody;
}

class _SourcePill extends StatelessWidget {
  const _SourcePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: selected
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(BestRadius.pill),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(BestRadius.pill),
                border: Border.all(
                  color: selected
                      ? theme.colorScheme.primary.withValues(alpha: 0.55)
                      : theme.colorScheme.outlineVariant,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.public_rounded,
                    size: 15,
                    color: selected
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 7),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 164),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: selected
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BrowseGrid extends StatelessWidget {
  const _BrowseGrid({
    required this.works,
    required this.onOpen,
    required this.onRefresh,
    this.footer,
  });

  final List<Media> works;
  final void Function(Media media) onOpen;
  final Future<void> Function() onRefresh;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = (width / 170).floor().clamp(2, 6).toInt();
        final tileWidth = (width - 40 - (columns - 1) * 12) / columns;

        return RefreshIndicator(
          onRefresh: onRefresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    mainAxisExtent: tileWidth * 1.5 + 66,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final media = works[index];
                    return MediaCard(
                      title: media.displayTitle,
                      subtitle: media.author?.trim().isNotEmpty == true
                          ? media.author!
                          : kindLabel(l10n, media.kind),
                      coverUrl: media.coverUrl,
                      badge: kindLabel(l10n, media.kind),
                      onTap: () => onOpen(media),
                    );
                  }, childCount: works.length),
                ),
              ),
              if (footer != null)
                SliverToBoxAdapter(child: footer)
              else
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        );
      },
    );
  }
}
