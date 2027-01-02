import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../actions.dart';
import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../navigation.dart';
import '../providers.dart';
import '../stats/stats_sessions_card.dart';
import 'downloads_screen.dart';

/// Everything you have read, newest first, in one place.
///
/// Two lists answer two questions: the works you opened and left, and the
/// chapters you are partway through. Both are grouped by day, and each row says
/// what matters for coming back to it: the chapter, the page and the time.
///
/// History also carries the controls Komikku keeps here: filters for unfinished
/// works, works outside the library and favourites, plus multi/range selection
/// and a confirmed batch reset of reading progress.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key, this.now, this.initialDownloads = false});

  /// Injected clock for tests; production uses [DateTime.now].
  final DateTime Function()? now;

  /// True when opened from `Routes.downloads` deep link.
  final bool initialDownloads;

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

enum _ActivitySection { history, downloads }

enum _HistoryTab { recent, continueReading }

enum _HistoryAction { favorite, addToLibrary, reset, remove }

class _HistoryScreenState extends ConsumerState<HistoryScreen>
    with WidgetsBindingObserver {
  late _ActivitySection _section = widget.initialDownloads
      ? _ActivitySection.downloads
      : _ActivitySection.history;
  _HistoryTab _tab = _HistoryTab.recent;
  bool _searching = false;
  String _query = '';
  final Set<String> _selected = <String>{};
  int? _anchor;
  bool _busy = false;
  Timer? _dayTicker;
  DateTime? _shownDay;

  bool get _selecting => _selected.isNotEmpty;

  DateTime _clock() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _shownDay = _clock();
    _scheduleDayTick();
  }

  @override
  void didUpdateWidget(covariant HistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDownloads != oldWidget.initialDownloads &&
        widget.initialDownloads) {
      _section = _ActivitySection.downloads;
    }
  }

  @override
  void dispose() {
    _dayTicker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDay();
  }

  void _scheduleDayTick() {
    _dayTicker?.cancel();
    final now = _clock();
    final nextDay = DateTime(now.year, now.month, now.day + 1);
    var delay = nextDay.difference(now);
    if (delay <= Duration.zero) delay = const Duration(seconds: 1);
    _dayTicker = Timer(delay, _refreshDay);
  }

  void _refreshDay() {
    if (!mounted) return;
    final now = _clock();
    final shown = _shownDay;
    final changed =
        shown == null ||
        shown.year != now.year ||
        shown.month != now.month ||
        shown.day != now.day;
    if (changed) {
      setState(() => _shownDay = now);
    }
    _scheduleDayTick();
  }

  /// Restores removed works by putting back the open timestamp the removal
  /// cleared. Reads the current row first so other edits made during the undo
  /// window are kept.
  Future<void> _undoRemove(Map<String, int> openedAt) async {
    final repository = ref.read(repositoryProvider);
    for (final entry in openedAt.entries) {
      final current = await repository.mediaById(entry.key);
      if (current == null) continue;
      await repository.saveMedia(current.copyWith(lastOpenedAt: entry.value));
    }
    if (!mounted) return;
    ref.invalidate(recentProvider);
    ref.invalidate(historyContinueProvider);
    ref.invalidate(allLibraryProvider);
  }

  /// Restores reset progress rows. [saveProgress] merges, so a chapter opened
  /// again before Undo keeps its newer position.
  Future<void> _undoReset(List<UnitProgress> progress) async {
    final repository = ref.read(repositoryProvider);
    for (final row in progress) {
      await repository.saveProgress(row);
    }
    if (!mounted) return;
    ref.invalidate(recentProvider);
    ref.invalidate(historyContinueProvider);
    ref.invalidate(allLibraryProvider);
  }

  Future<List<UnitProgress>> _progressSnapshot(
    LibraryRepository repository,
    List<Media> works,
  ) async {
    final unitLists = await Future.wait(
      works.map((media) => repository.unitsFor(media.id)),
    );
    final unitIds = <String>{
      for (final units in unitLists)
        for (final unit in units) unit.id,
    };
    if (unitIds.isEmpty) return const <UnitProgress>[];
    final rows = await repository.allProgress();
    return [
      for (final row in rows)
        if (unitIds.contains(row.unitId)) row,
    ];
  }

  void _showUndoSnack(
    String message, {
    Future<void> Function()? onUndo,
    Duration duration = const Duration(seconds: 4),
  }) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: duration,
          content: Text(message),
          action: onUndo == null
              ? null
              : SnackBarAction(
                  label: l10n.undo,
                  onPressed: () => unawaited(_runUndo(onUndo)),
                ),
        ),
      );
  }

  Future<void> _swipeRemove(Media media) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final openedAt = media.lastOpenedAt > 0
        ? <String, int>{media.id: media.lastOpenedAt}
        : const <String, int>{};
    BestHaptics.action();
    final repository = ref.read(repositoryProvider);
    await repository.forgetOpened(media.id);
    if (!mounted) return;
    ref.invalidate(recentProvider);
    ref.invalidate(historyContinueProvider);
    _showUndoSnack(
      l10n.historyRemovedCount(1),
      duration: const Duration(seconds: 3),
      onUndo: openedAt.isEmpty ? null : () => _undoRemove(openedAt),
    );
  }

  Future<void> _runUndo(Future<void> Function() undo) async {
    if (!mounted) return;
    try {
      await undo();
    } catch (_) {
      // The lists re-read from storage, so a failed undo keeps stored state.
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(historyContinueProvider);
    ref.invalidate(recentProvider);
    ref.invalidate(allLibraryProvider);
    try {
      await Future.wait([
        ref.read(historyContinueProvider.future),
        ref.read(recentProvider.future),
        ref.read(allLibraryProvider.future),
      ]);
    } catch (_) {
      // Rendered inline.
    }
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) _query = '';
    });
  }

  void _clearSelection() {
    if (_selected.isEmpty) return;
    setState(() {
      _selected.clear();
      _anchor = null;
    });
  }

  void _selectAll(List<String> ids) {
    setState(() {
      _selected
        ..clear()
        ..addAll(ids);
      _anchor = ids.isEmpty ? null : ids.length - 1;
    });
  }

  void _invertSelection(List<String> ids) {
    setState(() {
      final visible = ids.toSet();
      final current = Set<String>.from(_selected);
      _selected
        ..clear()
        ..addAll(current.where((id) => !visible.contains(id)))
        ..addAll(visible.where((id) => !current.contains(id)));
      _anchor = null;
    });
  }

  /// Tap toggles one row. A long press selects a row, and a second long press
  /// selects every visible row between the anchor and the pressed row, matching
  /// Komikku's range selection.
  void _toggleRow(
    String mediaId,
    int index,
    List<String> visibleIds, {
    required bool range,
  }) {
    setState(() {
      if (!range) {
        if (!_selected.remove(mediaId)) _selected.add(mediaId);
        _anchor = index;
        if (_selected.isEmpty) _anchor = null;
        return;
      }
      if (_selected.contains(mediaId)) {
        _selected.remove(mediaId);
        _anchor = index;
        if (_selected.isEmpty) _anchor = null;
        return;
      }
      final anchor = _anchor;
      if (anchor == null || anchor >= visibleIds.length) {
        _selected.add(mediaId);
        _anchor = index;
        return;
      }
      final start = anchor < index ? anchor : index;
      final end = anchor < index ? index : anchor;
      for (var i = start; i <= end && i < visibleIds.length; i++) {
        _selected.add(visibleIds[i]);
      }
      _anchor = index;
    });
  }

  Future<bool> _confirm(String title, String body, String actionLabel) async {
    final l10n = AppLocalizations.of(context);
    final answer = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  Future<void> _removeWorks(List<Media> works) async {
    if (works.isEmpty || _busy) return;
    final l10n = AppLocalizations.of(context);
    final count = works.length;
    final confirmed = await _confirm(
      l10n.historyRemoveSelectedTitle(count),
      l10n.historyRemoveSelectedBody,
      l10n.historyRemoveSelected,
    );
    if (!confirmed || !mounted) return;
    final openedAt = <String, int>{
      for (final media in works)
        if (media.lastOpenedAt > 0) media.id: media.lastOpenedAt,
    };
    setState(() => _busy = true);
    final repository = ref.read(repositoryProvider);
    try {
      for (final media in works) {
        await repository.forgetOpened(media.id);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    unawaited(HapticFeedback.selectionClick());
    ref.invalidate(recentProvider);
    ref.invalidate(historyContinueProvider);
    _clearSelection();
    _showUndoSnack(
      l10n.historyRemovedCount(count),
      onUndo: openedAt.isEmpty ? null : () => _undoRemove(openedAt),
    );
  }

  Future<void> _resetWorks(List<Media> works) async {
    if (works.isEmpty || _busy) return;
    final l10n = AppLocalizations.of(context);
    final count = works.length;
    final confirmed = await _confirm(
      count == 1 ? l10n.historyResetSingleTitle : l10n.historyResetTitle,
      count == 1 ? l10n.historyResetSingleBody : l10n.historyResetBody(count),
      l10n.historyResetProgress,
    );
    if (!confirmed || !mounted) return;
    final repository = ref.read(repositoryProvider);
    setState(() => _busy = true);
    var snapshot = const <UnitProgress>[];
    try {
      snapshot = await _progressSnapshot(repository, works);
      for (final media in works) {
        await repository.resetProgress(media.id);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    ref.invalidate(recentProvider);
    ref.invalidate(historyContinueProvider);
    ref.invalidate(allLibraryProvider);
    _clearSelection();
    _showUndoSnack(
      l10n.historyResetDone(count),
      onUndo: snapshot.isEmpty ? null : () => _undoReset(snapshot),
    );
  }

  Future<void> _runMenuAction(Media media, _HistoryAction action) async {
    final repository = ref.read(repositoryProvider);
    switch (action) {
      case _HistoryAction.favorite:
        if (!media.favorite && !media.inLibrary) {
          await repository.setInLibrary(media.id, true);
        }
        await repository.setFavorite(media.id, !media.favorite);
        break;
      case _HistoryAction.addToLibrary:
        final added = await addMediaToLibrary(context, ref, media);
        if (!added) return;
        break;
      case _HistoryAction.reset:
        await _resetWorks([media]);
        return;
      case _HistoryAction.remove:
        await _removeWorks([media]);
        return;
    }
    if (!mounted) return;
    ref.invalidate(recentProvider);
    ref.invalidate(historyContinueProvider);
    ref.invalidate(allLibraryProvider);
  }

  Future<void> _showFilters() async {
    final l10n = AppLocalizations.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => Consumer(
        builder: (context, ref, _) {
          final filter = ref.watch(historyFilterProvider);
          final controller = ref.read(historyFilterProvider.notifier);
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.historyFilter,
                    style: BestType.sectionTitle(context),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.historyFilterKind,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in <(HistoryKindFilter, String)>[
                        (HistoryKindFilter.all, l10n.historyFilterAllKinds),
                        (HistoryKindFilter.reading, l10n.historyFilterReading),
                        (
                          HistoryKindFilter.watching,
                          l10n.historyFilterWatching,
                        ),
                      ])
                        ChoiceChip(
                          key: ValueKey(
                            'history-filter-kind-${option.$1.name}',
                          ),
                          label: Text(option.$2),
                          selected: filter.kind == option.$1,
                          onSelected: (_) => controller.setKind(option.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    key: const ValueKey('history-filter-unread'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.historyFilterUnread),
                    value: filter.onlyUnread,
                    onChanged: controller.setOnlyUnread,
                  ),
                  SwitchListTile(
                    key: const ValueKey('history-filter-not-on-shelf'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.historyFilterNotOnShelf),
                    value: filter.onlyNotOnShelf,
                    onChanged: controller.setOnlyNotOnShelf,
                  ),
                  SwitchListTile(
                    key: const ValueKey('history-filter-favorites'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.historyFilterFavorites),
                    value: filter.onlyFavorites,
                    onChanged: controller.setOnlyFavorites,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: filter.isActive ? controller.clear : null,
                        icon: const Icon(
                          Icons.filter_alt_off_rounded,
                          size: 18,
                        ),
                        label: Text(l10n.historyFilterClear),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: Text(l10n.done),
                      ),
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

  /// M95: the weekly session review lives behind one button so the history
  /// lists keep their layout and selection semantics untouched.
  Future<void> _showSessions() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: ReadingSessionsCard(now: _clock),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final now = _clock();
    final query = _query.trim();
    final filter = ref.watch(historyFilterProvider);
    final shelf = <String, LibraryEntry>{
      for (final entry
          in ref.watch(allLibraryProvider).value ?? const <LibraryEntry>[])
        entry.media.id: entry,
    };
    final works = (ref.watch(recentProvider).value ?? const <Media>[])
        .where((media) => _matches(media.displayTitle, query))
        .where((media) => _passes(media, filter, shelf))
        .toList(growable: false);
    final continueAll =
        ref.watch(historyContinueProvider).value ?? const <ContinueEntry>[];
    final entries = continueAll
        .where((entry) => _matches(entry.media.displayTitle, query))
        .where((entry) => _passes(entry.media, filter, shelf))
        .toList(growable: false);
    final progressByMedia = <String, ContinueEntry>{
      for (final entry in continueAll) entry.media.id: entry,
    };
    final visibleIds = switch (_tab) {
      _HistoryTab.recent => [for (final media in works) media.id],
      _HistoryTab.continueReading => [
        for (final entry in entries) entry.media.id,
      ],
    };
    final unfinishedDownloads =
        ref
            .watch(downloadsProvider)
            .value
            ?.where((task) => !task.isFinished)
            .length ??
        0;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_selecting)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                BestLayout.gutter,
                12,
                BestLayout.gutter,
                0,
              ),
              child: _ActivityTabs(
                selected: _section,
                downloadsCount: unfinishedDownloads,
                onSelected: (next) => setState(() => _section = next),
              ),
            ),
          if (_section == _ActivitySection.downloads && !_selecting)
            const Expanded(child: DownloadsScreen(embedded: true))
          else ...[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 8, 0),
              child: _selecting
                  ? Row(
                      children: [
                        IconButton(
                          tooltip: l10n.cancel,
                          onPressed: _clearSelection,
                          icon: const Icon(Icons.close_rounded),
                        ),
                        Expanded(
                          child: Text(
                            l10n.historySelectedCount(_selected.length),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: BestType.sectionTitle(context),
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.historySelectAll,
                          onPressed: () => _selectAll(visibleIds),
                          icon: const Icon(Icons.select_all_rounded),
                        ),
                        IconButton(
                          tooltip: l10n.historyInvertSelection,
                          onPressed: () => _invertSelection(visibleIds),
                          icon: const Icon(Icons.flip_to_back_rounded),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.historyTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: BestType.sectionTitle(context),
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.historySearch,
                          visualDensity: VisualDensity.compact,
                          onPressed: _toggleSearch,
                          icon: Icon(
                            _searching
                                ? Icons.close_rounded
                                : Icons.search_rounded,
                          ),
                        ),
                        IconButton(
                          tooltip: filter.isActive
                              ? l10n.historyFilterActive(filter.activeCount)
                              : l10n.historyFilter,
                          visualDensity: VisualDensity.compact,
                          onPressed: _showFilters,
                          icon: Semantics(
                            label: filter.isActive
                                ? l10n.historyFilterActive(filter.activeCount)
                                : l10n.historyFilter,
                            excludeSemantics: true,
                            child: Badge(
                              isLabelVisible: filter.isActive,
                              // The outer node already speaks the localized
                              // "Filter history · N"; never read the raw digit.
                              label: ExcludeSemantics(
                                child: Text('${filter.activeCount}'),
                              ),
                              child: Icon(
                                filter.isActive
                                    ? Icons.filter_alt_rounded
                                    : Icons.filter_alt_outlined,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('history-sessions'),
                          tooltip: l10n.statsSessionsTitle,
                          visualDensity: VisualDensity.compact,
                          onPressed: _showSessions,
                          icon: const Icon(Icons.timer_outlined),
                        ),
                        IconButton(
                          tooltip: l10n.historySelectAll,
                          visualDensity: VisualDensity.compact,
                          onPressed: visibleIds.isEmpty
                              ? null
                              : () => _selectAll(visibleIds),
                          icon: const Icon(Icons.checklist_rounded),
                        ),
                      ],
                    ),
            ),
            AnimatedSize(
              duration: BestMotion.fast,
              alignment: Alignment.topCenter,
              child: _searching && !_selecting
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                      child: TextField(
                        autofocus: true,
                        onChanged: (value) {
                          setState(() {
                            _query = value;
                            _selected.clear();
                            _anchor = null;
                          });
                        },
                        decoration: InputDecoration(
                          hintText: l10n.historySearch,
                          prefixIcon: const Icon(Icons.search_rounded),
                          isDense: true,
                          filled: true,
                          fillColor: theme.colorScheme.surfaceContainerLow,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              BestRadius.pill,
                            ),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            if (!_selecting)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                child: _Segments(
                  selected: _tab,
                  onSelected: (tab) => setState(() {
                    _tab = tab;
                    _selected.clear();
                    _anchor = null;
                  }),
                ),
              ),
            if (filter.isActive && !_selecting)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 2),
                child: Row(
                  children: [
                    Icon(
                      Icons.filter_alt_rounded,
                      size: 14,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        l10n.historyFilterActive(filter.activeCount),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: ref.read(historyFilterProvider.notifier).clear,
                      child: Text(l10n.historyFilterClear),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: switch (_tab) {
                _HistoryTab.continueReading => _ContinueList(
                  now: now,
                  entries: entries,
                  query: query,
                  filterActive: filter.isActive,
                  onClearFilters: ref
                      .read(historyFilterProvider.notifier)
                      .clear,
                  onRefresh: _refresh,
                  shelf: shelf,
                  selected: _selected,
                  visibleIds: visibleIds,
                  onTap: (media, index) =>
                      _toggleRow(media.id, index, visibleIds, range: false),
                  onLongPress: (media, index) =>
                      _toggleRow(media.id, index, visibleIds, range: true),
                  onAction: _runMenuAction,
                ),
                _HistoryTab.recent => _RecentList(
                  now: now,
                  works: works,
                  continueByMedia: progressByMedia,
                  query: query,
                  filterActive: filter.isActive,
                  onClearFilters: ref
                      .read(historyFilterProvider.notifier)
                      .clear,
                  onRefresh: _refresh,
                  shelf: shelf,
                  selected: _selected,
                  visibleIds: visibleIds,
                  onTap: (media, index) =>
                      _toggleRow(media.id, index, visibleIds, range: false),
                  onLongPress: (media, index) =>
                      _toggleRow(media.id, index, visibleIds, range: true),
                  onAction: _runMenuAction,
                  onSwipeRemove: _swipeRemove,
                ),
              },
            ),
            if (_selecting)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Row(
                    children: [
                      if (_tab == _HistoryTab.recent) ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _removeWorks(
                                    works
                                        .where(
                                          (media) =>
                                              _selected.contains(media.id),
                                        )
                                        .toList(growable: false),
                                  ),
                            icon: const Icon(Icons.delete_sweep_outlined),
                            label: Text(l10n.historyRemoveSelected),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy
                              ? null
                              : () =>
                                    _resetWorks(_selectedMedia(works, entries)),
                          icon: const Icon(Icons.restart_alt_rounded),
                          label: Text(l10n.historyResetProgress),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  List<Media> _selectedMedia(List<Media> works, List<ContinueEntry> entries) {
    final byId = <String, Media>{
      for (final media in works) media.id: media,
      for (final entry in entries) entry.media.id: entry.media,
    };
    return [
      for (final id in _selected)
        if (byId[id] != null) byId[id]!,
    ];
  }
}

bool _matches(String title, String query) =>
    query.isEmpty ||
    SearchText.normalize(title).contains(SearchText.normalize(query));

bool _passes(
  Media media,
  HistoryFilter filter,
  Map<String, LibraryEntry> shelf,
) {
  final entry = shelf[media.id];
  final inLibrary = entry?.media.inLibrary ?? media.inLibrary;
  if (filter.kind == HistoryKindFilter.reading && !media.kind.isReading) {
    return false;
  }
  if (filter.kind == HistoryKindFilter.watching && !media.kind.isWatching) {
    return false;
  }
  if (filter.onlyNotOnShelf && inLibrary) return false;
  if (filter.onlyFavorites && !(entry?.media.favorite ?? media.favorite)) {
    return false;
  }
  if (filter.onlyUnread && (entry == null || entry.unreadUnits <= 0)) {
    return false;
  }
  return true;
}

/// Whole calendar days between [epochMillis] and [now]. UTC midnights keep the
/// count exact across daylight-saving changes.
int _daysAgo(int epochMillis, DateTime now) {
  final date = DateTime.fromMillisecondsSinceEpoch(epochMillis);
  return DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
}

String _dayLabel(AppLocalizations l10n, int daysAgo, int epochMillis) {
  if (daysAgo <= 0) return l10n.historyToday;
  if (daysAgo == 1) return l10n.historyYesterday;
  if (daysAgo < 30) return l10n.historyDaysAgo(daysAgo);
  return shortDate(epochMillis);
}

/// Rows under one header per calendar day. The input is already newest first,
/// so every day is a single run of rows.
List<Widget> _dayRows<T>({
  required AppLocalizations l10n,
  required DateTime now,
  required List<T> items,
  required int Function(T item) millisOf,
  required Widget Function(T item) rowOf,
}) {
  final children = <Widget>[];
  String? shown;
  for (final item in items) {
    final millis = millisOf(item);
    final label = _dayLabel(l10n, _daysAgo(millis, now), millis);
    if (label.isNotEmpty && label != shown) {
      shown = label;
      children.add(_DayHeader(label: label));
    }
    children.add(rowOf(item));
  }
  return children;
}

Widget _searchEmpty(AppLocalizations l10n, String query) => EmptyState(
  icon: Icons.search_off_rounded,
  title: l10n.searchNoMatch(query),
  body: l10n.searchNoMatchBody,
);

Widget _filterEmpty(AppLocalizations l10n, VoidCallback onClearFilters) =>
    EmptyState(
      icon: Icons.filter_alt_off_rounded,
      title: l10n.historyFilterEmptyTitle,
      body: l10n.historyFilterEmptyBody,
      action: OutlinedButton.icon(
        onPressed: onClearFilters,
        icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
        label: Text(l10n.historyFilterClear),
      ),
    );

class _ActivityTabs extends StatelessWidget {
  const _ActivityTabs({
    required this.selected,
    required this.downloadsCount,
    required this.onSelected,
  });

  final _ActivitySection selected;
  final int downloadsCount;
  final ValueChanged<_ActivitySection> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final options = <(_ActivitySection, String, int)>[
      (_ActivitySection.history, l10n.activityTabHistory, 0),
      (_ActivitySection.downloads, l10n.activityTabDownloads, downloadsCount),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant,
            width: 0.8,
          ),
        ),
      ),
      child: Row(
        children: [
          for (final option in options)
            Expanded(
              child: InkWell(
                key: ValueKey('activity-tab-${option.$1.name}'),
                onTap: () => onSelected(option.$1),
                borderRadius: BorderRadius.circular(BestRadius.xs),
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              option.$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: option.$1 == selected
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: option.$1 == selected
                                    ? theme.colorScheme.onSurface
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (option.$3 > 0) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary.withValues(
                                  alpha: 0.16,
                                ),
                                borderRadius: BorderRadius.circular(
                                  BestRadius.pill,
                                ),
                              ),
                              child: Text(
                                '${option.$3}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.primary,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: BestType.tabularFigures,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      AnimatedContainer(
                        duration: BestMotion.fast,
                        height: 2.5,
                        width: option.$1 == selected ? 52 : 0,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Segments extends StatelessWidget {
  const _Segments({required this.selected, required this.onSelected});

  final _HistoryTab selected;
  final ValueChanged<_HistoryTab> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final options = <(_HistoryTab, String)>[
      (_HistoryTab.recent, l10n.historyRecent),
      (_HistoryTab.continueReading, l10n.historyContinue),
    ];
    return Wrap(
      spacing: 8,
      children: [
        for (final option in options)
          ChoiceChip(
            label: Text(option.$2),
            selected: option.$1 == selected,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => onSelected(option.$1),
          ),
      ],
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
      child: Row(
        children: [
          Icon(
            Icons.schedule_rounded,
            size: 14,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// One work on one line of the list: cover, title, a detail line, an optional
/// progress bar, and a single action at the end.
class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    super.key,
    required this.media,
    required this.detail,
    required this.onTap,
    required this.onLongPress,
    required this.trailing,
    required this.selected,
    this.progress,
  });

  final Media media;
  final String detail;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final Widget trailing;
  final bool selected;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fraction = progress;
    return Material(
      color: selected
          ? theme.colorScheme.primary.withValues(alpha: 0.10)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 7, 4, 7),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
                width: 0.7,
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 74,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(BestRadius.sm),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.45,
                    ),
                    width: 0.7,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: BestCover(
                  title: media.displayTitle,
                  url: media.coverUrl,
                  radius: BestRadius.sm,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      media.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textDirection: autoTextDirection(
                        media.displayTitle,
                        Directionality.of(context),
                      ),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.24,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (fraction != null) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(BestRadius.pill),
                        child: BestProgressRule(
                          value: fraction,
                          track: theme.colorScheme.outlineVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyList extends StatelessWidget {
  const _EmptyList({required this.onRefresh, required this.empty});

  final Future<void> Function() onRefresh;
  final Widget empty;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: MediaQuery.sizeOf(context).height * 0.12),
          empty,
        ],
      ),
    );
  }
}

/// Fraction of a unit already read, clamped for the compact rule.
double _progressFraction(UnitProgress progress) {
  final total = progress.total;
  if (total <= 0) return progress.completed ? 1.0 : 0.0;
  return (progress.position / total).clamp(0.0, 1.0).toDouble();
}

/// One tap from a history row to the right engine: reader for a chapter,
/// player for an episode, the series page when no unit is known yet.
class _RowOpenButton extends StatelessWidget {
  const _RowOpenButton({
    super.key,
    required this.media,
    required this.unit,
    required this.onPressed,
  });

  final Media media;
  final MediaUnit? unit;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final label = '${l10n.open}: ${media.displayTitle}';
    return Semantics(
      button: true,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: IconButton(
        tooltip: l10n.open,
        onPressed: onPressed,
        icon: Icon(
          unit == null
              ? Icons.open_in_new_rounded
              : media.kind.isWatching
              ? Icons.play_arrow_rounded
              : Icons.menu_book_rounded,
          size: 20,
        ),
      ),
    );
  }
}

Widget _rowTrailing(
  BuildContext context,
  Media media,
  bool inLibrary,
  bool selected,
  ValueChanged<_HistoryAction> onAction,
) {
  final l10n = AppLocalizations.of(context);
  final theme = Theme.of(context);
  if (selected) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary),
    );
  }
  return PopupMenuButton<_HistoryAction>(
    key: ValueKey('history-menu-${media.id}'),
    tooltip: l10n.historyMoreActions,
    icon: const Icon(Icons.more_vert_rounded),
    onSelected: onAction,
    itemBuilder: (context) => [
      if (inLibrary)
        PopupMenuItem(
          value: _HistoryAction.favorite,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              media.favorite
                  ? Icons.favorite_border_rounded
                  : Icons.favorite_rounded,
            ),
            title: Text(media.favorite ? l10n.unfavorite : l10n.favorite),
          ),
        )
      else
        PopupMenuItem(
          value: _HistoryAction.addToLibrary,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.library_add_outlined),
            title: Text(l10n.addToLibrary),
          ),
        ),
      PopupMenuItem(
        value: _HistoryAction.reset,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.restart_alt_rounded),
          title: Text(l10n.historyResetProgress),
        ),
      ),
      PopupMenuItem(
        value: _HistoryAction.remove,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.delete_outline_rounded),
          title: Text(l10n.historyRemove),
        ),
      ),
    ],
  );
}

class _RecentList extends ConsumerWidget {
  const _RecentList({
    required this.now,
    required this.works,
    required this.continueByMedia,
    required this.query,
    required this.filterActive,
    required this.onClearFilters,
    required this.onRefresh,
    required this.shelf,
    required this.selected,
    required this.visibleIds,
    required this.onTap,
    required this.onLongPress,
    required this.onAction,
    required this.onSwipeRemove,
  });

  final DateTime now;
  final List<Media> works;
  final Map<String, ContinueEntry> continueByMedia;
  final String query;
  final bool filterActive;
  final VoidCallback onClearFilters;
  final Future<void> Function() onRefresh;
  final Map<String, LibraryEntry> shelf;
  final Set<String> selected;
  final List<String> visibleIds;
  final void Function(Media media, int index) onTap;
  final void Function(Media media, int index) onLongPress;
  final void Function(Media media, _HistoryAction action) onAction;
  final Future<void> Function(Media media) onSwipeRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    if (works.isEmpty) {
      return _EmptyList(
        onRefresh: onRefresh,
        empty: query.isNotEmpty
            ? _searchEmpty(l10n, query)
            : filterActive
            ? _filterEmpty(l10n, onClearFilters)
            : EmptyState(
                icon: Icons.history_toggle_off_rounded,
                title: l10n.historyEmptyTitle,
                body: l10n.historyRecentEmpty,
              ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: _dayRows<Media>(
          l10n: l10n,
          now: now,
          items: works,
          millisOf: (media) => media.lastOpenedAt,
          rowOf: (media) {
            final index = visibleIds.indexOf(media.id);
            final entry = shelf[media.id];
            final unread = entry?.unreadUnits ?? 0;
            final inLibrary = entry?.media.inLibrary ?? media.inLibrary;
            final favorite = entry?.media.favorite ?? media.favorite;
            final current = media.copyWith(
              inLibrary: inLibrary,
              favorite: favorite,
            );
            final resume = continueByMedia[media.id];
            final isSelected = selected.contains(media.id);
            final row = _HistoryRow(
              key: ValueKey('history-${media.id}'),
              media: current,
              selected: isSelected,
              detail: [
                kindLabel(l10n, media.kind),
                shortTime(media.lastOpenedAt),
                if (unread > 0)
                  l10n.historyUnreadLeft(unread)
                else if (!inLibrary)
                  l10n.historyNotOnShelf,
              ].where((part) => part.isNotEmpty).join(' · '),
              progress: resume == null
                  ? null
                  : _progressFraction(resume.progress),
              onTap: () {
                if (selected.isEmpty) {
                  openSeries(context, ref, media);
                } else {
                  onTap(media, index);
                }
              },
              onLongPress: () => onLongPress(media, index),
              trailing: isSelected
                  ? _rowTrailing(context, current, inLibrary, true, (_) {})
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _RowOpenButton(
                          key: ValueKey('history-open-${media.id}'),
                          media: current,
                          unit: resume?.unit,
                          onPressed: () {
                            if (selected.isNotEmpty) {
                              onTap(media, index);
                              return;
                            }
                            if (resume == null) {
                              openSeries(context, ref, current);
                            } else {
                              openUnit(context, ref, current, resume.unit);
                            }
                          },
                        ),
                        _rowTrailing(
                          context,
                          current,
                          inLibrary,
                          false,
                          (action) => onAction(current, action),
                        ),
                      ],
                    ),
            );
            if (selected.isNotEmpty) return row;
            final scheme = Theme.of(context).colorScheme;
            return Dismissible(
              key: ValueKey('history-dismiss-${media.id}'),
              direction: DismissDirection.endToStart,
              onDismissed: (_) => unawaited(onSwipeRemove(current)),
              background: Container(
                color: scheme.errorContainer,
                alignment: AlignmentDirectional.centerEnd,
                padding: const EdgeInsetsDirectional.only(end: 20),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.historyRemove,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: scheme.onErrorContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.delete_outline_rounded,
                      color: scheme.onErrorContainer,
                    ),
                  ],
                ),
              ),
              child: row,
            );
          },
        ),
      ),
    );
  }
}

class _ContinueList extends ConsumerWidget {
  const _ContinueList({
    required this.now,
    required this.entries,
    required this.query,
    required this.filterActive,
    required this.onClearFilters,
    required this.onRefresh,
    required this.shelf,
    required this.selected,
    required this.visibleIds,
    required this.onTap,
    required this.onLongPress,
    required this.onAction,
  });

  final DateTime now;
  final List<ContinueEntry> entries;
  final String query;
  final bool filterActive;
  final VoidCallback onClearFilters;
  final Future<void> Function() onRefresh;
  final Map<String, LibraryEntry> shelf;
  final Set<String> selected;
  final List<String> visibleIds;
  final void Function(Media media, int index) onTap;
  final void Function(Media media, int index) onLongPress;
  final void Function(Media media, _HistoryAction action) onAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    if (entries.isEmpty) {
      return _EmptyList(
        onRefresh: onRefresh,
        empty: query.isNotEmpty
            ? _searchEmpty(l10n, query)
            : filterActive
            ? _filterEmpty(l10n, onClearFilters)
            : EmptyState(
                icon: Icons.history_rounded,
                title: l10n.historyEmptyTitle,
                body: l10n.historyEmptyBody,
                action: FilledButton.icon(
                  onPressed: () => context.push(Routes.sources),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(l10n.homeAddSources),
                ),
              ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: _dayRows<ContinueEntry>(
          l10n: l10n,
          now: now,
          items: entries,
          millisOf: (entry) => entry.progress.updatedAt,
          rowOf: (entry) {
            final media = entry.media;
            final index = visibleIds.indexOf(media.id);
            final shelfEntry = shelf[media.id];
            final unread = shelfEntry?.unreadUnits ?? 0;
            final inLibrary = shelfEntry?.media.inLibrary ?? media.inLibrary;
            final favorite = shelfEntry?.media.favorite ?? media.favorite;
            final current = media.copyWith(
              inLibrary: inLibrary,
              favorite: favorite,
            );
            final total = entry.progress.total;
            final fraction = _progressFraction(entry.progress);
            final isSelected = selected.contains(media.id);
            return _HistoryRow(
              key: ValueKey('history-continue-${media.id}'),
              media: current,
              selected: isSelected,
              detail: [
                '${l10n.menuChaptersShort} ${shortNumber(entry.unit.number)}',
                if (total > 0)
                  l10n.pageOf(
                    (entry.progress.position + 1).clamp(1, total).toInt(),
                    total,
                  ),
                shortTime(entry.progress.updatedAt),
                if (unread > 0) l10n.historyUnreadLeft(unread),
              ].where((part) => part.isNotEmpty).join(' · '),
              progress: fraction,
              onTap: () {
                if (selected.isEmpty) {
                  openUnit(context, ref, media, entry.unit);
                } else {
                  onTap(media, index);
                }
              },
              onLongPress: () => onLongPress(media, index),
              trailing: isSelected
                  ? _rowTrailing(context, current, inLibrary, true, (_) {})
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _RowOpenButton(
                          key: ValueKey('history-resume-${media.id}'),
                          media: current,
                          unit: entry.unit,
                          onPressed: () {
                            if (selected.isNotEmpty) {
                              onTap(media, index);
                              return;
                            }
                            openUnit(context, ref, current, entry.unit);
                          },
                        ),
                        PopupMenuButton<_HistoryAction>(
                          key: ValueKey('history-menu-${media.id}'),
                          tooltip: l10n.historyMoreActions,
                          icon: const Icon(Icons.more_vert_rounded),
                          onSelected: (action) => onAction(current, action),
                          itemBuilder: (context) => [
                            PopupMenuItem(
                              value: _HistoryAction.reset,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.restart_alt_rounded),
                                title: Text(l10n.historyResetProgress),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}
