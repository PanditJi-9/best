import 'dart:async';
import 'dart:math' as math;

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../actions.dart';
import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../navigation.dart';
import '../providers.dart';
import '../progress_label.dart';
import '../series/series_follow.dart';
import '../series/series_schedule.dart';
import '../series/series_sheets.dart';
import '../series/series_units.dart';
import '../widgets/chapter_list_sheet.dart';

class SeriesScreen extends ConsumerWidget {
  const SeriesScreen({super.key, required this.sourceId, required this.url});

  final String sourceId;
  final String url;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final key = (sourceId: sourceId, url: url);
    final data = ref.watch(seriesProvider(key));
    final stored = ref.watch(localWorkProvider(mediaIdOf(sourceId, url))).value;

    Widget body(
      SeriesData series, {
      bool refreshing = false,
      bool cached = false,
      bool sourceMissing = false,
    }) => _SeriesBody(
      key: ValueKey(series.media.id),
      data: SeriesData(
        media: stored?.media ?? series.media,
        units: series.units,
        progress: stored?.progress ?? series.progress,
      ),
      seriesKey: key,
      refreshing: refreshing,
      cached: cached,
      sourceMissing: sourceMissing,
    );

    return data.when(
      loading: () => stored == null
          ? const _SeriesSkeleton()
          : body(stored, refreshing: true, cached: true),
      error: (error, stack) => stored != null
          ? body(
              stored,
              cached: true,
              sourceMissing: error is SourceNotInstalled,
            )
          : Scaffold(
              appBar: AppBar(),
              body: EmptyState(
                icon: Icons.cloud_off_outlined,
                title: l10n.sourceError,
                body: '$error',
                action: FilledButton.icon(
                  onPressed: () => ref.invalidate(seriesProvider(key)),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(l10n.retry),
                ),
              ),
            ),
      data: (series) =>
          series.units.isEmpty && stored != null && stored.units.isNotEmpty
          ? body(stored, cached: true, refreshing: data.isLoading)
          : body(series, refreshing: data.isLoading),
    );
  }
}

/// The series page while its details load: the same silhouette as the loaded
/// page (cover, title, primary action, a few chapter rows), so the layout does
/// not jump when the real content arrives.
class _SeriesSkeleton extends StatelessWidget {
  const _SeriesSkeleton();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          BestLayout.gutter,
          BestSpace.sm,
          BestLayout.gutter,
          BestSpace.xl,
        ),
        child: BestPulse(
          child: Column(
            children: [
              BestSkeletonBox(width: 124, height: 186, radius: BestRadius.md),
              SizedBox(height: BestSpace.xl),
              BestSkeletonBox(width: 220, height: 22, radius: 6),
              SizedBox(height: BestSpace.md),
              BestSkeletonBox(width: 140, height: 14, radius: 6),
              SizedBox(height: BestSpace.xl),
              BestSkeletonBox(height: 52, radius: BestRadius.md),
              SizedBox(height: BestSpace.xl),
              RowSkeleton(),
              SizedBox(height: 10),
              RowSkeleton(),
              SizedBox(height: 10),
              RowSkeleton(),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeriesBody extends ConsumerStatefulWidget {
  const _SeriesBody({
    super.key,
    required this.data,
    required this.seriesKey,
    this.refreshing = false,
    this.cached = false,
    this.sourceMissing = false,
  });

  final SeriesData data;
  final SeriesKey seriesKey;
  final bool refreshing;
  final bool cached;
  final bool sourceMissing;

  @override
  ConsumerState<_SeriesBody> createState() => _SeriesBodyState();
}

enum _SeriesAction { refresh, migrate, compare, share, reset, source }

class _SeriesBodyState extends ConsumerState<_SeriesBody> {
  final _search = TextEditingController();
  final _chapterHeader = GlobalKey();
  String _query = '';
  SeriesUnitFilter _filter = SeriesUnitFilter.all;
  UnitSort _sort = UnitSort.oldest;
  bool _compact = false;
  bool _selecting = false;
  bool _bulkBusy = false;
  bool _gapBusy = false;
  String? _rangeStartId;
  String? _rangeEndId;
  SeriesFollowStatus? _follow;
  Map<String, String> _notes = const <String, String>{};
  bool _reminder = false;
  int? _seenCount;

  SeriesExtras get _extras => SeriesExtras(ref.read(preferencesProvider));

  String get _viewPrefsKey =>
      'series_view_v1:${widget.data.media.id}:${widget.seriesKey.sourceId}';

  /// The page's scroll position. The app bar follows it: clear over the
  /// backdrop at the top, filled in as the hero title slides under it.
  late final ScrollController _scroll = ScrollController()
    ..addListener(_onScroll);
  final ValueNotifier<double> _bar = ValueNotifier<double>(0);
  final ValueNotifier<double> _parallax = ValueNotifier<double>(0);
  final GlobalKey _heroTitle = GlobalKey();

  SeriesData get data => widget.data;
  SeriesKey get seriesKey => widget.seriesKey;

  bool _prefsRestored = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_prefsRestored) return;
    _prefsRestored = true;
    _restorePrefs();
  }

  void _restorePrefs() {
    final mediaId = widget.data.media.id;
    _follow = _extras.followStatus(mediaId);
    _notes = _extras.notes(mediaId);
    _reminder = _extras.reminder(mediaId);
    _seenCount = _extras.seenCount(mediaId);
    final raw = ref.read(preferencesProvider)?.getString(_viewPrefsKey);
    if (raw == null || raw.isEmpty) return;
    final parts = raw.split('|');
    if (parts.isNotEmpty) {
      _sort = UnitSort.values.asNameMap()[parts[0]] ?? _sort;
    }
    if (parts.length > 1) {
      _filter = seriesFilterFromName(parts[1]) ?? _filter;
    }
    if (parts.length > 2) _compact = parts[2] == 'compact';
  }

  void _setFollow(SeriesFollowStatus? status) {
    setState(() => _follow = status);
    unawaited(_extras.setFollowStatus(data.media.id, status));
  }

  Future<String?> _editNote(MediaUnit unit) async {
    final l10n = AppLocalizations.of(context);
    final next = await showChapterNoteDialog(
      context,
      chapterTitle: unitTitle(l10n, unit),
      initial: _notes[unit.id] ?? '',
    );
    if (next == null) return null;
    final clean = next.trim();
    if (mounted) {
      setState(() {
        final updated = Map<String, String>.of(_notes);
        if (clean.isEmpty) {
          updated.remove(unit.id);
        } else {
          updated[unit.id] = clean;
        }
        _notes = updated;
      });
    }
    await _extras.setNote(data.media.id, unit.id, clean);
    if (clean.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.seriesNoteSaved)));
    }
    return clean;
  }

  void _toggleReminder(bool enabled, int totalUnits) {
    setState(() {
      _reminder = enabled;
      _seenCount = enabled ? totalUnits : null;
    });
    final extras = _extras;
    unawaited(extras.setReminder(data.media.id, enabled));
    if (enabled) {
      unawaited(extras.setSeenCount(data.media.id, totalUnits));
    }
  }

  void _markSeen(int totalUnits) {
    setState(() => _seenCount = totalUnits);
    unawaited(_extras.setSeenCount(data.media.id, totalUnits));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).seriesNewChaptersSeen),
        ),
      );
  }

  void _refreshAfterReset() {
    ref.invalidate(seriesProvider(seriesKey));
    ref.invalidate(localWorkProvider(data.media.id));
    ref.invalidate(libraryProvider);
    ref.invalidate(allLibraryProvider);
    ref.invalidate(continueProvider);
  }

  Future<void> _resetProgress(List<MediaUnit> targets) async {
    if (_bulkBusy || targets.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final downloads = {
      for (final task
          in ref.read(downloadsProvider).value ?? const <DownloadTask>[])
        task.unitId: task,
    };
    final downloadable = targets
        .where((unit) => downloads.containsKey(unit.id))
        .length;
    final choice = await showSeriesResetPreview(
      context,
      units: targets,
      downloadable: downloadable,
    );
    if (choice == null || !mounted) return;
    final repository = ref.read(repositoryProvider);
    final manager = ref.read(downloadManagerProvider);
    final snapshot = Map<String, UnitProgress>.of(data.progress);
    final selectedIds = {for (final unit in targets) unit.id};
    final hasProgress = selectedIds.any(snapshot.containsKey);
    final hasDownloads = choice.removeDownloads && downloadable > 0;
    if (!hasProgress && !hasDownloads) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.seriesResetNothing)));
      return;
    }
    setState(() => _bulkBusy = true);
    try {
      if (hasProgress) {
        // The repository only resets a whole work, so the untouched chapters
        // are written back from the snapshot right after.
        await repository.resetProgress(data.media.id);
        for (final entry in snapshot.entries) {
          if (selectedIds.contains(entry.key)) continue;
          await repository.saveProgress(entry.value);
        }
      }
      if (hasDownloads) {
        for (final unit in targets) {
          if (!downloads.containsKey(unit.id)) continue;
          try {
            await manager.cancel(unit.id);
          } catch (_) {
            // A failed cleanup must not stop the rest of the reset.
          }
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _bulkBusy = false;
          _selecting = false;
          _rangeStartId = null;
          _rangeEndId = null;
        });
      }
    }
    if (!mounted) return;
    _refreshAfterReset();
    final canUndo = hasProgress && snapshot.isNotEmpty;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.seriesResetDone),
          action: canUndo
              ? SnackBarAction(
                  label: l10n.undo,
                  onPressed: () => _undoReset(snapshot),
                )
              : null,
        ),
      );
  }

  Future<void> _undoReset(Map<String, UnitProgress> snapshot) async {
    final repository = ref.read(repositoryProvider);
    await repository.resetProgress(data.media.id);
    for (final entry in snapshot.entries) {
      await repository.saveProgress(entry.value);
    }
    if (!mounted) return;
    _refreshAfterReset();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).seriesResetRestored),
        ),
      );
  }

  void _persistPrefs() {
    final value =
        '${_sort.name}|${_filter.name}|${_compact ? 'compact' : 'comfortable'}';
    unawaited(ref.read(preferencesProvider)?.setString(_viewPrefsKey, value));
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    _bar.dispose();
    _parallax.dispose();
    super.dispose();
  }

  /// 0 while the hero title is fully visible, 1 once it has slid completely
  /// under the app bar. Measured from the title itself, so it holds for any
  /// font size or title length.
  void _onScroll() {
    if (!mounted) return;
    if (_scroll.hasClients) {
      final offset = (_scroll.offset.clamp(0.0, 220.0) * 0.28).toDouble();
      if ((offset - _parallax.value).abs() > 0.5) {
        _parallax.value = offset;
      }
    }
    final title = _heroTitle.currentContext?.findRenderObject();
    if (title is! RenderBox || !title.attached || !title.hasSize) return;
    final barBottom = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final titleTop = title.localToGlobal(Offset.zero).dy;
    final next = ((barBottom - titleTop) / title.size.height)
        .clamp(0.0, 1.0)
        .toDouble();
    // Only repaint the bar when the change is visible, not on every pixel.
    if ((next - _bar.value).abs() > 0.02 || next == 0 || next == 1) {
      _bar.value = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final media = data.media;
    final units = UnitNavigation.readingOrder(data.units);
    // The body runs behind the status bar and the app bar, so anything that
    // starts at the top of the page leaves this much room for them.
    final barHeight = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final downloads =
        ref.watch(downloadsProvider).value ?? const <DownloadTask>[];
    final tasks = {for (final task in downloads) task.unitId: task};
    final canDownload = media.kind.isReading && !widget.sourceMissing;
    final offlineCount = tasks.values
        .where((task) => task.mediaId == media.id && task.isFinished)
        .length;
    final visible = seriesGroupOrder(
      seriesVisibleUnits(
        units,
        query: _query,
        filter: _filter,
        sort: _sort,
        progress: data.progress,
        downloads: tasks,
      ),
    );
    final grouped = seriesHasExtraGroups(visible);
    final entries = <Object>[];
    if (grouped) {
      SeriesUnitGroup? lastGroup;
      for (final unit in visible) {
        final group = seriesUnitGroupOf(unit);
        if (group != lastGroup) {
          entries.add(group);
          lastGroup = group;
        }
        entries.add(unit);
      }
    } else {
      entries.addAll(visible);
    }
    bool pending(MediaUnit unit) {
      final task = tasks[unit.id];
      return task == null || task.isFailed;
    }

    final pendingDownloads = visible.where(pending).length;
    final bookmarks = ref.watch(readerBookmarksProvider);
    final bookmarked = units
        .where((unit) => bookmarks.containsKey(unit.id))
        .toList(growable: false);
    final pendingBookmarked = bookmarked.where(pending).length;
    final continuation = UnitNavigation.continuation(units, data.progress);
    final next = continuation?.unit;
    final needsSource =
        widget.sourceMissing &&
        next != null &&
        !(tasks[next.id]?.isFinished ?? false);
    final firstUnread = seriesFirstUnread(units, data.progress);
    final continueTarget = continuation?.kind == UnitContinuationKind.resume
        ? continuation!.unit
        : firstUnread;
    final releaseLabel = switch (estimateNextReleaseWindow(units)) {
      SeriesReleaseWindow.today => l10n.seriesReleaseToday,
      SeriesReleaseWindow.tomorrow => l10n.seriesReleaseTomorrow,
      SeriesReleaseWindow.none => null,
    };
    final newChapters = _reminder && _seenCount != null
        ? units.length - _seenCount!
        : 0;
    final hasNewChapters = newChapters > 0;
    final notes = _notes;
    final completed = units
        .where((unit) => data.progress[unit.id]?.completed ?? false)
        .length;
    final percent = units.isEmpty
        ? 0
        : (completed * 100 / units.length).round();
    final gaps = UnitGapRadar.scan(units);
    final gapTotal = gaps.fold<int>(0, (sum, gap) => sum + gap.count);
    final gapSummary = '${l10n.numberingGaps} ($gapTotal) · ${_gapLabel(gaps)}';
    final selectedIds = _selecting ? _selectedIdsIn(visible) : const <String>{};

    final overviewSlivers = <Widget>[
      SliverToBoxAdapter(
        child: _Hero(
          media: media,
          sourceMissing: widget.sourceMissing,
          offlineCount: offlineCount,
          titleKey: _heroTitle,
          releaseLabel: releaseLabel,
          parallax: _parallax,
        ),
      ),
      if (media.genres.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final genre in media.genres.take(6))
                  _GenrePill(label: genre),
              ],
            ),
          ),
        ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: needsSource
                  ? () => context.push(Routes.sources)
                  : next == null
                  ? null
                  : () => openUnit(
                      context,
                      ref,
                      media,
                      next,
                      fromStart:
                          continuation?.kind == UnitContinuationKind.replay,
                    ),
              icon: Icon(
                needsSource
                    ? Icons.extension_outlined
                    : media.kind.isReading
                    ? Icons.menu_book_rounded
                    : Icons.play_arrow_rounded,
                size: 20,
              ),
              label: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    needsSource
                        ? l10n.directoryTitle
                        : _primaryLabel(l10n, media, continuation),
                  ),
                  if (next != null)
                    Text(
                      _primaryDescription(l10n, media, continuation!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onPrimary.withValues(
                          alpha: 0.85,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: _QuickActionRow(
            media: media,
            onLibrary: () => _toggleShelf(media),
            onTrack: () => _setFollow(
              _follow == null
                  ? SeriesFollowStatus.reading
                  : _follow == SeriesFollowStatus.reading
                  ? SeriesFollowStatus.completed
                  : null,
            ),
            onGlossary: () => context.push(Routes.neuralModels),
            onSource: () => context.push(Routes.sources),
          ),
        ),
      ),
      if (gaps.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: _GapBanner(
              summary: gapSummary,
              onTap: units.isEmpty
                  ? null
                  : () => _showUnitPicker(media, units, focusGap: gaps.first),
              onDownload: canDownload
                  ? () => _downloadMissing(context, media, units, gaps)
                  : null,
              downloading: _gapBusy || _bulkBusy,
              downloadLabel: l10n.downloadAll,
              downloadTooltip: l10n.numberingGaps,
            ),
          ),
        ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: _FollowPanel(
            media: media,
            status: _follow,
            reminder: _reminder,
            newChapters: hasNewChapters ? newChapters : 0,
            onStatus: _setFollow,
            onReminder: (enabled) => _toggleReminder(enabled, units.length),
            onMarkSeen: () => _markSeen(units.length),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(BestRadius.pill),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
                width: 0.8,
              ),
            ),
            child: Text(
              [
                '${units.length} ${media.kind.isReading ? l10n.chapters : l10n.episodes}',
                '$offlineCount ${l10n.offlineLabel}',
                '$percent%',
                if (_follow != null) seriesFollowLabel(l10n, _follow!),
              ].join(' • '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                fontFeatures: BestType.tabularFigures,
              ),
            ),
          ),
        ),
      ),
      if (media.synopsis != null && media.synopsis!.trim().isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(title: l10n.aboutWork),
                _Synopsis(text: media.synopsis!),
              ],
            ),
          ),
        ),
    ];
    final chapterSlivers = <Widget>[
      if (widget.refreshing)
        const SliverToBoxAdapter(child: LinearProgressIndicator(minHeight: 2)),
      if (widget.cached && !widget.refreshing)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(BestLayout.gutter),
            child: _CachedChapterNotice(
              missingSource: widget.sourceMissing,
              hasDownloads: offlineCount > 0,
              onRetry: () => ref.invalidate(seriesProvider(seriesKey)),
              onSources: () => context.push(Routes.sources),
              onDownloads: () =>
                  _setFilter(SeriesUnitFilter.downloaded, reveal: true),
            ),
          ),
        ),
      SliverToBoxAdapter(
        child: Padding(
          key: _chapterHeader,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: SectionHeader(
            title: media.kind.isReading ? l10n.chapters : l10n.episodes,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _query.trim().isNotEmpty || _filter != SeriesUnitFilter.all
                      ? l10n.seriesVisibleCount(visible.length, units.length)
                      : media.kind.isReading
                      ? l10n.chapterCount(units.length)
                      : l10n.episodeCount(units.length),
                  textDirection:
                      _query.trim().isNotEmpty ||
                          _filter != SeriesUnitFilter.all
                      ? TextDirection.ltr
                      : null,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (_bulkBusy)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                if (units.length >= 10)
                  IconButton(
                    key: const ValueKey('series-quick-jump'),
                    tooltip:
                        Localizations.localeOf(context).languageCode == 'ar'
                        ? 'انتقال سريع للفصل'
                        : 'Jump to chapter',
                    icon: const Icon(Icons.pin_outlined, size: 19),
                    onPressed: () => _showQuickJumpDialog(media, units),
                  ),
                if (canDownload &&
                    (pendingDownloads > 0 || pendingBookmarked > 0)) ...[
                  const SizedBox(width: 2),
                  PopupMenuButton<bool>(
                    tooltip: l10n.downloadAll,
                    enabled: !_bulkBusy,
                    icon: const Icon(
                      Icons.download_for_offline_outlined,
                      size: 20,
                    ),
                    onSelected: (bookmarkedOnly) => _downloadAll(
                      context,
                      media,
                      bookmarkedOnly ? bookmarked : visible,
                      tasks,
                      bookmarkedOnly: bookmarkedOnly,
                    ),
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: false,
                        enabled: pendingDownloads > 0,
                        child: Text(
                          _query.trim().isNotEmpty ||
                                  _filter != SeriesUnitFilter.all
                              ? l10n.seriesDownloadShown
                              : l10n.downloadAll,
                        ),
                      ),
                      PopupMenuItem(
                        value: true,
                        enabled: pendingBookmarked > 0,
                        child: Text(l10n.downloadBookmarked),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      PinnedHeaderSliver(
        child: Material(
          color: theme.colorScheme.surface,
          child: _chapterTools(
            context,
            media,
            units,
            visible,
            tasks,
            canDownload,
            selectedIds,
          ),
        ),
      ),
      if (units.isEmpty && widget.refreshing)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(BestLayout.gutter),
            child: Text(l10n.seriesUpdating),
          ),
        )
      else if (units.isEmpty)
        SliverToBoxAdapter(
          child: EmptyState(
            icon: Icons.inbox_outlined,
            title: l10n.noUnits,
            body: l10n.nothingHereBody,
          ),
        )
      else if (visible.isEmpty)
        SliverToBoxAdapter(
          child: EmptyState(
            icon: Icons.filter_alt_off_outlined,
            title: l10n.seriesNoMatch,
            body: l10n.seriesNoMatchBody,
            action: TextButton(
              onPressed: _clearFilters,
              child: Text(l10n.seriesClearFilters),
            ),
          ),
        )
      else
        () {
          final nonNullDates = units
              .map((u) => u.publishedAt)
              .where((ms) => ms > 0)
              .map((ms) {
                final d = DateTime.fromMillisecondsSinceEpoch(ms);
                return '${d.year}-${d.month}-${d.day}';
              })
              .toSet();
          final allDatesIdentical =
              units.length > 1 && nonNullDates.length == 1;
          return SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              final entry = entries[index];
              if (entry is SeriesUnitGroup) {
                return _UnitGroupHeader(
                  key: ValueKey('series-group-${entry.name}'),
                  label: seriesUnitGroupLabel(l10n, entry),
                );
              }
              final unit = entry as MediaUnit;
              final task = tasks[unit.id];
              final unitProgress = data.progress[unit.id];
              final isCompleted = unitProgress?.completed ?? false;
              final tile = _UnitTile(
                key: ValueKey('series-unit-${unit.id}'),
                unit: unit,
                progress: unitProgress,
                download: task,
                canDownload: canDownload,
                compact: _compact,
                selected: selectedIds.contains(unit.id),
                note: notes[unit.id],
                hideDate: allDatesIdentical,
                onTap: _selecting
                    ? () => _pickRange(unit)
                    : () => openUnit(context, ref, media, unit),
                onLongPress: () {
                  if (!_selecting) {
                    setState(() => _selecting = true);
                  }
                  _pickRange(unit);
                },
                onDownload: () => _download(context, ref, media, unit),
                onPause: task == null
                    ? null
                    : () =>
                          ref.read(downloadManagerProvider).pause(task.unitId),
                onResume: task == null
                    ? null
                    : () =>
                          ref.read(downloadManagerProvider).resume(task.unitId),
              );
              if (_selecting) {
                return tile;
              }
              return Dismissible(
                key: ValueKey('series-unit-swipe-${unit.id}'),
                direction: canDownload
                    ? DismissDirection.horizontal
                    : DismissDirection.startToEnd,
                confirmDismiss: (DismissDirection direction) async {
                  BestHaptics.action();
                  if (direction == DismissDirection.startToEnd) {
                    await _toggleUnitRead(unit, !isCompleted);
                  } else if (canDownload) {
                    _download(context, ref, media, unit);
                  }
                  return false;
                },
                background: Container(
                  alignment: AlignmentDirectional.centerStart,
                  margin: EdgeInsets.fromLTRB(20, 0, 20, _compact ? 4 : 8),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    color: BestColors.jade.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(BestRadius.md),
                  ),
                  child: Icon(
                    isCompleted
                        ? Icons.radio_button_unchecked_rounded
                        : Icons.check_circle_rounded,
                    color: BestColors.jade,
                    size: 20,
                  ),
                ),
                secondaryBackground: Container(
                  alignment: AlignmentDirectional.centerEnd,
                  margin: EdgeInsets.fromLTRB(20, 0, 20, _compact ? 4 : 8),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(BestRadius.md),
                  ),
                  child: Icon(
                    Icons.download_rounded,
                    color: theme.colorScheme.primary,
                    size: 20,
                  ),
                ),
                child: tile,
              );
            }, childCount: entries.length),
          );
        }(),
      SliverToBoxAdapter(
        child: SizedBox(
          height: continueTarget != null && !needsSource ? 120 : 32,
        ),
      ),
    ];
    return Scaffold(
      extendBodyBehindAppBar: true,
      floatingActionButton: continueTarget != null && !needsSource
          ? ValueListenableBuilder<double>(
              valueListenable: _bar,
              builder: (context, progress, child) {
                final visible = progress >= 0.95;
                return IgnorePointer(
                  ignoring: !visible,
                  child: AnimatedOpacity(
                    duration: BestMotionPolicy.of(context, BestMotion.fast),
                    opacity: visible ? 1 : 0,
                    child: AnimatedSlide(
                      duration: BestMotionPolicy.of(context, BestMotion.fast),
                      offset: visible ? Offset.zero : const Offset(0, 0.35),
                      child: child,
                    ),
                  ),
                );
              },
              child: FloatingActionButton(
                key: const ValueKey('series-continue-fab'),
                tooltip: l10n.seriesContinueFab,
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: theme.colorScheme.onPrimary,
                elevation: 4,
                highlightElevation: 6,
                onPressed: () => openUnit(context, ref, media, continueTarget),
                child: Icon(
                  media.kind.isReading
                      ? Icons.auto_stories_rounded
                      : Icons.play_arrow_rounded,
                  size: 22,
                ),
              ),
            )
          : null,
      appBar: _SeriesAppBar(
        progress: _bar,
        title: Text(
          media.displayTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: autoTextDirection(
            media.displayTitle,
            Directionality.of(context),
          ),
        ),
        actions: [
          _GlassCircle(
            tooltip: media.favorite ? l10n.unfavorite : l10n.favorite,
            icon: media.favorite
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            active: media.favorite,
            onTap: () async {
              final repository = ref.read(repositoryProvider);
              if (!media.favorite && !media.inLibrary) {
                await repository.setInLibrary(media.id, true);
              }
              await repository.setFavorite(media.id, !media.favorite);
            },
          ),
          const SizedBox(width: BestSpace.xs),
          _GlassCircle(
            tooltip: media.inLibrary
                ? l10n.removeFromLibrary
                : l10n.addToLibrary,
            icon: media.inLibrary
                ? Icons.library_add_check_rounded
                : Icons.library_add_outlined,
            active: media.inLibrary,
            onTap: () => _toggleShelf(media),
          ),
          PopupMenuButton<_SeriesAction>(
            padding: EdgeInsets.zero,
            child: const _BarBubble(icon: Icons.more_vert_rounded),
            onSelected: (action) {
              switch (action) {
                case _SeriesAction.refresh:
                  ref.invalidate(seriesProvider(seriesKey));
                case _SeriesAction.migrate:
                  context.push(Routes.migrateOf(media));
                case _SeriesAction.compare:
                  showSeriesCompareSheet(
                    context,
                    media: media,
                    currentUnits: units,
                    progress: data.progress,
                  );
                case _SeriesAction.share:
                  showSeriesShareSheet(context, media: media, units: units);
                case _SeriesAction.reset:
                  _resetProgress([
                    for (final unit in units)
                      if (data.progress.containsKey(unit.id) ||
                          tasks.containsKey(unit.id))
                        unit,
                  ]);
                case _SeriesAction.source:
                  context.push(
                    widget.sourceMissing
                        ? Routes.sources
                        : Routes.browseSource(media.ref.sourceId),
                  );
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: _SeriesAction.refresh,
                child: Text(l10n.seriesRefresh),
              ),
              PopupMenuItem(
                value: _SeriesAction.migrate,
                child: Text(l10n.migrateTitle),
              ),
              PopupMenuItem(
                value: _SeriesAction.compare,
                child: Text(l10n.seriesCompareSources),
              ),
              PopupMenuItem(
                value: _SeriesAction.share,
                child: Text(l10n.seriesShareTitle),
              ),
              PopupMenuItem(
                value: _SeriesAction.reset,
                child: Text(l10n.seriesResetAction),
              ),
              PopupMenuItem(
                value: _SeriesAction.source,
                child: Text(l10n.sourceLabel),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: LayoutBuilder(
              builder: (context, constraints) {
                Widget chapterList(
                  List<Widget> slivers,
                  String key, {
                  ScrollController? controller,
                }) => RefreshIndicator(
                  onRefresh: _refresh,
                  child: CustomScrollView(
                    key: PageStorageKey(key),
                    controller: controller,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: slivers,
                  ),
                );
                if (constraints.maxWidth < 600) {
                  return chapterList(
                    [...overviewSlivers, ...chapterSlivers],
                    'series-phone',
                    controller: _scroll,
                  );
                }
                final sideWidth = constraints.maxWidth >= 840 ? 340.0 : 280.0;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: sideWidth,
                      child: CustomScrollView(
                        key: const PageStorageKey('series-overview'),
                        controller: _scroll,
                        slivers: overviewSlivers,
                      ),
                    ),
                    VerticalDivider(
                      width: 1,
                      color: theme.colorScheme.outlineVariant,
                    ),
                    Expanded(
                      child: chapterList([
                        SliverToBoxAdapter(child: SizedBox(height: barHeight)),
                        ...chapterSlivers,
                      ], 'series-chapters'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _toggleUnitRead(MediaUnit unit, bool markRead) async {
    final repository = ref.read(repositoryProvider);
    final total = unit.pageCount;
    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      await repository.saveProgress(
        UnitProgress(
          unitId: unit.id,
          position: markRead && total > 0 ? total - 1 : 0,
          total: total,
          completed: markRead,
          started: markRead,
          updatedAt: now,
        ),
      );
      if (!mounted) return;
      ref.invalidate(seriesProvider(seriesKey));
      ref.invalidate(localWorkProvider(data.media.id));
    } catch (_) {
      // Keep the swipe gesture resilient.
    }
  }

  Future<void> _showQuickJumpDialog(Media media, List<MediaUnit> units) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final controller = TextEditingController();
    final number = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'انتقال سريع للفصل' : 'Jump to chapter #'),
        content: TextField(
          key: const ValueKey('series-quick-jump-input'),
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText: isAr ? 'مثال: 120' : 'e.g. 120',
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (raw) =>
              Navigator.of(dialogContext).pop(double.tryParse(raw.trim())),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext)
                    .pop(double.tryParse(controller.text.trim())),
            child: Text(isAr ? 'انتقال' : 'Jump'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (number == null || !mounted) return;
    MediaUnit? target;
    for (final unit in units) {
      if ((unit.number - number).abs() < 0.01) {
        target = unit;
        break;
      }
    }
    target ??= units.reduce(
      (a, b) => (a.number - number).abs() <= (b.number - number).abs() ? a : b,
    );
    BestHaptics.confirm();
    openUnit(context, ref, media, target);
  }

  Future<void> _refresh() async {
    ref.invalidate(seriesProvider(seriesKey));
    try {
      await ref.read(seriesProvider(seriesKey).future);
    } catch (_) {
      // The saved list stays visible; the cache notice offers recovery.
    }
  }

  void _setFilter(SeriesUnitFilter filter, {bool reveal = false}) {
    setState(() {
      _filter = filter;
      _rangeStartId = null;
      _rangeEndId = null;
    });
    _persistPrefs();
    if (reveal) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _chapterHeader.currentContext;
        if (mounted && target != null) {
          Scrollable.ensureVisible(
            target,
            duration: BestMotion.normal,
            curve: BestMotion.curve,
          );
        }
      });
    }
  }

  void _clearFilters() {
    _search.clear();
    setState(() {
      _query = '';
      _filter = SeriesUnitFilter.all;
      _rangeStartId = null;
      _rangeEndId = null;
    });
    _persistPrefs();
  }

  Set<String> _selectedIdsIn(List<MediaUnit> visible) {
    final start = _rangeStartId;
    if (!_selecting || start == null) return const <String>{};
    final first = visible.indexWhere((unit) => unit.id == start);
    if (first < 0) return const <String>{};
    final end = _rangeEndId;
    final second = end == null
        ? first
        : visible.indexWhere((unit) => unit.id == end);
    if (second < 0) return {start};
    final from = math.min(first, second);
    final to = math.max(first, second);
    return {for (var i = from; i <= to; i++) visible[i].id};
  }

  void _pickRange(MediaUnit unit) {
    setState(() {
      if (_rangeStartId == null || _rangeEndId != null) {
        _rangeStartId = unit.id;
        _rangeEndId = null;
      } else {
        _rangeEndId = unit.id;
      }
    });
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _rangeStartId = null;
      _rangeEndId = null;
    });
  }

  Future<void> _markSelected(
    BuildContext context,
    List<MediaUnit> targets,
  ) async {
    if (_bulkBusy || targets.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final repository = ref.read(repositoryProvider);
    final now = DateTime.now().millisecondsSinceEpoch;
    setState(() => _bulkBusy = true);
    try {
      for (final unit in targets) {
        final total = unit.pageCount;
        try {
          await repository.saveProgress(
            UnitProgress(
              unitId: unit.id,
              position: total > 0 ? total - 1 : 0,
              total: total,
              completed: true,
              started: true,
              updatedAt: now,
            ),
          );
        } catch (_) {
          // One failed row must not stop the rest of the selection.
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _bulkBusy = false;
          _selecting = false;
          _rangeStartId = null;
          _rangeEndId = null;
        });
      }
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.updatesMarkedRead)));
  }

  String _primaryLabel(
    AppLocalizations l10n,
    Media media,
    UnitContinuation? next,
  ) {
    final reading = media.kind.isReading;
    return switch (next?.kind) {
      UnitContinuationKind.resume =>
        reading ? l10n.continueReading : l10n.continueWatching,
      UnitContinuationKind.next =>
        reading ? l10n.readerNextChapter : l10n.seriesNextEpisode,
      UnitContinuationKind.catchUp =>
        reading ? l10n.seriesReadRemaining : l10n.seriesWatchRemaining,
      UnitContinuationKind.replay =>
        reading ? l10n.seriesReadAgain : l10n.seriesWatchAgain,
      _ => reading ? l10n.startReading : l10n.startWatching,
    };
  }

  String _primaryDescription(
    AppLocalizations l10n,
    Media media,
    UnitContinuation next,
  ) {
    if (next.kind == UnitContinuationKind.resume && next.progress != null) {
      return '${unitTitle(l10n, next.unit)} · ${continueProgressLabel(l10n, ContinueEntry(media: media, unit: next.unit, progress: next.progress!))}';
    }
    return unitTitle(l10n, next.unit);
  }

  Widget _chapterTools(
    BuildContext context,
    Media media,
    List<MediaUnit> units,
    List<MediaUnit> visible,
    Map<String, DownloadTask> tasks,
    bool canDownload,
    Set<String> selectedIds,
  ) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final numbered = UnitNavigation.hasChronologicalOrder(units);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Column(
        children: [
          SizedBox(
            height: 40,
            child: TextField(
              key: const ValueKey('series-unit-search'),
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: (value) => setState(() {
                _query = value;
                _rangeStartId = null;
                _rangeEndId = null;
              }),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                hintText: media.kind.isReading
                    ? l10n.seriesChapterSearch
                    : l10n.seriesEpisodeSearch,
                prefixIcon: const Icon(Icons.search_rounded, size: 19),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        padding: EdgeInsets.zero,
                        onPressed: () {
                          _search.clear();
                          setState(() {
                            _query = '';
                            _rangeStartId = null;
                            _rangeEndId = null;
                          });
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Spacer(),
              IconButton(
                key: const ValueKey('series-chapter-picker'),
                tooltip: media.kind.isReading ? l10n.chapters : l10n.episodes,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                onPressed: units.isEmpty
                    ? null
                    : () => _showUnitPicker(media, units),
                icon: const Icon(Icons.format_list_numbered_rounded, size: 19),
              ),
              PopupMenuButton<UnitSort>(
                tooltip: l10n.seriesSort,
                initialValue: _sort,
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.sort_rounded, size: 19),
                onSelected: (sort) {
                  setState(() {
                    _sort = sort;
                    _rangeStartId = null;
                    _rangeEndId = null;
                  });
                  _persistPrefs();
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: UnitSort.oldest,
                    child: Text(
                      numbered ? l10n.readerSortOldest : l10n.seriesSourceOrder,
                    ),
                  ),
                  PopupMenuItem(
                    value: UnitSort.newest,
                    child: Text(
                      numbered
                          ? l10n.readerSortNewest
                          : l10n.seriesReverseOrder,
                    ),
                  ),
                ],
              ),
              IconButton(
                key: const ValueKey('series-density-toggle'),
                tooltip: l10n.libraryView,
                isSelected: _compact,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                onPressed: () {
                  setState(() => _compact = !_compact);
                  _persistPrefs();
                },
                icon: const Icon(Icons.density_medium, size: 19),
                selectedIcon: const Icon(Icons.density_small, size: 19),
              ),
              IconButton(
                key: const ValueKey('series-range-toggle'),
                tooltip: l10n.bulkSelectAll,
                isSelected: _selecting,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                onPressed: units.isEmpty || _bulkBusy
                    ? null
                    : () {
                        if (_selecting) {
                          _exitSelection();
                        } else {
                          setState(() {
                            _selecting = true;
                            _rangeStartId = null;
                            _rangeEndId = null;
                          });
                        }
                      },
                icon: const Icon(Icons.library_add_check_outlined, size: 19),
                selectedIcon: const Icon(
                  Icons.library_add_check_rounded,
                  size: 19,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final filter in SeriesUnitFilter.values)
                  if (filter != SeriesUnitFilter.downloaded ||
                      media.kind.isReading)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        key: ValueKey('series-filter-${filter.name}'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        label: Text(switch (filter) {
                          SeriesUnitFilter.all => l10n.seriesAllUnits,
                          SeriesUnitFilter.unread => l10n.seriesUnreadUnits,
                          SeriesUnitFilter.read => l10n.seriesFilterRead,
                          SeriesUnitFilter.inProgress =>
                            l10n.seriesStartedUnits,
                          SeriesUnitFilter.downloaded =>
                            l10n.seriesDownloadedUnits,
                          SeriesUnitFilter.missing => l10n.seriesFilterMissing,
                        }),
                        selected: _filter == filter,
                        onSelected: (selected) => _setFilter(
                          selected ? filter : SeriesUnitFilter.all,
                        ),
                      ),
                    ),
              ],
            ),
          ),
          if (_selecting) ...[
            const SizedBox(height: BestSpace.xs),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.historySelectedCount(selectedIds.length),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('series-range-cancel'),
                  tooltip: l10n.cancel,
                  visualDensity: VisualDensity.compact,
                  onPressed: _bulkBusy ? null : _exitSelection,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.xs,
              children: [
                TextButton.icon(
                  key: const ValueKey('series-range-mark-read'),
                  onPressed: _bulkBusy || selectedIds.isEmpty
                      ? null
                      : () => _markSelected(
                          context,
                          visible
                              .where((unit) => selectedIds.contains(unit.id))
                              .toList(growable: false),
                        ),
                  icon: _bulkBusy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.done_all_rounded, size: 18),
                  label: Text(l10n.updatesMarkAllRead),
                ),
                TextButton.icon(
                  key: const ValueKey('series-range-reset'),
                  onPressed: _bulkBusy || selectedIds.isEmpty
                      ? null
                      : () => _resetProgress(
                          visible
                              .where((unit) => selectedIds.contains(unit.id))
                              .toList(growable: false),
                        ),
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: Text(l10n.seriesResetConfirm),
                ),
                if (canDownload)
                  FilledButton.tonalIcon(
                    key: const ValueKey('series-range-download'),
                    onPressed: _bulkBusy || selectedIds.isEmpty
                        ? null
                        : () => _downloadSelected(
                            context,
                            media,
                            selectedIds,
                            visible,
                            tasks,
                          ),
                    icon: const Icon(
                      Icons.download_for_offline_outlined,
                      size: 18,
                    ),
                    label: Text(l10n.downloadAll),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Condenses the missing runs to one readable line, e.g. `3 · 7–8 +2`.
  String _gapLabel(List<UnitGap> gaps) {
    final shown = gaps
        .take(4)
        .map((gap) {
          return gap.from == gap.to ? '${gap.from}' : '${gap.from}–${gap.to}';
        })
        .join(' · ');
    final hidden = gaps.length - 4;
    return hidden > 0 ? '$shown +$hidden' : shown;
  }

  void _showUnitPicker(
    Media media,
    List<MediaUnit> units, {
    UnitGap? focusGap,
  }) {
    FocusScope.of(context).unfocus();
    final continuation = UnitNavigation.continuation(units, data.progress);
    var initialId = continuation?.unit.id;
    final gap = focusGap;
    if (gap != null) {
      MediaUnit? target;
      for (final unit in units) {
        if (unit.number == gap.before) {
          target = unit;
          break;
        }
      }
      if (target == null) {
        for (final unit in units) {
          if (unit.number == gap.after) {
            target = unit;
            break;
          }
        }
      }
      if (target != null) initialId = target.id;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(BestRadius.sheet),
        ),
      ),
      builder: (sheetContext) => ChapterListSheet(
        units: units,
        workTitle: media.displayTitle,
        initialUnitId: initialId,
        currentUnitId: continuation?.kind == UnitContinuationKind.resume
            ? continuation!.unit.id
            : '',
        notes: _notes,
        onEditNote: _editNote,
        onSelected: (unit) {
          Navigator.of(sheetContext).pop();
          openUnit(context, ref, media, unit);
        },
      ),
    );
  }

  Future<void> _toggleShelf(Media media) async {
    if (media.inLibrary) {
      final l10n = AppLocalizations.of(context);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.removeFromLibrary),
          content: Text(l10n.seriesRemoveBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.removeFromLibrary),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    if (media.inLibrary) {
      await ref.read(repositoryProvider).setInLibrary(media.id, false);
    } else {
      await addMediaToLibrary(context, ref, media);
    }
  }

  Future<void> _downloadAll(
    BuildContext context,
    Media media,
    List<MediaUnit> units,
    Map<String, DownloadTask> tasks, {
    bool bookmarkedOnly = false,
  }) async {
    if (_bulkBusy) return;
    final l10n = AppLocalizations.of(context);
    final pending = units
        .where((unit) {
          final task = tasks[unit.id];
          return task == null || task.isFailed;
        })
        .toList(growable: false);
    if (pending.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          bookmarkedOnly ? l10n.downloadBookmarked : l10n.downloadAllTitle,
        ),
        content: Text(l10n.downloadAllBody(pending.length)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.downloadAll),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await _enqueueUnits(context, media, pending);
  }

  Future<void> _downloadSelected(
    BuildContext context,
    Media media,
    Set<String> selectedIds,
    List<MediaUnit> visible,
    Map<String, DownloadTask> tasks,
  ) async {
    final pending = visible
        .where((unit) => selectedIds.contains(unit.id))
        .where((unit) {
          final task = tasks[unit.id];
          return task == null || task.isFailed;
        })
        .toList(growable: false);
    if (pending.isEmpty) return;
    await _enqueueUnits(context, media, pending, exitSelection: true);
  }

  Future<void> _enqueueUnits(
    BuildContext context,
    Media media,
    List<MediaUnit> pending, {
    bool exitSelection = false,
  }) async {
    if (_bulkBusy || pending.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final manager = ref.read(downloadManagerProvider);
    final repository = ref.read(repositoryProvider);
    var queued = 0;
    var failed = 0;
    setState(() => _bulkBusy = true);
    try {
      for (final unit in pending) {
        try {
          final current = await repository.downloadFor(unit.id);
          if (current != null &&
              (current.isFinished || current.isActive || current.isPaused)) {
            continue;
          }
          final task = await manager.enqueue(media, unit);
          if (task.isActive) queued++;
        } catch (_) {
          failed++;
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _bulkBusy = false;
          if (exitSelection) {
            _selecting = false;
            _rangeStartId = null;
            _rangeEndId = null;
          }
        });
      }
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${l10n.downloadAllQueued(queued)}'
          '${failed == 0 ? '' : '\n${l10n.seriesQueueFailed(failed)}'}',
        ),
      ),
    );
  }

  Future<void> _downloadMissing(
    BuildContext context,
    Media media,
    List<MediaUnit> loaded,
    List<UnitGap> gaps,
  ) async {
    if (_gapBusy || _bulkBusy) return;
    final l10n = AppLocalizations.of(context);
    final repository = ref.read(repositoryProvider);
    final manager = ref.read(downloadManagerProvider);
    final tasks = {
      for (final task
          in ref.read(downloadsProvider).value ?? const <DownloadTask>[])
        task.unitId: task,
    };
    setState(() => _gapBusy = true);
    var queued = 0;
    var failed = 0;
    var candidates = 0;
    try {
      final byNumber = <double, MediaUnit>{};
      try {
        for (final unit in await repository.unitsFor(media.id)) {
          if (unit.number.isFinite) byNumber[unit.number] = unit;
        }
      } catch (_) {
        // Fall back to the units already loaded on screen.
      }
      for (final unit in loaded) {
        if (unit.number.isFinite) {
          byNumber.putIfAbsent(unit.number, () => unit);
        }
      }
      for (final gap in gaps) {
        for (var number = gap.from; number <= gap.to; number++) {
          final unit = byNumber[number.toDouble()];
          if (unit == null) continue;
          final task = tasks[unit.id];
          if (task != null && !task.isFailed) continue;
          candidates++;
          try {
            final current = await repository.downloadFor(unit.id);
            if (current != null &&
                (current.isFinished || current.isActive || current.isPaused)) {
              continue;
            }
            final queuedTask = await manager.enqueue(media, unit);
            if (queuedTask.isActive) queued++;
          } catch (_) {
            failed++;
          }
        }
      }
    } finally {
      if (mounted) setState(() => _gapBusy = false);
    }
    if (!context.mounted) return;
    if (candidates == 0) {
      // The missing numbers are not in any locally known chapter list, so the
      // source catalogue is the place to look for them.
      context.push(Routes.browseSource(media.ref.sourceId));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${l10n.downloadAllQueued(queued)}'
          '${failed == 0 ? '' : '\n${l10n.seriesQueueFailed(failed)}'}',
        ),
      ),
    );
  }

  Future<void> _download(
    BuildContext context,
    WidgetRef ref,
    Media media,
    MediaUnit unit,
  ) async {
    try {
      await ref.read(downloadManagerProvider).enqueue(media, unit);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).readerDownloadFailed),
          ),
        );
      }
      return;
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).downloadStarted)),
    );
  }
}

class _CachedChapterNotice extends StatelessWidget {
  const _CachedChapterNotice({
    required this.missingSource,
    required this.hasDownloads,
    required this.onRetry,
    required this.onSources,
    required this.onDownloads,
  });

  final bool missingSource;
  final bool hasDownloads;
  final VoidCallback onRetry;
  final VoidCallback onSources;
  final VoidCallback onDownloads;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Container(
      key: const ValueKey('series-cache-notice'),
      padding: const EdgeInsets.all(BestSpace.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(BestRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            missingSource
                ? l10n.sourceNotInstalledTitle
                : l10n.seriesSavedTitle,
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: BestSpace.sm),
          Text(
            missingSource ? l10n.sourceNotInstalledBody : l10n.seriesCachedBody,
            style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
          ),
          const SizedBox(height: BestSpace.sm),
          Wrap(
            spacing: BestSpace.sm,
            children: [
              TextButton.icon(
                onPressed: missingSource ? onSources : onRetry,
                icon: Icon(
                  missingSource
                      ? Icons.extension_outlined
                      : Icons.refresh_rounded,
                  size: 18,
                ),
                label: Text(missingSource ? l10n.directoryTitle : l10n.retry),
              ),
              if (hasDownloads)
                TextButton.icon(
                  onPressed: onDownloads,
                  icon: const Icon(Icons.offline_pin_outlined, size: 18),
                  label: Text(l10n.seriesShowDownloaded),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The work's front page: artwork, cover, title and the facts a reader checks
/// before starting. Left-aligned and layered, never a centred poster on an
/// empty background — a missing cover degrades to a themed gradient instead of
/// a broken-looking blur.
class _QuickActionRow extends StatelessWidget {
  const _QuickActionRow({
    required this.media,
    required this.onLibrary,
    required this.onTrack,
    required this.onGlossary,
    required this.onSource,
  });

  final Media media;
  final VoidCallback onLibrary;
  final VoidCallback onTrack;
  final VoidCallback onGlossary;
  final VoidCallback onSource;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final inLibrary = media.inLibrary;

    return Row(
      children: [
        Expanded(
          child: BestFavoritePulse(
            active: inLibrary,
            child: _QuickActionItem(
              icon: inLibrary
                  ? Icons.library_add_check_rounded
                  : Icons.library_add_outlined,
              label: isAr ? 'المكتبة' : 'Library',
              active: inLibrary,
              onTap: () {
                BestHaptics.favorite();
                onLibrary();
              },
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _QuickActionItem(
            icon: Icons.track_changes_rounded,
            label: isAr ? 'تتبع' : 'Track',
            onTap: () {
              BestHaptics.tab();
              onTrack();
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _QuickActionItem(
            icon: Icons.translate_rounded,
            label: isAr ? 'المسرد' : 'Glossary',
            onTap: () {
              BestHaptics.tab();
              onGlossary();
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _QuickActionItem(
            icon: Icons.public_rounded,
            label: isAr ? 'المصدر' : 'Source',
            onTap: () {
              BestHaptics.tab();
              onSource();
            },
          ),
        ),
      ],
    );
  }
}

class _QuickActionItem extends StatelessWidget {
  const _QuickActionItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = active
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    return Material(
      color: active
          ? theme.colorScheme.primary.withValues(alpha: 0.14)
          : theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(BestRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(BestRadius.md),
            border: Border.all(
              color: active
                  ? theme.colorScheme.primary.withValues(alpha: 0.45)
                  : theme.colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: color),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Hero extends ConsumerWidget {
  const _Hero({
    required this.media,
    required this.sourceMissing,
    required this.offlineCount,
    this.titleKey,
    this.releaseLabel,
    this.parallax,
  });

  final Media media;
  final bool sourceMissing;
  final int offlineCount;

  /// "New chapter today/tomorrow" when the schedule metadata supports it.
  final String? releaseLabel;

  /// Lets the page measure where the title sits as it scrolls.
  final Key? titleKey;

  /// Optional scroll-driven parallax offset for the hero backdrop.
  final ValueListenable<double>? parallax;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final source = ref.watch(sourceRegistryProvider).byId(media.ref.sourceId);
    final sourceName =
        source?.name ??
        (sourceMissing ? l10n.sourceNotInstalledTitle : media.ref.sourceId);
    final gradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Colors.transparent,
        theme.colorScheme.surface.withValues(alpha: 0.28),
        theme.colorScheme.surface.withValues(alpha: 0.82),
        theme.colorScheme.surface,
      ],
      stops: const [0.0, 0.45, 0.8, 1.0],
    );

    final top = MediaQuery.paddingOf(context).top + 56;
    return Stack(
      children: [
        Positioned.fill(
          child: media.coverUrl != null
              // Clipped to the hero, so the blur never spills past its edge.
              ? ClipRect(
                  child: parallax == null
                      ? BestBackdrop(
                          title: media.displayTitle,
                          url: media.coverUrl,
                          blur: 24,
                          opacity: 0.45,
                        )
                      : ValueListenableBuilder<double>(
                          valueListenable: parallax!,
                          builder: (context, offset, _) => BestBackdrop(
                            title: media.displayTitle,
                            url: media.coverUrl,
                            blur: 24,
                            opacity: 0.45,
                            parallaxOffset: offset,
                          ),
                        ),
                )
              : DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.topStart,
                      end: AlignmentDirectional.bottomEnd,
                      colors: [
                        theme.colorScheme.primary.withValues(alpha: 0.28),
                        theme.colorScheme.secondary.withValues(alpha: 0.14),
                        theme.colorScheme.surface,
                      ],
                    ),
                  ),
                ),
        ),
        Positioned.fill(
          child: DecoratedBox(decoration: BoxDecoration(gradient: gradient)),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, top + 8, 20, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                width: 108,
                height: 162,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(BestRadius.md),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.42),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(BestRadius.md),
                  child: BestCover(
                    title: media.displayTitle,
                    url: media.coverUrl,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      media.displayTitle,
                      key: titleKey,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      textDirection: autoTextDirection(
                        media.displayTitle,
                        Directionality.of(context),
                      ),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        height: 1.12,
                        letterSpacing: 0,
                        shadows: const [
                          Shadow(color: Colors.black54, blurRadius: 12),
                        ],
                      ),
                    ),
                    if (media.nativeTitle != null &&
                        media.nativeTitle!.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        media.nativeTitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white70,
                          shadows: const [
                            Shadow(color: Colors.black54, blurRadius: 8),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _HeroTag(
                          text: sourceName,
                          icon: Icons.extension_outlined,
                        ),
                        _HeroTag(text: kindLabel(l10n, media.kind)),
                        if (media.year != null) _HeroTag(text: '${media.year}'),
                        if (media.status != MediaStatus.unknown)
                          _HeroTag(text: statusLabel(l10n, media.status)),
                        if (media.rating != null)
                          _HeroTag(text: media.rating!.toStringAsFixed(1)),
                        if (releaseLabel != null)
                          _HeroTag(
                            text: releaseLabel!,
                            icon: Icons.schedule_rounded,
                          ),
                        if (offlineCount > 0)
                          _HeroTag(
                            text: l10n.offlineCount(offlineCount),
                            accent: true,
                          ),
                      ],
                    ),
                    if (media.author != null &&
                        media.author!.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        media.author!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white70,
                          shadows: const [
                            Shadow(color: Colors.black54, blurRadius: 8),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeroTag extends StatelessWidget {
  const _HeroTag({required this.text, this.accent = false, this.icon});

  final String text;

  /// Reserved for a real state (offline copies). Everything else stays neutral.
  final bool accent;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = accent ? scheme.onSecondary : Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: accent
            ? scheme.secondary.withValues(alpha: 0.94)
            : Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(BestRadius.pill),
        border: accent
            ? null
            : Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: foreground, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _GenrePill extends StatelessWidget {
  const _GenrePill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BestRadius.pill),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _GlassCircle extends StatelessWidget {
  const _GlassCircle({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        fixedSize: const Size(40, 40),
        shape: const CircleBorder(),
        backgroundColor: active
            ? BestColors.jade
            : Colors.black.withValues(alpha: 0.38),
        foregroundColor: active ? BestColors.ink : Colors.white,
        side: active
            ? null
            : BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      icon: Icon(icon, size: 20),
    );
  }
}

/// The visual of a round top-bar button, for the control that opens a menu.
class _BarBubble extends StatelessWidget {
  const _BarBubble({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: 0.38),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Icon(icon, size: 20, color: Colors.white),
    );
  }
}

/// The series page's app bar. It starts clear, so the backdrop runs up behind
/// the status bar, and fills in as the hero title scrolls under it.
class _SeriesAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _SeriesAppBar({
    required this.progress,
    required this.title,
    required this.actions,
  });

  final ValueListenable<double> progress;
  final Widget title;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return ValueListenableBuilder<double>(
      valueListenable: progress,
      builder: (context, value, _) => AppBar(
        backgroundColor: surface.withValues(alpha: value),
        title: Opacity(opacity: value, child: title),
        actions: actions,
      ),
    );
  }
}

class _Synopsis extends StatefulWidget {
  const _Synopsis({required this.text});

  final String text;

  @override
  State<_Synopsis> createState() => _SynopsisState();
}

class _SynopsisState extends State<_Synopsis> {
  bool _open = false;

  @override
  void didUpdateWidget(_Synopsis oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _open = false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final textDirection = autoTextDirection(
      widget.text,
      Directionality.of(context),
    );
    final style = theme.textTheme.bodyMedium?.copyWith(
      height: 1.65,
      color: theme.colorScheme.onSurfaceVariant,
      letterSpacing: 0,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final measure = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 3,
          textDirection: textDirection,
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final expandable = measure.didExceedMaxLines;
        measure.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Align(
              alignment: textDirection == TextDirection.rtl
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              child: Text(
                widget.text,
                textDirection: textDirection,
                textAlign: TextAlign.start,
                maxLines: _open ? null : 3,
                overflow: _open ? null : TextOverflow.ellipsis,
                style: style,
              ),
            ),
            if (expandable || _open)
              TextButton(
                onPressed: () => setState(() => _open = !_open),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(_open ? l10n.less : l10n.more),
              ),
          ],
        );
      },
    );
  }
}

class _GapBanner extends StatelessWidget {
  const _GapBanner({
    required this.summary,
    required this.onTap,
    required this.onDownload,
    required this.downloading,
    required this.downloadLabel,
    required this.downloadTooltip,
  });

  final String summary;
  final VoidCallback? onTap;
  final VoidCallback? onDownload;
  final bool downloading;
  final String downloadLabel;
  final String downloadTooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: BestColors.amber.withValues(alpha: 0.14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BestRadius.md),
        side: BorderSide(color: BestColors.amber.withValues(alpha: 0.40)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: onTap != null,
                label: summary,
                excludeSemantics: true,
                child: InkWell(
                  key: const ValueKey('series-gaps'),
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(10, 0, 4, 0),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.radar_rounded,
                          size: 16,
                          color: BestColors.amber,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: BestColors.amber,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (onDownload != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 4),
                child: Tooltip(
                  message: downloadTooltip,
                  child: TextButton.icon(
                    key: const ValueKey('series-gap-download'),
                    onPressed: downloading ? null : onDownload,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                    ),
                    icon: downloading
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.download_for_offline_outlined,
                            size: 16,
                          ),
                    label: Text(
                      downloadLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _UnitTile extends StatelessWidget {
  const _UnitTile({
    super.key,
    required this.unit,
    required this.progress,
    required this.download,
    required this.canDownload,
    required this.onTap,
    required this.onDownload,
    required this.onPause,
    required this.onResume,
    this.compact = false,
    this.selected = false,
    this.note,
    this.onLongPress,
    this.hideDate = false,
  });

  final MediaUnit unit;
  final UnitProgress? progress;
  final DownloadTask? download;
  final bool canDownload;
  final VoidCallback onTap;
  final VoidCallback onDownload;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final bool compact;
  final bool selected;

  /// The person's quick note for this chapter, shown as one italic line.
  final String? note;
  final VoidCallback? onLongPress;
  final bool hideDate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final saved = progress;
    final completed = saved?.completed ?? false;
    final started = UnitNavigation.hasStarted(saved) && !completed;
    final task = download;
    final heading = unitTitle(l10n, unit);
    final published = unit.publishedAt;
    final isFuture =
        published >
        DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch;
    final date = (hideDate || published <= 0 || isFuture)
        ? ''
        : shortDate(published);
    final hasPages = unit.pageCount > 0;
    final totalPages = hasPages ? unit.pageCount : (saved?.total ?? 0);
    final readPage = saved == null
        ? 0
        : math.min(
            saved.position + 1,
            totalPages > 0 ? totalPages : saved.position + 1,
          );
    final metaStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final meta = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (date.isNotEmpty)
          Flexible(
            child: Text(
              date,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: metaStyle,
            ),
          ),
        if (date.isNotEmpty && hasPages) Text(' · ', style: metaStyle),
        if (hasPages) ...[
          Icon(
            Icons.description_outlined,
            size: 12,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              l10n.pages(unit.pageCount),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: metaStyle,
            ),
          ),
        ],
      ],
    );
    final Widget? readingDetail = started && saved != null
        ? Row(
            children: [
              SizedBox(
                width: 54,
                child: LinearProgressIndicator(
                  value: saved.fraction,
                  minHeight: 3,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  totalPages > 0 && readPage > 0
                      ? l10n.pageOf(readPage, totalPages)
                      : '${(saved.fraction * 100).round()}%',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          )
        : null;
    final downloadDetail = _downloadDetail(l10n, theme, task);

    return Semantics(
      selected: selected,
      child: Material(
        color: selected
            ? theme.colorScheme.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Container(
            padding: EdgeInsets.fromLTRB(
              20,
              compact ? 8 : 11,
              12,
              compact ? 8 : 11,
            ),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected
                      ? theme.colorScheme.primary.withValues(alpha: 0.45)
                      : theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
                  width: 0.75,
                ),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: compact ? 22 : 24,
                  height: compact ? 22 : 24,
                  child: Center(
                    child: completed
                        ? const Icon(
                            Icons.check_circle_rounded,
                            color: BestColors.jade,
                            size: 19,
                          )
                        : started
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              value: saved!.fraction,
                              strokeWidth: 2.2,
                              backgroundColor: theme.colorScheme.outlineVariant
                                  .withValues(alpha: 0.35),
                            ),
                          )
                        : Icon(
                            Icons.radio_button_unchecked,
                            size: 17,
                            color: theme.colorScheme.outlineVariant.withValues(
                              alpha: 0.85,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              heading,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textDirection: autoTextDirection(
                                heading,
                                Directionality.of(context),
                              ),
                              style:
                                  (compact
                                          ? theme.textTheme.bodyMedium
                                          : theme.textTheme.titleSmall)
                                      ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: completed
                                            ? theme.colorScheme.onSurfaceVariant
                                            : theme.colorScheme.onSurface,
                                      ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(
                                BestRadius.pill,
                              ),
                            ),
                            child: Text(
                              '#${shortNumber(unit.number)}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurfaceVariant,
                                fontFeatures: BestType.tabularFigures,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (date.isNotEmpty || hasPages) ...[
                        SizedBox(height: compact ? 1 : 2),
                        meta,
                      ],
                      if (readingDetail != null) ...[
                        SizedBox(height: compact ? 3 : 4),
                        readingDetail,
                      ],
                      if (downloadDetail != null) ...[
                        SizedBox(height: compact ? 3 : 4),
                        downloadDetail,
                      ],
                      if (note != null && note!.trim().isNotEmpty) ...[
                        SizedBox(height: compact ? 3 : 4),
                        Row(
                          children: [
                            Icon(
                              Icons.sticky_note_2_outlined,
                              size: 12,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                note!.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (canDownload)
                  _DownloadControl(
                    unit: unit,
                    download: task,
                    onDownload: onDownload,
                    onPause: onPause,
                    onResume: onResume,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget? _downloadDetail(
    AppLocalizations l10n,
    ThemeData theme,
    DownloadTask? task,
  ) {
    if (task == null) return null;
    final parts = <String>[];
    switch (task.status) {
      case DownloadStatus.queued:
        parts.add(l10n.downloadQueued);
        break;
      case DownloadStatus.running:
        if (task.total > 0) {
          parts.add(l10n.downloadProgress(task.completed, task.total));
          parts.add('${(task.progress * 100).round()}%');
        } else {
          parts.add(l10n.readerDownloading);
        }
        break;
      case DownloadStatus.paused:
        parts.add(l10n.downloadPaused);
        if (task.total > 0) {
          parts.add(l10n.downloadProgress(task.completed, task.total));
        }
        break;
      case DownloadStatus.done:
        parts.add(l10n.downloadDone);
        break;
      case DownloadStatus.failed:
        parts.add(l10n.downloadFailed);
        break;
    }
    if (task.bytes > 0) parts.add(formatBytes(task.bytes));
    final detailStyle = theme.textTheme.labelSmall?.copyWith(
      color: task.isFailed
          ? theme.colorScheme.error
          : theme.colorScheme.onSurfaceVariant,
    );
    final showBar = task.isActive || task.isPaused;
    return Row(
      children: [
        Icon(
          Icons.download_for_offline_outlined,
          size: 13,
          color: task.isFailed
              ? theme.colorScheme.error
              : theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 3),
        if (showBar) ...[
          SizedBox(
            width: 44,
            child: LinearProgressIndicator(
              value: task.progress,
              minHeight: 3,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(
            parts.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: detailStyle,
          ),
        ),
      ],
    );
  }
}

class _DownloadControl extends StatelessWidget {
  const _DownloadControl({
    required this.unit,
    required this.download,
    required this.onDownload,
    required this.onPause,
    required this.onResume,
  });

  final MediaUnit unit;
  final DownloadTask? download;
  final VoidCallback onDownload;
  final VoidCallback? onPause;
  final VoidCallback? onResume;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final task = download;

    if (task == null) {
      return IconButton(
        tooltip: unit.kind == UnitKind.episode
            ? l10n.downloadEpisode
            : l10n.downloadChapter,
        visualDensity: VisualDensity.compact,
        onPressed: onDownload,
        icon: const Icon(Icons.download_outlined, size: 20),
      );
    }
    if (task.isFinished) {
      return Tooltip(
        message: l10n.downloadDone,
        child: const Padding(
          padding: EdgeInsets.all(12),
          child: Icon(
            Icons.download_done_rounded,
            color: BestColors.jade,
            size: 20,
          ),
        ),
      );
    }
    if (task.isFailed) {
      return IconButton(
        tooltip: l10n.downloadRetry,
        visualDensity: VisualDensity.compact,
        onPressed: onResume,
        icon: Icon(
          Icons.refresh_rounded,
          size: 20,
          color: Theme.of(context).colorScheme.error,
        ),
      );
    }
    if (task.isPaused) {
      return IconButton(
        tooltip: l10n.downloadResume,
        visualDensity: VisualDensity.compact,
        onPressed: onResume,
        icon: const Icon(Icons.play_arrow_rounded, size: 22),
      );
    }
    return IconButton(
      tooltip: l10n.downloadPause,
      visualDensity: VisualDensity.compact,
      onPressed: onPause,
      icon: SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          value: task.progress,
          strokeWidth: 2.2,
        ),
      ),
    );
  }
}

/// A heading between chapter groups: main run, side stories, specials,
/// summaries. Only shown when the list actually holds more than one group.
class _UnitGroupHeader extends StatelessWidget {
  const _UnitGroupHeader({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 14,
            decoration: BoxDecoration(
              color: theme.colorScheme.tertiary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                letterSpacing: BestType.tracking(context, 1.1),
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Unified library status, reminder, and custom lists panel.
/// Merges the former separate `_ShelfPlan` and `_FollowPanel` into one
/// coherent control with zero icon overlap.
class _FollowPanel extends ConsumerWidget {
  const _FollowPanel({
    required this.media,
    required this.status,
    required this.reminder,
    required this.newChapters,
    required this.onStatus,
    required this.onReminder,
    required this.onMarkSeen,
  });

  final Media media;
  final SeriesFollowStatus? status;
  final bool reminder;
  final int newChapters;
  final ValueChanged<SeriesFollowStatus?> onStatus;
  final ValueChanged<bool> onReminder;
  final VoidCallback onMarkSeen;

  static IconData _icon(SeriesFollowStatus status) => switch (status) {
    SeriesFollowStatus.reading => Icons.menu_book_rounded,
    SeriesFollowStatus.paused => Icons.pause_circle_outline_rounded,
    SeriesFollowStatus.completed => Icons.check_circle_outline_rounded,
    SeriesFollowStatus.dropped => Icons.flag_outlined,
  };

  static ReadingState _readingStateFor(SeriesFollowStatus? status) =>
      switch (status) {
        SeriesFollowStatus.reading => ReadingState.reading,
        SeriesFollowStatus.paused => ReadingState.paused,
        SeriesFollowStatus.completed => ReadingState.none,
        SeriesFollowStatus.dropped => ReadingState.none,
        null => ReadingState.none,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stored = ref.watch(mediaByIdProvider(media.id)).value ?? media;
    final activeStatus = status;
    final statusLabelText = activeStatus == null
        ? l10n.seriesFollowSection
        : seriesFollowLabel(l10n, activeStatus);
    return Material(
      key: const ValueKey('series-follow-panel'),
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(BestRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openSheet(context, ref, stored),
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(BestRadius.md),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Row(
            children: [
              Icon(
                activeStatus == null
                    ? Icons.bookmark_border_rounded
                    : _icon(activeStatus),
                size: 18,
                color: activeStatus == null
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  statusLabelText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: activeStatus == null
                        ? theme.colorScheme.onSurface
                        : theme.colorScheme.primary,
                  ),
                ),
              ),
              if (newChapters > 0) ...[
                BestPillBadge(
                  key: const ValueKey('series-new-chapters-badge'),
                  label: '$newChapters',
                  tone: BestTone.accent,
                  compact: true,
                  icon: Icons.fiber_new_rounded,
                ),
                const SizedBox(width: 8),
              ],
              Icon(
                reminder
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_none_rounded,
                size: 18,
                color: reminder
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.expand_more_rounded,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openSheet(
    BuildContext context,
    WidgetRef ref,
    Media initialMedia,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(BestRadius.sheet),
        ),
      ),
      builder: (_) => _FollowSheetBody(
        mediaId: initialMedia.id,
        fallbackMedia: initialMedia,
        initialStatus: status,
        initialReminder: reminder,
        newChapters: newChapters,
        onStatus: onStatus,
        onReminder: onReminder,
        onMarkSeen: onMarkSeen,
      ),
    );
  }

  static Future<void> _addList(
    BuildContext context,
    WidgetRef ref,
    Media media,
  ) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.listName),
        content: TextField(
          controller: controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(hintText: l10n.listAdd),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(l10n.listAdd),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;
    await addTag(ref, media, name);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.listAdded(name.trim()))));
  }
}

class _FollowSheetBody extends ConsumerStatefulWidget {
  const _FollowSheetBody({
    required this.mediaId,
    required this.fallbackMedia,
    required this.initialStatus,
    required this.initialReminder,
    required this.newChapters,
    required this.onStatus,
    required this.onReminder,
    required this.onMarkSeen,
  });

  final String mediaId;
  final Media fallbackMedia;
  final SeriesFollowStatus? initialStatus;
  final bool initialReminder;
  final int newChapters;
  final ValueChanged<SeriesFollowStatus?> onStatus;
  final ValueChanged<bool> onReminder;
  final VoidCallback onMarkSeen;

  @override
  ConsumerState<_FollowSheetBody> createState() => _FollowSheetBodyState();
}

class _FollowSheetBodyState extends ConsumerState<_FollowSheetBody> {
  late SeriesFollowStatus? _status = widget.initialStatus;
  late bool _reminder = widget.initialReminder;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stored =
        ref.watch(mediaByIdProvider(widget.mediaId)).value ??
        widget.fallbackMedia;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.seriesFollowSection,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final value in SeriesFollowStatus.values)
                ChoiceChip(
                  key: ValueKey('series-follow-${value.name}'),
                  avatar: Icon(_FollowPanel._icon(value), size: 15),
                  label: Text(seriesFollowLabel(l10n, value)),
                  selected: _status == value,
                  showCheckmark: false,
                  onSelected: (selected) {
                    final next = selected ? value : null;
                    setState(() => _status = next);
                    widget.onStatus(next);
                    unawaited(
                      setReadingState(
                        context,
                        ref,
                        stored,
                        _FollowPanel._readingStateFor(next),
                      ),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final tag in stored.tags)
                InputChip(
                  label: Text(tag),
                  visualDensity: VisualDensity.compact,
                  onDeleted: () => removeTag(ref, stored, tag),
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 15),
                label: Text(l10n.listAdd),
                visualDensity: VisualDensity.compact,
                onPressed: () => _FollowPanel._addList(context, ref, stored),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                _reminder
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_none_rounded,
                size: 19,
                color: _reminder
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.seriesReminderTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      l10n.seriesReminderBody,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Switch(
                key: const ValueKey('series-reminder-toggle'),
                value: _reminder,
                onChanged: (enabled) {
                  setState(() => _reminder = enabled);
                  widget.onReminder(enabled);
                },
              ),
            ],
          ),
          if (widget.newChapters > 0) ...[
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('series-mark-seen'),
                onPressed: () {
                  widget.onMarkSeen();
                  Navigator.of(context).pop();
                },
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.done_rounded, size: 18),
                label: Text(l10n.seriesMarkSeen),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
