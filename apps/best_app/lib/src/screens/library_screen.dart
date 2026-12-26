import 'dart:async';
import 'dart:math';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../actions.dart';
import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../navigation.dart';
import '../providers.dart';
import 'epub_reader_screen.dart';

/// The category registry of the shelf on screen. Manga and anime keep separate
/// lists, so a name made on one shelf never shows up on the other.
ShelfCategoriesController shelfRegistry(WidgetRef ref) {
  final shelf = ref.read(libraryQueryProvider).shelf ?? LibraryShelf.reading;
  return shelf == LibraryShelf.watching
      ? ref.read(watchingCategoriesProvider.notifier)
      : ref.read(categoriesProvider.notifier);
}

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  static const String _sortReversedKey = 'library.sort_reversed';
  static const String _recentSearchKey = 'library_search_history_v1';
  static const int _recentSearchLimit = 8;

  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  late bool _grid;
  late bool _searchOpen;
  late bool _sortReversed;

  /// Selection is keyed by stored id and keeps the row it selected, so a bulk
  /// action never needs to re-read the shelf (and cannot act on a stale list).
  final Map<String, Media> _selected = {};
  final Set<String> _recentRandomIds = {};
  List<String> _recentSearches = const <String>[];
  bool _selecting = false;
  bool _bulkBusy = false;
  int _bulkDone = 0;
  int _bulkTotal = 0;

  void _pickRandomWork(BuildContext context, List<LibraryEntry> entries) {
    if (entries.isEmpty) return;
    final available = entries
        .where((e) => !_recentRandomIds.contains(e.media.id))
        .toList(growable: false);
    final pool = available.isNotEmpty ? available : entries;
    if (available.isEmpty) _recentRandomIds.clear();
    final chosen = pool[Random().nextInt(pool.length)].media;
    _recentRandomIds.add(chosen.id);
    context.push(Routes.series(chosen.ref.sourceId, chosen.ref.url));
  }

  @override
  void initState() {
    super.initState();
    final preferences = ref.read(preferencesProvider);
    _grid = preferences?.getBool('library.grid') ?? true;
    _sortReversed = preferences?.getBool(_sortReversedKey) ?? false;
    _recentSearches = _readRecentSearches(preferences);
    _search.text = ref.read(libraryQueryProvider).search.trim();
    _searchOpen = _search.text.isNotEmpty;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Same folding the matcher applies, so the stored query and the words
  /// remembered for recent searches never keep stray spaces or Arabic variants.
  String _cleanSearch(String value) => SearchText.normalize(value).trim();

  List<String> _readRecentSearches(SharedPreferences? preferences) {
    final stored = preferences?.getStringList(_recentSearchKey);
    if (stored == null) return const <String>[];
    return stored
        .map(_cleanSearch)
        .where((value) => value.length >= 2)
        .take(_recentSearchLimit)
        .toList(growable: false);
  }

  void _persistRecentSearches(List<String> next) {
    unawaited(
      ref.read(preferencesProvider)?.setStringList(_recentSearchKey, next),
    );
  }

  void _rememberSearch(String raw) {
    final value = _cleanSearch(raw);
    if (value.length < 2) return;
    final lower = value.toLowerCase();
    final next = <String>[
      value,
      ..._recentSearches.where((entry) => entry.toLowerCase() != lower),
    ].take(_recentSearchLimit).toList(growable: false);
    if (_sameList(next, _recentSearches)) return;
    _persistRecentSearches(next);
    if (!mounted) {
      _recentSearches = next;
      return;
    }
    setState(() => _recentSearches = next);
  }

  bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _removeRecentSearch(String query) {
    final lower = query.toLowerCase();
    final next = _recentSearches
        .where((entry) => entry.toLowerCase() != lower)
        .toList(growable: false);
    if (next.length == _recentSearches.length) return;
    _persistRecentSearches(next);
    setState(() => _recentSearches = next);
  }

  void _clearRecentSearches() {
    if (_recentSearches.isEmpty) return;
    _persistRecentSearches(const <String>[]);
    setState(() => _recentSearches = const <String>[]);
  }

  void _useRecentSearch(String query) {
    _debounce?.cancel();
    final clean = _cleanSearch(query);
    _search.value = TextEditingValue(
      text: clean,
      selection: TextSelection.collapsed(offset: clean.length),
    );
    ref.read(libraryQueryProvider.notifier).setSearch(clean);
    _rememberSearch(clean);
    setState(() {});
  }

  void _submitSearch(String value) {
    _debounce?.cancel();
    final clean = _cleanSearch(value);
    if (_search.text != clean) {
      _search.value = TextEditingValue(
        text: clean,
        selection: TextSelection.collapsed(offset: clean.length),
      );
    }
    ref.read(libraryQueryProvider.notifier).setSearch(clean);
    _rememberSearch(clean);
    setState(() {});
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    final clean = _cleanSearch(value);
    setState(() {});
    if (clean.isEmpty) {
      ref.read(libraryQueryProvider.notifier).setSearch('');
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 240), () {
      ref.read(libraryQueryProvider.notifier).setSearch(clean);
    });
  }

  void _toggleSearch() {
    if (_searchOpen) {
      _debounce?.cancel();
      _search.clear();
      ref.read(libraryQueryProvider.notifier).setSearch('');
    }
    setState(() => _searchOpen = !_searchOpen);
  }

  void _toggleGrid() {
    setState(() => _grid = !_grid);
    ref.read(preferencesProvider)?.setBool('library.grid', _grid);
  }

  void _resetNarrowing() {
    _debounce?.cancel();
    _search.clear();
    ref.read(libraryQueryProvider.notifier)
      ..setSearch('')
      ..setFilter(LibraryFilter.all);
    setState(() {});
  }

  void _switchShelf(LibraryShelf shelf) {
    _clearSelection();
    ref.read(libraryQueryProvider.notifier).setShelf(shelf);
  }

  /// The provider orders title A→Z and dates newest first. [reversed] flips
  /// that natural order for the active sort, and the direction is remembered.
  List<LibraryEntry> _ordered(
    List<LibraryEntry> entries,
    LibraryQuery query,
  ) {
    if (!_sortReversed || query.sort == LibrarySort.random) return entries;
    return entries.reversed.toList(growable: false);
  }

  bool _effectiveDescending(LibrarySort sort) {
    return switch (sort) {
      LibrarySort.title => _sortReversed,
      LibrarySort.recentlyRead || LibrarySort.recentlyAdded => !_sortReversed,
      LibrarySort.random => false,
    };
  }

  String _directionLabel(
    AppLocalizations l10n,
    LibrarySort sort,
    bool descending,
  ) {
    if (sort == LibrarySort.title) return descending ? 'Z→A' : 'A→Z';
    return descending ? l10n.readerSortNewest : l10n.readerSortOldest;
  }

  void _setSortDirection(LibrarySort sort, bool descending) {
    if (sort == LibrarySort.random) return;
    final reversed = sort == LibrarySort.title ? descending : !descending;
    if (reversed == _sortReversed) return;
    setState(() => _sortReversed = reversed);
    unawaited(
      ref.read(preferencesProvider)?.setBool(_sortReversedKey, reversed),
    );
  }

  void _toggleSortDirection(LibrarySort sort) {
    _setSortDirection(sort, !_effectiveDescending(sort));
  }

  void _startSelection(Media media) {
    if (_bulkBusy) return;
    setState(() {
      _selecting = true;
      _selected[media.id] = media;
    });
  }

  void _toggleSelection(Media media) {
    if (_bulkBusy) return;
    setState(() {
      if (_selected.containsKey(media.id)) {
        _selected.remove(media.id);
      } else {
        _selected[media.id] = media;
      }
      if (_selected.isEmpty) _selecting = false;
    });
  }

  void _clearSelection() {
    setState(() {
      _selected.clear();
      _selecting = false;
    });
  }

  /// Empties the check marks but keeps select mode open, so "select all"
  /// followed by "clear" leaves the person free to pick individual works.
  void _clearSelectedOnly() {
    if (_bulkBusy || _selected.isEmpty) return;
    setState(() => _selected.clear());
  }

  void _selectAll(List<LibraryEntry> entries) {
    if (_bulkBusy || entries.isEmpty) return;
    setState(() {
      _selecting = true;
      _selected
        ..clear()
        ..addEntries(
          entries.map((entry) => MapEntry(entry.media.id, entry.media)),
        );
    });
  }

  void _onOpen(Media media) {
    if (_selecting) {
      _toggleSelection(media);
      return;
    }
    final searching = ref.read(libraryQueryProvider).search;
    if (searching.isNotEmpty) _rememberSearch(searching);
    openSeries(context, ref, media);
  }

  /// Pull to refresh means "ask the sources what changed", not "re-run the
  /// query": the shelf is a local database, so a repaint alone would be a lie.
  Future<void> _refresh() async {
    final l10n = AppLocalizations.of(context);
    final controller = ref.read(libraryRefreshProvider.notifier);
    await controller.refreshAll();
    ref.invalidate(libraryProvider);
    ref.invalidate(libraryTabsProvider);
    ref.invalidate(continueProvider);
    ref.invalidate(resumeProvider);
    try {
      await ref.read(libraryProvider.future);
    } catch (_) {
      // The error state is already rendered by the list below.
    }
    if (!mounted) return;
    final progress = ref.read(libraryRefreshProvider);
    controller.clear();
    if (progress.total == 0) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.refreshDone(progress.done, progress.failed)),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final query = ref.watch(libraryQueryProvider);
    final shelf = ref.watch(libraryProvider);
    final tabs = ref.watch(libraryVisibleTabsProvider).value;
    final shelfKind = query.shelf ?? LibraryShelf.reading;
    final filtering = query.filter != LibraryFilter.all;
    final currentTag = query.tag;
    final total = tabs?.total;
    final categories = tabs?.categories ?? const <CategorySummary>[];
    final defaultCount = tabs?.uncategorized ?? 0;
    final hidden = ref.watch(hiddenCategoriesProvider);
    final reveal = ref.watch(revealHiddenProvider);
    final shownQuery = query.copyWith(
      hiddenTags: hidden,
      includeHidden: reveal,
    );
    // The visible shelf: the same rules the provider applies, so select-all
    // only ever picks what the person can see under search/filter/category.
    final visibleEntries = _ordered(
      LibraryPolicy.apply(shelf.value ?? const <LibraryEntry>[], shownQuery),
      shownQuery,
    );

    return PopScope(
      canPop: !_selecting && _selected.isEmpty,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop &&
            !_bulkBusy &&
            (_selecting || _selected.isNotEmpty)) {
          _clearSelection();
        }
      },
      child: SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 8, 0),
            child: _selecting
                ? _selectionHeader(l10n, visibleEntries)
                : _header(context, l10n, query, total, visibleEntries),
          ),
          if (_selecting)
            _BulkBar(
              busy: _bulkBusy,
              done: _bulkDone,
              total: _bulkTotal,
              onFavorite: _favoriteAll,
              onCategory: _addCategoryToSelection,
              onRemove: _removeAll,
              onRemoveFromCategory: currentTag == null
                  ? null
                  : () => _removeFromCategory(currentTag),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: SegmentedButton<LibraryShelf>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: LibraryShelf.reading,
                    label: Text(l10n.kindManga),
                    icon: const Icon(Icons.menu_book_outlined, size: 18),
                  ),
                  ButtonSegment(
                    value: LibraryShelf.watching,
                    label: Text(l10n.kindAnime),
                    icon: const Icon(Icons.movie_outlined, size: 18),
                  ),
                ],
                selected: {shelfKind},
                onSelectionChanged: (value) => _switchShelf(value.first),
              ),
            ),
            const SizedBox(height: 8),
            _ShelfTabs(
              defaultLabel: l10n.categoryDefault,
              defaultCount: defaultCount,
              defaultSelected: query.uncategorized && currentTag == null,
              categories: categories,
              selectedTag: currentTag,
              onDefault: () =>
                  ref.read(libraryQueryProvider.notifier).setUncategorized(),
              onCategory: (name) =>
                  ref.read(libraryQueryProvider.notifier).setTag(name),
              onCategoryLongPress: _showTabActions,
              onManage: () => _showCategories(context),
              manageLabel: l10n.categoryManage,
            ),
            if (_searchOpen) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: TextField(
                  key: const ValueKey('library-search'),
                  controller: _search,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: _onSearch,
                  onSubmitted: _submitSearch,
                  decoration: InputDecoration(
                    hintText: l10n.searchLibrary,
                    helperText: l10n.librarySearchHint,
                    helperMaxLines: 2,
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _search.clear();
                              _onSearch('');
                            },
                          ),
                  ),
                ),
              ),
              if (_cleanSearch(_search.text).isEmpty &&
                  _recentSearches.isNotEmpty)
                _recentSearchBar(context, l10n),
            ],
            if (filtering)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Wrap(
                  children: [
                    InputChip(
                      label: Text(filterLabel(l10n, query.filter)),
                      visualDensity: VisualDensity.compact,
                      onDeleted: () => ref
                          .read(libraryQueryProvider.notifier)
                          .setFilter(LibraryFilter.all),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 4),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  ..._shelfSlivers(
                    context,
                    l10n,
                    shelf,
                    query,
                    total,
                    shelfKind,
                    shownQuery,
                  ),
                  // Breathing room after the last work, above the navigation dock.
                  const SliverToBoxAdapter(child: SizedBox(height: 28)),
                ],
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _header(
    BuildContext context,
    AppLocalizations l10n,
    LibraryQuery query,
    int? total,
    List<LibraryEntry> visibleEntries,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final filtering = query.filter != LibraryFilter.all;
    final sort = query.sort;
    final randomOrder = sort == LibrarySort.random;
    final descending = _effectiveDescending(sort);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.navLibrary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: BestType.pageTitle(context),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    total == null ? l10n.tagline : l10n.librarySummary(total),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: BestType.body(context),
                  ),
                ],
              ),
            ),
            IconButton(
              key: const ValueKey('library-select'),
              tooltip: l10n.bulkSelectAll,
              onPressed: _bulkBusy || visibleEntries.isEmpty
                  ? null
                  : () => _selectAll(visibleEntries),
              icon: const Icon(Icons.checklist_rounded),
            ),
            IconButton(
              tooltip: l10n.searchLibrary,
              onPressed: _toggleSearch,
              icon: Icon(
                _searchOpen ? Icons.search_off_rounded : Icons.search_rounded,
                color: _searchOpen ? scheme.primary : null,
              ),
            ),
            PopupMenuButton<String>(
              tooltip: l10n.libraryMore,
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (String value) {
                if (value == 'categories') {
                  _showCategories(context);
                } else if (value == 'sort') {
                  _showSort(context, query);
                } else if (value == 'local') {
                  LocalArchivePicker.pickAndOpen(context);
                } else if (value == 'random') {
                  _pickRandomWork(context, visibleEntries);
                }
              },
              itemBuilder: (BuildContext ctx) {
                return [
                  PopupMenuItem<String>(
                    value: 'categories',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.folder_outlined),
                      title: Text(l10n.categoryManage),
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'local',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.folder_zip_outlined),
                      title: Text(l10n.libraryOpenLocal),
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'random',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.casino_outlined),
                      title: Text(l10n.libraryRandomPick),
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'sort',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.swap_vert),
                      title: Text(l10n.sort),
                    ),
                  ),
                ];
              },
            ),
          ],
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            Flexible(
              child: Tooltip(
                message: l10n.librarySort,
                child: TextButton.icon(
                  key: const ValueKey('library-sort'),
                  onPressed: () => _showSort(context, query),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.sort_rounded, size: 18),
                  label: Text(
                    sortLabel(l10n, sort),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('library-sort-direction'),
              tooltip: randomOrder
                  ? l10n.sortRandom
                  : _directionLabel(l10n, sort, descending),
              onPressed: randomOrder ? null : () => _toggleSortDirection(sort),
              visualDensity: VisualDensity.compact,
              icon: Icon(
                randomOrder
                    ? Icons.swap_vert_rounded
                    : descending
                        ? Icons.arrow_downward_rounded
                        : Icons.arrow_upward_rounded,
                size: 20,
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: l10n.libraryFilter,
              onPressed: () => _showFilters(context, query),
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.tune_rounded,
                color: filtering ? scheme.primary : null,
              ),
            ),
            IconButton(
              tooltip: _grid ? l10n.libraryListView : l10n.libraryGridView,
              onPressed: _toggleGrid,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                _grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _recentSearchBar(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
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
                key: const ValueKey('library-recent-clear'),
                onPressed: _clearRecentSearches,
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
              for (final item in _recentSearches)
                InputChip(
                  key: ValueKey('library-recent-search-$item'),
                  avatar: const Icon(Icons.history_rounded, size: 15),
                  label: Text(item, style: const TextStyle(fontSize: 11)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _useRecentSearch(item),
                  onDeleted: () => _removeRecentSearch(item),
                  deleteButtonTooltipMessage:
                      MaterialLocalizations.of(context).deleteButtonTooltip,
                  side: BorderSide(color: theme.colorScheme.outlineVariant),
                  backgroundColor: theme.colorScheme.surfaceContainerLow,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _selectionHeader(
    AppLocalizations l10n,
    List<LibraryEntry> visibleEntries,
  ) {
    return Row(
      children: [
        IconButton(
          key: const ValueKey('library-selection-exit'),
          tooltip: l10n.cancel,
          onPressed: _bulkBusy ? null : _clearSelection,
          icon: const Icon(Icons.close_rounded),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            '${_selected.length} ${l10n.bulkSelected}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: BestType.sectionTitle(context),
          ),
        ),
        TextButton(
          key: const ValueKey('library-selection-clear'),
          onPressed: _bulkBusy || _selected.isEmpty ? null : _clearSelectedOnly,
          child: Text(l10n.bulkClear),
        ),
        TextButton(
          key: const ValueKey('library-selection-all'),
          onPressed: _bulkBusy || visibleEntries.isEmpty
              ? null
              : () => _selectAll(visibleEntries),
          child: Text(l10n.bulkSelectAll),
        ),
      ],
    );
  }

  /// Re-reads the selection so bulk writes act on current rows, not the copy
  /// captured when the person tapped a card.
  Future<List<Media>> _loadMedia(List<Media> selected) async {
    final repository = ref.read(repositoryProvider);
    final rows = await Future.wait(
      selected.map((media) => repository.mediaById(media.id)),
    );
    return [
      for (var i = 0; i < selected.length; i++) rows[i] ?? selected[i],
    ];
  }

  ShelfCategoriesController _categoriesFor(MediaKind kind) {
    return LibraryShelf.of(kind) == LibraryShelf.watching
        ? ref.read(watchingCategoriesProvider.notifier)
        : ref.read(categoriesProvider.notifier);
  }

  void _showBulkSnack(String message, {Future<void> Function()? onUndo}) {
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: onUndo == null
              ? null
              : SnackBarAction(
                  label: l10n.undo,
                  onPressed: () {
                    unawaited(_runUndo(onUndo));
                  },
                ),
        ),
      );
  }

  Future<void> _runUndo(Future<void> Function() undo) async {
    if (!mounted) return;
    try {
      await undo();
    } catch (_) {
      // The shelf re-reads from storage, so failed undo keeps stored state.
    }
  }

  void _beginBulk() {
    setState(() {
      _bulkBusy = true;
      _bulkDone = 0;
      _bulkTotal = 0;
    });
  }

  /// Runs the per-row writes together and reports each finished row, so the
  /// progress bar advances while the action chips stay disabled.
  Future<void> _writeAll<T>(
    List<T> items,
    Future<void> Function(T item) action,
  ) async {
    if (items.isEmpty) return;
    if (mounted) {
      setState(() {
        _bulkDone = 0;
        _bulkTotal = items.length;
      });
    }
    var completed = 0;
    await Future.wait([
      for (final item in items)
        () async {
          await action(item);
          completed++;
          if (mounted) setState(() => _bulkDone = completed);
        }(),
    ]);
  }

  void _endBulk() {
    if (!mounted) return;
    setState(() {
      _bulkBusy = false;
      _bulkDone = 0;
      _bulkTotal = 0;
    });
  }

  Future<void> _favoriteAll() async {
    if (_bulkBusy) return;
    final l10n = AppLocalizations.of(context);
    final selected = List<Media>.of(_selected.values);
    if (selected.isEmpty) return;
    _beginBulk();
    try {
      final repository = ref.read(repositoryProvider);
      final targets = [
        for (final media in selected)
          if (!media.favorite) media,
      ];
      await _writeAll(
        targets,
        (media) => repository.setFavorite(media.id, true),
      );
      if (!mounted) return;
      _clearSelection();
      _showBulkSnack(
        l10n.bulkFavorited,
        onUndo: targets.isEmpty
            ? null
            : () async {
                final repo = ref.read(repositoryProvider);
                await Future.wait(
                  targets
                      .map((media) => repo.setFavorite(media.id, false)),
                );
              },
      );
    } finally {
      _endBulk();
    }
  }

  Future<void> _removeAll() async {
    if (_bulkBusy) return;
    final l10n = AppLocalizations.of(context);
    final selected = List<Media>.of(_selected.values);
    if (selected.isEmpty) return;
    _beginBulk();
    try {
      final repository = ref.read(repositoryProvider);
      await _writeAll(
        selected,
        (media) => repository.setInLibrary(media.id, false),
      );
      if (!mounted) return;
      _clearSelection();
      _showBulkSnack(
        l10n.bulkRemoved,
        onUndo: () async {
          final repo = ref.read(repositoryProvider);
          await Future.wait(
            selected.map((media) => repo.setInLibrary(media.id, true)),
          );
        },
      );
    } finally {
      _endBulk();
    }
  }

  Future<void> _addCategoryToSelection() async {
    if (_bulkBusy) return;
    final l10n = AppLocalizations.of(context);
    final name = await _pickCategoryName(context, ref);
    if (name == null || !mounted || _bulkBusy) return;
    final selected = List<Media>.of(_selected.values);
    if (selected.isEmpty) return;
    _beginBulk();
    try {
      final repository = ref.read(repositoryProvider);
      final current = await _loadMedia(selected);
      if (!mounted) return;
      final eligible = [
        for (final media in current)
          if (media.inLibrary) media,
      ];
      final touched = [
        for (final media in eligible)
          if (!media.tags.contains(name)) media,
      ];
      for (final kind in {for (final media in eligible) media.kind}) {
        await _categoriesFor(kind).add(name);
      }
      await _writeAll(
        touched,
        (media) => repository.setTags(media.id, [...media.tags, name]),
      );
      if (!mounted) return;
      _clearSelection();
      _showBulkSnack(
        l10n.bulkAdded,
        onUndo: touched.isEmpty
            ? null
            : () async {
                final repo = ref.read(repositoryProvider);
                await Future.wait(
                  touched
                      .map((media) => repo.setTags(media.id, media.tags)),
                );
              },
      );
    } finally {
      _endBulk();
    }
  }

  Future<void> _removeFromCategory(String tag) async {
    if (_bulkBusy) return;
    final l10n = AppLocalizations.of(context);
    final selected = List<Media>.of(_selected.values);
    if (selected.isEmpty) return;
    _beginBulk();
    try {
      final repository = ref.read(repositoryProvider);
      final current = await _loadMedia(selected);
      if (!mounted) return;
      final touched = [
        for (final media in current)
          if (media.tags.contains(tag)) media,
      ];
      await _writeAll(
        touched,
        (media) => repository.setTags(media.id, [
          for (final existing in media.tags)
            if (existing != tag) existing,
        ]),
      );
      if (!mounted) return;
      _clearSelection();
      _showBulkSnack(
        l10n.bulkRemovedFromCategory,
        onUndo: touched.isEmpty
            ? null
            : () async {
                final repo = ref.read(repositoryProvider);
                await Future.wait(
                  touched
                      .map((media) => repo.setTags(media.id, media.tags)),
                );
              },
      );
    } finally {
      _endBulk();
    }
  }

  /// Long press on a category tab: the same actions as the manager, one tap
  /// away from the tab itself.
  Future<void> _showTabActions(CategorySummary category) async {
    final l10n = AppLocalizations.of(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
              child: Text(
                category.name,
                style: BestType.sectionTitle(context),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined, size: 20),
              title: Text(l10n.categoryRename),
              onTap: () => Navigator.of(sheetContext).pop('rename'),
            ),
            ListTile(
              leading: Icon(
                category.hidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 20,
              ),
              title: Text(
                category.hidden ? l10n.categoryShow : l10n.categoryHide,
              ),
              onTap: () =>
                  Navigator.of(sheetContext)
                      .pop(category.hidden ? 'show' : 'hide'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, size: 20),
              title: Text(l10n.categoryDeleteTitle),
              onTap: () => Navigator.of(sheetContext).pop('delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    await runCategoryAction(context, ref, category.name, action);
  }

  Future<void> _showFilters(BuildContext context, LibraryQuery query) async {
    final l10n = AppLocalizations.of(context);
    final result = await showModalBottomSheet<LibraryFilter>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    l10n.libraryFilter,
                    style: BestType.sectionTitle(context),
                  ),
                ),
              ),
              for (final filter in LibraryFilter.values)
                ListTile(
                  selected: query.filter == filter,
                  title: Text(filterLabel(l10n, filter)),
                  trailing: query.filter == filter
                      ? const Icon(Icons.check_rounded, size: 20)
                      : null,
                  onTap: () => Navigator.of(context).pop(filter),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (!mounted || result == null) return;
    ref.read(libraryQueryProvider.notifier).setFilter(result);
  }

  Future<void> _showCategories(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => const _CategoriesSheet(),
    );
  }

  List<Widget> _shelfSlivers(
    BuildContext context,
    AppLocalizations l10n,
    AsyncValue<List<LibraryEntry>> shelf,
    LibraryQuery query,
    int? total,
    LibraryShelf shelfKind,
    LibraryQuery shownQuery,
  ) {
    final registry = ref.watch(sourceRegistryProvider);
    return shelf.when<List<Widget>>(
      // Switching tabs keeps the cards on screen until the new ones arrive,
      // instead of flashing the skeleton on every tap.
      skipLoadingOnReload: true,
      loading: () => [
        if (_grid)
          const SliverPosterGridSkeleton()
        else
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: BestLayout.gutter),
              child: RowListSkeleton(),
            ),
          ),
      ],
      error: (error, stack) => [
        SliverFillRemaining(
          hasScrollBody: true,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) =>
                SingleChildScrollView(
                  primary: false,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.hasBoundedHeight
                          ? constraints.maxHeight
                          : 0,
                    ),
                    child: EmptyState(
                      icon: Icons.error_outline,
                      title: l10n.sourceError,
                      body: '$error',
                      action: FilledButton(
                        onPressed: () => ref.invalidate(libraryProvider),
                        child: Text(l10n.retry),
                      ),
                    ),
                  ),
                ),
          ),
        ),
      ],
      data: (rawEntries) {
        final entries = _ordered(
          LibraryPolicy.apply(rawEntries, shownQuery),
          shownQuery,
        );
        if (entries.isEmpty) {
          return [
            SliverFillRemaining(
              hasScrollBody: true,
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) =>
                    SingleChildScrollView(
                      primary: false,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.hasBoundedHeight
                              ? constraints.maxHeight
                              : 0,
                        ),
                        child: _emptyState(
                          context,
                          l10n,
                          query,
                          total,
                          shelfKind,
                        ),
                      ),
                    ),
              ),
            ),
          ];
        }

        if (!_grid) {
          return [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverList.builder(
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: WorkCard(
                      density: WorkCardDensity.row,
                      title: entry.media.displayTitle,
                      subtitle: _subtitle(l10n, entry),
                      footnote: _footnote(registry, entry.media),
                      coverUrl: entry.media.coverUrl,
                      progress: entry.fraction,
                      selected: _selected.containsKey(entry.media.id),
                      onLongPress: () => _startSelection(entry.media),
                      onTap: () => _onOpen(entry.media),
                    ),
                  );
                },
              ),
            ),
          ];
        }

        return [
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.crossAxisExtent;
              final columns = (width / 170).floor().clamp(2, 6).toInt();
              final tileWidth = (width - 40 - (columns - 1) * 12) / columns;
              return SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    mainAxisExtent: tileWidth * 1.5 + 80,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final entry = entries[index];
                    return WorkCard(
                      title: entry.media.displayTitle,
                      subtitle: _subtitle(l10n, entry),
                      footnote: _footnote(registry, entry.media),
                      coverUrl: entry.media.coverUrl,
                      // Unread chapters, the way a reader counts what is left.
                      badge: entry.unreadUnits > 0
                          ? '${entry.unreadUnits}'
                          : null,
                      progress: entry.fraction,
                      selected: _selected.containsKey(entry.media.id),
                      onLongPress: () => _startSelection(entry.media),
                      onTap: () => _onOpen(entry.media),
                    );
                  }, childCount: entries.length),
                ),
              );
            },
          ),
        ];
      },
    );
  }

  /// One empty state per situation: nothing at all, a search or filter that
  /// hides everything, the Default tab once every work has a category, or a
  /// category tab with no works yet.
  Widget _emptyState(
    BuildContext context,
    AppLocalizations l10n,
    LibraryQuery query,
    int? total,
    LibraryShelf shelfKind,
  ) {
    final narrowed =
        query.search.isNotEmpty || query.filter != LibraryFilter.all;
    if (narrowed) {
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: l10n.libraryFilterEmpty,
        body: l10n.libraryFilterEmptyBody,
        action: OutlinedButton(
          onPressed: _resetNarrowing,
          child: Text(l10n.filterAll),
        ),
      );
    }
    if ((total ?? 0) == 0) {
      return EmptyState(
        icon: shelfKind == LibraryShelf.watching
            ? Icons.movie_outlined
            : Icons.menu_book_outlined,
        title: l10n.shelfEmptyTitle,
        body: l10n.shelfEmptyBody,
        action: FilledButton.icon(
          onPressed: () => context.push(Routes.sources),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(l10n.homeAddSources),
        ),
      );
    }
    if (query.uncategorized && query.tag == null) {
      return EmptyState(
        icon: Icons.done_all_rounded,
        title: l10n.libraryAllCategorized,
        body: l10n.libraryAllCategorizedBody,
      );
    }
    return EmptyState(
      icon: Icons.folder_open_outlined,
      title: l10n.libraryTabEmpty,
      body: l10n.libraryTabEmptyBody,
    );
  }

  String _subtitle(AppLocalizations l10n, LibraryEntry entry) {
    if (entry.totalUnits == 0) {
      return kindLabel(l10n, entry.media.kind);
    }
    return '${entry.completedUnits}/${entry.totalUnits} · ${kindLabel(l10n, entry.media.kind)}';
  }

  /// Where a work lives, as a quiet card line. A source id is a machine name,
  /// so an uninstalled adapter falls back to the id rather than inventing one.
  String _footnote(SourceRegistry registry, Media media) {
    final source = registry.byId(media.ref.sourceId);
    final name = source?.name ?? media.ref.sourceId;
    final language = source?.language ?? '';
    if (language.isEmpty || language == 'all') return name;
    return '$name · ${language.toUpperCase()}';
  }

  Future<void> _showSort(BuildContext context, LibraryQuery query) async {
    final l10n = AppLocalizations.of(context);
    final selected = await showModalBottomSheet<LibrarySort>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final active = query.sort;
          final descending = _effectiveDescending(active);
          final randomOrder = active == LibrarySort.random;
          final theme = Theme.of(context);
          return SafeArea(
            child: SingleChildScrollView(
              child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 4),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      l10n.sort,
                      style: BestType.sectionTitle(context),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      randomOrder
                          ? sortLabel(l10n, active)
                          : '${sortLabel(l10n, active)} · '
                                '${_directionLabel(l10n, active, descending)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                for (final sort in LibrarySort.values)
                  ListTile(
                    key: ValueKey('library-sort-option-${sort.name}'),
                    selected: active == sort,
                    title: Text(sortLabel(l10n, sort)),
                    trailing: active == sort
                        ? const Icon(Icons.check_rounded, size: 20)
                        : null,
                    onTap: () => Navigator.of(context).pop(sort),
                  ),
                if (!randomOrder)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 6, 24, 8),
                    child: SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: false,
                          icon: const Icon(
                            Icons.arrow_upward_rounded,
                            size: 16,
                          ),
                          label: Text(_directionLabel(l10n, active, false)),
                        ),
                        ButtonSegment(
                          value: true,
                          icon: const Icon(
                            Icons.arrow_downward_rounded,
                            size: 16,
                          ),
                          label: Text(_directionLabel(l10n, active, true)),
                        ),
                      ],
                      selected: {descending},
                      onSelectionChanged: (values) {
                        _setSortDirection(active, values.first);
                        setSheetState(() {});
                      },
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            ),
            ),
          );
        },
      ),
    );
    if (!mounted || selected == null) return;
    ref.read(libraryQueryProvider.notifier).setSort(selected);
  }
}

/// Every action a category can take, shared by the manager and the tab's long
/// press menu. Hiding or deleting the category on screen moves the person to
/// Default, never to a list of every work.
Future<void> runCategoryAction(
  BuildContext context,
  WidgetRef ref,
  String name,
  String action,
) async {
  final l10n = AppLocalizations.of(context);
  switch (action) {
    case 'rename':
      final next = await _askName(
        context,
        title: l10n.categoryRename,
        initial: name,
        submitLabel: l10n.save,
      );
      if (next == null || next == name) return;
      await shelfRegistry(ref).rename(name, next);
      if (ref.read(libraryQueryProvider).tag == name) {
        ref.read(libraryQueryProvider.notifier).setTag(next);
      }
    case 'hide':
      await ref.read(hiddenCategoriesProvider.notifier).setHidden(name, true);
      if (ref.read(libraryQueryProvider).tag == name) {
        ref.read(libraryQueryProvider.notifier).setUncategorized();
      }
    case 'show':
      await ref.read(hiddenCategoriesProvider.notifier).setHidden(name, false);
    case 'delete':
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.categoryDeleteTitle),
          content: Text(l10n.categoryDeleteBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.delete),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await shelfRegistry(ref).remove(name);
      if (ref.read(libraryQueryProvider).tag == name) {
        ref.read(libraryQueryProvider.notifier).setUncategorized();
      }
  }
}

class _BulkBar extends StatelessWidget {
  const _BulkBar({
    required this.busy,
    required this.done,
    required this.total,
    required this.onFavorite,
    required this.onCategory,
    required this.onRemove,
    this.onRemoveFromCategory,
  });

  final bool busy;
  final int done;
  final int total;
  final VoidCallback onFavorite;
  final VoidCallback onCategory;
  final VoidCallback onRemove;

  /// Only offered while a category tab is open: takes the selection out of it
  /// and leaves the works in every other category they belong to.
  final VoidCallback? onRemoveFromCategory;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final removeFromCategory = onRemoveFromCategory;
    final double? progress = total > 0
        ? (done / total).clamp(0.0, 1.0).toDouble()
        : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 0, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (busy)
            Padding(
              padding: const EdgeInsets.only(right: 20, bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 4,
                      ),
                    ),
                  ),
                  if (total > 0) ...[
                    const SizedBox(width: 10),
                    Text(
                      '$done / $total',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ],
              ),
            ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.favorite_rounded, size: 17),
                  label: Text(l10n.bulkFavorite),
                  onPressed: busy ? null : onFavorite,
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.create_new_folder_outlined, size: 17),
                  label: Text(l10n.categoryAddTo),
                  onPressed: busy ? null : onCategory,
                ),
                const SizedBox(width: 8),
                if (removeFromCategory != null) ...[
                  ActionChip(
                    avatar: const Icon(Icons.folder_off_outlined, size: 17),
                    label: Text(l10n.bulkRemoveFromCategory),
                    onPressed: busy ? null : removeFromCategory,
                  ),
                  const SizedBox(width: 8),
                ],
                ActionChip(
                  avatar: const Icon(Icons.library_add_outlined, size: 17),
                  label: Text(l10n.bulkRemove),
                  onPressed: busy ? null : onRemove,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The category manager: create, rename, hide and delete in one list.
class _CategoriesSheet extends ConsumerWidget {
  const _CategoriesSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final categories =
        ref.watch(libraryCategoriesProvider).value ?? const <CategorySummary>[];
    final hidden = ref.watch(hiddenCategoriesProvider);
    final reveal = ref.watch(revealHiddenProvider);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.categoryManage,
                      style: BestType.sectionTitle(context),
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.categoryNew,
                    onPressed: () => _create(context, ref),
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                l10n.categoryHideNote,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ),
            if (hidden.isNotEmpty)
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                title: Text(l10n.categoryReveal),
                value: reveal,
                onChanged: (value) =>
                    ref.read(revealHiddenProvider.notifier).set(value),
              ),
            Flexible(
              child: categories.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                      child: Text(
                        l10n.categoryNone,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final category in categories)
                          ListTile(
                            contentPadding: const EdgeInsetsDirectional.only(
                              start: 24,
                            ),
                            leading: Icon(
                              category.hidden
                                  ? Icons.folder_off_outlined
                                  : Icons.folder_outlined,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            title: Text(category.name),
                            subtitle: Text(
                              category.hidden
                                  ? '${l10n.categoryHidden} · '
                                        '${l10n.librarySummary(category.count)}'
                                  : l10n.librarySummary(category.count),
                            ),
                            onTap: () {
                              if (category.hidden) {
                                ref
                                    .read(hiddenCategoriesProvider.notifier)
                                    .setHidden(category.name, false);
                                return;
                              }
                              ref
                                  .read(libraryQueryProvider.notifier)
                                  .setTag(category.name);
                              Navigator.of(context).pop();
                            },
                            trailing: PopupMenuButton<String>(
                              onSelected: (value) => runCategoryAction(
                                context,
                                ref,
                                category.name,
                                value,
                              ),
                              itemBuilder: (context) => [
                                PopupMenuItem(
                                  value: 'rename',
                                  child: Text(l10n.categoryRename),
                                ),
                                PopupMenuItem(
                                  value: category.hidden ? 'show' : 'hide',
                                  child: Text(
                                    category.hidden
                                        ? l10n.categoryShow
                                        : l10n.categoryHide,
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text(l10n.categoryDeleteTitle),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final name = await _askName(
      context,
      title: l10n.categoryNew,
      submitLabel: l10n.add,
    );
    if (name == null || name.trim().isEmpty) return;
    await shelfRegistry(ref).add(name);
  }
}

/// A name prompt shared by "new category" and "rename".
Future<String?> _askName(
  BuildContext context, {
  required String title,
  String? initial,
  String? submitLabel,
}) async {
  final l10n = AppLocalizations.of(context);
  final controller = TextEditingController(text: initial ?? '');
  controller.selection = TextSelection(
    baseOffset: 0,
    extentOffset: controller.text.length,
  );
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(hintText: l10n.categoryName),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(controller.text),
          child: Text(submitLabel ?? l10n.add),
        ),
      ],
    ),
  );
  controller.dispose();
  if (name == null) return null;
  final clean = name.trim();
  return clean.isEmpty ? null : clean;
}

/// Existing categories plus a free-text field, so adding to a category never
/// requires leaving the shelf. Hidden categories are offered only once revealed.
Future<String?> _pickCategoryName(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context);
  final controller = TextEditingController();
  final reveal = ref.read(revealHiddenProvider);
  final categories = [
    for (final category
        in ref.read(libraryCategoriesProvider).value ??
            const <CategorySummary>[])
      if (reveal || !category.hidden) category,
  ];
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.categoryAddTo),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: controller,
            autofocus: categories.isEmpty,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(hintText: l10n.categoryName),
            onSubmitted: (value) => Navigator.of(context).pop(value),
          ),
          if (categories.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final category in categories)
                  ActionChip(
                    label: Text(category.name),
                    onPressed: () => Navigator.of(context).pop(category.name),
                  ),
              ],
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(controller.text),
          child: Text(l10n.add),
        ),
      ],
    ),
  );
  controller.dispose();
  if (result == null) return null;
  final clean = result.trim();
  return clean.isEmpty ? null : clean;
}

/// The shelf's tab strip: Default first, then each category with its count.
/// The selected tab is scrolled into view whenever the selection changes.
class _ShelfTabs extends StatefulWidget {
  const _ShelfTabs({
    required this.defaultLabel,
    required this.defaultCount,
    required this.defaultSelected,
    required this.categories,
    required this.selectedTag,
    required this.onDefault,
    required this.onCategory,
    required this.onCategoryLongPress,
    required this.onManage,
    required this.manageLabel,
  });

  final String defaultLabel;
  final int defaultCount;
  final bool defaultSelected;
  final List<CategorySummary> categories;
  final String? selectedTag;
  final VoidCallback onDefault;
  final ValueChanged<String> onCategory;
  final ValueChanged<CategorySummary> onCategoryLongPress;
  final VoidCallback onManage;
  final String manageLabel;

  @override
  State<_ShelfTabs> createState() => _ShelfTabsState();
}

class _ShelfTabsState extends State<_ShelfTabs> {
  static const String _defaultId = 'default';

  /// One key per tab, so the strip can find the selected tab's position.
  final Map<String, GlobalKey> _keys = {};

  GlobalKey _keyFor(String id) => _keys.putIfAbsent(id, () => GlobalKey());

  String? get _selectedId {
    if (widget.defaultSelected) return _defaultId;
    final tag = widget.selectedTag;
    return tag == null ? null : 'category:$tag';
  }

  @override
  void initState() {
    super.initState();
    _revealSelected();
  }

  @override
  void didUpdateWidget(covariant _ShelfTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.defaultSelected != widget.defaultSelected ||
        oldWidget.selectedTag != widget.selectedTag) {
      _revealSelected();
    }
  }

  /// Only when the selection changes, so a person scrolling the strip by hand
  /// is never pulled back while the counts refresh.
  void _revealSelected() {
    final id = _selectedId;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tabContext = _keys[id]?.currentContext;
      if (tabContext == null || !tabContext.mounted) return;
      Scrollable.ensureVisible(
        tabContext,
        alignment: 0.5,
        duration: BestMotion.fast,
        curve: BestMotion.curve,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                _ShelfTab(
                  key: _keyFor(_defaultId),
                  label: widget.defaultLabel,
                  count: widget.defaultCount,
                  selected: widget.defaultSelected,
                  onTap: widget.onDefault,
                ),
                for (final category in widget.categories)
                  _ShelfTab(
                    key: _keyFor('category:${category.name}'),
                    label: category.name,
                    count: category.count,
                    selected: widget.selectedTag == category.name,
                    dimmed: category.hidden,
                    onTap: () => widget.onCategory(category.name),
                    onLongPress: () => widget.onCategoryLongPress(category),
                  ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: widget.manageLabel,
          onPressed: widget.onManage,
          icon: const Icon(Icons.folder_outlined),
        ),
      ],
    );
  }
}

class _ShelfTab extends StatelessWidget {
  const _ShelfTab({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.onLongPress,
    this.dimmed = false,
  });

  final String label;
  final int count;
  final bool selected;
  final bool dimmed;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $count',
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: 20),
        child: Opacity(
          opacity: dimmed ? 0.5 : 1,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
              child: IntrinsicWidth(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: color,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 6),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: selected
                                ? scheme.primaryContainer
                                : scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 1,
                            ),
                            child: Text(
                              '$count',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: selected
                                    ? scheme.onPrimaryContainer
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    AnimatedContainer(
                      duration: BestMotion.fast,
                      curve: BestMotion.curve,
                      height: 3,
                      decoration: BoxDecoration(
                        color: selected ? scheme.primary : Colors.transparent,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
