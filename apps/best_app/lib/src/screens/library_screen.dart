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
import '../library/library_models.dart';
import '../library/library_state.dart';
import '../library/library_widgets.dart';
import '../navigation.dart';
import '../providers.dart';
import 'epub_reader_screen.dart';
import 'library_updates_screen.dart';

/// The category registry of the shelf on screen. Manga and anime keep separate
/// lists, so a name made on one shelf never shows up on the other.
ShelfCategoriesController shelfRegistry(WidgetRef ref) {
  final shelf = ref.read(libraryQueryProvider).shelf ?? LibraryShelf.reading;
  return shelf == LibraryShelf.watching
      ? ref.read(watchingCategoriesProvider.notifier)
      : ref.read(categoriesProvider.notifier);
}

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key, this.initialUpdates = false});

  /// True when opened from `Routes.updates` deep link to show the Updates tab.
  final bool initialUpdates;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

enum _LibraryView { shelf, updates }

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  static const String _sortReversedKey = 'library.sort_reversed';
  static const String _recentSearchKey = 'library_search_history_v1';
  static const int _recentSearchLimit = 8;

  final TextEditingController _search = TextEditingController();
  final ScrollController _scroll = ScrollController();
  Timer? _debounce;
  late bool _grid;
  late bool _searchOpen;
  late bool _sortReversed;
  late _LibraryView _view = widget.initialUpdates
      ? _LibraryView.updates
      : _LibraryView.shelf;

  /// Selection is keyed by stored id and keeps the row it selected, so a bulk
  /// action never needs to re-read the shelf (and cannot act on a stale list).
  final Map<String, Media> _selected = {};
  final Set<String> _recentRandomIds = {};
  List<String> _recentSearches = const <String>[];
  bool _selecting = false;
  bool _bulkBusy = false;
  int _bulkDone = 0;
  int _bulkTotal = 0;

  Color? _libraryStatusDotColor(MediaStatus status) => switch (status) {
    MediaStatus.ongoing => BestColors.cobalt,
    MediaStatus.completed => BestColors.jade,
    MediaStatus.hiatus => BestColors.amber,
    _ => null,
  };

  Media _chooseRandomMedia(List<LibraryEntry> entries) {
    final available = entries
        .where((e) => !_recentRandomIds.contains(e.media.id))
        .toList(growable: false);
    final pool = available.isNotEmpty ? available : entries;
    if (available.isEmpty) _recentRandomIds.clear();
    final chosen = pool[Random().nextInt(pool.length)].media;
    _recentRandomIds.add(chosen.id);
    return chosen;
  }

  void _pickRandomWork(BuildContext context, List<LibraryEntry> entries) {
    if (entries.isEmpty) return;
    BestHaptics.action();
    var chosen = _chooseRandomMedia(entries);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final l10n = AppLocalizations.of(sheetContext);
          final theme = Theme.of(sheetContext);
          final isRtl = Directionality.of(sheetContext) == TextDirection.rtl;
          final statusColor = _libraryStatusDotColor(chosen.status);
          return SafeArea(
            key: const ValueKey('library-random-sheet'),
            top: false,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.casino_outlined,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        l10n.libraryRandomPick,
                        style: BestType.sectionTitle(sheetContext),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 82,
                        height: 120,
                        child: BestCover(
                          title: chosen.displayTitle,
                          url: chosen.coverUrl,
                          radius: BestRadius.md,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              chosen.displayTitle,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              textDirection: autoTextDirection(
                                chosen.displayTitle,
                                Directionality.of(sheetContext),
                              ),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                if (statusColor != null) ...[
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: statusColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Expanded(
                                  child: Text(
                                    kindLabel(l10n, chosen.kind),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (chosen.rating != null) ...[
                              const SizedBox(height: 8),
                              RatingBadge(score: chosen.rating!, compact: true),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('library-random-open'),
                          onPressed: () {
                            final picked = chosen;
                            Navigator.of(sheetContext).pop();
                            openSeries(context, ref, picked);
                          },
                          icon: const Icon(Icons.menu_book_rounded, size: 18),
                          label: Text(l10n.open),
                        ),
                      ),
                      if (entries.length > 1) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const ValueKey('library-random-again'),
                            onPressed: () {
                              BestHaptics.action();
                              setSheetState(() {
                                chosen = _chooseRandomMedia(entries);
                              });
                            },
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: Text(isRtl ? 'اختر آخر' : 'Pick another'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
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
  void didUpdateWidget(covariant LibraryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialUpdates != oldWidget.initialUpdates &&
        widget.initialUpdates) {
      _view = _LibraryView.updates;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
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
    if (ref.read(libraryCompactProvider)) {
      unawaited(ref.read(libraryCompactProvider.notifier).set(false));
      return;
    }
    setState(() => _grid = !_grid);
    ref.read(preferencesProvider)?.setBool('library.grid', _grid);
  }

  void _resetNarrowing() {
    _debounce?.cancel();
    _search.clear();
    ref.read(libraryQueryProvider.notifier)
      ..setSearch('')
      ..setFilter(LibraryFilter.all);
    unawaited(ref.read(libraryRatingFilterProvider.notifier).set(null));
    ref.read(libraryActiveSmartShelfProvider.notifier).select(null);
    setState(() {});
  }

  void _switchShelf(LibraryShelf shelf) {
    _clearSelection();
    ref.read(libraryQueryProvider.notifier).setShelf(shelf);
  }

  /// The provider orders title A→Z and dates newest first. [reversed] flips
  /// that natural order for the active sort, and the direction is remembered.
  List<LibraryEntry> _ordered(List<LibraryEntry> entries, LibraryQuery query) {
    if (!_sortReversed || query.sort == LibrarySort.random) return entries;
    return entries.reversed.toList(growable: false);
  }

  bool _effectiveDescending(LibrarySort sort, {bool myRating = false}) {
    if (myRating) return !_sortReversed;
    return switch (sort) {
      LibrarySort.title => _sortReversed,
      LibrarySort.recentlyRead || LibrarySort.recentlyAdded => !_sortReversed,
      LibrarySort.random => false,
    };
  }

  String _directionLabel(
    AppLocalizations l10n,
    LibrarySort sort,
    bool descending, {
    bool myRating = false,
  }) {
    if (myRating) {
      return descending ? l10n.sortRatingHigh : l10n.sortRatingLow;
    }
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

  void _setDirection(
    LibrarySort sort,
    bool descending, {
    required bool myRating,
  }) {
    if (!myRating) {
      _setSortDirection(sort, descending);
      return;
    }
    final reversed = !descending;
    if (reversed == _sortReversed) return;
    setState(() => _sortReversed = reversed);
    unawaited(
      ref.read(preferencesProvider)?.setBool(_sortReversedKey, reversed),
    );
  }

  void _toggleDirection(LibrarySort sort, {required bool myRating}) {
    if (!myRating) {
      _toggleSortDirection(sort);
      return;
    }
    final reversed = !_sortReversed;
    setState(() => _sortReversed = reversed);
    unawaited(
      ref.read(preferencesProvider)?.setBool(_sortReversedKey, reversed),
    );
  }

  SmartShelf? _findSmartShelf(List<SmartShelf> shelves, String? activeId) {
    if (activeId == null) return null;
    for (final shelf in shelves) {
      if (shelf.id == activeId) return shelf;
    }
    return null;
  }

  /// Provider output plus the screen-level refinements: smart shelf, personal
  /// rating filter and personal rating order. Kept in one place so the header,
  /// selection and slivers all agree on the same visible set.
  List<LibraryEntry> _displayEntries(
    List<LibraryEntry> raw,
    LibraryQuery shownQuery, {
    required SmartShelf? smartShelf,
    required Map<String, int> ratings,
    required int? ratingFilter,
    required bool myRatingSort,
  }) {
    var entries = _ordered(LibraryPolicy.apply(raw, shownQuery), shownQuery);
    entries = filterSmartShelf(entries, smartShelf);
    entries = filterByPersonalRating(entries, ratings, ratingFilter);
    if (myRatingSort) {
      entries = sortByPersonalRating(
        entries,
        ratings,
        descending: _effectiveDescending(shownQuery.sort, myRating: true),
      );
    }
    return entries;
  }

  void _jumpToLetter(String letter, Map<String, int> positions, int count) {
    final index = positions[letter];
    if (index == null || count <= 0 || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    final fraction = index / count;
    final target = (position.maxScrollExtent * fraction)
        .clamp(0.0, position.maxScrollExtent)
        .toDouble();
    unawaited(
      _scroll.animateTo(
        target,
        duration: BestMotion.fast,
        curve: BestMotion.curve,
      ),
    );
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
    final ratings = ref.watch(libraryPersonalRatingsProvider);
    final smartShelves = ref.watch(librarySmartShelvesProvider);
    final activeSmartId = ref.watch(libraryActiveSmartShelfProvider);
    final activeSmartShelf = _findSmartShelf(smartShelves, activeSmartId);
    final ratingFilter = ref.watch(libraryRatingFilterProvider);
    final myRatingSort = ref.watch(libraryMyRatingSortProvider);
    final collapseCompleted = ref.watch(libraryCollapseCompletedProvider);
    final completedExpanded = ref.watch(libraryCompletedExpandedProvider);
    // The visible shelf: the same rules the provider applies, so select-all
    // only ever picks what the person can see under search/filter/category.
    final allVisible = _displayEntries(
      shelf.value ?? const <LibraryEntry>[],
      shownQuery,
      smartShelf: activeSmartShelf,
      ratings: ratings,
      ratingFilter: ratingFilter,
      myRatingSort: myRatingSort,
    );
    final visibleEntries = collapseCompleted && !completedExpanded
        ? allVisible
              .where((entry) => !isFinishedEntry(entry))
              .toList(growable: false)
        : allVisible;
    final indexPositions = libraryIndexPositions(visibleEntries);
    final showIndex = visibleEntries.length >= 6 && indexPositions.length > 1;
    final unreadUpdates = ref.watch(libraryUpdatesProvider).value?.length ?? 0;

    return PopScope(
      canPop: !_selecting && _selected.isEmpty,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_bulkBusy && (_selecting || _selected.isNotEmpty)) {
          _clearSelection();
        }
      },
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!_selecting)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  BestLayout.gutter,
                  6,
                  BestLayout.gutter,
                  0,
                ),
                child: _LibraryViewTabs(
                  selected: _view,
                  updatesCount: unreadUpdates,
                  onSelected: (next) => setState(() => _view = next),
                ),
              ),
            if (_view == _LibraryView.updates && !_selecting)
              const Expanded(child: LibraryUpdatesScreen(embedded: true))
            else ...[
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 8, 0),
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
                  onRate: _rateSelected,
                  onPin: _pinSelected,
                  onEditMetadata: _editSelectedMetadata,
                  onCover: _selected.length == 1
                      ? () => _editCover(_selected.values.first)
                      : null,
                  onRemoveFromCategory: currentTag == null
                      ? null
                      : () => _removeFromCategory(currentTag),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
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
                const SizedBox(height: 4),
                _ShelfTabs(
                  defaultLabel: l10n.categoryDefault,
                  defaultCount: defaultCount,
                  defaultSelected: query.uncategorized && currentTag == null,
                  categories: categories,
                  selectedTag: currentTag,
                  onDefault: () => ref
                      .read(libraryQueryProvider.notifier)
                      .setUncategorized(),
                  onCategory: (name) =>
                      ref.read(libraryQueryProvider.notifier).setTag(name),
                  onCategoryLongPress: _showTabActions,
                  onManage: () => _showCategories(context),
                  manageLabel: l10n.categoryManage,
                ),
                if (allVisible.isNotEmpty)
                  _LibraryStatsStrip(
                    worksCount: allVisible.length,
                    unreadCount: allVisible.fold<int>(
                      0,
                      (sum, entry) => sum + entry.unreadUnits,
                    ),
                    downloadedCount: () {
                      final tasks =
                          ref.watch(downloadsProvider).value ??
                          const <DownloadTask>[];
                      final visibleIds = <String>{
                        for (final entry in allVisible) entry.media.id,
                      };
                      return tasks
                          .where(
                            (task) =>
                                task.isFinished &&
                                visibleIds.contains(task.mediaId),
                          )
                          .length;
                    }(),
                  ),
                if (smartShelves.isNotEmpty)
                  _smartShelfStrip(context, l10n, smartShelves, activeSmartId),
                if (_searchOpen) ...[
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      20,
                      10,
                      20,
                      0,
                    ),
                    child: TextField(
                      key: const ValueKey('library-search'),
                      controller: _search,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: _onSearch,
                      onSubmitted: _submitSearch,
                      decoration: InputDecoration(
                        hintText: l10n.searchLibrary,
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
                if (filtering ||
                    ratingFilter != null ||
                    activeSmartShelf != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (filtering)
                          InputChip(
                            label: Text(filterLabel(l10n, query.filter)),
                            visualDensity: VisualDensity.compact,
                            onDeleted: () => ref
                                .read(libraryQueryProvider.notifier)
                                .setFilter(LibraryFilter.all),
                          ),
                        if (activeSmartShelf != null)
                          InputChip(
                            key: const ValueKey('library-smart-chip'),
                            avatar: const Icon(
                              Icons.auto_awesome_rounded,
                              size: 16,
                            ),
                            label: Text(activeSmartShelf.name),
                            visualDensity: VisualDensity.compact,
                            onDeleted: () => ref
                                .read(libraryActiveSmartShelfProvider.notifier)
                                .select(null),
                          ),
                        if (ratingFilter != null)
                          InputChip(
                            key: const ValueKey('library-rating-chip'),
                            avatar: const Icon(Icons.star_rounded, size: 16),
                            label: Text(
                              ratingFilter == 0
                                  ? l10n.ratingUnrated
                                  : '${l10n.ratingFilter} $ratingFilter ★',
                            ),
                            visualDensity: VisualDensity.compact,
                            onDeleted: () => unawaited(
                              ref
                                  .read(libraryRatingFilterProvider.notifier)
                                  .set(null),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 4),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _refresh,
                        child: CustomScrollView(
                          controller: _scroll,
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
                            const SliverToBoxAdapter(
                              child: SizedBox(height: 28),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (showIndex)
                      LibraryAlphabetIndex(
                        letters: indexPositions.keys.toList(growable: false),
                        label: l10n.libraryIndex,
                        onLetter: (letter) => _jumpToLetter(
                          letter,
                          indexPositions,
                          visibleEntries.length,
                        ),
                      ),
                  ],
                ),
              ),
            ],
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
    final myRating = ref.watch(libraryMyRatingSortProvider);
    final compact = ref.watch(libraryCompactProvider);
    final ratingFilter = ref.watch(libraryRatingFilterProvider);
    final activeSmartId = ref.watch(libraryActiveSmartShelfProvider);
    final collapseCompleted = ref.watch(libraryCollapseCompletedProvider);
    final randomOrder = sort == LibrarySort.random && !myRating;
    final descending = _effectiveDescending(sort, myRating: myRating);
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
                } else if (value == 'smart') {
                  _showSmartShelves(context);
                } else if (value == 'export') {
                  _showExport(context);
                } else if (value == 'import') {
                  _importLibrary(context);
                } else if (value == 'sort') {
                  _showSort(context, query);
                } else if (value == 'local') {
                  LocalArchivePicker.pickAndOpen(context);
                } else if (value == 'random') {
                  _pickRandomWork(context, visibleEntries);
                } else if (value == 'compact') {
                  unawaited(
                    ref.read(libraryCompactProvider.notifier).set(!compact),
                  );
                } else if (value == 'collapse') {
                  unawaited(
                    ref
                        .read(libraryCollapseCompletedProvider.notifier)
                        .set(!collapseCompleted),
                  );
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
                    value: 'smart',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.auto_awesome_outlined),
                      title: Text(l10n.smartShelves),
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'export',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.upload_file_outlined),
                      title: Text(l10n.libraryExport),
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'import',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.download_outlined),
                      title: Text(l10n.libraryImport),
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
                  PopupMenuItem<String>(
                    key: const ValueKey('library-menu-compact'),
                    value: 'compact',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        compact
                            ? Icons.check_circle_rounded
                            : Icons.view_stream_outlined,
                      ),
                      title: Text(l10n.compactView),
                    ),
                  ),
                  PopupMenuItem<String>(
                    key: const ValueKey('library-menu-collapse'),
                    value: 'collapse',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        collapseCompleted
                            ? Icons.check_circle_rounded
                            : Icons.workspaces_outline,
                      ),
                      title: Text(l10n.libraryCollapseCompleted),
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
                    myRating ? l10n.sortMyRating : sortLabel(l10n, sort),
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
                  : _directionLabel(l10n, sort, descending, myRating: myRating),
              onPressed: randomOrder
                  ? null
                  : () => _toggleDirection(sort, myRating: myRating),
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
                color:
                    filtering || ratingFilter != null || activeSmartId != null
                    ? scheme.primary
                    : null,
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
                  deleteButtonTooltipMessage: MaterialLocalizations.of(context)
                      .deleteButtonTooltip,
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
    return [for (var i = 0; i < selected.length; i++) rows[i] ?? selected[i]];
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
                  targets.map((media) => repo.setFavorite(media.id, false)),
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
                  touched.map((media) => repo.setTags(media.id, media.tags)),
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
                  touched.map((media) => repo.setTags(media.id, media.tags)),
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

  Future<void> _showFilters(BuildContext context, LibraryQuery query) =>
      _showLibrarySheet(context, query, initialTab: 0);

  Future<void> _showSort(BuildContext context, LibraryQuery query) =>
      _showLibrarySheet(context, query, initialTab: 1);

  Future<void> _showLibrarySheet(
    BuildContext context,
    LibraryQuery query, {
    int initialTab = 0,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => DefaultTabController(
        length: 3,
        initialIndex: initialTab.clamp(0, 2).toInt(),
        child: StatefulBuilder(
          builder: (sheetContext, setSheetState) => Consumer(
            builder: (sheetContext, sheetRef, _) {
              final l10n = AppLocalizations.of(sheetContext);
              final theme = Theme.of(sheetContext);
              final activeQuery = sheetRef.watch(libraryQueryProvider);
              final ratingFilter = sheetRef.watch(libraryRatingFilterProvider);
              final myRating = sheetRef.watch(libraryMyRatingSortProvider);
              final compact = sheetRef.watch(libraryCompactProvider);
              final collapseCompleted = sheetRef.watch(
                libraryCollapseCompletedProvider,
              );
              final active = activeQuery.sort;
              final descending = _effectiveDescending(
                active,
                myRating: myRating,
              );
              final randomOrder = active == LibrarySort.random && !myRating;
              final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.72;

              return SafeArea(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxHeight),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TabBar(
                        tabs: [
                          Tab(text: l10n.libraryFilter),
                          Tab(text: l10n.sort),
                          Tab(text: l10n.librarySheetDisplay),
                        ],
                      ),
                      Flexible(
                        child: TabBarView(
                          children: [
                            // Tab 0: Filter
                            SingleChildScrollView(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final filter in LibraryFilter.values)
                                    ListTile(
                                      key: ValueKey(
                                        'library-filter-${filter.name}',
                                      ),
                                      selected: activeQuery.filter == filter,
                                      title: Text(filterLabel(l10n, filter)),
                                      trailing: activeQuery.filter == filter
                                          ? const Icon(
                                              Icons.check_rounded,
                                              size: 20,
                                            )
                                          : null,
                                      onTap: () {
                                        sheetRef
                                            .read(libraryQueryProvider.notifier)
                                            .setFilter(filter);
                                        Navigator.of(sheetContext).pop();
                                      },
                                    ),
                                  Padding(
                                    padding:
                                        const EdgeInsetsDirectional.fromSTEB(
                                          24,
                                          10,
                                          24,
                                          4,
                                        ),
                                    child: Text(
                                      l10n.ratingFilter,
                                      style: theme.textTheme.labelLarge
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                  for (final option in const <int?>[
                                    null,
                                    5,
                                    4,
                                    3,
                                    2,
                                    1,
                                    0,
                                  ])
                                    ListTile(
                                      key: ValueKey(
                                        'library-rating-filter-${option ?? 'any'}',
                                      ),
                                      selected: ratingFilter == option,
                                      title: Text(
                                        option == null
                                            ? l10n.ratingAny
                                            : option == 0
                                            ? l10n.ratingUnrated
                                            : '$option ★',
                                      ),
                                      trailing: ratingFilter == option
                                          ? const Icon(
                                              Icons.check_rounded,
                                              size: 20,
                                            )
                                          : null,
                                      onTap: () {
                                        unawaited(
                                          sheetRef
                                              .read(
                                                libraryRatingFilterProvider
                                                    .notifier,
                                              )
                                              .set(option),
                                        );
                                        Navigator.of(sheetContext).pop();
                                      },
                                    ),
                                ],
                              ),
                            ),
                            // Tab 1: Sort
                            SingleChildScrollView(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final sort in LibrarySort.values)
                                    ListTile(
                                      key: ValueKey(
                                        'library-sort-option-${sort.name}',
                                      ),
                                      selected: !myRating && active == sort,
                                      title: Text(sortLabel(l10n, sort)),
                                      trailing: !myRating && active == sort
                                          ? const Icon(
                                              Icons.check_rounded,
                                              size: 20,
                                            )
                                          : null,
                                      onTap: () async {
                                        await sheetRef
                                            .read(
                                              libraryMyRatingSortProvider
                                                  .notifier,
                                            )
                                            .set(false);
                                        sheetRef
                                            .read(libraryQueryProvider.notifier)
                                            .setSort(sort);
                                        if (sheetContext.mounted) {
                                          Navigator.of(sheetContext).pop();
                                        }
                                      },
                                    ),
                                  ListTile(
                                    key: const ValueKey(
                                      'library-sort-option-myRating',
                                    ),
                                    selected: myRating,
                                    leading: const Icon(
                                      Icons.star_outline_rounded,
                                      size: 20,
                                    ),
                                    title: Text(l10n.sortMyRating),
                                    trailing: myRating
                                        ? const Icon(
                                            Icons.check_rounded,
                                            size: 20,
                                          )
                                        : null,
                                    onTap: () async {
                                      await sheetRef
                                          .read(
                                            libraryMyRatingSortProvider
                                                .notifier,
                                          )
                                          .set(true);
                                      if (sheetContext.mounted) {
                                        Navigator.of(sheetContext).pop();
                                      }
                                    },
                                  ),
                                  if (!randomOrder)
                                    Padding(
                                      padding:
                                          const EdgeInsetsDirectional.fromSTEB(
                                            24,
                                            6,
                                            24,
                                            8,
                                          ),
                                      child: SegmentedButton<bool>(
                                        showSelectedIcon: false,
                                        segments: [
                                          ButtonSegment(
                                            value: false,
                                            icon: const Icon(
                                              Icons.arrow_upward_rounded,
                                              size: 16,
                                            ),
                                            label: Text(
                                              _directionLabel(
                                                l10n,
                                                active,
                                                false,
                                                myRating: myRating,
                                              ),
                                            ),
                                          ),
                                          ButtonSegment(
                                            value: true,
                                            icon: const Icon(
                                              Icons.arrow_downward_rounded,
                                              size: 16,
                                            ),
                                            label: Text(
                                              _directionLabel(
                                                l10n,
                                                active,
                                                true,
                                                myRating: myRating,
                                              ),
                                            ),
                                          ),
                                        ],
                                        selected: {descending},
                                        onSelectionChanged: (values) {
                                          _setDirection(
                                            active,
                                            values.first,
                                            myRating: myRating,
                                          );
                                          setSheetState(() {});
                                        },
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            // Tab 2: Display
                            SingleChildScrollView(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ListTile(
                                    selected: !compact && _grid,
                                    leading: const Icon(
                                      Icons.grid_view_rounded,
                                      size: 20,
                                    ),
                                    title: Text(l10n.libraryGridView),
                                    trailing: !compact && _grid
                                        ? const Icon(
                                            Icons.check_rounded,
                                            size: 20,
                                          )
                                        : null,
                                    onTap: () {
                                      unawaited(
                                        sheetRef
                                            .read(
                                              libraryCompactProvider.notifier,
                                            )
                                            .set(false),
                                      );
                                      setState(() => _grid = true);
                                      ref
                                          .read(preferencesProvider)
                                          ?.setBool('library.grid', true);
                                      setSheetState(() {});
                                    },
                                  ),
                                  ListTile(
                                    selected: !compact && !_grid,
                                    leading: const Icon(
                                      Icons.view_agenda_outlined,
                                      size: 20,
                                    ),
                                    title: Text(l10n.libraryListView),
                                    trailing: !compact && !_grid
                                        ? const Icon(
                                            Icons.check_rounded,
                                            size: 20,
                                          )
                                        : null,
                                    onTap: () {
                                      unawaited(
                                        sheetRef
                                            .read(
                                              libraryCompactProvider.notifier,
                                            )
                                            .set(false),
                                      );
                                      setState(() => _grid = false);
                                      ref
                                          .read(preferencesProvider)
                                          ?.setBool('library.grid', false);
                                      setSheetState(() {});
                                    },
                                  ),
                                  SwitchListTile(
                                    value: compact,
                                    title: Text(l10n.compactView),
                                    onChanged: (value) {
                                      unawaited(
                                        sheetRef
                                            .read(
                                              libraryCompactProvider.notifier,
                                            )
                                            .set(value),
                                      );
                                    },
                                  ),
                                  SwitchListTile(
                                    value: collapseCompleted,
                                    title: Text(l10n.libraryCollapseCompleted),
                                    onChanged: (value) {
                                      unawaited(
                                        sheetRef
                                            .read(
                                              libraryCollapseCompletedProvider
                                                  .notifier,
                                            )
                                            .set(value),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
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
      loading: () {
        final compact = ref.watch(libraryCompactProvider);
        return [
          if (!compact && _grid)
            const SliverPosterGridSkeleton()
          else
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: BestLayout.gutter),
                child: RowListSkeleton(),
              ),
            ),
        ];
      },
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
        final ratings = ref.watch(libraryPersonalRatingsProvider);
        final smartShelves = ref.watch(librarySmartShelvesProvider);
        final activeId = ref.watch(libraryActiveSmartShelfProvider);
        final activeShelf = _findSmartShelf(smartShelves, activeId);
        final ratingFilter = ref.watch(libraryRatingFilterProvider);
        final myRatingSort = ref.watch(libraryMyRatingSortProvider);
        final entries = _displayEntries(
          rawEntries,
          shownQuery,
          smartShelf: activeShelf,
          ratings: ratings,
          ratingFilter: ratingFilter,
          myRatingSort: myRatingSort,
        );
        final extraNarrowed = activeShelf != null || ratingFilter != null;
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
                          extraNarrowed: extraNarrowed,
                        ),
                      ),
                    ),
              ),
            ),
          ];
        }

        final covers = ref.watch(libraryCustomCoversProvider);
        final pins = ref.watch(libraryPinsProvider);
        final collapsedPins = ref.watch(libraryPinsCollapsedProvider);
        final collapseCompleted = ref.watch(libraryCollapseCompletedProvider);
        final completedExpanded = ref.watch(libraryCompletedExpandedProvider);
        final slivers = <Widget>[];

        final pinnedEntries = [
          for (final entry in entries)
            if (pins.contains(entry.media.id)) entry,
        ];
        if (pinnedEntries.isNotEmpty) {
          slivers.add(
            SliverToBoxAdapter(
              child: LibraryPinnedStrip(
                entries: pinnedEntries,
                collapsed: collapsedPins,
                onToggle: () => unawaited(
                  ref.read(libraryPinsCollapsedProvider.notifier).toggle(),
                ),
                onOpen: _onOpen,
                onUnpin: (media) => unawaited(_togglePin(media)),
              ),
            ),
          );
        }

        var mainEntries = entries;
        var finishedEntries = const <LibraryEntry>[];
        if (collapseCompleted) {
          mainEntries = [
            for (final entry in entries)
              if (!isFinishedEntry(entry)) entry,
          ];
          finishedEntries = [
            for (final entry in entries)
              if (isFinishedEntry(entry)) entry,
          ];
        }
        slivers.addAll(
          _entrySlivers(
            context,
            l10n,
            registry,
            mainEntries,
            query: query,
            ratings: ratings,
            covers: covers,
            pins: pins,
          ),
        );
        if (collapseCompleted && finishedEntries.isNotEmpty) {
          slivers.add(
            SliverToBoxAdapter(
              child: _completedHeader(
                context,
                l10n,
                finishedEntries.length,
                completedExpanded,
              ),
            ),
          );
          if (completedExpanded) {
            slivers.addAll(
              _entrySlivers(
                context,
                l10n,
                registry,
                finishedEntries,
                query: query,
                ratings: ratings,
                covers: covers,
                pins: pins,
              ),
            );
          }
        }
        return slivers;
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
    LibraryShelf shelfKind, {
    bool extraNarrowed = false,
  }) {
    final narrowed =
        extraNarrowed ||
        query.search.isNotEmpty ||
        query.filter != LibraryFilter.all;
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
      final isRtl = Directionality.of(context) == TextDirection.rtl;
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final isDark = theme.brightness == Brightness.dark;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                BestAmbientFloat(
                  child: Container(
                    width: 96,
                    height: 96,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          scheme.primary.withValues(alpha: 0.34),
                          scheme.primary.withValues(alpha: 0.08),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: Container(
                      width: 66,
                      height: 66,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.lerp(scheme.primary, Colors.white, 0.22) ??
                                scheme.primary,
                            scheme.primary,
                          ],
                        ),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.26),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: scheme.primary.withValues(
                              alpha: isDark ? 0.48 : 0.30,
                            ),
                            blurRadius: 24,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Icon(
                        shelfKind == LibraryShelf.watching
                            ? Icons.movie_rounded
                            : Icons.auto_stories_rounded,
                        size: 32,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.shelfEmptyTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.shelfEmptyBody,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 22),
                BestGlowButton(
                  key: const ValueKey('library-empty-sources'),
                  onPressed: () => context.push(Routes.sources),
                  icon: Icons.add_circle_outline_rounded,
                  label: l10n.homeAddSources,
                  height: 48,
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: OutlinedButton.icon(
                    key: const ValueKey('library-empty-local'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: scheme.surfaceContainerLow,
                      side: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.8),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(BestRadius.lg),
                      ),
                    ),
                    onPressed: () => LocalArchivePicker.pickAndOpen(context),
                    icon: const Icon(Icons.folder_zip_outlined, size: 18),
                    label: Text(
                      isRtl ? 'استيراد CBZ / EPUB' : 'Import CBZ / EPUB',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  key: const ValueKey('library-empty-restore'),
                  onPressed: () => _importLibrary(context),
                  icon: const Icon(Icons.restore_rounded, size: 17),
                  label: Text(l10n.libraryImport),
                ),
              ],
            ),
          ),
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
  /// The person's own rating and a relative date ride on the same line.
  String _footnote(
    AppLocalizations l10n,
    SourceRegistry registry,
    Media media, {
    required LibrarySort sort,
    int? personalRating,
  }) {
    final source = registry.byId(media.ref.sourceId);
    final name = source?.name ?? media.ref.sourceId;
    final language = source?.language ?? '';
    final parts = <String>[
      if (personalRating != null) '★ $personalRating',
      language.isEmpty || language == 'all'
          ? name
          : '$name · ${language.toUpperCase()}',
    ];
    final stamp = sort == LibrarySort.recentlyAdded
        ? media.addedAt
        : (media.lastOpenedAt > 0 ? media.lastOpenedAt : media.addedAt);
    final when = relativeLibraryDate(l10n, stamp);
    if (when.isNotEmpty) parts.add(when);
    return parts.join(' · ');
  }

  Widget _smartShelfStrip(
    BuildContext context,
    AppLocalizations l10n,
    List<SmartShelf> shelves,
    String? activeId,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 0, 0),
      child: SizedBox(
        height: 48,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final shelf in shelves)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: Center(
                  child: FilterChip(
                    key: ValueKey('smart-shelf-chip-${shelf.id}'),
                    avatar: const Icon(Icons.auto_awesome_rounded, size: 16),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Text(
                        shelf.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    selected: shelf.id == activeId,
                    onSelected: (_) => ref
                        .read(libraryActiveSmartShelfProvider.notifier)
                        .select(shelf.id == activeId ? null : shelf.id),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _completedHeader(
    BuildContext context,
    AppLocalizations l10n,
    int count,
    bool expanded,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: const ValueKey('library-completed-toggle'),
          onPressed: () =>
              ref.read(libraryCompletedExpandedProvider.notifier).toggle(),
          icon: Icon(
            expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
            size: 20,
          ),
          label: Text(
            '${expanded ? l10n.completedHide : l10n.completedShow} ($count)',
          ),
        ),
      ),
    );
  }

  Widget _workMenu(Media media, bool pinned) {
    final l10n = AppLocalizations.of(context);
    return PopupMenuButton<String>(
      key: ValueKey('library-work-menu-${media.id}'),
      tooltip: l10n.libraryWorkMenu,
      padding: EdgeInsets.zero,
      onSelected: (value) => _onWorkAction(media, value),
      itemBuilder: (_) => [
        PopupMenuItem<String>(
          value: 'rate',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.star_outline_rounded),
            title: Text(l10n.rateWork),
          ),
        ),
        PopupMenuItem<String>(
          value: 'pin',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
            title: Text(pinned ? l10n.unpinAction : l10n.pinAction),
          ),
        ),
        PopupMenuItem<String>(
          value: 'cover',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.image_outlined),
            title: Text(l10n.coverMenu),
          ),
        ),
      ],
    );
  }

  Widget _rowTile(
    BuildContext context,
    AppLocalizations l10n,
    SourceRegistry registry,
    LibraryEntry entry, {
    required LibraryQuery query,
    required Map<String, int> ratings,
    required Map<String, CoverConfig> covers,
    required bool pinned,
  }) {
    final media = entry.media;
    final cover = covers[media.id];
    final subtitle = _subtitle(l10n, entry);
    final footnote = _footnote(
      l10n,
      registry,
      media,
      sort: query.sort,
      personalRating: ratings[media.id],
    );
    final selected = _selected.containsKey(media.id);
    final menu = _workMenu(media, pinned);
    if (cover != null && cover.hasSource) {
      return LibraryCustomRow(
        title: media.displayTitle,
        config: cover,
        subtitle: subtitle,
        footnote: footnote,
        progress: entry.fraction,
        selected: selected,
        trailing: menu,
        onLongPress: () => _startSelection(media),
        onTap: () => _onOpen(media),
      );
    }
    return WorkCard(
      density: WorkCardDensity.row,
      title: media.displayTitle,
      subtitle: subtitle,
      footnote: footnote,
      coverUrl: media.coverUrl,
      heroTag: 'library-cover-${media.id}',
      statusDotColor: _libraryStatusDotColor(media.status),
      dimmed: isFinishedEntry(entry),
      progress: entry.fraction,
      selected: selected,
      trailing: menu,
      onLongPress: () => _startSelection(media),
      onTap: () => _onOpen(media),
    );
  }

  Widget _gridTile(
    BuildContext context,
    AppLocalizations l10n,
    SourceRegistry registry,
    LibraryEntry entry, {
    required LibraryQuery query,
    required Map<String, int> ratings,
    required Map<String, CoverConfig> covers,
  }) {
    final media = entry.media;
    final cover = covers[media.id];
    final subtitle = _subtitle(l10n, entry);
    final footnote = _footnote(
      l10n,
      registry,
      media,
      sort: query.sort,
      personalRating: ratings[media.id],
    );
    final selected = _selected.containsKey(media.id);
    final badge = entry.unreadUnits > 0 ? '${entry.unreadUnits}' : null;
    if (cover != null && cover.hasSource) {
      return LibraryCustomPoster(
        title: media.displayTitle,
        config: cover,
        subtitle: subtitle,
        footnote: footnote,
        badge: badge,
        progress: entry.fraction,
        selected: selected,
        onLongPress: () => _startSelection(media),
        onTap: () => _onOpen(media),
      );
    }
    return WorkCard(
      title: media.displayTitle,
      subtitle: subtitle,
      footnote: footnote,
      coverUrl: media.coverUrl,
      heroTag: 'library-cover-${media.id}',
      statusDotColor: _libraryStatusDotColor(media.status),
      dimmed: isFinishedEntry(entry),
      // Unread chapters, the way a reader counts what is left.
      badge: badge,
      progress: entry.fraction,
      selected: selected,
      onLongPress: () => _startSelection(media),
      onTap: () => _onOpen(media),
    );
  }

  Widget _compactTile(
    BuildContext context,
    AppLocalizations l10n,
    SourceRegistry registry,
    LibraryEntry entry, {
    required LibraryQuery query,
    required Map<String, int> ratings,
    required bool pinned,
  }) {
    final media = entry.media;
    return LibraryCompactTile(
      title: media.displayTitle,
      lines: [
        _subtitle(l10n, entry),
        _footnote(
          l10n,
          registry,
          media,
          sort: query.sort,
          personalRating: ratings[media.id],
        ),
      ],
      rating: ratings[media.id],
      pinned: pinned,
      selected: _selected.containsKey(media.id),
      trailing: _workMenu(media, pinned),
      onLongPress: () => _startSelection(media),
      onTap: () => _onOpen(media),
    );
  }

  /// Renders one group of entries in the active view (grid, row or compact).
  List<Widget> _entrySlivers(
    BuildContext context,
    AppLocalizations l10n,
    SourceRegistry registry,
    List<LibraryEntry> entries, {
    required LibraryQuery query,
    required Map<String, int> ratings,
    required Map<String, CoverConfig> covers,
    required Set<String> pins,
  }) {
    if (entries.isEmpty) return const <Widget>[];
    final compact = ref.read(libraryCompactProvider);
    if (compact) {
      return [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverList.builder(
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _compactTile(
                  context,
                  l10n,
                  registry,
                  entry,
                  query: query,
                  ratings: ratings,
                  pinned: pins.contains(entry.media.id),
                ),
              );
            },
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
                child: _rowTile(
                  context,
                  l10n,
                  registry,
                  entry,
                  query: query,
                  ratings: ratings,
                  covers: covers,
                  pinned: pins.contains(entry.media.id),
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
                return _gridTile(
                  context,
                  l10n,
                  registry,
                  entry,
                  query: query,
                  ratings: ratings,
                  covers: covers,
                );
              }, childCount: entries.length),
            ),
          );
        },
      ),
    ];
  }

  Future<void> _onWorkAction(Media media, String action) async {
    if (action == 'rate') {
      await _rateMedia(media);
    } else if (action == 'pin') {
      await _togglePin(media);
    } else if (action == 'cover') {
      await _editCover(media);
    }
  }

  Future<void> _rateMedia(Media media) async {
    final existing = ref.read(libraryPersonalRatingsProvider)[media.id];
    final value = await showPersonalRatingSheet(
      context,
      title: media.displayTitle,
      current: existing,
    );
    if (value == null || !mounted) return;
    await ref
        .read(libraryPersonalRatingsProvider.notifier)
        .setRating(media.id, value == 0 ? null : value);
  }

  Future<void> _rateSelected() async {
    final l10n = AppLocalizations.of(context);
    final selected = List<Media>.of(_selected.values);
    if (selected.isEmpty) return;
    final value = await showPersonalRatingSheet(
      context,
      title: '${selected.length} ${l10n.bulkSelected}',
      current: null,
    );
    if (value == null || !mounted) return;
    final ratingValue = value == 0 ? null : value;
    await ref.read(libraryPersonalRatingsProvider.notifier).setMany({
      for (final media in selected) media.id: ratingValue,
    });
  }

  Future<void> _togglePin(Media media) async {
    final l10n = AppLocalizations.of(context);
    final pinned = ref.read(libraryPinsProvider).contains(media.id);
    await ref.read(libraryPinsProvider.notifier).setPinned(media.id, !pinned);
    if (!mounted) return;
    _showBulkSnack(pinned ? l10n.pinnedRemoved : l10n.pinnedDone);
  }

  Future<void> _pinSelected() async {
    if (_bulkBusy) return;
    final l10n = AppLocalizations.of(context);
    final selected = List<Media>.of(_selected.values);
    if (selected.isEmpty) return;
    await ref
        .read(libraryPinsProvider.notifier)
        .setMany(selected.map((media) => media.id), true);
    if (!mounted) return;
    _clearSelection();
    _showBulkSnack(l10n.pinnedDone);
  }

  Future<void> _editCover(Media media) async {
    final l10n = AppLocalizations.of(context);
    final existing = ref.read(libraryCustomCoversProvider)[media.id];
    final outcome = await showModalBottomSheet<CoverEditorOutcome>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => CoverEditorSheet(media: media, initial: existing),
    );
    if (outcome == null || !mounted) return;
    _showBulkSnack(
      outcome == CoverEditorOutcome.saved ? l10n.coverSaved : l10n.coverRemoved,
    );
  }

  Future<void> _editSelectedMetadata() async {
    if (_bulkBusy) return;
    final l10n = AppLocalizations.of(context);
    final selected = List<Media>.of(_selected.values);
    if (selected.isEmpty) return;
    final categories = <String>[];
    final shelfCategories =
        ref.read(libraryCategoriesProvider).value ?? const <CategorySummary>[];
    for (final category in shelfCategories) {
      if (!categories.contains(category.name)) categories.add(category.name);
    }
    for (final media in selected) {
      for (final tag in media.tags) {
        final clean = tag.trim();
        if (clean.isNotEmpty && !categories.contains(clean)) {
          categories.add(clean);
        }
      }
    }
    final plan = await showModalBottomSheet<BulkEditPlan>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => BulkEditSheet(selected: selected, categories: categories),
    );
    if (plan == null || plan.isEmpty || !mounted || _bulkBusy) return;
    _beginBulk();
    try {
      final repository = ref.read(repositoryProvider);
      final current = await _loadMedia(selected);
      if (!mounted) return;
      final ratings = ref.read(libraryPersonalRatingsProvider);
      final ratingsBefore = <String, int?>{
        for (final media in current) media.id: ratings[media.id],
      };
      if (plan.addTags.isNotEmpty) {
        for (final kind in {for (final media in current) media.kind}) {
          for (final tag in plan.addTags) {
            await _categoriesFor(kind).add(tag);
          }
        }
      }
      await _writeAll(current, (media) async {
        if (plan.setState) {
          await repository.setReadingState(media.id, plan.state);
        }
        if (plan.setFavorite) {
          await repository.setFavorite(media.id, plan.favorite);
        }
        if (plan.addTags.isNotEmpty || plan.removeTags.isNotEmpty) {
          final next = plan.applyTags(media.tags);
          if (!_sameTags(next, media.tags)) {
            await repository.setTags(media.id, next);
          }
        }
      });
      if (plan.setRating) {
        await ref.read(libraryPersonalRatingsProvider.notifier).setMany({
          for (final media in current) media.id: plan.rating,
        });
      }
      if (!mounted) return;
      _clearSelection();
      _showBulkSnack(
        l10n.bulkEditDone,
        onUndo: () async {
          final repo = ref.read(repositoryProvider);
          await Future.wait([
            for (final media in current)
              () async {
                if (plan.setState) {
                  await repo.setReadingState(media.id, media.state);
                }
                if (plan.setFavorite) {
                  await repo.setFavorite(media.id, media.favorite);
                }
                if (plan.addTags.isNotEmpty || plan.removeTags.isNotEmpty) {
                  await repo.setTags(media.id, media.tags);
                }
              }(),
          ]);
          if (plan.setRating) {
            await ref
                .read(libraryPersonalRatingsProvider.notifier)
                .setMany(ratingsBefore);
          }
        },
      );
    } finally {
      _endBulk();
    }
  }

  Future<void> _showSmartShelves(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const SmartShelvesSheet(),
    );
  }

  Future<void> _showExport(BuildContext context) async {
    List<LibraryEntry> entries;
    try {
      entries = await ref.read(allLibraryProvider.future);
    } catch (_) {
      entries = const <LibraryEntry>[];
    }
    if (!mounted || !context.mounted) return;
    final ratings = ref.read(libraryPersonalRatingsProvider);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => LibraryExportSheet(entries: entries, ratings: ratings),
    );
  }

  Future<void> _importLibrary(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final works = await showModalBottomSheet<List<LibraryExportWork>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const LibraryImportSheet(),
    );
    if (works == null || works.isEmpty || !mounted) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final repository = ref.read(repositoryProvider);
    final ratings = <String, int?>{};
    final touchedTags = <MediaKind, Set<String>>{};
    try {
      for (final work in works) {
        final sourceRef = SourceRef(work.sourceId, work.sourceUrl);
        final id = mediaIdOf(sourceRef.sourceId, sourceRef.url);
        final existing = await repository.mediaById(id);
        if (existing == null) {
          await repository.saveMedia(
            Media(
              ref: sourceRef,
              title: work.title,
              kind: work.kind,
              author: work.author,
              status: work.status,
              state: work.state,
              favorite: work.favorite,
              tags: work.tags,
              inLibrary: true,
              addedAt: work.addedAt > 0 ? work.addedAt : now,
              lastOpenedAt: work.lastOpenedAt,
            ),
          );
          if (work.tags.isNotEmpty) {
            (touchedTags[work.kind] ??= <String>{}).addAll(work.tags);
          }
          if (work.personalRating != null) {
            ratings[id] = work.personalRating;
          }
          continue;
        }
        await repository.setInLibrary(id, true);
        if (work.state != existing.state) {
          await repository.setReadingState(id, work.state);
        }
        if (work.favorite != existing.favorite) {
          await repository.setFavorite(id, work.favorite);
        }
        if (!_sameTags(work.tags, existing.tags)) {
          await repository.setTags(id, work.tags);
        }
        if (work.tags.isNotEmpty) {
          (touchedTags[existing.kind] ??= <String>{}).addAll(work.tags);
        }
        if (work.personalRating != null) {
          ratings[id] = work.personalRating;
        }
      }
      for (final entry in touchedTags.entries) {
        for (final tag in entry.value) {
          await _categoriesFor(entry.key).add(tag);
        }
      }
      if (ratings.isNotEmpty) {
        await ref
            .read(libraryPersonalRatingsProvider.notifier)
            .setMany(ratings);
      }
      if (!mounted) return;
      _showBulkSnack(l10n.libraryImportDone);
    } catch (_) {
      if (mounted) _showBulkSnack(l10n.libraryImportError);
    }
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
    case 'subcategory':
      final subName = await _askName(
        context,
        title: l10n.subcategoryNew,
        initial: '$name/',
        submitLabel: l10n.add,
      );
      if (subName == null || subName == name) return;
      await ref.read(libraryCollapsedCategoriesProvider.notifier).expand(name);
      await shelfRegistry(ref).add(subName);
      return;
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
    required this.onRate,
    required this.onPin,
    required this.onEditMetadata,
    this.onCover,
    this.onRemoveFromCategory,
  });

  final bool busy;
  final int done;
  final int total;
  final VoidCallback onFavorite;
  final VoidCallback onCategory;
  final VoidCallback onRemove;
  final VoidCallback onRate;
  final VoidCallback onPin;
  final VoidCallback onEditMetadata;

  /// Only offered while exactly one work is selected.
  final VoidCallback? onCover;

  /// Only offered while a category tab is open: takes the selection out of it
  /// and leaves the works in every other category they belong to.
  final VoidCallback? onRemoveFromCategory;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final removeFromCategory = onRemoveFromCategory;
    final coverAction = onCover;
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
                  avatar: const Icon(
                    Icons.create_new_folder_outlined,
                    size: 17,
                  ),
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
                  key: const ValueKey('bulk-rate'),
                  avatar: const Icon(Icons.star_outline_rounded, size: 17),
                  label: Text(l10n.rateWork),
                  onPressed: busy ? null : onRate,
                ),
                const SizedBox(width: 8),
                ActionChip(
                  key: const ValueKey('bulk-pin'),
                  avatar: const Icon(Icons.push_pin_outlined, size: 17),
                  label: Text(l10n.pinAction),
                  onPressed: busy ? null : onPin,
                ),
                const SizedBox(width: 8),
                ActionChip(
                  key: const ValueKey('bulk-edit'),
                  avatar: const Icon(Icons.edit_note_rounded, size: 17),
                  label: Text(l10n.bulkEdit),
                  onPressed: busy ? null : onEditMetadata,
                ),
                const SizedBox(width: 8),
                if (coverAction != null) ...[
                  ActionChip(
                    key: const ValueKey('bulk-cover'),
                    avatar: const Icon(Icons.image_outlined, size: 17),
                    label: Text(l10n.coverMenu),
                    onPressed: busy ? null : coverAction,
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

/// The category manager: a collapsible path tree with create, rename, hide,
/// delete and add-subcategory in one list. A child named `Parent/Child` hangs
/// under its parent without needing a separate parent category.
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
    final collapsed = ref.watch(libraryCollapsedCategoriesProvider);
    final roots = buildCategoryTree(categories);
    final nodes = visibleCategoryNodes(roots, collapsed);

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
              child: nodes.isEmpty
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
                        for (final node in nodes)
                          _treeTile(context, ref, l10n, theme, node, collapsed),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _treeTile(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    ThemeData theme,
    CategoryNode node,
    Set<String> collapsed,
  ) {
    final summary = node.summary;
    final isHidden = summary?.hidden ?? false;
    final isCollapsed = collapsed.contains(node.path);
    final hasChildren = node.hasChildren;
    final start = 24.0 + node.depth * 18.0;
    return ListTile(
      key: ValueKey('category-node-${node.path}'),
      contentPadding: EdgeInsetsDirectional.only(start: start, end: 4),
      leading: hasChildren
          ? IconButton(
              tooltip: isCollapsed ? l10n.libraryExpand : l10n.libraryCollapse,
              onPressed: () => unawaited(
                ref
                    .read(libraryCollapsedCategoriesProvider.notifier)
                    .toggle(node.path),
              ),
              icon: Icon(
                isCollapsed
                    ? Icons.chevron_right_rounded
                    : Icons.expand_more_rounded,
              ),
            )
          : Icon(
              isHidden ? Icons.folder_off_outlined : Icons.folder_outlined,
              color: theme.colorScheme.onSurfaceVariant,
            ),
      title: Text(
        summary == null ? '${node.label}/' : node.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        isHidden
            ? '${l10n.categoryHidden} · ${l10n.librarySummary(node.totalCount)}'
            : l10n.librarySummary(node.totalCount),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () {
        if (summary == null) {
          unawaited(
            ref
                .read(libraryCollapsedCategoriesProvider.notifier)
                .toggle(node.path),
          );
          return;
        }
        if (isHidden) {
          unawaited(
            ref
                .read(hiddenCategoriesProvider.notifier)
                .setHidden(summary.name, false),
          );
          return;
        }
        ref.read(libraryQueryProvider.notifier).setTag(summary.name);
        Navigator.of(context).pop();
      },
      trailing: summary == null
          ? null
          : PopupMenuButton<String>(
              onSelected: (value) =>
                  runCategoryAction(context, ref, summary.name, value),
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'subcategory',
                  child: Text(l10n.subcategoryNew),
                ),
                PopupMenuItem(
                  value: 'rename',
                  child: Text(l10n.categoryRename),
                ),
                PopupMenuItem(
                  value: summary.hidden ? 'show' : 'hide',
                  child: Text(
                    summary.hidden ? l10n.categoryShow : l10n.categoryHide,
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(l10n.categoryDeleteTitle),
                ),
              ],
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
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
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
                    const SizedBox(height: 5),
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

class _LibraryStatsStrip extends StatelessWidget {
  const _LibraryStatsStrip({
    required this.worksCount,
    required this.unreadCount,
    required this.downloadedCount,
  });

  final int worksCount;
  final int unreadCount;
  final int downloadedCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    Widget chip(IconData icon, String label, {Color? color}) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(BestRadius.pill),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.7),
            width: 0.75,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: color ?? scheme.onSurfaceVariant),
            const SizedBox(width: 5),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
                fontFeatures: BestType.tabularFigures,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: SingleChildScrollView(
        key: const ValueKey('library-stats-strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            chip(
              Icons.collections_bookmark_outlined,
              isRtl ? '$worksCount عمل' : '$worksCount works',
              color: scheme.primary,
            ),
            const SizedBox(width: 6),
            chip(
              Icons.mark_chat_unread_outlined,
              isRtl ? '$unreadCount غير مقروء' : '$unreadCount unread',
              color: unreadCount > 0 ? BestColors.cobalt : null,
            ),
            const SizedBox(width: 6),
            chip(
              Icons.download_done_rounded,
              isRtl ? '$downloadedCount محمّل' : '$downloadedCount downloaded',
              color: downloadedCount > 0 ? BestColors.jade : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _LibraryViewTabs extends StatelessWidget {
  const _LibraryViewTabs({
    required this.selected,
    required this.updatesCount,
    required this.onSelected,
  });

  final _LibraryView selected;
  final int updatesCount;
  final ValueChanged<_LibraryView> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return BestSlidingPillSwitch<_LibraryView>(
      expand: true,
      height: 38,
      selected: selected,
      onSelected: onSelected,
      options: [
        BestPillOption<_LibraryView>(
          value: _LibraryView.shelf,
          label: l10n.libraryTabShelf,
          key: const ValueKey('library-view-shelf'),
        ),
        BestPillOption<_LibraryView>(
          value: _LibraryView.updates,
          label: l10n.libraryTabUpdates,
          badge: updatesCount,
          key: const ValueKey('library-view-updates'),
        ),
      ],
    );
  }
}

bool _sameTags(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
