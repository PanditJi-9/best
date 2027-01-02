import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../actions.dart';
import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../navigation.dart';
import '../providers.dart';
import '../series/series_sheets.dart';
import '../ui/command_palette.dart';
import '../ui/event_feedback.dart';
import '../ui/feedback_sheet.dart';
import '../ui/notifications.dart';
import '../ui/shortcuts_help.dart';
import '../widgets/source_avatar.dart';

/// The front door is one source at a time.
///
/// Best is not a merged search engine: the reader chooses where they read or
/// watch, and the home feed shows that site's catalogue — never a silent mix of
/// a manga site, an anime site and an external database. The source and the
/// manga/anime half stay pinned above the grid, so changing either never needs
/// a scroll back to the top.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

enum _Feed { latest, popular }

enum _HomeDensity { cozy, compact, list }

enum _CardAction { open, shelf, download, share }

Color? _homeStatusDotColor(MediaStatus status) => switch (status) {
  MediaStatus.ongoing => BestColors.cobalt,
  MediaStatus.completed => BestColors.jade,
  MediaStatus.hiatus => BestColors.amber,
  _ => null,
};

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final ScrollController _scroll = ScrollController();

  String? _sourceId;
  _Feed _feed = _Feed.latest;
  _HomeDensity _density = _HomeDensity.cozy;

  List<Media> _works = const [];
  int _page = 0;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _initialised = false;
  String? _error;
  int _generation = 0;
  String? _boundSourceId;
  _Feed? _boundFeed;

  @override
  void initState() {
    super.initState();
    final scope = ref.read(homeScopeProvider);
    _sourceId = scope.sourceId;
    final prefs = ref.read(preferencesProvider);
    final savedDensity = prefs?.getInt('home.density');
    if (savedDensity != null &&
        savedDensity >= 0 &&
        savedDensity < _HomeDensity.values.length) {
      _density = _HomeDensity.values[savedDensity];
    } else {
      final legacyGrid = prefs?.getBool('home.grid') ?? true;
      _density = legacyGrid ? _HomeDensity.cozy : _HomeDensity.list;
    }
    _scroll.addListener(_onScroll);
  }

  void _cycleDensity() {
    BestHaptics.action();
    final next = switch (_density) {
      _HomeDensity.cozy => _HomeDensity.compact,
      _HomeDensity.compact => _HomeDensity.list,
      _HomeDensity.list => _HomeDensity.cozy,
    };
    setState(() => _density = next);
    final prefs = ref.read(preferencesProvider);
    prefs?.setInt('home.density', next.index);
    prefs?.setBool('home.grid', next != _HomeDensity.list);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 900) {
      unawaited(_load());
    }
  }

  /// Every source the reader installed, manga and anime alike, minus the ones
  /// they hid from Home. No switch is shown: a source already knows what it
  /// publishes, and a reader who never adds an anime extension should never see
  /// an anime control.
  List<SourceAdapter> _sources() {
    final hidden = ref.read(sourceVisibilityProvider);
    return ref
        .read(sourceRegistryProvider)
        .all
        .where((source) => !hidden.contains(source.id))
        .toList(growable: false);
  }

  bool get _hasInstalledSources =>
      ref.read(sourceRegistryProvider).all.isNotEmpty;

  Future<List<Media>> _fetch(SourceAdapter source, _Feed feed, int page) {
    if (feed == _Feed.latest && source is LatestSource) {
      return (source as LatestSource).latest(page: page);
    }
    return source.popular(page: page);
  }

  Future<void> _load({bool reset = false}) async {
    final sources = _sources();
    if (sources.isEmpty) {
      setState(() {
        _works = const [];
        _loading = false;
        _loadingMore = false;
        _error = null;
        _initialised = true;
      });
      return;
    }
    SourceAdapter source = sources.first;
    for (final candidate in sources) {
      if (candidate.id == _sourceId) {
        source = candidate;
        break;
      }
    }
    if (_sourceId != source.id) {
      _sourceId = source.id;
    }

    final feed = _feed == _Feed.latest && source is LatestSource
        ? _Feed.latest
        : _Feed.popular;
    if (_loadingMore || (!reset && !_hasMore)) return;

    final generation = ++_generation;
    final page = reset ? 1 : _page + 1;
    if (reset) {
      setState(() {
        _works = const [];
        _page = 0;
        _hasMore = true;
        _error = null;
        _loading = true;
        _loadingMore = false;
        _boundSourceId = source.id;
        _boundFeed = feed;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } else {
      setState(() => _loadingMore = true);
    }

    final started = DateTime.now();
    try {
      final works = await _fetch(source, feed, page);
      if (mounted) {
        ref
            .read(sourceHealthProvider.notifier)
            .recordSuccess(source.id, DateTime.now().difference(started));
      }
      if (!mounted || generation != _generation) return;
      final seen = {for (final work in _works) work.id};
      final fresh = <Media>[];
      for (final work in works) {
        if (seen.add(work.id)) fresh.add(work);
      }
      setState(() {
        _works = reset ? fresh : [..._works, ...fresh];
        _page = page;
        // A short page or a page made entirely of repeats is the end. Never
        // keep asking a source that has started repeating itself.
        _hasMore = works.isNotEmpty && fresh.isNotEmpty;
        _loading = false;
        _loadingMore = false;
        _initialised = true;
        _boundSourceId = source.id;
        _boundFeed = feed;
      });
    } catch (error) {
      if (mounted) {
        ref.read(sourceHealthProvider.notifier).recordFailure(source.id, error);
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _initialised = true;
        _error = reset || _works.isEmpty ? '$error' : null;
        if (_works.isNotEmpty) _hasMore = false;
      });
    }
  }

  void _selectSource(SourceAdapter source) {
    if (source.id == _sourceId) return;
    setState(() {
      _sourceId = source.id;
      _boundSourceId = null;
      _boundFeed = null;
    });
    ref.read(homeScopeProvider.notifier).selectSource(source.id);
    unawaited(_load(reset: true));
  }

  void _setFeed(_Feed feed) {
    if (feed == _feed) return;
    setState(() {
      _feed = feed;
      _boundFeed = null;
    });
    unawaited(_load(reset: true));
  }

  void _openSourcePicker(
    BuildContext context,
    SourceAdapter? current,
    List<SourceAdapter> sources,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _SourcePicker(
        current: current,
        sources: sources,
        onSelected: (source) {
          Navigator.of(sheetContext).pop();
          _selectSource(source);
        },
        onManage: () {
          Navigator.of(sheetContext).pop();
          context.push(Routes.manageSources);
        },
        onAdd: () {
          Navigator.of(sheetContext).pop();
          context.push(Routes.sources);
        },
      ),
    );
  }

  Future<void> _toggleShelf(Media media, AppLocalizations l10n) async {
    final repository = ref.read(repositoryProvider);
    if (!media.inLibrary) {
      final added = await addMediaToLibrary(context, ref, media);
      if (!added || !mounted) return;
      EventFeedback.emit(ref, FeedbackEvent.save);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('${media.displayTitle} · ${l10n.addToLibrary}'),
            duration: const Duration(seconds: 2),
          ),
        );
      return;
    }
    if (!mounted) return;
    final remove = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.bookmark_added_rounded),
              title: Text(media.displayTitle, maxLines: 2),
              subtitle: Text(l10n.inLibrary),
            ),
            ListTile(
              leading: const Icon(Icons.bookmark_remove_outlined),
              title: Text(l10n.removeFromLibrary),
              onTap: () => Navigator.of(sheetContext).pop(true),
            ),
          ],
        ),
      ),
    );
    if (remove == true) {
      await repository.setInLibrary(media.id, false);
      if (mounted) EventFeedback.emit(ref, FeedbackEvent.save);
    }
  }

  Future<void> _showCardActions(Media media, AppLocalizations l10n) async {
    BestHaptics.action();
    final statusColor = _homeStatusDotColor(media.status);
    final action = await showModalBottomSheet<_CardAction>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;
        final isRtl = Directionality.of(sheetContext) == TextDirection.rtl;
        return SafeArea(
          key: const ValueKey('home-card-actions'),
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 82,
                      height: 120,
                      child: BestCover(
                        title: media.displayTitle,
                        url: media.coverUrl,
                        radius: BestRadius.md,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            media.displayTitle,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            textDirection: autoTextDirection(
                              media.displayTitle,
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
                                  '${kindLabel(l10n, media.kind)}'
                                  '${media.inLibrary ? ' · ${l10n.inLibrary}' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (media.rating != null) ...[
                            const SizedBox(height: 8),
                            RatingBadge(score: media.rating!, compact: true),
                          ],
                          if (media.genres.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final genre in media.genres.take(4))
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.surfaceContainerHigh,
                                      borderRadius: BorderRadius.circular(
                                        BestRadius.pill,
                                      ),
                                    ),
                                    child: Text(
                                      genre,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(fontSize: 10),
                                    ),
                                  ),
                              ],
                            ),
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
                        key: const ValueKey('home-card-action-open'),
                        onPressed: () =>
                            Navigator.of(sheetContext).pop(_CardAction.open),
                        icon: Icon(
                          media.kind.isReading
                              ? Icons.menu_book_rounded
                              : Icons.play_arrow_rounded,
                          size: 18,
                        ),
                        label: Text(
                          isRtl
                              ? (media.kind.isReading
                                    ? 'اقرأ الآن'
                                    : 'شاهد الآن')
                              : l10n.open,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('home-card-action-shelf'),
                        onPressed: () =>
                            Navigator.of(sheetContext).pop(_CardAction.shelf),
                        icon: Icon(
                          media.inLibrary
                              ? Icons.bookmark_remove_outlined
                              : Icons.bookmark_add_outlined,
                          size: 18,
                        ),
                        label: Text(
                          media.inLibrary
                              ? l10n.removeFromLibrary
                              : l10n.addToLibrary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ListTile(
                  key: const ValueKey('home-card-action-download'),
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: BestLayout.minTouch,
                  leading: const Icon(Icons.download_rounded),
                  title: Text(
                    media.kind.isReading
                        ? l10n.downloadChapter
                        : l10n.downloadEpisode,
                  ),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_CardAction.download),
                ),
                ListTile(
                  key: const ValueKey('home-card-action-share'),
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: BestLayout.minTouch,
                  leading: const Icon(Icons.ios_share_rounded),
                  title: Text(l10n.seriesShareLink),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_CardAction.share),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _CardAction.open:
        await openSeries(context, ref, media);
        break;
      case _CardAction.shelf:
        await _toggleShelf(media, l10n);
        break;
      case _CardAction.download:
        await _downloadFirstUnit(media, l10n);
        break;
      case _CardAction.share:
        await _shareWork(media, l10n);
        break;
    }
  }

  /// Shares a work's own link (never a shelf-private record) with the system
  /// sheet. A platform without a share target falls back to a snackbar.
  Future<void> _shareWork(Media media, AppLocalizations l10n) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final link = seriesShareLink(media);
    final title = media.displayTitle;
    try {
      await SharePlus.instance.share(
        ShareParams(text: '$title\n$link', subject: title),
      );
    } catch (_) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.seriesShareFailed)));
    }
  }

  Future<void> _showMoreMenu(AppLocalizations l10n) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        key: const ValueKey('home-more-sheet'),
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('home-more-palette'),
              minTileHeight: BestLayout.minTouch,
              leading: const Icon(Icons.keyboard_rounded),
              title: Text(l10n.commandPaletteTitle),
              onTap: () => Navigator.of(sheetContext).pop('palette'),
            ),
            ListTile(
              key: const ValueKey('home-more-notifications'),
              minTileHeight: BestLayout.minTouch,
              leading: const Icon(Icons.notifications_none_rounded),
              title: Text(l10n.notificationsTitle),
              onTap: () => Navigator.of(sheetContext).pop('notifications'),
            ),
            ListTile(
              key: const ValueKey('home-more-shortcuts'),
              minTileHeight: BestLayout.minTouch,
              leading: const Icon(Icons.help_outline_rounded),
              title: Text(l10n.appShortcutsTitle),
              onTap: () => Navigator.of(sheetContext).pop('shortcuts'),
            ),
            ListTile(
              key: const ValueKey('home-more-feedback'),
              minTileHeight: BestLayout.minTouch,
              leading: const Icon(Icons.vibration),
              title: Text(l10n.feedbackTitle),
              subtitle: Text(l10n.feedbackSubtitle),
              onTap: () => Navigator.of(sheetContext).pop('feedback'),
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
    if (!mounted || picked == null) return;
    switch (picked) {
      case 'palette':
        await showCommandPalette(context, ref);
        break;
      case 'notifications':
        await showNotificationCenter(context, ref);
        break;
      case 'shortcuts':
        await showShortcutsHelp(context);
        break;
      case 'feedback':
        await showFeedbackSettings(context);
        break;
    }
  }

  Future<void> _downloadFirstUnit(Media media, AppLocalizations l10n) async {
    final repository = ref.read(repositoryProvider);
    final units = await repository.unitsFor(media.id);
    if (!mounted) return;
    if (units.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.noUnits)));
      return;
    }
    try {
      await ref.read(downloadManagerProvider).enqueue(media, units.first);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.readerDownloadFailed)));
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.downloadStarted)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Rebuild when a source is hidden or shown in Manage sources.
    ref.watch(sourceVisibilityProvider);
    final sources = _sources();
    SourceAdapter? current;
    for (final source in sources) {
      if (source.id == _sourceId) {
        current = source;
        break;
      }
    }
    current ??= sources.isEmpty ? null : sources.first;
    // The remembered source was hidden. Move to the first visible source after
    // this frame instead of showing a chip that is no longer there.
    if (_sourceId != null && current != null && current.id != _sourceId) {
      final fallback = current;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _sourceId != fallback.id) _selectSource(fallback);
      });
    }
    final feed = _feed == _Feed.latest && current is LatestSource
        ? _Feed.latest
        : _Feed.popular;

    // The source list can arrive after the first frame (extensions load
    // asynchronously) or change when a source is installed. Binding here keeps
    // the first real source supplied without a state write during build.
    if (current != null &&
        !_loading &&
        (_boundSourceId != current.id || _boundFeed != feed)) {
      _boundSourceId = current.id;
      _boundFeed = feed;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load(reset: true));
      });
    }

    // One bell for every room: shelf updates, transfers and source health.
    // Nothing is fetched here; the feed is built from what is already loaded.
    final notifications = buildAppNotifications(
      l10n: l10n,
      updates:
          ref.watch(libraryUpdatesProvider).value ?? const <LibraryUpdate>[],
      downloads: ref.watch(downloadsProvider).value ?? const <DownloadTask>[],
      health: ref.watch(sourceHealthProvider),
      registry: ref.watch(sourceRegistryProvider),
    );
    final seenNotifications = ref.watch(notificationSeenProvider);
    final unreadNotifications = notifications
        .where((item) => !seenNotifications.contains(item.id))
        .length;
    final isWide = MediaQuery.sizeOf(context).width >= 600;

    return FocusTraversalGroup(
      child: SafeArea(
        bottom: false,
        child: _body(
          context,
          l10n,
          current,
          feed,
          sources,
          unreadNotifications,
          isWide: isWide,
        ),
      ),
    );
  }

  /// Empty states sit under a collapsing header on small phones. Letting them
  /// scroll keeps large text and a 320 dp screen from overflowing.
  Widget _scrollableEmpty(Widget child) {
    return SliverFillRemaining(hasScrollBody: false, child: child);
  }

  Widget _headerSliver(
    BuildContext context,
    AppLocalizations l10n,
    SourceAdapter? current,
    _Feed feed,
    List<SourceAdapter> sources,
    int unreadNotifications, {
    required bool isWide,
  }) {
    final theme = Theme.of(context);
    final compactWidth = MediaQuery.sizeOf(context).width < 360;
    return SliverAppBar(
      floating: true,
      snap: true,
      automaticallyImplyLeading: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: theme.scaffoldBackgroundColor,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: 54,
      titleSpacing: BestLayout.gutter,
      title: Row(
        children: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              boxShadow: [
                BoxShadow(
                  color: theme.colorScheme.primary.withValues(alpha: 0.35),
                  blurRadius: 12,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: const BestMark(size: 28),
          ),
          const SizedBox(width: BestSpace.sm),
          Flexible(
            child: Semantics(
              header: true,
              child: Text(
                l10n.appName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontFamily: BestFonts.display,
                  fontSize: compactWidth ? 18 : 21,
                  fontWeight: FontWeight.w900,
                  height: 1.05,
                  letterSpacing: 0,
                ),
              ),
            ),
          ),
          if (!compactWidth && current != null && sources.isNotEmpty) ...[
            const SizedBox(width: 8),
            Flexible(
              child: _InlineSourcePill(
                key: const ValueKey('home-floating-source-pill'),
                source: current,
                onTap: () => _openSourcePicker(context, current, sources),
              ),
            ),
          ],
        ],
      ),
      actions: [
        _MastheadAction(
          key: const ValueKey('home-unified-search'),
          tooltip: l10n.searchEverything,
          icon: Icons.search_rounded,
          onPressed: () => context.push(Routes.metaSearch),
        ),
        if (isWide) ...[
          const SizedBox(width: 4),
          _MastheadAction(
            key: const ValueKey('home-command-palette'),
            tooltip: l10n.commandPaletteTitle,
            icon: Icons.keyboard_rounded,
            onPressed: () => showCommandPalette(context, ref),
          ),
        ],
        const SizedBox(width: 4),
        _MastheadAction(
          key: const ValueKey('home-notifications'),
          tooltip: unreadNotifications > 0
              ? '${l10n.notificationsTitle}, $unreadNotifications'
              : l10n.notificationsTitle,
          icon: unreadNotifications > 0
              ? Icons.notifications_active_rounded
              : Icons.notifications_none_rounded,
          badge: unreadNotifications,
          badgeKey: const ValueKey('home-notifications-badge'),
          onPressed: () => showNotificationCenter(context, ref),
        ),
        const SizedBox(width: 4),
        _MastheadAction(
          key: const ValueKey('home-grid-toggle'),
          tooltip: switch (_density) {
            _HomeDensity.cozy => l10n.compactView,
            _HomeDensity.compact => l10n.libraryListView,
            _HomeDensity.list => l10n.libraryGridView,
          },
          icon: switch (_density) {
            _HomeDensity.cozy => Icons.grid_view_rounded,
            _HomeDensity.compact => Icons.apps_rounded,
            _HomeDensity.list => Icons.view_agenda_outlined,
          },
          onPressed: _cycleDensity,
        ),
        const SizedBox(width: 4),
        _MastheadAction(
          key: const ValueKey('home-settings'),
          tooltip: l10n.navSettings,
          icon: Icons.settings_outlined,
          onPressed: () => context.push(Routes.settings),
        ),
        const SizedBox(width: BestLayout.gutter - 4),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(48),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            BestLayout.gutter,
            4,
            BestLayout.gutter,
            8,
          ),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _FeedTabs(
                        selected: feed,
                        latestAvailable: current is LatestSource,
                        latestLabel: l10n.homeLatest,
                        popularLabel: l10n.homePopular,
                        onSelected: _setFeed,
                      ),
                      if (compactWidth &&
                          current != null &&
                          sources.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        _InlineSourcePill(
                          key: const ValueKey('home-floating-source-pill'),
                          source: current,
                          onTap: () =>
                              _openSourcePicker(context, current, sources),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              BestTapScale(
                borderRadius: BorderRadius.circular(BestRadius.pill),
                onTap: () => _showMoreMenu(l10n),
                child: Container(
                  key: const ValueKey('home-more-menu'),
                  height: 36,
                  padding: EdgeInsets.symmetric(
                    horizontal: compactWidth ? 10 : 12,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(BestRadius.pill),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.75,
                      ),
                      width: 0.85,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.swap_vert_rounded,
                        size: 16,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      if (!compactWidth) ...[
                        const SizedBox(width: 5),
                        Text(
                          Localizations.localeOf(context).languageCode == 'ar'
                              ? 'تصفية'
                              : l10n.more,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    AppLocalizations l10n,
    SourceAdapter? current,
    _Feed feed,
    List<SourceAdapter> sources,
    int unreadNotifications, {
    required bool isWide,
  }) {
    final header = _headerSliver(
      context,
      l10n,
      current,
      feed,
      sources,
      unreadNotifications,
      isWide: isWide,
    );
    Widget withFloatingSource(Widget scroll) => scroll;

    if (current == null) {
      return CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          header,
          _scrollableEmpty(
            _hasInstalledSources
                ? EmptyState(
                    icon: Icons.visibility_off_outlined,
                    title: l10n.sourcesHiddenEmptyTitle,
                    body: l10n.sourcesHiddenEmptyBody,
                    action: FilledButton.icon(
                      onPressed: () => context.push(Routes.manageSources),
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: Text(l10n.sourcesManage),
                    ),
                  )
                : EmptyState(
                    icon: Icons.extension_outlined,
                    title: l10n.mangaNoSourcesTitle,
                    body: l10n.mangaNoSourcesBody,
                    action: FilledButton.icon(
                      onPressed: () => context.push(Routes.sources),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(l10n.homeAddSources),
                    ),
                  ),
          ),
        ],
      );
    }
    if (_works.isEmpty && (_loading || !_initialised)) {
      return withFloatingSource(
        CustomScrollView(
          physics: const NeverScrollableScrollPhysics(),
          slivers: [header, const SliverPosterGridSkeleton()],
        ),
      );
    }
    if (_works.isEmpty && _error != null) {
      return withFloatingSource(
        CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            header,
            _scrollableEmpty(
              EmptyState(
                icon: Icons.cloud_off_outlined,
                title: l10n.sourceError,
                body: '${current.name}\n$_error',
                action: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: BestSpace.sm,
                  runSpacing: BestSpace.xs,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _load(reset: true),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(l10n.retry),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.push(Routes.manageSources),
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: Text(l10n.sourcesManage),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (_works.isEmpty) {
      return withFloatingSource(
        CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            header,
            _scrollableEmpty(
              EmptyState(
                icon: Icons.auto_stories_outlined,
                title: feed == _Feed.latest
                    ? l10n.homeNoLatest
                    : l10n.homeNoResults,
                body: l10n.homeDiscoveryBody,
                action: OutlinedButton.icon(
                  onPressed: () => _load(reset: true),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(l10n.retry),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final progressByMedia = <String, double>{};
    for (final entry
        in ref.watch(continueProvider).value ?? const <ContinueEntry>[]) {
      final total = entry.progress.total;
      final fraction = total <= 0
          ? (entry.progress.completed ? 1.0 : 0.0)
          : (entry.progress.position / total).clamp(0.0, 1.0).toDouble();
      progressByMedia.putIfAbsent(entry.media.id, () => fraction);
    }
    final downloads = ref.watch(downloadsProvider).value;
    final downloadingIds = <String>{
      if (downloads != null)
        for (final task in downloads)
          if (!task.isFinished) task.mediaId,
    };

    return withFloatingSource(
      RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            header,
            const SliverToBoxAdapter(child: SizedBox(height: 6)),
            if (_density == _HomeDensity.cozy)
              SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: BestLayout.gutter,
                ),
                sliver: SliverLayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.crossAxisExtent;
                    final columns = width >= 340
                        ? (width / 118).floor().clamp(3, 6).toInt()
                        : 2;
                    const crossSpacing = 8.0;
                    final tileWidth =
                        (width - (columns - 1) * crossSpacing) / columns;
                    return SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: crossSpacing,
                        mainAxisExtent: tileWidth * 1.54,
                      ),
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final media = _works[index];
                        final progress = progressByMedia[media.id] ?? 0;
                        final pillParts = <String>[
                          if (downloadingIds.contains(media.id)) '↓',
                          if (media.inLibrary) '✓',
                          if (media.genres.isNotEmpty)
                            media.genres.first
                          else
                            kindLabel(l10n, media.kind),
                        ];
                        return BestStaggeredItem(
                          index: index,
                          child: _CompactOverlayTile(
                            media: media,
                            kindTag: kindLabel(l10n, media.kind),
                            infoPill: pillParts.join(' · '),
                            progress: progress,
                            downloading: downloadingIds.contains(media.id),
                            onTap: () => openSeries(context, ref, media),
                            onLongPress: () => _showCardActions(media, l10n),
                          ),
                        );
                      }, childCount: _works.length),
                    );
                  },
                ),
              )
            else if (_density == _HomeDensity.compact)
              SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: BestLayout.gutter,
                ),
                sliver: SliverLayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.crossAxisExtent;
                    final columns = width >= 340
                        ? (width / 108).floor().clamp(3, 7).toInt()
                        : 2;
                    const crossSpacing = 6.0;
                    final tileWidth =
                        (width - (columns - 1) * crossSpacing) / columns;
                    return SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: crossSpacing,
                        mainAxisExtent: tileWidth * 1.48,
                      ),
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final media = _works[index];
                        final progress = progressByMedia[media.id] ?? 0;
                        return BestStaggeredItem(
                          index: index,
                          child: _CompactOverlayTile(
                            media: media,
                            kindTag: kindLabel(l10n, media.kind),
                            progress: progress,
                            downloading: downloadingIds.contains(media.id),
                            onTap: () => openSeries(context, ref, media),
                            onLongPress: () => _showCardActions(media, l10n),
                          ),
                        );
                      }, childCount: _works.length),
                    );
                  },
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: BestLayout.gutter,
                ),
                sliver: SliverList.separated(
                  itemCount: _works.length,
                  separatorBuilder: (BuildContext _, int _) =>
                      const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final media = _works[index];
                    final theme = Theme.of(context);
                    final progress = progressByMedia[media.id] ?? 0;
                    final downloadingNow = downloadingIds.contains(media.id);
                    final statusColor = _homeStatusDotColor(media.status);
                    return BestTapScale(
                      borderRadius: BorderRadius.circular(BestRadius.md),
                      onTap: () => openSeries(context, ref, media),
                      onLongPress: () => _showCardActions(media, l10n),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(BestRadius.md),
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant,
                            width: 0.9,
                          ),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 62,
                              height: 88,
                              child: BestCover(
                                title: media.displayTitle,
                                url: media.coverUrl,
                                radius: BestRadius.sm,
                                heroTag: 'home-cover-${media.id}',
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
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
                                          media.displayTitle,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w800,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (media.genres.isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    Text(
                                      media.genres.take(3).join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                  if (media.rating != null) ...[
                                    const SizedBox(height: 6),
                                    RatingBadge(
                                      score: media.rating!,
                                      compact: true,
                                    ),
                                  ],
                                  if (progress > 0) ...[
                                    const SizedBox(height: 6),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        BestRadius.pill,
                                      ),
                                      child: BestProgressRule(value: progress),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (downloadingNow || media.inLibrary)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (downloadingNow)
                                    Icon(
                                      Icons.downloading_rounded,
                                      key: ValueKey(
                                        'home-downloading-${media.id}',
                                      ),
                                      size: 18,
                                      color: theme.colorScheme.primary,
                                    ),
                                  if (downloadingNow && media.inLibrary)
                                    const SizedBox(width: 4),
                                  if (media.inLibrary)
                                    Icon(
                                      Icons.bookmark_added_rounded,
                                      size: 18,
                                      color: theme.colorScheme.primary,
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            SliverToBoxAdapter(
              child: _FeedFooter(
                loading: _loadingMore,
                hasMore: _hasMore,
                failed: _error != null && _works.isNotEmpty,
                retryLabel: l10n.retry,
                onRetry: () => _load(),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 108)),
          ],
        ),
      ),
    );
  }
}

class _CompactOverlayTile extends StatelessWidget {
  const _CompactOverlayTile({
    required this.media,
    required this.progress,
    required this.downloading,
    required this.onTap,
    required this.onLongPress,
    this.kindTag,
    this.infoPill,
  });

  final Media media;
  final double progress;
  final bool downloading;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final String? kindTag;
  final String? infoPill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusColor = _homeStatusDotColor(media.status);
    return BestTapScale(
      borderRadius: BorderRadius.circular(BestRadius.lg),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(BestRadius.lg),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.10),
            width: 0.85,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.34),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(BestRadius.lg),
          child: Stack(
            fit: StackFit.expand,
            children: [
              BestCover(
                title: media.displayTitle,
                url: media.coverUrl,
                radius: BestRadius.lg,
                heroTag: 'home-cover-${media.id}',
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x00000000),
                        Color(0x78060A12),
                        Color(0xF2060A12),
                      ],
                      stops: [0.36, 0.70, 1.0],
                    ),
                  ),
                ),
              ),
              if (media.inLibrary || downloading)
                PositionedDirectional(
                  top: 6,
                  end: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: downloading
                          ? BestColors.jade.withValues(alpha: 0.88)
                          : theme.colorScheme.primary.withValues(alpha: 0.90),
                      borderRadius: BorderRadius.circular(BestRadius.pill),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (media.inLibrary)
                          const Icon(
                            Icons.bookmark_added_rounded,
                            size: 11,
                            color: Colors.white,
                          ),
                        if (downloading)
                          const Icon(
                            Icons.downloading_rounded,
                            size: 11,
                            color: Colors.white,
                          ),
                      ],
                    ),
                  ),
                ),
              PositionedDirectional(
                start: 8,
                end: 8,
                bottom: progress > 0 ? 10 : 8,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (infoPill != null && infoPill!.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xBF0B101B),
                          borderRadius: BorderRadius.circular(BestRadius.sm),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                            width: 0.7,
                          ),
                        ),
                        child: Text(
                          infoPill!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFE5EDF9),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            height: 1.15,
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                    ],
                    Row(
                      children: [
                        if (statusColor != null) ...[
                          Container(
                            width: 5.5,
                            height: 5.5,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            media.displayTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textDirection: autoTextDirection(
                              media.displayTitle,
                              Directionality.of(context),
                            ),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              height: 1.18,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (kindTag != null && kindTag!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        kindTag!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.62),
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (progress > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: BestProgressRule(value: progress, height: 3),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InlineSourcePill extends StatelessWidget {
  const _InlineSourcePill({
    super.key,
    required this.source,
    required this.onTap,
  });

  final SourceAdapter source;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      label: source.name,
      child: BestTapScale(
        onTap: () {
          BestHaptics.tab();
          onTap();
        },
        borderRadius: BorderRadius.circular(BestRadius.pill),
        scale: 0.96,
        child: Container(
          height: 34,
          padding: const EdgeInsetsDirectional.fromSTEB(11, 0, 8, 0),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(BestRadius.pill),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.12),
              width: 0.85,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  source.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeedTabs extends StatelessWidget {
  const _FeedTabs({
    required this.selected,
    required this.latestAvailable,
    required this.latestLabel,
    required this.popularLabel,
    required this.onSelected,
  });

  final _Feed selected;
  final bool latestAvailable;
  final String latestLabel;
  final String popularLabel;
  final ValueChanged<_Feed> onSelected;

  @override
  Widget build(BuildContext context) {
    final options = <BestPillOption<_Feed>>[
      if (latestAvailable)
        BestPillOption<_Feed>(
          value: _Feed.latest,
          label: latestLabel,
          key: const ValueKey('home-feed-latest'),
        ),
      BestPillOption<_Feed>(
        value: _Feed.popular,
        label: popularLabel,
        key: const ValueKey('home-feed-popular'),
      ),
    ];
    return BestSlidingPillSwitch<_Feed>(
      options: options,
      selected: selected,
      onSelected: onSelected,
      height: 36,
    );
  }
}

/// A circular masthead action. Two of these are the whole global chrome on
/// Home; a square icon button made the header look like a toolbar instead of
/// a title page.
class _MastheadAction extends StatelessWidget {
  const _MastheadAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.badge = 0,
    this.badgeKey,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final int badge;
  final Key? badgeKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wide = badge > 9;
    return Tooltip(
      message: tooltip,
      child: BestFocusRing(
        shape: const CircleBorder(),
        child: Material(
          color: scheme.surfaceContainerLow,
          shape: CircleBorder(side: BorderSide(color: scheme.outlineVariant)),
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 40,
              height: 40,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 19, color: scheme.onSurface),
                  if (badge > 0)
                    PositionedDirectional(
                      top: 4,
                      end: 4,
                      child: MediaQuery.withNoTextScaling(
                        child: Container(
                          key: badgeKey,
                          constraints: const BoxConstraints(
                            minWidth: 15,
                            minHeight: 15,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: scheme.error,
                            borderRadius: BorderRadius.circular(
                              BestRadius.pill,
                            ),
                            border: Border.all(
                              color: scheme.surfaceContainerLow,
                              width: 1.2,
                            ),
                          ),
                          child: Text(
                            wide ? '9+' : '$badge',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 9,
                              height: 1,
                              fontWeight: FontWeight.w800,
                              color: scheme.onError,
                            ),
                          ),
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

class _FeedFooter extends StatelessWidget {
  const _FeedFooter({
    required this.loading,
    required this.hasMore,
    required this.failed,
    required this.retryLabel,
    required this.onRetry,
  });

  final bool loading;
  final bool hasMore;
  final bool failed;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return Padding(
        padding: const EdgeInsets.all(BestSpace.lg),
        child: Center(
          child: TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(retryLabel),
          ),
        ),
      );
    }
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(BestSpace.lg),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }
    return SizedBox(height: hasMore ? BestSpace.md : BestSpace.sm);
  }
}

class _SourcePicker extends StatelessWidget {
  const _SourcePicker({
    required this.current,
    required this.sources,
    required this.onSelected,
    required this.onManage,
    required this.onAdd,
  });

  final SourceAdapter? current;
  final List<SourceAdapter> sources;
  final ValueChanged<SourceAdapter> onSelected;
  final VoidCallback onManage;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      builder: (context, controller) => Material(
        color: theme.colorScheme.surfaceContainerLow,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(BestRadius.sheet),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            const SizedBox(height: BestSpace.sm),
            Container(
              width: 42,
              height: 5,
              decoration: BoxDecoration(
                color: theme.colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(BestRadius.pill),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                BestLayout.gutter,
                BestSpace.lg,
                BestSpace.sm,
                BestSpace.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.homeChooseSource,
                          style: BestType.sectionTitle(context),
                        ),
                        const SizedBox(height: BestSpace.xs),
                        Text(
                          l10n.homeSourcesSubtitle,
                          style: BestType.body(context),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.sourcesManage,
                    onPressed: onManage,
                    icon: const Icon(Icons.tune_rounded),
                  ),
                  IconButton(
                    tooltip: l10n.homeAddSources,
                    onPressed: onAdd,
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: sources.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(BestSpace.xxl),
                        child: Text(
                          l10n.homeSourcesEmpty,
                          textAlign: TextAlign.center,
                          style: BestType.body(context),
                        ),
                      ),
                    )
                  : ListView.separated(
                      controller: controller,
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        BestLayout.gutter,
                        BestSpace.sm,
                        BestLayout.gutter,
                        BestSpace.lg,
                      ),
                      itemCount: sources.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: BestSpace.xs),
                      itemBuilder: (context, index) {
                        final source = sources[index];
                        final selected = source.id == current?.id;
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 2,
                          ),
                          tileColor: selected
                              ? theme.colorScheme.primary.withValues(
                                  alpha: 0.10,
                                )
                              : null,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(BestRadius.md),
                            side: BorderSide(
                              color: selected
                                  ? theme.colorScheme.primary.withValues(
                                      alpha: 0.65,
                                    )
                                  : theme.colorScheme.outlineVariant.withValues(
                                      alpha: 0.65,
                                    ),
                              width: selected ? 1.1 : 0.75,
                            ),
                          ),
                          leading: SourceAvatar(source: source),
                          title: Text(
                            source.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            [
                              homeKindOf(source) == HomeKind.watching
                                  ? l10n.kindAnime
                                  : l10n.kindManga,
                              if (source.language.trim().isNotEmpty)
                                source.language.toUpperCase(),
                            ].join(' · '),
                          ),
                          trailing: selected
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  color: theme.colorScheme.primary,
                                )
                              : null,
                          onTap: () => onSelected(source),
                        );
                      },
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  BestLayout.gutter,
                  BestSpace.sm,
                  BestLayout.gutter,
                  BestSpace.md,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onAdd,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(l10n.homeAddSources),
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
