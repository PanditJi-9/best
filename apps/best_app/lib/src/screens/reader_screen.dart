import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../extension_host.dart';
import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../navigation.dart';
import '../network.dart';
import '../ocr/bubble_overlay_widget.dart';
import '../ocr/ocr_client.dart';
import '../providers.dart';
import '../reader/auto_crop.dart';
import '../reader/filter_profiles.dart';
import '../reader/reader_a11y.dart';
import '../reader/reader_extras.dart';
import '../reader/reader_control_center.dart';
import '../reader/reader_extras_sheets.dart';
import '../reader/reader_gesture_lab.dart';
import '../reader/reader_insights.dart';
import '../reader/reader_page_lab.dart';
import '../reader/reader_perf_monitor.dart';
import '../reader/reader_share.dart';
import '../reader/reader_timer_lab.dart';
import '../reader/reader_typography_lab.dart';
import '../reader/region_translate.dart';
import '../reader/vertical_strip.dart';
import '../widgets/chapter_list_sheet.dart';
import '../widgets/reader_color_filter.dart';
import '../widgets/reader_controls_bar.dart';
import '../widgets/reader_gesture_viewport.dart';
import '../widgets/reader_page_grid.dart';
import '../widgets/reader_quick_dock.dart';
import '../widgets/reader_reading_hud.dart';
import '../widgets/reader_settings_sheet.dart';

class ReaderScreen extends ConsumerWidget {
  const ReaderScreen({
    super.key,
    required this.sourceId,
    required this.url,
    required this.unitUrl,
    this.startAtEnd = false,
    this.fromStart = false,
  });

  final String sourceId;
  final String url;
  final String unitUrl;
  final bool fromStart;

  /// Going *back* a chapter starts on its last page, the way a paper volume
  /// works. Without saved progress, opening it at page one would reverse the
  /// reading flow the person just asked for.
  final bool startAtEnd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final key = (sourceId: sourceId, url: url, unitUrl: unitUrl);
    final data = ref.watch(readerProvider(key));

    return data.when(
      loading: () => const Scaffold(
        backgroundColor: Color(0xFF0B0E14),
        body: Center(child: CircularProgressIndicator(color: Colors.white)),
      ),
      error: (error, stack) => Theme(
        data: bestTheme(Brightness.dark),
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
          ),
          backgroundColor: Colors.black,
          body: EmptyState(
            icon: Icons.broken_image_outlined,
            title: error is SourceNotInstalled
                ? l10n.sourceNotInstalledTitle
                : l10n.sourceError,
            body: error is SourceNotInstalled
                ? l10n.sourceNotInstalledBody
                : '$error',
            action: FilledButton.icon(
              onPressed: error is SourceNotInstalled
                  ? () => context.push(Routes.sources)
                  : () => ref.invalidate(readerProvider(key)),
              icon: Icon(
                error is SourceNotInstalled
                    ? Icons.extension_outlined
                    : Icons.refresh,
                size: 18,
              ),
              label: Text(
                error is SourceNotInstalled ? l10n.directoryTitle : l10n.retry,
              ),
            ),
          ),
        ),
      ),
      data: (reader) => _ReaderView(
        key: ValueKey(reader.unit.id),
        data: reader,
        startAtEnd: startAtEnd,
        fromStart: fromStart,
      ),
    );
  }
}

class _ReaderView extends ConsumerStatefulWidget {
  const _ReaderView({
    super.key,
    required this.data,
    this.startAtEnd = false,
    this.fromStart = false,
  });

  final ReaderData data;
  final bool startAtEnd;
  final bool fromStart;

  @override
  ConsumerState<_ReaderView> createState() => _ReaderViewState();
}

class _ReaderViewState extends ConsumerState<_ReaderView>
    with WidgetsBindingObserver {
  /// Readers replace each other when a chapter ends, and the old one is
  /// disposed *after* the new one starts. Restoring the system UI or releasing
  /// the wakelock on every dispose would therefore undo the new chapter.
  static int _openReaders = 0;

  PageController? _pagedController;
  ReaderPageLayout? _pagedLayout;
  ReaderDirection? _pagedDirection;
  ReaderMode? _lastMode;
  late final LibraryRepository _repository;
  final ItemScrollController _verticalController = ItemScrollController();
  final ScrollOffsetController _verticalOffsetController =
      ScrollOffsetController();
  final GlobalKey<ReaderGestureViewportState> _viewportKey = GlobalKey();
  final ItemPositionsListener _verticalPositions =
      ItemPositionsListener.create();
  late int _index;
  Timer? _saveTimer;
  Timer? _autoScrollTimer;

  /// Reading time is local activity, like pages. Count visible minutes in
  /// whole-minute steps so statistics and the streak include reading, not only
  /// video. A partial minute is carried into the next flush.
  Timer? _readingTimer;
  DateTime? _readingSince;
  int _pendingReadingSeconds = 0;

  /// Reading totals accumulated since this reader screen opened.
  int _sessionReadSeconds = 0;
  SharedPreferences? _readerPrefs;
  int _sessionPagesRead = 0;

  /// Gentle session timer, independent of activity tracking.
  Timer? _sessionTimer;
  Timer? _sleepTimer;
  int _sessionMinutes = 0;
  bool _sessionRunning = false;
  final ValueNotifier<int> _sessionRemaining = ValueNotifier<int>(0);

  /// Selected-region translation mode and its in-flight request guard.
  bool _regionMode = false;
  bool _regionTranslating = false;

  /// Share of the strip above the reading line, from 0 to 1. A notifier keeps
  /// scrolling from rebuilding the whole reader for a percentage.
  final ValueNotifier<double> _verticalProgress = ValueNotifier<double>(0);

  /// Current viewport zoom, kept out of setState so pinching only rebuilds the
  /// compact indicator instead of the whole reader chrome.
  final ValueNotifier<double> _zoomScale = ValueNotifier<double>(1.0);
  late double _autoScrollSpeed = ref.read(readerAutoScrollSpeedProvider);
  bool _autoScrolling = false;

  /// The furthest page reached in this session. Activity counts new ground
  /// only: flipping back and forth is one page read, not twenty.
  late int _furthest;

  List<MediaResource> get _resources => widget.data.resources;

  bool _showChrome = false;
  bool _localOcrReady = false;
  ScaffoldMessengerState? _messenger;
  bool _readerZoomed = false;
  bool _zoomedTapHintShown = false;
  bool _gestureInputLocked = false;
  bool _scrubbing = false;
  bool _freezeVerticalPositions = false;
  bool _manualScrollScheduled = false;
  bool _manualZoomScroll = false;
  double _pendingManualScroll = 0;
  int _navigationGestureRevision = 0;
  bool _awake = false;
  bool _openingUnit = false;
  bool _refreshingPartial = false;
  bool _unfinishedDownloadSeen = false;
  bool _restoreActivityBaseline = false;
  bool _restoringVerticalPosition = false;
  int _verticalRestoreRevision = 0;
  bool _dragStartedAtStart = false;
  bool _dragStartedAtEnd = false;
  double _edgeDrag = 0;
  double _verticalOverscroll = 0;

  AppSettings _effectiveReaderSettings(AppSettings base) {
    if (ref.read(readerProfilesProvider).containsKey(widget.data.media.id)) {
      return base;
    }
    final prefs = ref.read(preferencesProvider);
    var resolved = base;
    final longStrip = _isLongStripMedia(widget.data.media);
    if (longStrip && prefs?.containsKey('reader_mode') != true) {
      resolved = resolved.copyWith(readerMode: ReaderMode.vertical);
    } else if (!longStrip &&
        widget.data.media.kind == MediaKind.manga &&
        prefs?.containsKey('reader_direction') != true) {
      resolved = resolved.copyWith(readerDirection: ReaderDirection.rtl);
    }
    return resolved;
  }

  AppSettings get _readerSettings => _effectiveReaderSettings(
    ref.read(readerSettingsForProvider(widget.data.media.id)),
  );
  ReaderSettingsController get _readerController =>
      ref.read(readerSettingsControllerProvider(widget.data.media.id));
  ReaderColorFilter get _colorFilter => _filterFrom(_readerSettings);

  bool _readerPrefBool(String key, {required bool fallback}) =>
      ref.read(preferencesProvider)?.getBool(key) ?? fallback;
  String _readerPrefString(String key, {required String fallback}) =>
      ref.read(preferencesProvider)?.getString(key) ?? fallback;

  Duration get _saveDebounceDuration {
    final value = _readerPrefString(
      ReaderPrefKeys.saveDebounce,
      fallback: ReaderPrefKeys.debounceBalanced,
    );
    if (value == ReaderPrefKeys.debounceFast) {
      return const Duration(milliseconds: 160);
    }
    if (value == ReaderPrefKeys.debounceRelaxed) {
      return const Duration(milliseconds: 600);
    }
    return const Duration(milliseconds: 320);
  }

  int get _lastVisiblePage => _pagedLayout?.lastVisiblePage(_index) ?? _index;

  /// Decode scans once at twice the display width instead of their full source
  /// size. Zooming then magnifies the pixels that are already decoded; it must
  /// never swap the image provider and make the page look like it reloaded.
  /// Original size is the exception: it exists to inspect the whole scan, so
  /// it keeps the full resolution. Returns null for that full decode.
  /// Data saver decodes once at display width and caps the long edge lower.
  int? get _decodeWidth {
    final settings = _readerSettings;
    return computeReaderDecodeWidth(
      context,
      fit: settings.readerFit,
      continuous: settings.readerMode == ReaderMode.vertical,
      prefs: ref.read(preferencesProvider),
    );
  }

  int get _chapterTotal {
    final expected = widget.data.totalPages ?? _resources.length;
    return expected > _resources.length ? expected : _resources.length;
  }

  bool get _atAvailableEnd =>
      _resources.isNotEmpty && _lastVisiblePage >= _resources.length - 1;
  bool get _atEnd =>
      !widget.data.partial &&
      _resources.isNotEmpty &&
      _lastVisiblePage >= _chapterTotal - 1;

  /// Pages already handed to the cache this session. Preloading the same page
  /// on every scroll tick would be wasted work.
  final Set<int> _prefetched = <int>{};
  final Set<int> _ocrPrefetched = <int>{};

  void _toggleChrome() {
    if (_gestureInputLocked || ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    setState(() => _showChrome = !_showChrome);
  }

  /// Reading can dismiss the menu once, but can never bring it back. Only a
  /// confirmed tap or the menu shortcut changes hidden chrome to visible.
  void _hideChromeForReading() {
    if (!mounted || !_showChrome || _scrubbing) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    setState(() => _showChrome = false);
  }

  void _onViewportInputLock(bool locked) {
    _gestureInputLocked = locked;
    if (locked) {
      _stopAutoScroll();
      _navigationGestureRevision++;
      _edgeDrag = 0;
      _verticalOverscroll = 0;
      if (_pagedLayout != null && (_pagedController?.hasClients ?? false)) {
        _pagedController!.jumpToPage(_pagedLayout!.viewForPage(_index));
      }
    } else if (_manualZoomScroll) {
      _freezeVerticalPositions = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onVerticalPositions();
      });
    }
  }

  void _onViewportZoom(ReaderZoomChange change) {
    _readerZoomed = change.scale > 1.02;
    if ((change.scale - _zoomScale.value).abs() >= 0.005 ||
        (change.scale - 1.0).abs() <= 0.005) {
      _zoomScale.value = change.scale;
    }
    if (!change.preserveContent) {
      _freezeVerticalPositions = false;
      return;
    }
    // Constant viewport layout size lets the GPU Matrix4 transform hold the
    // exact focal point under the fingers with zero relayout or scroll-anchor
    // feedback jitter on every pinch/double-tap frame.
  }

  void _onViewportZoomEnd() {
    _freezeVerticalPositions = false;
    if (_manualZoomScroll && !_gestureInputLocked) {
      _freezeVerticalPositions = false;
      _manualZoomScroll = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onVerticalPositions();
      });
    }
  }

  void _onManualViewportScroll(double offset) {
    if (_readerSettings.readerMode != ReaderMode.vertical) return;
    _manualZoomScroll = true;
    _pendingManualScroll += offset;
    if (_manualScrollScheduled) return;
    _manualScrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _manualScrollScheduled = false;
      if (!mounted || !_verticalController.isAttached) return;
      final scroll = _pendingManualScroll;
      _pendingManualScroll = 0;
      unawaited(() async {
        try {
          await _verticalOffsetController.animateScroll(
            offset: scroll,
            duration: const Duration(milliseconds: 1),
          );
        } catch (_) {
          // The reader can be closed between the pointer and this frame.
        }
        if (!mounted || _gestureInputLocked) return;
        _freezeVerticalPositions = false;
        _onVerticalPositions();
      }());
    });
  }

  void _updateFilter(ReaderColorFilter filter) {
    _readerController.setReaderFilter(
      mode: filter.mode.name,
      brightness: filter.customBrightnessOffset,
    );
  }

  void _showColorFilterSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(BestRadius.sheet),
        ),
      ),
      builder: (context) => ReaderColorFilterSheet(
        filter: _colorFilter,
        onChanged: _updateFilter,
      ),
    );
  }

  bool get _cropEnabled => ReaderExtrasStore.prefBool(
    ref.read(preferencesProvider),
    ReaderExtrasStore.cropEnabledKey,
    fallback: false,
  );

  bool get _autoCrop => ReaderExtrasStore.prefBool(
    ref.read(preferencesProvider),
    ReaderExtrasStore.autoCropKey,
    fallback: true,
  );

  bool get _smartWebtoon => ReaderExtrasStore.prefBool(
    ref.read(preferencesProvider),
    ReaderExtrasStore.smartWebtoonKey,
    fallback: false,
  );

  double get _cropMargin => ReaderExtrasStore.prefDouble(
    ref.read(preferencesProvider),
    ReaderExtrasStore.cropMarginKey,
    fallback: 0.06,
  ).clamp(0.02, 0.18).toDouble();

  String _unitTitleForStore() {
    final title = widget.data.unit.title.trim();
    if (title.isNotEmpty) return title;
    return widget.data.media.displayTitle;
  }

  Future<void> _rememberPosition({int? page}) async {
    final prefs = ref.read(preferencesProvider);
    if (prefs == null) return;
    await ReaderExtrasStore.rememberPosition(
      prefs,
      widget.data.media.id,
      ReaderRecentPosition(
        unitId: widget.data.unit.id,
        unitUrl: widget.data.unit.url,
        unitTitle: _unitTitleForStore(),
        page: page ?? _index,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  void _initSession() {
    final prefs = ref.read(preferencesProvider);
    final bool hasExtraGoal =
        prefs?.containsKey(ReaderExtrasStore.sessionMinutesKey) ?? false;
    final bool hasLabGoal =
        prefs?.containsKey(ReaderTimerLabStore.goalKey) ?? false;
    // Legacy behaviour stays untouched when neither a session length nor a
    // timer-lab goal has been stored: the timer remains off by default.
    final int minutes = hasExtraGoal
        ? ReaderExtrasStore.prefInt(
            prefs,
            ReaderExtrasStore.sessionMinutesKey,
            fallback: 0,
          )
        : hasLabGoal
        ? ReaderTimerLabStore.goalMinutes(prefs)
        : 0;
    if (minutes > 0) {
      _sessionMinutes = minutes;
      _startSessionTimer(seconds: minutes * 60);
    }
    _syncSleepTimer(prefs);
  }

  void _syncSleepTimer(SharedPreferences? prefs) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    final sleepMinutes = ReaderTimerLabStore.sleepMinutes(prefs);
    if (sleepMinutes <= 0) return;
    _sleepTimer = Timer(Duration(minutes: sleepMinutes), () {
      if (!mounted) return;
      _stopAutoScroll();
      final isAr = Localizations.localeOf(context).languageCode == 'ar';
      _showReaderMessage(
        isAr ? 'انتهى مؤقت النوم' : 'Sleep timer finished',
      );
    });
  }

  /// True when the page-motion lab explicitly saved a setting, so the reader
  /// can keep its original timing until the user opts into the lab.
  bool _hasPageMotionPref() {
    final prefs = ref.read(preferencesProvider);
    if (prefs == null) return false;
    return prefs.containsKey(ReaderPageLabStore.transitionKey) ||
        prefs.containsKey(ReaderPageLabStore.speedKey) ||
        prefs.containsKey(ReaderPageLabStore.turnAnimationKey) ||
        prefs.containsKey(ReaderPageLabStore.reduceMotionKey);
  }

  Duration _pageTurnDuration() {
    final prefs = ref.read(preferencesProvider);
    if (prefs == null || !_hasPageMotionPref()) return BestMotion.fast;
    return ReaderPageLabStore.transitionDuration(prefs);
  }

  bool _pageTurnNoMotion() {
    final prefs = ref.read(preferencesProvider);
    if (prefs == null || !_hasPageMotionPref()) return false;
    return !ReaderPageLabStore.turnAnimation(prefs) ||
        ReaderPageLabStore.reduceMotion(prefs) ||
        ReaderPageLabStore.transition(prefs) ==
            ReaderPageLabStore.transitionNone ||
        ReaderPageLabStore.transitionDuration(prefs) == Duration.zero;
  }

  bool _pageTurnHapticEnabled() {
    if (!_readerPrefBool(ReaderPrefKeys.pageTurnHaptic, fallback: true)) {
      return false;
    }
    return ReaderGestureLabStore.hapticEnabled(ref.read(preferencesProvider));
  }

  ReaderTapZoneSize _labTapZoneSize(String name) => switch (name) {
    ReaderGestureLabStore.tapNarrow => ReaderTapZoneSize.small,
    ReaderGestureLabStore.tapWide => ReaderTapZoneSize.large,
    _ => ReaderTapZoneSize.medium,
  };

  void _startSessionTimer({required int seconds}) {
    _sessionTimer?.cancel();
    _sessionTimer = null;
    if (seconds <= 0) return;
    _sessionRemaining.value = seconds;
    _sessionRunning = true;
    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        _sessionTimer?.cancel();
        return;
      }
      final next = _sessionRemaining.value - 1;
      if (next <= 0) {
        _sessionRemaining.value = 0;
        _sessionTimer?.cancel();
        _sessionTimer = null;
        _sessionRunning = false;
        _showSessionBreakReminder();
        return;
      }
      _sessionRemaining.value = next;
    });
  }

  void _showSessionBreakReminder() {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 12),
          content: Text(l10n.readerSessionBreakDue),
          action: SnackBarAction(
            label: l10n.readerSessionContinue,
            onPressed: () {
              if (!mounted) return;
              _startSessionTimer(seconds: _sessionMinutes * 60);
            },
          ),
        ),
      );
  }

  void _setSessionMinutes(int minutes) {
    unawaited(
      ReaderExtrasStore.setInt(
        ref.read(preferencesProvider),
        ReaderExtrasStore.sessionMinutesKey,
        minutes,
      ),
    );
    _sessionMinutes = minutes;
    _sessionTimer?.cancel();
    _sessionTimer = null;
    if (minutes > 0) {
      _startSessionTimer(seconds: minutes * 60);
    } else {
      _sessionRunning = false;
      _sessionRemaining.value = 0;
    }
  }

  void _toggleSession() {
    if (_sessionMinutes <= 0) return;
    if (_sessionRunning) {
      _sessionTimer?.cancel();
      _sessionTimer = null;
      _sessionRunning = false;
      return;
    }
    final remaining = _sessionRemaining.value;
    _startSessionTimer(
      seconds: remaining > 0 ? remaining : _sessionMinutes * 60,
    );
  }

  void _resetSession() {
    _sessionTimer?.cancel();
    _sessionTimer = null;
    _sessionRunning = false;
    _sessionRemaining.value = _sessionMinutes > 0 ? _sessionMinutes * 60 : 0;
  }

  void _resetSessionStats() {
    if (!mounted) return;
    setState(() {
      _sessionReadSeconds = 0;
      _sessionPagesRead = 0;
    });
  }

  void _setRegionMode(bool value) {
    if (_regionMode == value) return;
    setState(() => _regionMode = value);
    if (value) {
      _resetViewportZoom();
      _hideChromeForReading();
    }
  }

  void _onRegionSelected(Rect normalized, Uint8List? bytes) {
    if (bytes == null || bytes.isEmpty) {
      _showReaderMessage(
        AppLocalizations.of(context).readerRegionTranslateFailed,
      );
      return;
    }
    unawaited(_translateRegion(normalized, bytes));
  }

  Future<void> _translateRegion(Rect normalized, Uint8List bytes) async {
    if (_regionTranslating) return;
    final l10n = AppLocalizations.of(context);
    _regionTranslating = true;
    if (mounted) setState(() {});
    try {
      final bubbles = await translateRegion(
        pageBytes: bytes,
        normalized: normalized,
        seriesOrigin: widget.data.media.displayTitle,
      );
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(BestRadius.sheet),
          ),
        ),
        builder: (_) => ReaderRegionResultSheet(bubbles: bubbles),
      );
    } catch (_) {
      if (!mounted) return;
      _showReaderMessage(l10n.readerRegionTranslateFailed);
    } finally {
      _regionTranslating = false;
      if (mounted) setState(() {});
    }
  }

  void _showReaderMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _showExtrasSheet() {
    unawaited(_rememberPosition());
    _flushReadingTime();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(BestRadius.sheet),
        ),
      ),
      builder: (sheetContext) => ReaderExtrasSheet(
        regionMode: _regionMode,
        onRegionModeChanged: _setRegionMode,
        sessionMinutes: _sessionMinutes,
        sessionRunning: _sessionRunning,
        sessionRemaining: _sessionRemaining,
        onSessionMinutesChanged: _setSessionMinutes,
        onSessionToggle: _toggleSession,
        onSessionReset: _resetSession,
        onSessionStatsReset: _resetSessionStats,
        sessionElapsedSeconds: _sessionReadSeconds,
        sessionPagesRead: _sessionPagesRead,
        currentPage: _index + 1,
        totalPages: _chapterTotal,
        onOpenNotes: _showNotesSheet,
        onOpenJump: _showJumpSheet,
        onOpenReadAloud: _openReadAloud,
        onSharePage: _sharePageImage,
        onChanged: () {
          if (mounted) setState(() {});
        },
      ),
    );
  }

  void _showNotesSheet() {
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(BestRadius.sheet),
        ),
      ),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: ReaderNotesSheet(
          mediaId: widget.data.media.id,
          unitId: widget.data.unit.id,
          unitUrl: widget.data.unit.url,
          unitTitle: _unitTitleForStore(),
          page: _index,
          onJump: _jumpToNote,
          onShareNote: (text) => unawaited(_shareExcerpt(text)),
        ),
      ),
    );
  }

  void _showJumpSheet() {
    if (!mounted) return;
    unawaited(_rememberPosition());
    final recents = ReaderExtrasStore.loadRecents(
      ref.read(preferencesProvider),
      widget.data.media.id,
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(BestRadius.sheet),
        ),
      ),
      builder: (sheetContext) => ReaderJumpSheet(
        currentPage: _index + 1,
        totalPages: _chapterTotal,
        recents: recents,
        onJump: (page) => _jumpToPage(page, offerUndo: false),
        onOpenRecent: _openRecent,
        onOpenChapters: _showChaptersSheet,
      ),
    );
  }

  void _openReadAloud() {
    if (!mounted) return;
    final index = _index;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(BestRadius.sheet),
        ),
      ),
      builder: (_) =>
          ReaderReadAloudLoader(load: () => _loadPageBubbles(index)),
    );
  }

  Future<List<Bubble>> _loadPageBubbles(int index) async {
    if (index < 0 || index >= _resources.length) return const <Bubble>[];
    final repository = ref.read(repositoryProvider);
    PageOcrResult? cached;
    try {
      cached = await repository.getPageOcr(widget.data.unit.id, index);
    } catch (_) {
      cached = null;
    }
    if (cached != null &&
        cached.imageWidth > 0 &&
        cached.imageHeight > 0 &&
        cached.bubbles.isNotEmpty) {
      return cached.bubbles;
    }
    if (!ref.read(settingsProvider).ocrTranslationEnabled) {
      return cached?.bubbles ?? const <Bubble>[];
    }
    final bytes = await _readResourceBytes(_resources[index]);
    if (bytes == null || bytes.isEmpty) {
      return cached?.bubbles ?? const <Bubble>[];
    }
    try {
      final result = await ref
          .read(ocrClientProvider)
          .processAndTranslatePage(
            unitId: widget.data.unit.id,
            pageIndex: index,
            imageBytes: bytes,
            seriesOrigin: widget.data.media.displayTitle,
            chapterLanguage: widget.data.unit.language,
            seriesId: widget.data.media.id,
            dbPath: ref.read(databasePathProvider),
          );
      if (result.imageWidth <= 0 || result.imageHeight <= 0) {
        return cached?.bubbles ?? const <Bubble>[];
      }
      return result.bubbles;
    } catch (_) {
      return cached?.bubbles ?? const <Bubble>[];
    }
  }

  Future<Uint8List?> _readResourceBytes(MediaResource resource) async {
    if (resource is FileResource) {
      try {
        return await File(resource.path).readAsBytes();
      } catch (_) {
        return null;
      }
    }
    if (resource is ImageResource) {
      final cache = ref.read(pageImageCacheProvider);
      final memory = cache.memoryBytes(resource);
      if (memory != null && memory.isNotEmpty) return memory;
      final source = extensionSourceIdOf(widget.data.media.ref.sourceId);
      try {
        if (source != null) {
          final host = ref.read(extensionHostProvider);
          return await cache.loadWith(
            resource,
            () => host.imageBytes(
              source,
              resource.url,
              headers: resource.headers,
            ),
          );
        }
        return await cache.load(resource);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  MediaUnit? _findUnit(String unitId, String unitUrl) {
    for (final unit in widget.data.units) {
      if (unit.id == unitId) return unit;
    }
    if (unitUrl.isNotEmpty) {
      for (final unit in widget.data.units) {
        if (unit.url == unitUrl) return unit;
      }
    }
    return null;
  }

  void _jumpToNote(ReaderNote note) {
    if (note.unitId == widget.data.unit.id) {
      _jumpToPage(note.page, offerUndo: false);
      return;
    }
    final unit = _findUnit(note.unitId, note.unitUrl);
    if (unit != null) unawaited(_jumpToUnitPage(unit, note.page));
  }

  void _openRecent(ReaderRecentPosition recent) {
    if (recent.unitId == widget.data.unit.id) {
      _jumpToPage(recent.page, offerUndo: false);
      return;
    }
    final unit = _findUnit(recent.unitId, recent.unitUrl);
    if (unit != null) unawaited(_jumpToUnitPage(unit, recent.page));
  }

  Future<void> _jumpToUnitPage(MediaUnit unit, int page) async {
    if (!mounted) return;
    if (unit.id == widget.data.unit.id) {
      _jumpToPage(page, offerUndo: false);
      return;
    }
    await ReaderExtrasStore.setPendingJump(
      ref.read(preferencesProvider),
      unit.id,
      page,
    );
    if (!mounted) return;
    _openUnit(unit);
  }

  Future<void> _sharePageImage() async {
    final l10n = AppLocalizations.of(context);
    final index = _index;
    if (index < 0 || index >= _resources.length) return;
    try {
      final bytes = await _readResourceBytes(_resources[index]);
      await shareReaderCard(
        workTitle: widget.data.media.displayTitle,
        chapterTitle: _unitTitleForStore(),
        pageLabel: _pagePositionLabel(l10n, index),
        pageBytes: bytes,
      );
    } catch (_) {
      if (!mounted) return;
      _showReaderMessage(l10n.readerShareFailed);
    }
  }

  Future<void> _shareExcerpt(String excerpt) async {
    final l10n = AppLocalizations.of(context);
    try {
      await shareReaderCard(
        workTitle: widget.data.media.displayTitle,
        chapterTitle: _unitTitleForStore(),
        pageLabel: _pagePositionLabel(l10n),
        excerpt: excerpt,
      );
    } catch (_) {
      if (!mounted) return;
      _showReaderMessage(l10n.readerShareFailed);
    }
  }

  void _showReaderSettings() {
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(BestRadius.sheet),
          ),
        ),
        builder: (context) => ReaderSettingsSheet(
          media: widget.data.media,
          unit: widget.data.unit,
          onOpenControlCenter: _showControlCenter,
          onOpenChapters: _showChaptersSheet,
          onOpenColorFilter: _showColorFilterSheet,
          onOpenPageGrid: () => _showPageGrid(),
          onOpenBookmarks: _showBookmarks,
          onOpenShortcuts: _showShortcutsSheet,
          onRetranslatePage: _retranslateCurrentPage,
          onChanged: () {
            if (mounted) setState(() {});
          },
        ),
      ).whenComplete(() {
        if (mounted) setState(() {});
      }),
    );
  }

  void _showControlCenter() {
    unawaited(_rememberPosition());
    _flushReadingTime();
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(BestRadius.sheet),
          ),
        ),
        builder: (sheetContext) => ReaderControlCenterSheet(
          media: widget.data.media,
          unit: widget.data.unit,
          currentPage: _index,
          totalPages: _chapterTotal,
          bookmarked:
              (ref.read(readerBookmarksProvider)[widget.data.unit.id] ??
                      const <int>[])
                  .contains(_index),
          autoScrolling: _autoScrolling,
          autoScrollSpeedLabel: _autoScrollSpeedLabel,
          sessionElapsedSeconds: _sessionReadSeconds,
          sessionPagesRead: _sessionPagesRead,
          hasPreviousUnit: _previousUnit != null,
          hasNextUnit: _nextUnit != null && !widget.data.partial,
          onJump: (index) => _jumpToPage(index),
          onPreviousUnit: _openPreviousUnit,
          onNextUnit: _openNextUnit,
          onOpenJump: _showJumpSheet,
          onOpenPageGrid: () => _showPageGrid(),
          onOpenBookmarks: _showBookmarks,
          onOpenChapters: _showChaptersSheet,
          onOpenNotes: _showNotesSheet,
          onOpenExtras: _showExtrasSheet,
          onOpenSettings: _showReaderSettings,
          onOpenShortcuts: _showShortcutsSheet,
          onOpenColorFilter: _showColorFilterSheet,
          onSharePage: () => unawaited(_sharePageImage()),
          onReadAloud: _openReadAloud,
          onToggleBookmark: _toggleBookmark,
          onToggleMode: _toggleMode,
          onToggleDirection: _toggleDirection,
          onToggleAutoScroll: _toggleAutoScroll,
          onCycleAutoScrollSpeed: _cycleAutoScrollSpeed,
          onResetZoom: _resetViewportZoom,
          onRetranslate: _retranslateCurrentPage,
          onChanged: () {
            if (mounted) setState(() {});
          },
        ),
      ).whenComplete(() {
        if (mounted) setState(() {});
      }),
    );
  }

  void _showShortcutsSheet() {
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(BestRadius.sheet),
        ),
      ),
      builder: (context) => const ReaderShortcutsSheet(),
    );
  }

  void _retranslateCurrentPage() {
    final unitId = widget.data.unit.id;
    final pageIndex = _index;
    _ocrPrefetched.remove(pageIndex);
    setState(_ocrPrefetched.clear);
    BestHaptics.confirm();
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    _showReaderMessage(
      isAr ? 'تمت جدولة إعادة ترجمة الصفحة' : 'Re-translating current page',
    );
    unawaited(() async {
      await ref.read(repositoryProvider).deletePageOcr(unitId, pageIndex);
      MangaTranslationPipeline.clearMemoryCache();
      if (mounted) _readerRetranslateEpoch.value++;
    }());
  }

  void _showPageGrid({bool bookmarksOnly = false}) {
    if (_resources.isEmpty) return;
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
      builder: (sheetContext) => ReaderPageGridSheet(
        resources: _resources,
        unitId: widget.data.unit.id,
        current: _index,
        totalPages: widget.data.partial && widget.data.totalPages == null
            ? 0
            : _chapterTotal,
        initialBookmarksOnly: bookmarksOnly,
        onSelected: (index) {
          Navigator.of(sheetContext).pop();
          _jumpToPage(index);
        },
      ),
    );
  }

  void _showBookmarks() => _showPageGrid(bookmarksOnly: true);

  void _resetViewportZoom() {
    _viewportKey.currentState?.reset();
    _zoomScale.value = 1.0;
    unawaited(HapticFeedback.selectionClick());
  }

  void _jumpToPage(int index, {bool offerUndo = true}) {
    _stopAutoScroll();
    final total = _resources.length;
    if (total == 0) return;
    final previous = _index;
    _viewportKey.currentState?.reset();
    final target = index.clamp(0, total - 1);
    if (target != _index) setState(() => _index = target);
    if (_readerSettings.readerMode == ReaderMode.vertical) {
      if (_verticalController.isAttached) {
        _verticalController.jumpTo(index: target);
      }
    } else if (_pagedController?.hasClients ?? false) {
      _pagedController!.jumpToPage(_pagedLayout!.viewForPage(target));
    }
    _markRead(_lastVisiblePage);
    _saveNow();
    _precacheAround(_lastVisiblePage);
    unawaited(_rememberPosition(page: target));
    if (offerUndo && target != previous) _offerJumpUndo(previous);
  }

  /// A scrub or page-grid jump can overshoot. Offer a one-tap way back instead
  /// of making the reader hunt for the page they just left.
  void _offerJumpUndo(int page) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          content: Text(l10n.readerBackToPage(page + 1)),
          action: SnackBarAction(
            label: l10n.undo,
            onPressed: () {
              if (mounted) _jumpToPage(page, offerUndo: false);
            },
          ),
        ),
      );
  }

  void _toggleBookmark() {
    if (_resources.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final bookmarks = ref.read(readerBookmarksProvider);
    final wasMarked = (bookmarks[widget.data.unit.id] ?? const <int>[])
        .contains(_index);
    ref
        .read(readerBookmarksProvider.notifier)
        .toggle(widget.data.unit.id, _index);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(milliseconds: 1300),
          content: Text(
            wasMarked
                ? l10n.readerBookmarkRemoved
                : l10n.readerBookmarkAdded(_index + 1),
          ),
        ),
      );
  }

  void _toggleDirection() {
    final next = _readerSettings.readerDirection.isRtl
        ? ReaderDirection.ltr
        : ReaderDirection.rtl;
    _readerController.setReaderDirection(next);
    unawaited(HapticFeedback.selectionClick());
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final label = next.isRtl
        ? l10n.readerDirectionRtl
        : l10n.readerDirectionLtr;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(milliseconds: 1300),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 112),
          content: Text('${l10n.readerDirection} · $label'),
        ),
      );
  }

  void _toggleMode() {
    _stopAutoScroll();
    final current = _readerSettings.readerMode;
    _readerController.setReaderMode(
      current == ReaderMode.paged ? ReaderMode.vertical : ReaderMode.paged,
    );
    // The new layout keeps the same scan bytes, but its neighbours may never
    // have been decoded. Warm them now so the first scrolls after a switch do
    // not each wait for a fresh decode.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _precacheAround(_index);
    });
    unawaited(HapticFeedback.selectionClick());
  }

  String? get _autoScrollSpeedLabel => autoScrollSpeedLabel(_autoScrollSpeed);

  /// Long-pressing the auto-scroll button steps through 1x, 2x, 3x and 0.5x.
  void _cycleAutoScrollSpeed() {
    final next = nextAutoScrollSpeed(_autoScrollSpeed);
    setState(() => _autoScrollSpeed = next);
    ref.read(readerAutoScrollSpeedProvider.notifier).setSpeed(next);
    unawaited(HapticFeedback.selectionClick());
  }

  /// Continuous mode can crawl at reading speed, one line at a time. It is a
  /// deliberate mode: any drag, pinch, page jump or chapter change gives the
  /// reader their hands back instead of fighting an invisible motor.
  void _toggleAutoScroll() {
    if (_autoScrolling) {
      _stopAutoScroll();
      return;
    }
    if (_resources.isEmpty ||
        _readerSettings.readerMode != ReaderMode.vertical) {
      return;
    }
    _autoScrollTimer?.cancel();
    setState(() => _autoScrolling = true);
    unawaited(HapticFeedback.selectionClick());
    _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 50), (
      timer,
    ) {
      if (!mounted || !_autoScrolling) {
        timer.cancel();
        return;
      }
      if (!_verticalController.isAttached) return;
      unawaited(() async {
        try {
          await _verticalOffsetController.animateScroll(
            offset: 2 * _autoScrollSpeed,
            duration: const Duration(milliseconds: 52),
          );
        } catch (_) {
          // A chapter or layout can replace the list while the timer fires.
        }
      }());
    });
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    if (!_autoScrolling) return;
    _autoScrolling = false;
    if (!mounted) return;
    // Scroll notifications can arrive during layout; repaint the pause icon on
    // the next frame without marking the tree dirty mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_autoScrolling) setState(() {});
    });
  }

  void _showChaptersSheet() {
    final units = widget.data.units;
    if (units.isEmpty) return;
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
        currentUnitId: widget.data.unit.id,
        workTitle: widget.data.media.displayTitle,
        onSelected: (unit) {
          Navigator.of(sheetContext).pop();
          _openUnit(unit);
        },
      ),
    );
  }

  /// Replaces the route so a chapter does not stack dozens of readers on the
  /// back stack, and saves the current page before the old state is disposed.
  void _openUnit(MediaUnit unit, {bool startAtEnd = false}) {
    if (!mounted || _openingUnit) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _stopAutoScroll();
    _openingUnit = true;
    unawaited(_rememberPosition());
    _saveNow();
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.pushReplacement(
        Routes.reader(
          sourceId: widget.data.media.ref.sourceId,
          url: widget.data.media.ref.url,
          unitUrl: unit.url,
          atEnd: startAtEnd,
        ),
      );
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ReaderScreen(
          sourceId: widget.data.media.ref.sourceId,
          url: widget.data.media.ref.url,
          unitUrl: unit.url,
          startAtEnd: startAtEnd,
        ),
      ),
    );
  }

  int get _unitIndex =>
      widget.data.units.indexWhere((unit) => unit.id == widget.data.unit.id);

  MediaUnit? get _previousUnit {
    final index = _unitIndex;
    if (index <= 0) return null;
    return widget.data.units[index - 1];
  }

  MediaUnit? get _nextUnit {
    final index = _unitIndex;
    if (index < 0 || index >= widget.data.units.length - 1) return null;
    return widget.data.units[index + 1];
  }

  /// The chapter the strip's end card offers. A partly offline chapter offers
  /// none, the rule the control bar and auto-advance already follow, so the end
  /// of the loaded pages cannot skip the missing ones.
  MediaUnit? get _stripEndUnit => widget.data.partial ? null : _nextUnit;

  void _openPreviousUnit() {
    final previous = _previousUnit;
    if (previous == null) return;
    _openUnit(previous, startAtEnd: true);
  }

  void _openNextUnit() {
    if (widget.data.partial) {
      _showPartialWarning();
      return;
    }
    final next = _nextUnit;
    if (next == null) return;
    _openUnit(next);
  }

  void _showPartialWarning() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context).readerPartialOffline),
      ),
    );
  }

  /// The outer thirds turn a page; the middle third toggles the controls. In a
  /// right-to-left chapter the forward zone is the left side, matching the way
  /// the pages themselves move.
  void _handleTap(Offset position, double width) {
    if (_regionMode ||
        _gestureInputLocked ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final settings = _readerSettings;
    final prefs = ref.read(preferencesProvider);
    if (settings.readerMode == ReaderMode.vertical ||
        !settings.readerTapZones ||
        !ReaderGestureLabStore.tapZonesEnabled(prefs)) {
      _toggleChrome();
      return;
    }
    final dx = position.dx;
    final bool hasLabZoneSize =
        prefs?.containsKey(ReaderGestureLabStore.tapZoneSizeKey) ?? false;
    final ReaderTapZoneSize zones = hasLabZoneSize
        ? _labTapZoneSize(ReaderGestureLabStore.tapZoneSizeName(prefs))
        : settings.readerTapZoneSize;
    // Enlarged scans are inspected by panning (Yomihon smart pan-tap): edge
    // taps pan toward that edge before turning the page; the centre remains
    // the explicit menu target.
    if (_readerZoomed) {
      if (dx >= width * zones.middleStart && dx <= width * zones.middleEnd) {
        _toggleChrome();
      } else {
        final viewport = _viewportKey.currentState;
        if (viewport != null) {
          final panX = dx < width * zones.middleStart
              ? width * 0.55
              : -width * 0.55;
          viewport.panBy(Offset(panX, 0));
          if (ReaderGestureLabStore.hapticEnabled(prefs)) {
            BestHaptics.tab();
          }
        }
        _showZoomedTapHint();
      }
      return;
    }
    var leftDelta = settings.readerDirection.isRtl ? 1 : -1;
    var rightDelta = -leftDelta;
    if (ReaderGestureLabStore.invertHorizontal(prefs)) {
      leftDelta = -leftDelta;
      rightDelta = -rightDelta;
    }
    if (ReaderGestureLabStore.mirrorTapEnabled(prefs)) {
      final swap = leftDelta;
      leftDelta = rightDelta;
      rightDelta = swap;
    }
    if (dx < width * zones.middleStart) {
      _turnPage(leftDelta);
    } else if (dx > width * zones.middleEnd) {
      _turnPage(rightDelta);
    } else {
      _toggleChrome();
    }
  }

  /// One gentle explanation per reader when an edge tap cannot turn a page
  /// because the scan is zoomed. The badge in the corner resets the zoom.
  void _showZoomedTapHint() {
    if (_zoomedTapHintShown || !mounted) return;
    _zoomedTapHintShown = true;
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          content: Text(l10n.readerZoomedTapHint),
          action: SnackBarAction(
            label: l10n.readerZoomReset,
            onPressed: _resetViewportZoom,
          ),
        ),
      );
  }

  void _turnPage(int delta) {
    if (_readerZoomed || _gestureInputLocked) return;
    final layout = _pagedLayout;
    if (layout == null || layout.viewCount == 0 || _openingUnit) return;
    final current = layout.viewForPage(_index);
    final target = (current + delta).clamp(0, layout.viewCount - 1);
    if (target == current) {
      // At the edge, the same forward gesture continues the story instead of
      // dead-ending on a static page. Backward starts the previous chapter on
      // its last page, so the reading direction is preserved.
      if (delta > 0) {
        _openNextUnit();
      } else {
        _openPreviousUnit();
      }
      return;
    }
    if (_pageTurnHapticEnabled()) {
      unawaited(switch (ReaderA11yStore.hapticStrength(
        ref.read(preferencesProvider),
      )) {
        ReaderA11yStore.hapticLight => HapticFeedback.lightImpact(),
        ReaderA11yStore.hapticStrong => HapticFeedback.heavyImpact(),
        _ => HapticFeedback.selectionClick(),
      });
    }
    if (_readerPrefBool(ReaderPrefKeys.pageTurnImmediate, fallback: false) ||
        _pageTurnNoMotion()) {
      _pagedController?.jumpToPage(target);
    } else {
      _pagedController?.animateToPage(
        target,
        duration: _pageTurnDuration(),
        curve: BestMotion.curve,
      );
    }
    _hideChromeForReading();
  }

  Future<void> _setAwake(bool enabled) async {
    if (_awake == enabled) return;
    _awake = enabled;
    try {
      await WakelockPlus.toggle(enable: enabled);
    } catch (_) {
      // A platform without the plugin still reads; only the screen sleeps.
    }
  }

  ReaderColorFilter _filterFrom(AppSettings settings) {
    final mode = ReaderColorFilterMode.values.firstWhere(
      (candidate) => candidate.name == settings.readerFilterMode,
      orElse: () => ReaderColorFilterMode.none,
    );
    final profile = ReaderFilterProfiles.load(
      ref.read(preferencesProvider),
    )[mode.name];
    return ReaderColorFilter(
      mode: mode,
      customBrightnessOffset:
          (profile?.brightness ??
                  (mode == ReaderColorFilterMode.none
                      ? 0
                      : settings.readerBrightness))
              .clamp(-75, 0)
              .toInt(),
      tintIntensity: profile?.intensity ?? 0.35,
      contrast: profile?.contrast ?? 1.0,
      warmth: profile?.warmth ?? 0.0,
    );
  }

  /// Warm the disk cache and the decoded image cache around the current page.
  ///
  /// Ordinary image URLs and extension pages are both written to
  /// [PageImageCache]. Extension pages use the host's signed response through
  /// [PageImageCache.loadWith], so the warm-up never issues a second,
  /// differently-signed request. Bytes are then decoded at the same stable
  /// width the page will use, so the next swipe or mode switch paints at once.
  void _precacheAround(int index) {
    if (!mounted) return;
    final settings = _readerSettings;
    if (!settings.readerPreload) return;
    if (settings.wifiOnly) {
      final network = ref.read(networkProvider).value;
      if (network == NetworkKind.mobile || network == NetworkKind.none) {
        return;
      }
    }
    final total = _resources.length;
    if (total == 0) return;
    final extension = extensionSourceIdOf(widget.data.media.ref.sourceId);
    final host = extension == null ? null : ref.read(extensionHostProvider);
    final cache = ref.read(pageImageCacheProvider);
    final cacheWidth = _decodeWidth;
    final dataSaver = _readerPrefBool(
      ReaderPrefKeys.dataSaver,
      fallback: false,
    );
    final ocrPrefetch = _readerPrefBool(
      ReaderPrefKeys.ocrPrefetch,
      fallback: true,
    );
    final depth = _readerPrefString(
      ReaderPrefKeys.prefetchDepth,
      fallback: ReaderPrefKeys.depthBalanced,
    );
    final offsets = dataSaver
        ? const <int>[1]
        : depth == ReaderPrefKeys.depthNear
        ? const <int>[1, -1]
        : depth == ReaderPrefKeys.depthWide
        ? const <int>[1, 2, 3, 4, 5, -1, -2, -3]
        : const <int>[1, 2, 3, -1, -2];
    for (final offset in offsets) {
      final target = index + offset;
      if (target < 0 || target >= total) continue;
      if (!_prefetched.add(target)) continue;
      final resource = _resources[target];
      try {
        if (resource is ImageResource) {
          unawaited(() async {
            try {
              final bytes = extension == null
                  ? await cache.load(resource)
                  : await cache.loadWith(
                      resource,
                      () => host!.imageBytes(
                        extension,
                        resource.url,
                        headers: resource.headers,
                      ),
                    );
              if (!mounted || bytes == null || bytes.isEmpty) return;
              ImageProvider<Object> provider = MemoryImage(bytes);
              if (cacheWidth != null) {
                provider = ResizeImage(provider, width: cacheWidth);
              }
              await precacheImage(provider, context, onError: (_, __) {});
              if (!dataSaver &&
                  ocrPrefetch &&
                  _readerSettings.ocrTranslationEnabled &&
                  _readerScrollFilterQuality.value != FilterQuality.low &&
                  offset == 1 &&
                  _ocrPrefetched.add(target)) {
                unawaited(
                  ref
                      .read(ocrClientProvider)
                      .processAndTranslatePage(
                        unitId: widget.data.unit.id,
                        pageIndex: target,
                        imageBytes: bytes,
                        seriesOrigin: widget.data.media.displayTitle,
                        chapterLanguage: widget.data.unit.language,
                        seriesId: widget.data.media.id,
                        dbPath: ref.read(databasePathProvider),
                        isPrefetch: true,
                      )
                      .catchError(
                        (_) => PageOcrResult(
                          pageIndex: target,
                          imageWidth: 0,
                          imageHeight: 0,
                          bubbles: const [],
                        ),
                      ),
                );
              }
            } catch (_) {
              // The page itself will retry; warming the cache is best effort.
            }
          }());
        } else if (resource is FileResource) {
          ImageProvider<Object> provider = FileImage(File(resource.path));
          if (cacheWidth != null) {
            provider = ResizeImage(provider, width: cacheWidth);
          }
          unawaited(precacheImage(provider, context, onError: (_, __) {}));
          if (!dataSaver &&
              ocrPrefetch &&
              _readerSettings.ocrTranslationEnabled &&
              _readerScrollFilterQuality.value != FilterQuality.low &&
              offset == 1 &&
              _ocrPrefetched.add(target)) {
            unawaited(() async {
              try {
                final bytes = await File(resource.path).readAsBytes();
                if (!mounted || bytes.isEmpty) return;
                await ref
                    .read(ocrClientProvider)
                    .processAndTranslatePage(
                      unitId: widget.data.unit.id,
                      pageIndex: target,
                      imageBytes: bytes,
                      seriesOrigin: widget.data.media.displayTitle,
                      chapterLanguage: widget.data.unit.language,
                      seriesId: widget.data.media.id,
                      dbPath: ref.read(databasePathProvider),
                      isPrefetch: true,
                    );
              } catch (_) {
                // Best-effort background translation warm-up.
              }
            }());
          }
        }
      } catch (_) {
        // A failed warm-up is never a reading failure; the page reports its own
        // error and offers a retry.
      }
    }
  }

  void _stepVertical(int delta) {
    if (_gestureInputLocked) return;
    final total = _resources.length;
    if (total == 0) return;
    final target = (_index + delta).clamp(0, total - 1);
    if (target == _index) {
      if (delta > 0) {
        _openNextUnit();
      } else {
        _openPreviousUnit();
      }
      return;
    }
    if (_verticalController.isAttached) {
      if (_pageTurnHapticEnabled()) {
        unawaited(HapticFeedback.selectionClick());
      }
      _hideChromeForReading();
      if (_readerPrefBool(ReaderPrefKeys.pageTurnImmediate, fallback: false) ||
          _pageTurnNoMotion()) {
        _verticalController.jumpTo(index: target);
      } else {
        _verticalController.scrollTo(
          index: target,
          duration: _pageTurnDuration(),
          curve: BestMotion.curve,
        );
      }
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    // A sheet, dialog or the next chapter route owns the keyboard while it is
    // on top; otherwise an arrow pressed in chapter search would also flip the
    // hidden page behind it.
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return KeyEventResult.ignored;
    final settings = _readerSettings;
    final vertical = settings.readerMode == ReaderMode.vertical;
    final rtl = settings.readerDirection.isRtl;
    final key = event.logicalKey;

    if (_readerZoomed &&
        (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.arrowRight ||
            key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown ||
            key == LogicalKeyboardKey.pageUp ||
            key == LogicalKeyboardKey.pageDown ||
            key == LogicalKeyboardKey.space)) {
      final size = MediaQuery.sizeOf(context);
      final offset = switch (key) {
        LogicalKeyboardKey.arrowLeft => Offset(size.width * 0.6, 0),
        LogicalKeyboardKey.arrowRight => Offset(-size.width * 0.6, 0),
        LogicalKeyboardKey.arrowUp ||
        LogicalKeyboardKey.pageUp => Offset(0, size.height * 0.6),
        _ => Offset(0, -size.height * 0.6),
      };
      _viewportKey.currentState?.panBy(offset);
      return KeyEventResult.handled;
    }

    if ((key == LogicalKeyboardKey.audioVolumeUp ||
            key == LogicalKeyboardKey.audioVolumeDown) &&
        _readerPrefBool(ReaderPrefKeys.volumeKeys, fallback: false)) {
      final forward = key == LogicalKeyboardKey.audioVolumeUp;
      if (vertical) {
        _stepVertical(forward ? 1 : -1);
      } else {
        // Volume up always means the next page in reading order, regardless
        // of which physical side LTR or RTL puts that page on.
        _turnPage(forward ? 1 : -1);
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowLeft) {
      vertical ? _stepVertical(-1) : _turnPage(rtl ? 1 : -1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      vertical ? _stepVertical(1) : _turnPage(rtl ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.space) {
      vertical ? _stepVertical(1) : _turnPage(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.pageUp) {
      vertical ? _stepVertical(-1) : _turnPage(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyB) {
      _toggleBookmark();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyG) {
      _showPageGrid();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      _toggleMode();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyS) {
      _showReaderSettings();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF) {
      _toggleChrome();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void initState() {
    super.initState();
    _repository = ref.read(repositoryProvider);
    final settings = _readerSettings;
    final total = _resources.length;
    final saved = widget.data.progress?.position;
    if (total == 0) {
      _index = 0;
      // An empty/error reading surface still needs a visible way back.
      _showChrome = true;
    } else if (widget.fromStart) {
      _index = 0;
    } else if (widget.startAtEnd) {
      _index = total - 1;
    } else if (saved != null) {
      _index = saved.clamp(0, total - 1);
    } else {
      _index = 0;
    }
    final pendingJump = ReaderExtrasStore.takePendingJump(
      ref.read(preferencesProvider),
      widget.data.unit.id,
    );
    if (pendingJump != null && total > 0) {
      _index = pendingJump.clamp(0, total - 1);
    }
    _furthest = _index;
    _verticalPositions.itemPositions.addListener(_onVerticalPositions);
    WidgetsBinding.instance.addObserver(this);
    _startReadingClock();
    _initSession();
    _openReaders++;
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
    if (settings.readerKeepAwake) {
      unawaited(_setAwake(true));
    }
    if (settings.ocrTranslationEnabled) {
      // Finish the one-time model download while the reader is already
      // translating online. Future chapters then work in airplane mode, in
      // English, Japanese and Korean alike.
      unawaited(ref.read(translationModelClientProvider).downloadAllModels());
    }
    unawaited(
      ref.read(translationModelClientProvider).isAllModelsDownloaded().then((
        ready,
      ) {
        if (mounted && ready != _localOcrReady) {
          setState(() => _localOcrReady = ready);
        }
      }),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _precacheAround(_index);
      }
    });
  }

  @override
  void didUpdateWidget(_ReaderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data.unit.id != widget.data.unit.id) {
      _prefetched.clear();
      _ocrPrefetched.clear();
    }
    final total = _resources.length;
    if (total == 0) {
      _index = 0;
      _restoreActivityBaseline = false;
      _restoringVerticalPosition = false;
      _verticalRestoreRevision++;
    } else if ((oldWidget.data.partial && !widget.data.partial) ||
        _restoringVerticalPosition) {
      _index = (widget.data.progress?.position ?? _index).clamp(0, total - 1);
      _furthest = _furthest < _index ? _index : _furthest;
      _restoreActivityBaseline = true;
      // A longer item list retains its old offset. Ignore stale prefix
      // positions until the saved-page jump has been laid out.
      if (_readerSettings.readerMode == ReaderMode.vertical) {
        _restoringVerticalPosition = true;
        final revision = ++_verticalRestoreRevision;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || revision != _verticalRestoreRevision) return;
          if (_verticalController.isAttached) {
            _verticalController.jumpTo(index: _index);
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || revision != _verticalRestoreRevision) return;
            _restoringVerticalPosition = false;
            _onVerticalPositions();
          });
          WidgetsBinding.instance.scheduleFrame();
        });
      } else {
        _restoringVerticalPosition = false;
        _verticalRestoreRevision++;
      }
    } else {
      _index = _index.clamp(0, total - 1);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startReadingClock();
      return;
    }
    // The process can be killed while backgrounded. Save the page now instead
    // of relying on dispose, and stop auto-scroll so returning does not resume
    // a strip that moved while the reader was away.
    _saveNow();
    _stopAutoScroll();
    // A phone in a pocket is not reading time. Flush before the process is
    // suspended so the last minute is not lost, then stop the clock.
    _flushReadingTime();
    _readingTimer?.cancel();
    _readingSince = null;
  }

  @override
  void didHaveMemoryPressure() {
    // Flutter already drops its decoded-image cache; drop our byte cache too
    // so a low-memory device keeps the reader alive instead of being killed.
    ref.read(pageImageCacheProvider).trimMemory();
    PaintingBinding.instance.imageCache.clear();
  }

  void _startReadingClock() {
    if (_readingTimer != null || !mounted) return;
    if (WidgetsBinding.instance.lifecycleState != null &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _readingSince = DateTime.now();
    _readingTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _flushReadingTime(),
    );
  }

  void _flushReadingTime() {
    final since = _readingSince;
    if (since == null) return;
    final now = DateTime.now();
    _readingSince = now;
    final elapsed = now.difference(since).inSeconds;
    if (elapsed > 0) {
      _pendingReadingSeconds += elapsed;
      _sessionReadSeconds += elapsed;
      unawaited(ReaderInsightsStore.addSeconds(_readerPrefs, elapsed));
    }
    if (_pendingReadingSeconds < 60) return;
    final minutes = _pendingReadingSeconds ~/ 60;
    _pendingReadingSeconds -= minutes * 60;
    unawaited(_repository.recordActivity(minutes: minutes));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
    _readerPrefs = ref.read(preferencesProvider);
  }

  @override
  void dispose() {
    _messenger?.clearSnackBars();
    WidgetsBinding.instance.removeObserver(this);
    _readingTimer?.cancel();
    _flushReadingTime();
    _sessionTimer?.cancel();
    _sleepTimer?.cancel();
    _sessionRemaining.dispose();
    _verticalProgress.dispose();
    _zoomScale.dispose();
    _autoScrollTimer?.cancel();
    _saveTimer?.cancel();
    _saveNow();
    _verticalPositions.itemPositions.removeListener(_onVerticalPositions);
    _pagedController?.dispose();
    _openReaders = _openReaders > 0 ? _openReaders - 1 : 0;
    if (_openReaders == 0) {
      unawaited(_setAwake(false));
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    super.dispose();
  }

  void _onPageChanged(int view, ReaderPageLayout layout) {
    if (!mounted || !identical(layout, _pagedLayout)) return;
    final pages = layout.pagesForView(view);
    if (pages.isEmpty) return;
    // A jump or a reflow keeps the exact source page selected, including the
    // second scan of a pair. Only a swipe into a different pair changes it.
    final index = pages.contains(_index) ? _index : pages.first;
    if (index == _index) return;
    _viewportKey.currentState?.reset();
    setState(() => _index = index);
    _markRead(pages.last);
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDebounceDuration, _saveNow);
    _precacheAround(pages.last);
  }

  /// Continuous mode has no page callback, so the item under the top of the
  /// viewport is the current page. Its top half is the threshold: a page is
  /// reached when the reader can actually see it, not when its first pixel
  /// enters from below.
  void _onVerticalPositions() {
    if (!mounted ||
        _restoringVerticalPosition ||
        _freezeVerticalPositions ||
        _gestureInputLocked ||
        ModalRoute.of(context)?.isCurrent == false ||
        _readerSettings.readerMode != ReaderMode.vertical) {
      return;
    }
    final total = _resources.length;
    if (total == 0) return;
    final positions = _verticalPositions.itemPositions.value
        .where((position) => position.itemTrailingEdge > 0)
        .toList();
    if (positions.isEmpty) return;
    positions.sort((a, b) => a.index.compareTo(b.index));
    final current = positions.firstWhere(
      (position) =>
          position.itemLeadingEdge <= 0.5 && position.itemTrailingEdge > 0.5,
      orElse: () => positions.first,
    );
    // Progress follows the strip itself: the page at the reading line plus how
    // far that page has been crossed, so a tall webtoon page moves the bar.
    final lastVisible = positions.last;
    final atStripEnd = isAtVerticalStripEnd(
      lastIndex: lastVisible.index,
      itemCount: total + (_stripEndUnit == null ? 0 : 1),
      trailing: lastVisible.itemTrailingEdge,
    );
    // A partial chapter's loaded end is not its end, so it never reads complete.
    _verticalProgress.value = verticalStripProgress(
      pageCount: total,
      index: current.index,
      leading: current.itemLeadingEdge,
      trailing: current.itemTrailingEdge,
      atStripEnd: atStripEnd && !widget.data.partial,
    );
    final index = current.index.clamp(0, total - 1);
    // Auto-scroll ends at the bottom of the strip. Stopping once the reading
    // line reached the last page cut off a tall final page.
    if (_autoScrolling && atStripEnd) _stopAutoScroll();
    if (index == _index) return;
    setState(() => _index = index);
    _markRead(index);
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDebounceDuration, _saveNow);
    _precacheAround(index);
  }

  void _markRead(int index) {
    if (index <= _furthest) return;
    final fresh = index - _furthest;
    _furthest = index;
    _sessionPagesRead += fresh;
    unawaited(ReaderInsightsStore.addPages(_readerPrefs, fresh));
    unawaited(_repository.recordActivity(pages: fresh));
  }

  void _saveNow() {
    final total = _resources.length;
    if (total == 0) return;
    final saved = widget.data.progress?.position ?? 0;
    final position = widget.data.partial && saved > _index ? saved : _index;
    unawaited(
      _repository.saveProgress(
        UnitProgress(
          unitId: widget.data.unit.id,
          position: position,
          total: widget.data.partial && widget.data.totalPages == null
              ? (widget.data.progress?.total ?? 0)
              : _chapterTotal,
          completed: _atEnd,
          started: true,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      ),
    );
  }

  Color _backgroundFor(ReaderBackground background) {
    return switch (background) {
      ReaderBackground.black => Colors.black,
      ReaderBackground.charcoal => const Color(0xFF1C1C1E),
      ReaderBackground.sepia => const Color(0xFFF2E6D0),
      ReaderBackground.white => Colors.white,
    };
  }

  void _configurePagedLayout(AppSettings settings, Size viewport) {
    if (_lastMode != null && _lastMode != settings.readerMode) {
      // A new scroll view is laid out before it knows which page is under the
      // reader's eyes. Freeze position callbacks and place the saved page
      // explicitly, so a layout switch can never report page 2 or 3 as the
      // starting page or persist a phantom scroll position.
      _verticalRestoreRevision++;
      if (settings.readerMode == ReaderMode.vertical) {
        _restoringVerticalPosition = true;
        final revision = _verticalRestoreRevision;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || revision != _verticalRestoreRevision) return;
          if (_verticalController.isAttached) {
            _verticalController.jumpTo(index: _index);
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || revision != _verticalRestoreRevision) return;
            _restoringVerticalPosition = false;
            _onVerticalPositions();
          });
          WidgetsBinding.instance.scheduleFrame();
        });
      } else {
        _restoringVerticalPosition = false;
      }
    }
    _lastMode = settings.readerMode;
    final override = _readerPrefString(
      ReaderPrefKeys.spreadOverride,
      fallback: ReaderPrefKeys.spreadAuto,
    );
    final bool doublePage;
    if (override == ReaderPrefKeys.spreadSingle) {
      doublePage = false;
    } else if (override == ReaderPrefKeys.spreadDouble) {
      // Forced two-page still needs Fit screen so each scan keeps its slot.
      doublePage =
          settings.readerFit == ReaderFit.screen && _resources.length > 1;
    } else {
      doublePage = settings.readerPreferences.usesSpreads(
        width: viewport.width,
        height: viewport.height,
      );
    }
    final next =
        settings.readerMode == ReaderMode.paged && _resources.isNotEmpty
        ? ReaderPageLayout(
            pageCount: _resources.length,
            doublePage: doublePage,
            coverAlone: settings.readerCoverAlone,
          )
        : null;
    if (_restoreActivityBaseline) {
      // The restored scan can land in a pair. Its visible neighbour belongs to
      // the restoration baseline too, not to a new reading gesture.
      final restoredLastPage = next?.lastVisiblePage(_index) ?? _index;
      if (restoredLastPage > _furthest) {
        _furthest = restoredLastPage;
      }
      _restoreActivityBaseline = false;
    }
    if (next == _pagedLayout &&
        settings.readerDirection == _pagedDirection &&
        (next == null || _pagedController != null)) {
      return;
    }

    final oldController = _pagedController;
    _pagedLayout = next;
    _pagedDirection = settings.readerDirection;
    _pagedController = next == null
        ? null
        : PageController(
            initialPage: next.viewForPage(_index),
            keepPage: false,
          );
    _edgeDrag = 0;
    _dragStartedAtStart = false;
    _dragStartedAtEnd = false;

    // A controller's pixels refer to viewports, not source scans. Recreate it
    // when the grouping changes and detach the old view before disposing it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      oldController?.dispose();
      if (!mounted || next == null || !identical(next, _pagedLayout)) return;
      _markRead(_lastVisiblePage);
      _precacheAround(_lastVisiblePage);
    });
  }

  /// Vertical mode has no page boundaries, so "continue to the next chapter"
  /// is a deliberate pull past the end of the last page. At that point — and
  /// only when auto-advance is on — the next chapter opens by itself.
  bool _handleVerticalScroll(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _stopAutoScroll();
      _freezeVerticalPositions = false;
      _hideChromeForReading();
    }
    if (_readerZoomed || _gestureInputLocked) {
      _verticalOverscroll = 0;
      return false;
    }
    final metrics = notification.metrics;
    if (notification is ScrollStartNotification) {
      if (_readerScrollFilterQuality.value != FilterQuality.low) {
        _readerScrollFilterQuality.value = FilterQuality.low;
      }
      _verticalOverscroll = 0;
    } else if (notification is OverscrollNotification &&
        notification.overscroll > 0 &&
        metrics.extentAfter <= 0.5) {
      _verticalOverscroll += notification.overscroll;
    } else if (notification is ScrollEndNotification) {
      if (_readerScrollFilterQuality.value != FilterQuality.medium) {
        _readerScrollFilterQuality.value = FilterQuality.medium;
      }
      if (_autoScrolling && metrics.extentAfter <= 0.5) _stopAutoScroll();
      final go = _verticalOverscroll >= 180;
      _verticalOverscroll = 0;
      if (go &&
          _readerSettings.readerAutoAdvance &&
          !widget.data.partial &&
          _nextUnit != null) {
        final revision = _navigationGestureRevision;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              !_openingUnit &&
              !_readerZoomed &&
              !_gestureInputLocked &&
              revision == _navigationGestureRevision) {
            _openNextUnit();
          }
        });
      }
    }
    return false;
  }

  bool _handlePagedScroll(ScrollNotification notification) {
    if (_readerZoomed || _gestureInputLocked) {
      _edgeDrag = 0;
      return false;
    }
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.horizontal) {
      return false;
    }
    final metrics = notification.metrics;
    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) _hideChromeForReading();
      _edgeDrag = 0;
      _dragStartedAtStart = metrics.pixels <= metrics.minScrollExtent + 0.5;
      _dragStartedAtEnd = metrics.pixels >= metrics.maxScrollExtent - 0.5;
    } else if (notification is OverscrollNotification &&
        notification.dragDetails != null) {
      if ((notification.overscroll > 0 && _dragStartedAtEnd) ||
          (notification.overscroll < 0 && _dragStartedAtStart)) {
        _edgeDrag += notification.overscroll;
      }
    } else if (notification is ScrollEndNotification) {
      final delta = _edgeDrag >= 88 ? 1 : (_edgeDrag <= -88 ? -1 : 0);
      final layout = _pagedLayout;
      _edgeDrag = 0;
      // Reaching the final page mid-swipe is not permission to skip chapters.
      // The gesture must start at the boundary and deliberately go beyond it.
      if (delta != 0) {
        final revision = _navigationGestureRevision;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              _openingUnit ||
              _readerZoomed ||
              _gestureInputLocked ||
              revision != _navigationGestureRevision ||
              !identical(layout, _pagedLayout)) {
            return;
          }
          delta > 0 ? _openNextUnit() : _openPreviousUnit();
        });
      }
    }
    return false;
  }

  Widget _buildPagedView(
    AppSettings settings,
    ReaderViewportGeometry geometry,
  ) {
    final layout = _pagedLayout!;
    final interfaceDirection = Directionality.of(context);
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) => identical(layout, _pagedLayout)
          ? _handlePagedScroll(notification)
          : false,
      // PageView already reverses for the reading direction. Inheriting Arabic
      // UI direction here would reverse its drag axis a second time.
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: PageView.builder(
          key: ValueKey((layout, settings.readerDirection)),
          reverse: settings.readerDirection.isRtl,
          physics:
              settings.readerFit == ReaderFit.original ||
                  geometry.zoomed ||
                  geometry.inputLocked ||
                  _regionMode
              ? const NeverScrollableScrollPhysics()
              : const PageScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(
                    parent: ClampingScrollPhysics(),
                  ),
                ),
          controller: _pagedController,
          onPageChanged: (view) => _onPageChanged(view, layout),
          itemCount: layout.viewCount,
          itemBuilder: (context, view) {
            final pages = layout.pagesForView(view);
            final activePages = layout.pagesForView(layout.viewForPage(_index));
            Widget scan(int page) => _ResourcePage(
              key: ValueKey(page),
              unitId: widget.data.unit.id,
              resource: _resources[page],
              sourceId: widget.data.media.ref.sourceId,
              seriesId: widget.data.media.id,
              seriesOrigin: widget.data.media.displayTitle,
              chapterLanguage: widget.data.unit.language,
              index: page,
              total: _chapterTotal,
              fit: settings.readerFit,
              colorFilter: _colorFilter,
              viewportScale: geometry.scale,
              inputLocked: geometry.inputLocked || _regionMode,
              zoomFocal: geometry.focalPoint,
              manualScroll: geometry.manualScroll,
              active: activePages.contains(page),
              cropEnabled: _cropEnabled,
              cropAuto: _autoCrop,
              cropMargin: _cropMargin,
              smartWebtoon: _smartWebtoon,
              regionMode: _regionMode,
              onRegionSelected: _onRegionSelected,
            );
            final content = pages.length == 1
                ? scan(pages.single)
                : Row(
                    // Reading direction, not interface language, orders the artwork.
                    textDirection: settings.readerDirection.isRtl
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    children: [
                      Expanded(child: scan(pages.first)),
                      const SizedBox(width: BestSpace.xs),
                      Expanded(child: scan(pages.last)),
                    ],
                  );
            return Directionality(
              textDirection: interfaceDirection,
              child: content,
            );
          },
        ),
      ),
    );
  }

  Widget _buildReadingViewport(AppSettings settings, Color background) {
    return ReaderGestureViewport(
      key: _viewportKey,
      contentKey: (
        settings.readerMode,
        settings.readerFit,
        settings.readerDirection,
        _pagedLayout,
      ),
      scrollableContent:
          settings.readerMode == ReaderMode.vertical ||
          settings.readerFit == ReaderFit.width,
      onTap: (position) =>
          _handleTap(position, MediaQuery.sizeOf(context).width),
      immediateTapPredicate: (position, size) {
        if (_readerZoomed || _regionMode || _gestureInputLocked) return false;
        if (settings.readerMode == ReaderMode.vertical ||
            !settings.readerTapZones) {
          return false;
        }
        final prefs = ref.read(preferencesProvider);
        if (!ReaderGestureLabStore.tapZonesEnabled(prefs)) return false;
        final hasLabZoneSize =
            prefs?.containsKey(ReaderGestureLabStore.tapZoneSizeKey) ?? false;
        final zones = hasLabZoneSize
            ? _labTapZoneSize(ReaderGestureLabStore.tapZoneSizeName(prefs))
            : settings.readerTapZoneSize;
        return position.dx < size.width * zones.middleStart ||
            position.dx > size.width * zones.middleEnd;
      },
      onReadingDrag: _hideChromeForReading,
      onInputLock: _onViewportInputLock,
      onZoom: _onViewportZoom,
      onZoomEnd: _onViewportZoomEnd,
      onManualScroll: _onManualViewportScroll,
      builder: (context, geometry) => ColoredBox(
        color: background,
        child: settings.readerMode == ReaderMode.vertical
            ? NotificationListener<ScrollNotification>(
                onNotification: _handleVerticalScroll,
                child: ScrollablePositionedList.builder(
                  itemScrollController: _verticalController,
                  scrollOffsetController: _verticalOffsetController,
                  itemPositionsListener: _verticalPositions,
                  initialScrollIndex: _index,
                  physics: geometry.inputLocked || _regionMode
                      ? const NeverScrollableScrollPhysics()
                      : const ClampingScrollPhysics(),
                  minCacheExtent: 2400,
                  itemCount:
                      _resources.length + (_stripEndUnit == null ? 0 : 1),
                  itemBuilder: (context, index) {
                    if (index >= _resources.length) {
                      final next = _stripEndUnit;
                      return _VerticalChapterEnd(
                        title: next == null
                            ? null
                            : unitTitle(AppLocalizations.of(context), next),
                        onOpen: _openNextUnit,
                      );
                    }
                    final page = _ResourcePage(
                      key: ValueKey(index),
                      unitId: widget.data.unit.id,
                      resource: _resources[index],
                      sourceId: widget.data.media.ref.sourceId,
                      seriesId: widget.data.media.id,
                      seriesOrigin: widget.data.media.displayTitle,
                      chapterLanguage: widget.data.unit.language,
                      index: index,
                      total: _chapterTotal,
                      continuous: true,
                      fit: settings.readerFit,
                      colorFilter: _colorFilter,
                      viewportScale: geometry.scale,
                      inputLocked: geometry.inputLocked || _regionMode,
                      zoomFocal: geometry.focalPoint,
                      manualScroll: geometry.manualScroll,
                      cropEnabled: _cropEnabled,
                      cropAuto: _autoCrop,
                      cropMargin: _cropMargin,
                      smartWebtoon: _smartWebtoon,
                      regionMode: _regionMode,
                      onRegionSelected: _onRegionSelected,
                    );
                    final gap = _smartWebtoon
                        ? 0.0
                        : settings.readerWebtoonGap.toDouble();
                    return gap <= 0
                        ? page
                        : Padding(
                            padding: EdgeInsets.only(bottom: gap.toDouble()),
                            child: page,
                          );
                  },
                ),
              )
            : _buildPagedView(settings, geometry),
      ),
    );
  }

  /// The HUD uses the compact mono form from the design language, not the
  /// sentence already shown by the controls. It also keeps the two labels from
  /// competing for the same widget-test finder while both are in the tree.
  String _hudPositionLabel() {
    final page = (_index + 1).clamp(1, _chapterTotal <= 0 ? 1 : _chapterTotal);
    return '$page / $_chapterTotal';
  }

  String _pagePositionLabel(AppLocalizations l10n, [int? index]) {
    final page = index ?? _index;
    if (widget.data.partial && widget.data.totalPages == null) {
      return l10n.readerSavedPage(page + 1);
    }
    final pages = _pagedLayout?.pagesForView(_pagedLayout!.viewForPage(page));
    if (pages != null && pages.length == 2) {
      return l10n.readerSpreadPageOf(
        pages.first + 1,
        pages.last + 1,
        _chapterTotal,
      );
    }
    return l10n.pageOf(page + 1, _chapterTotal);
  }

  Widget _buildTopBarTitle(
    AppLocalizations l10n,
    MediaUnit unit,
    bool rightToLeft,
  ) {
    final title = unitTitle(l10n, unit);
    final interfaceDirection = Directionality.of(context);
    return Row(
      children: [
        _chapterStep(
          forward: false,
          rightToLeft: rightToLeft,
          tooltip: l10n.readerPreviousChapter,
          onPressed: _previousUnit == null ? null : _openPreviousUnit,
        ),
        Expanded(
          child: Tooltip(
            message: l10n.chapters,
            child: InkWell(
              key: const ValueKey('reader-chapter-picker'),
              onTap: widget.data.units.isNotEmpty ? _showChaptersSheet : null,
              borderRadius: BorderRadius.circular(BestRadius.sm),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 2, end: 4),
                child: Row(
                  children: [
                    Container(
                      width: 2.5,
                      height: 24,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Theme.of(context).colorScheme.primary,
                            Theme.of(context).colorScheme.secondary,
                          ],
                        ),
                        borderRadius: const BorderRadius.all(
                          Radius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: autoTextDirection(
                              title,
                              interfaceDirection,
                            ),
                            style: const TextStyle(
                              fontFamily: BestFonts.display,
                              color: Colors.white,
                              fontSize: 15,
                              height: 1.15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            widget.data.media.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: autoTextDirection(
                              widget.data.media.displayTitle,
                              interfaceDirection,
                            ),
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.62),
                              fontSize: 10,
                              height: 1.1,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        _chapterStep(
          forward: true,
          rightToLeft: rightToLeft,
          tooltip: l10n.readerNextChapter,
          onPressed: _nextUnit == null || widget.data.partial
              ? null
              : _openNextUnit,
        ),
      ],
    );
  }

  Widget _chapterStep({
    required bool forward,
    required bool rightToLeft,
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    final icon = rightToLeft
        ? (forward ? Icons.chevron_left_rounded : Icons.chevron_right_rounded)
        : (forward ? Icons.chevron_right_rounded : Icons.chevron_left_rounded);
    return IconButton(
      key: ValueKey(forward ? 'reader-top-next' : 'reader-top-previous'),
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      color: Colors.white.withValues(alpha: 0.88),
      disabledColor: Colors.white.withValues(alpha: 0.22),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(
        width: 30,
        height: BestLayout.minTouch,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final unit = widget.data.unit;
    final total = _resources.length;
    final settings = _effectiveReaderSettings(
      ref.watch(readerSettingsForProvider(widget.data.media.id)),
    );
    final direction = settings.readerDirection;
    final background = _backgroundFor(settings.readerBackground);
    final viewport = MediaQuery.sizeOf(context);
    _configurePagedLayout(settings, viewport);
    final showHud = _readerPrefBool(ReaderPrefKeys.hudVisible, fallback: true);
    final showHudProgress = _readerPrefBool(
      ReaderPrefKeys.hudProgress,
      fallback: true,
    );
    final showImmersiveProgress = _readerPrefBool(
      ReaderPrefKeys.immersiveProgress,
      fallback: true,
    );
    final showZoomIndicator = _readerPrefBool(
      ReaderPrefKeys.zoomIndicator,
      fallback: true,
    );
    final a11yPrefs = ref.read(preferencesProvider);
    final showFocusMask = ReaderA11yStore.focusEnabled(a11yPrefs);
    final focusMask = ReaderFocusMask(
      key: const ValueKey('reader-focus-mask'),
      bandFraction: ReaderA11yStore.focusHeight(a11yPrefs),
      opacity: ReaderA11yStore.focusOpacity(a11yPrefs),
      color: ReaderA11yStore.focusColor(a11yPrefs),
    );
    final hudLinger = ReaderA11yStore.hudLinger(a11yPrefs);
    final hudTextScale = ReaderA11yStore.hudScale(a11yPrefs);

    // Device wake policy is shared; work profiles only override presentation.
    ref.listen(settingsProvider.select((s) => s.readerKeepAwake), (_, next) {
      unawaited(_setAwake(next));
    });
    if (!widget.data.partial) _refreshingPartial = false;
    ref.listen(downloadForProvider(unit.id), (previous, next) {
      if (!mounted || !widget.data.partial || _refreshingPartial) return;
      if (next.value?.isFinished == false) _unfinishedDownloadSeen = true;
      if (_unfinishedDownloadSeen && next.value?.isFinished == true) {
        _refreshingPartial = true;
        _saveNow();
        ref.invalidate(
          readerProvider((
            sourceId: widget.data.media.ref.sourceId,
            url: widget.data.media.ref.url,
            unitUrl: unit.url,
          )),
        );
      }
    });

    return Focus(
      autofocus: true,
      onKeyEvent: _onKeyEvent,
      child: Scaffold(
        backgroundColor: background,
        extendBodyBehindAppBar: true,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(BestLayout.minTouch),
          child: AnimatedOpacity(
            opacity: _showChrome ? 1.0 : 0.0,
            duration: BestMotion.normal,
            child: IgnorePointer(
              ignoring: !_showChrome,
              child: AppBar(
                toolbarHeight: BestLayout.minTouch,
                leadingWidth: BestLayout.minTouch,
                backgroundColor: Colors.transparent,
                foregroundColor: Colors.white,
                elevation: 0,
                scrolledUnderElevation: 0,
                surfaceTintColor: Colors.transparent,
                titleSpacing: 0,
                flexibleSpace: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: BestColors.scrimTop,
                      stops: [0, 0.55, 1],
                    ),
                  ),
                ),
                title: _buildTopBarTitle(l10n, unit, direction.isRtl),
                // One-tap Live Translation toggle with honest privacy badge
                // (local/cloud) alongside the unified toolkit trigger.
                actions: [
                  () {
                    final ocrOn = ref.watch(
                      settingsProvider.select((s) => s.ocrTranslationEnabled),
                    );
                    final isAr =
                        Localizations.localeOf(context).languageCode == 'ar';
                    final privacyColor = _localOcrReady
                        ? BestColors.teal
                        : BestColors.violet;
                    final privacyLabel = _localOcrReady
                        ? (isAr ? 'محلي' : 'Local')
                        : (isAr ? 'سحابي' : 'Cloud');
                    return Padding(
                      padding: const EdgeInsetsDirectional.only(end: 4),
                      child: Tooltip(
                        message: ocrOn
                            ? '${l10n.readerOcrTitle} · $privacyLabel'
                            : l10n.readerOcrTitle,
                        child: Material(
                          color: ocrOn
                              ? privacyColor.withValues(alpha: 0.22)
                              : Colors.white.withValues(alpha: 0.10),
                          shape: StadiumBorder(
                            side: BorderSide(
                              color: ocrOn
                                  ? privacyColor.withValues(alpha: 0.7)
                                  : Colors.white.withValues(alpha: 0.16),
                              width: 0.9,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: const ValueKey('reader-translate-toggle'),
                            onTap: () {
                              final next = !ocrOn;
                              ref
                                  .read(settingsProvider.notifier)
                                  .setOcrTranslationEnabled(next);
                              if (next) {
                                unawaited(
                                  ref
                                      .read(translationModelClientProvider)
                                      .isAllModelsDownloaded()
                                      .then((ready) {
                                        if (mounted &&
                                            ready != _localOcrReady) {
                                          setState(
                                            () => _localOcrReady = ready,
                                          );
                                        }
                                      }),
                                );
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.translate_rounded,
                                    size: 16,
                                    color: ocrOn ? privacyColor : Colors.white,
                                  ),
                                  if (ocrOn) ...[
                                    const SizedBox(width: 4),
                                    Text(
                                      privacyLabel,
                                      style: TextStyle(
                                        color: privacyColor,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }(),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: IconButton(
                      key: const ValueKey('reader-tools'),
                      tooltip: l10n.readerSettings,
                      onPressed: _showReaderSettings,
                      style: IconButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.white.withValues(alpha: 0.10),
                        minimumSize: const Size(38, 38),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.tune_rounded, size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        body: total == 0
            ? Theme(
                data: bestTheme(Brightness.dark),
                child: Center(
                  child: EmptyState(
                    icon: Icons.play_circle_outline,
                    title: unit.kind == UnitKind.episode
                        ? l10n.videoInPlayer
                        : l10n.noPagesTitle,
                    body: unit.kind == UnitKind.episode
                        ? l10n.nothingHereBody
                        : l10n.noPagesBody,
                  ),
                ),
              )
            : Stack(
                children: [
                  _buildReadingViewport(settings, background),
                  if (showFocusMask) Positioned.fill(child: focusMask),
                  const ReaderPerfOverlay(),
                  if (_regionMode)
                    Positioned(
                      left: 8,
                      right: 8,
                      top: MediaQuery.paddingOf(context).top + 8,
                      child: _RegionBanner(
                        busy: _regionTranslating,
                        label: _regionTranslating
                            ? l10n.readerRegionTranslateLoading
                            : l10n.readerRegionTranslateHint,
                        closeLabel: l10n.readerRegionTranslateClose,
                        onClose: () => _setRegionMode(false),
                      ),
                    ),
                  Positioned(
                    right: 12,
                    bottom: _showChrome ? 176 : 24,
                    child: ValueListenableBuilder<double>(
                      valueListenable: _zoomScale,
                      builder: (context, scale, _) {
                        if (!showZoomIndicator ||
                            (scale - 1.0).abs() <= 0.005) {
                          return const SizedBox.shrink();
                        }
                        return Semantics(
                          button: true,
                          label: l10n.readerZoomReset,
                          child: Tooltip(
                            message: l10n.readerZoomReset,
                            child: Material(
                              color: const Color(0xD90E1420),
                              shape: StadiumBorder(
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.18),
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                key: const ValueKey('reader-zoom-indicator'),
                                onTap: _resetViewportZoom,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${scale.toStringAsFixed(1)}×',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.zoom_out_map_rounded,
                                        size: 14,
                                        color: Colors.white70,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: ValueListenableBuilder<double>(
                      valueListenable: _verticalProgress,
                      builder: (context, progress, _) => ReaderReadingHud(
                        chapterTitle: unitTitle(l10n, unit),
                        pageLabel: _hudPositionLabel(),
                        progress: showHudProgress ? progress : null,
                        linger: hudLinger,
                        textScale: hudTextScale,
                        visible:
                            showHud &&
                            settings.readerMode == ReaderMode.vertical &&
                            !_showChrome,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: AnimatedOpacity(
                      opacity: _showChrome ? 1.0 : 0.0,
                      duration: BestMotion.normal,
                      child: IgnorePointer(
                        ignoring: !_showChrome,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: BestColors.scrimBottom,
                              stops: [0, 0.45, 1],
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ReaderQuickDock(
                                bookmarked:
                                    (ref.watch(
                                              readerBookmarksProvider,
                                            )[unit.id] ??
                                            const <int>[])
                                        .contains(_index),
                                vertical:
                                    settings.readerMode == ReaderMode.vertical,
                                onBookmark: _toggleBookmark,
                                onPages: _showPageGrid,
                                onChapters: _showChaptersSheet,
                                chaptersEnabled: widget.data.units.isNotEmpty,
                                onToggleMode: _toggleMode,
                                onDisplay: _showColorFilterSheet,
                                onExtras: _showExtrasSheet,
                              ),
                              ReaderControlsBar(
                                key: const ValueKey('reader-controls'),
                                chapterId: unit.id,
                                pageIndex: _index,
                                pageCount: total,
                                pageLabel: (page) =>
                                    _pagePositionLabel(l10n, page),
                                rightToLeft: direction.isRtl,
                                finished: _atEnd,
                                partialEnd:
                                    widget.data.partial && _atAvailableEnd,
                                nextChapterTitle: _nextUnit == null
                                    ? null
                                    : unitTitle(l10n, _nextUnit!),
                                onSeek: _jumpToPage,
                                onScrubStart: () => _scrubbing = true,
                                onScrubEnd: () => _scrubbing = false,
                                onNextChapter:
                                    _nextUnit == null || widget.data.partial
                                    ? null
                                    : _openNextUnit,
                                autoScrollAvailable:
                                    settings.readerMode == ReaderMode.vertical,
                                autoScrolling: _autoScrolling,
                                onToggleAutoScroll: _toggleAutoScroll,
                                autoScrollSpeedLabel: _autoScrollSpeedLabel,
                                onCycleAutoScrollSpeed: _cycleAutoScrollSpeed,
                                onToggleDirection:
                                    settings.readerMode == ReaderMode.paged
                                    ? _toggleDirection
                                    : null,
                                verticalProgress:
                                    settings.readerMode == ReaderMode.vertical
                                    ? _verticalProgress
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (!_showChrome && total > 0 && showImmersiveProgress)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        child: SizedBox(
                          key: const ValueKey('reader-immersive-progress'),
                          height: 2,
                          child: LinearProgressIndicator(
                            value: ((_index + 1) / total).clamp(0.0, 1.0),
                            minHeight: 2,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.08,
                            ),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Theme.of(context).colorScheme.primary
                                  .withValues(alpha: 0.72),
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

Widget _pageFrame(
  BuildContext context,
  Widget child,
  int? frame,
  bool wasSynchronouslyLoaded, {
  bool reserveHeight = false,
  int? index,
  int? total,
  double? aspectRatio,
}) {
  if (frame == null && !wasSynchronouslyLoaded) {
    return _PageLoading(
      index: index,
      total: total,
      fill: !reserveHeight,
      aspectRatio: aspectRatio,
    );
  }
  // Announced by screen readers, and the smoke gate waits for it so a page
  // count alone can never be mistaken for a decoded image again.
  return Semantics(
    label: AppLocalizations.of(context).pageImage,
    image: true,
    child: child,
  );
}

/// The end of a continuous strip. The next chapter is one tap away here, not
/// only a drag past the last page or a small icon in the control bar.
class _VerticalChapterEnd extends StatelessWidget {
  const _VerticalChapterEnd({required this.title, required this.onOpen});

  final String? title;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 36, 20, 120),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF131822),
          borderRadius: BorderRadius.circular(BestRadius.lg),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              size: 32,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 10),
            Text(
              l10n.readerFinished,
              style: theme.textTheme.titleMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onOpen,
                icon: const Icon(Icons.skip_next_rounded),
                label: Text(
                  title == null
                      ? l10n.readerNextChapter
                      : '${l10n.readerNextChapter} · $title',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The page slot while its image is still arriving.
///
/// Continuous mode reserves a page-shaped box so the strip keeps its scroll
/// extent; a spinner per page turned the reader into a column of tiny rings.
/// The page number tells the reader where they are without pretending the
/// page has loaded.
class _PageLoading extends StatelessWidget {
  const _PageLoading({
    this.index,
    this.total,
    required this.fill,
    this.aspectRatio,
  });

  final int? index;
  final int? total;
  final bool fill;
  final double? aspectRatio;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final content = ColoredBox(
      color: const Color(0xFF0B0E14),
      child: Stack(
        fit: StackFit.expand,
        children: [
          BestPulse(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.03),
              ),
            ),
          ),
          Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xE00B0E14),
                borderRadius: BorderRadius.circular(BestRadius.pill),
                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: accent,
                      ),
                    ),
                    if (index != null && total != null && total! > 0) ...[
                      const SizedBox(width: 8),
                      Text(
                        l10n.pageOf(index! + 1, total!),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                          fontFeatures: BestType.tabularFigures,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (fill) {
      return LayoutBuilder(
        builder: (context, constraints) {
          // FittedBox and original-size pan surfaces intentionally give their
          // children unbounded constraints. A loading scan is a viewport slot,
          // not an infinitely large image.
          final viewport = MediaQuery.sizeOf(context);
          return SizedBox(
            width: constraints.hasBoundedWidth
                ? constraints.maxWidth
                : viewport.width,
            height: constraints.hasBoundedHeight
                ? constraints.maxHeight
                : viewport.height,
            child: content,
          );
        },
      );
    }
    if (aspectRatio != null && aspectRatio! > 0) {
      return SizedBox(
        width: double.infinity,
        child: AspectRatio(aspectRatio: aspectRatio!, child: content),
      );
    }
    return SizedBox(
      width: double.infinity,
      height: MediaQuery.sizeOf(context).width * 1.4,
      child: content,
    );
  }
}

/// Shared decode-width calculation so prefetch (`_decodeWidth`) and display
/// (`_cacheWidth`) always hit the exact same Flutter `ImageCache` entry and
/// honour Data Saver and Sharp decode settings consistently.
int? computeReaderDecodeWidth(
  BuildContext context, {
  required ReaderFit fit,
  required bool continuous,
  required SharedPreferences? prefs,
}) {
  if (!continuous && fit == ReaderFit.original) return null;
  final media = MediaQuery.maybeOf(context);
  if (media == null) return null;
  final dataSaver = prefs?.getBool(ReaderPrefKeys.dataSaver) ?? false;
  final sharp =
      !dataSaver &&
      (prefs?.getString(ReaderPrefKeys.decodeQuality) ??
              ReaderPrefKeys.decodeBalanced) ==
          ReaderPrefKeys.decodeSharp;
  final multiplier = dataSaver ? 1 : (sharp ? 3 : 2);
  return (media.size.width * media.devicePixelRatio * multiplier)
      .round()
      .clamp(
        dataSaver ? 540 : (sharp ? 1080 : 720),
        dataSaver ? 1080 : (sharp ? 2400 : 1600),
      )
      .toInt();
}

bool _isLongStripMedia(Media media) {
  if (media.kind == MediaKind.manhwa ||
      media.kind == MediaKind.manhua ||
      media.kind == MediaKind.webtoon) {
    return true;
  }
  return media.genres.map((g) => g.toLowerCase()).any(
    (g) =>
        g.contains('long strip') ||
        g.contains('webtoon') ||
        g.contains('manhwa') ||
        g.contains('manhua'),
  );
}

/// Bounded cache of known page aspect ratios (`width / height`) so scrolling
/// back up in vertical webtoon mode reserves each page's exact height instead
/// of jumping from a 1.4× placeholder to a 6000 px strip.
const int _webtoonAspectCacheLimit = 250;
final Map<String, double> _webtoonAspectCache = <String, double>{};

void _rememberWebtoonAspect(String key, int width, int height) {
  if (width <= 0 || height <= 0) return;
  final aspect = width / height;
  if (!aspect.isFinite || aspect <= 0) return;
  _webtoonAspectCache.remove(key);
  _webtoonAspectCache[key] = aspect;
  while (_webtoonAspectCache.length > _webtoonAspectCacheLimit) {
    _webtoonAspectCache.remove(_webtoonAspectCache.keys.first);
  }
}

/// Lowers image filter quality during active scrolling to keep 120Hz flings
/// smooth on mobile GPUs, restoring medium quality when scrolling settles.
final ValueNotifier<FilterQuality> _readerScrollFilterQuality =
    ValueNotifier<FilterQuality>(FilterQuality.medium);

final ValueNotifier<int> _readerRetranslateEpoch = ValueNotifier<int>(0);

Widget _networkImage(
  String url,
  Map<String, String> headers, {
  BoxFit fit = BoxFit.contain,
  double? width,
  int? cacheWidth,
  Key? key,
  VoidCallback? onRetry,
  VoidCallback? onError,
  bool reserveHeight = false,
  int? index,
  int? total,
}) {
  return ValueListenableBuilder<FilterQuality>(
    valueListenable: _readerScrollFilterQuality,
    builder: (context, quality, _) => Image.network(
      url,
      key: key,
      headers: headers.isEmpty ? null : headers,
      width: width,
      cacheWidth: cacheWidth,
      fit: fit,
      filterQuality: quality,
      frameBuilder:
          (
            BuildContext context,
            Widget child,
            int? frame,
            bool wasSynchronouslyLoaded,
          ) => _pageFrame(
            context,
            child,
            frame,
            wasSynchronouslyLoaded,
            reserveHeight: reserveHeight,
            index: index,
            total: total,
          ),
      loadingBuilder:
          (BuildContext context, Widget child, ImageChunkEvent? progress) {
            if (progress == null) return child;
            return _PageLoading(
              index: index,
              total: total,
              fill: !reserveHeight,
            );
          },
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) {
        onError?.call();
        return _PageError(
          message: '$error',
          onRetry: onRetry,
          index: index,
          total: total,
        );
      },
    ),
  );
}

class _PageError extends StatelessWidget {
  const _PageError({this.message, this.onRetry, this.index, this.total});

  final String? message;
  final VoidCallback? onRetry;
  final int? index;
  final int? total;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = message?.trim();
    final pageLabel = switch (index) {
      null => l10n.pageImageError,
      final page when total != null && total! > 0 => l10n.pageOf(
        page + 1,
        total!,
      ),
      final page => l10n.pageImageErrorPage(page + 1),
    };
    return Semantics(
      label: '$pageLabel. ${l10n.pageImageErrorBody}',
      container: true,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 280),
        margin: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xEB0B0E14),
          borderRadius: BorderRadius.circular(BestRadius.lg),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.broken_image_outlined,
                color: Theme.of(context).colorScheme.primary,
                size: 34,
              ),
              const SizedBox(height: 12),
              Text(
                pageLabel,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.pageImageErrorBody,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
              if (text != null && text.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white30, fontSize: 10),
                ),
              ],
              if (onRetry != null) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.primary,
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: Text(l10n.retry),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OcrPageOverlay extends ConsumerStatefulWidget {
  const _OcrPageOverlay({
    required this.unitId,
    required this.index,
    required this.getBytes,
    required this.continuous,
    this.seriesId,
    this.seriesOrigin,
    this.chapterLanguage,
    required this.child,
  });

  final String unitId;
  final int index;
  final Future<Uint8List?> Function() getBytes;
  final bool continuous;
  final String? seriesId;
  final String? seriesOrigin;
  final String? chapterLanguage;
  final Widget child;

  @override
  ConsumerState<_OcrPageOverlay> createState() => _OcrPageOverlayState();
}

class _OcrPageOverlayState extends ConsumerState<_OcrPageOverlay> {
  PageOcrResult? _ocrResult;
  bool _loading = false;
  bool _failed = false;
  bool _holdingOriginal = false;
  String? _settledUnitId;
  int? _settledIndex;

  /// Monotonic token for the request owning the spinner. Changing page (or
  /// turning translation off) bumps it so a late reply from the previous page
  /// can never overwrite the current one.
  int _generation = 0;

  void _onForceRetranslate() {
    if (!mounted) return;
    _checkOcr(force: true);
  }

  @override
  void initState() {
    super.initState();
    _readerRetranslateEpoch.addListener(_onForceRetranslate);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkOcr());
  }

  @override
  void dispose() {
    _readerRetranslateEpoch.removeListener(_onForceRetranslate);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _OcrPageOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.unitId != widget.unitId || oldWidget.index != widget.index) {
      _checkOcr();
    }
  }

  void _clear() {
    _generation++;
    if (!mounted) return;
    setState(() {
      _ocrResult = null;
      _loading = false;
      _failed = false;
      _holdingOriginal = false;
      _settledUnitId = null;
      _settledIndex = null;
    });
  }

  Future<void> _checkOcr({bool force = false}) async {
    if (!mounted) return;
    final enabled = ref.read(settingsProvider).ocrTranslationEnabled;
    if (!enabled) {
      _clear();
      return;
    }

    final unitId = widget.unitId;
    final index = widget.index;
    if (!force &&
        _settledUnitId == unitId &&
        _settledIndex == index &&
        (_ocrResult != null || _failed)) {
      return;
    }

    final generation = ++_generation;
    setState(() {
      _loading = true;
      _failed = false;
      _holdingOriginal = false;
      _ocrResult = null;
    });

    try {
      if (!force) {
        final cached = await ref
            .read(repositoryProvider)
            .getPageOcr(unitId, index);
        if (!mounted || generation != _generation) return;
        // Ignore legacy cache entries that froze untranslated Japanese/Korean
        // bubbles; completing them again replaces the stale row.
        if (cached != null && OcrClient.isCompletePageOcr(cached)) {
          setState(() {
            _ocrResult = cached;
            _loading = false;
            _failed = false;
            _settledUnitId = unitId;
            _settledIndex = index;
          });
          return;
        }
        // Scroll-Pause Gate: wait briefly while flicking quickly so off-screen
        // pass-through pages never waste ONNX/LLM cycles.
        if (_readerScrollFilterQuality.value == FilterQuality.low) {
          await Future<void>.delayed(const Duration(milliseconds: 240));
          if (!mounted || generation != _generation) return;
        }
      }

      final bytes = await widget.getBytes();
      if (!mounted || generation != _generation) return;
      if (bytes == null || bytes.isEmpty) {
        setState(() {
          _loading = false;
          _failed = true;
          _settledUnitId = unitId;
          _settledIndex = index;
        });
        return;
      }

      final result = await ref
          .read(ocrClientProvider)
          .processAndTranslatePage(
            unitId: unitId,
            pageIndex: index,
            imageBytes: bytes,
            seriesOrigin: widget.seriesOrigin,
            chapterLanguage: widget.chapterLanguage,
            seriesId: widget.seriesId,
            dbPath: ref.read(databasePathProvider),
            forceRefresh: force,
          )
          .timeout(const Duration(seconds: 150));
      if (!mounted || generation != _generation) return;
      // A zero-size result is the native/ONNX failure sentinel. Show Retry
      // instead of silently pretending the page has no dialogue.
      final failed = result.imageWidth <= 0 || result.imageHeight <= 0;
      setState(() {
        _ocrResult = failed ? null : result;
        _loading = false;
        _failed = failed;
        _settledUnitId = unitId;
        _settledIndex = index;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _ocrResult = null;
        _loading = false;
        _failed = true;
        _settledUnitId = unitId;
        _settledIndex = index;
      });
    }
  }

  Widget _statusPill(BuildContext context, AppLocalizations l10n) {
    final failed = _failed && !_loading;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      button: failed,
      label: failed ? l10n.readerTranslateFailed : l10n.readerTranslating,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey(failed ? 'reader-ocr-retry' : 'reader-ocr-loading'),
          onTap: failed ? () => _checkOcr(force: true) : null,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Material(
                color: const Color(0xD90E1420),
                shape: StadiumBorder(
                  side: BorderSide(
                    color: failed
                        ? scheme.error.withValues(alpha: 0.75)
                        : scheme.primary.withValues(alpha: 0.45),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (failed)
                        Icon(
                          Icons.error_outline_rounded,
                          size: 14,
                          color: scheme.error,
                        )
                      else
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: scheme.primary,
                          ),
                        ),
                      const SizedBox(width: 6),
                      Text(
                        failed
                            ? l10n.readerTranslateFailed
                            : l10n.readerTranslating,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (failed) ...[
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.refresh_rounded,
                          size: 14,
                          color: Colors.white70,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    ref.listen(settingsProvider.select((s) => s.ocrTranslationEnabled), (
      prev,
      next,
    ) {
      if (next) {
        _checkOcr();
      } else {
        _clear();
      }
    });

    final ocr = _ocrResult;
    final enabled = ref.watch(
      settingsProvider.select((s) => s.ocrTranslationEnabled),
    );
    final preferences = ref.read(preferencesProvider);
    var bubbleOpacity =
        (preferences?.getDouble(ReaderPrefKeys.bubbleOpacity) ??
                ReaderPrefKeys.bubbleOpacityHigh)
            .clamp(0.4, 1.0)
            .toDouble();
    var bubbleTextScale =
        (preferences?.getDouble(ReaderPrefKeys.bubbleTextScale) ??
                ReaderPrefKeys.bubbleScaleMedium)
            .clamp(0.75, 1.4)
            .toDouble();
    // Only stack the typography profile when the lab saved one, so readers
    // that never opened the lab keep their exact bubble defaults.
    if (preferences != null &&
        preferences.containsKey(ReaderTypographyStore.profileKey)) {
      final typo = ReaderTypographyStore.loadProfile(preferences);
      bubbleOpacity = (bubbleOpacity * typo.opacity).clamp(0.4, 1.0).toDouble();
      bubbleTextScale = (bubbleTextScale * typo.fontScale)
          .clamp(0.75, 1.4)
          .toDouble();
    }

    if (!enabled ||
        ocr == null ||
        ocr.bubbles.isEmpty ||
        ocr.imageWidth <= 0 ||
        ocr.imageHeight <= 0) {
      if (enabled && (_loading || _failed)) {
        return Stack(
          alignment: Alignment.center,
          children: [
            widget.child,
            Positioned(
              top: MediaQuery.paddingOf(context).top + BestLayout.minTouch + 8,
              right: 12,
              child: _statusPill(context, l10n),
            ),
          ],
        );
      }
      return widget.child;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Original-size pages are laid out with unbounded constraints; a bubble
        // overlay has no width to position against, so the page stays clean.
        if (!constraints.maxWidth.isFinite) return widget.child;
        final cw = constraints.maxWidth;
        final ch = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : cw * 1.4;

        double displayW, displayH, offsetX, offsetY;
        final imageAspect = ocr.imageWidth / ocr.imageHeight;

        if (widget.continuous) {
          displayW = cw;
          displayH = cw / imageAspect;
          offsetX = 0;
          offsetY = 0;
        } else {
          final containerAspect = cw / ch;
          if (containerAspect > imageAspect) {
            displayH = ch;
            displayW = ch * imageAspect;
            offsetX = (cw - displayW) / 2;
            offsetY = 0;
          } else {
            displayW = cw;
            displayH = cw / imageAspect;
            offsetX = 0;
            offsetY = (ch - displayH) / 2;
          }
        }

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onLongPressStart: (_) => setState(() => _holdingOriginal = true),
          onLongPressEnd: (_) => setState(() => _holdingOriginal = false),
          onLongPressCancel: () => setState(() => _holdingOriginal = false),
          child: Stack(
            alignment: Alignment.center,
            children: [
              widget.child,
              Positioned(
                left: offsetX,
                top: offsetY,
                width: displayW,
                height: displayH,
                child: BubbleOverlayWidget(
                  bubbles: ocr.bubbles,
                  imageWidth: ocr.imageWidth,
                  imageHeight: ocr.imageHeight,
                  displayWidth: displayW,
                  displayHeight: displayH,
                  visible: !_holdingOriginal,
                  forceHide: _holdingOriginal,
                  opacity: bubbleOpacity,
                  textScale: bubbleTextScale,
                  seriesId: widget.seriesId,
                  dbPath: ref.read(databasePathProvider),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Renders a very tall webtoon scan as native 2048 px tiles instead of one
/// texture. Flutter can decode a 20,000 px strip, but a single oversized
/// texture is exactly where low-end GPUs stutter or fail. The native slicer
/// already existed (ported from HikariManga); this is the missing reader hook.
class _WebtoonSliceImage extends ConsumerStatefulWidget {
  const _WebtoonSliceImage({
    super.key,
    this.bytes,
    this.filePath,
    required this.pageId,
    required this.aspectKey,
    required this.fallback,
    required this.index,
    required this.total,
    required this.cacheWidth,
  }) : assert(bytes != null || filePath != null);

  final Uint8List? bytes;
  final String? filePath;
  final String pageId;
  final String aspectKey;
  final Widget fallback;
  final int index;
  final int total;
  final int? cacheWidth;

  @override
  ConsumerState<_WebtoonSliceImage> createState() => _WebtoonSliceImageState();
}

class _WebtoonSliceImageState extends ConsumerState<_WebtoonSliceImage> {
  static const int _sliceHeightThreshold = 3000;
  static const int _slicePixelBytesThreshold = 80000000;

  Future<List<WebtoonSlice>>? _future;

  @override
  void initState() {
    super.initState();
    _future = _loadSlices();
  }

  @override
  void didUpdateWidget(_WebtoonSliceImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bytes != widget.bytes ||
        oldWidget.filePath != widget.filePath ||
        oldWidget.pageId != widget.pageId) {
      _future = _loadSlices();
    }
  }

  Future<List<WebtoonSlice>> _loadSlices() async {
    final Uint8List bytes;
    final source = widget.bytes;
    if (source != null) {
      bytes = source;
    } else {
      final path = widget.filePath;
      if (path == null) return const <WebtoonSlice>[];
      try {
        bytes = await File(path).readAsBytes();
      } catch (_) {
        return const <WebtoonSlice>[];
      }
    }
    if (bytes.isEmpty) return const <WebtoonSlice>[];
    // Decide slicing from image header dimensions (<1 ms, zero pixel decode)
    // instead of a byte-size cutoff, and cache aspect ratio to stop scroll jumps.
    var needsSlice = false;
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final width = descriptor.width;
      final height = descriptor.height;
      descriptor.dispose();
      buffer.dispose();
      _rememberWebtoonAspect(widget.aspectKey, width, height);
      needsSlice =
          height > _sliceHeightThreshold ||
          (width * height * 4 > _slicePixelBytesThreshold);
    } catch (_) {
      final client = ref.read(ocrClientProvider);
      needsSlice = await client.shouldSliceWebtoon(bytes);
    }
    if (!needsSlice) return const <WebtoonSlice>[];
    final client = ref.read(ocrClientProvider);
    final slices = await client.sliceWebtoon(
      bytes: bytes,
      pageId: widget.pageId,
    );
    if (slices.isNotEmpty) {
      final totalH = slices.fold<int>(0, (sum, s) => sum + s.height);
      _rememberWebtoonAspect(widget.aspectKey, slices.first.width, totalH);
    }
    return slices;
  }

  void _reload() {
    setState(() => _future = _loadSlices());
  }

  @override
  Widget build(BuildContext context) {
    final cachedAspect = _webtoonAspectCache[widget.aspectKey];
    return FutureBuilder<List<WebtoonSlice>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _PageLoading(
            index: widget.index,
            total: widget.total,
            fill: false,
            aspectRatio: cachedAspect,
          );
        }
        final slices = snapshot.data ?? const <WebtoonSlice>[];
        if (snapshot.hasError || slices.isEmpty) return widget.fallback;
        return Semantics(
          label: AppLocalizations.of(context).pageImage,
          image: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final slice in slices)
                SizedBox(
                  width: double.infinity,
                  child: AspectRatio(
                    aspectRatio: slice.aspectRatio,
                    child: RepaintBoundary(
                      child: ValueListenableBuilder<FilterQuality>(
                        valueListenable: _readerScrollFilterQuality,
                        builder: (context, quality, _) => Image.file(
                          File(slice.filePath),
                          width: double.infinity,
                          fit: BoxFit.fill,
                          cacheWidth: widget.cacheWidth,
                          filterQuality: quality,
                          gaplessPlayback: true,
                          errorBuilder: (context, error, stack) {
                            return _PageError(
                              message: '$error',
                              onRetry: _reload,
                              index: widget.index,
                              total: widget.total,
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ResourcePage extends ConsumerStatefulWidget {
  const _ResourcePage({
    super.key,
    required this.unitId,
    required this.resource,
    required this.sourceId,
    required this.index,
    required this.total,
    this.continuous = false,
    this.fit = ReaderFit.screen,
    this.colorFilter = const ReaderColorFilter(),
    this.viewportScale = 1,
    this.inputLocked = false,
    this.zoomFocal = Offset.zero,
    this.manualScroll = 0,
    this.active = true,
    this.seriesId,
    this.seriesOrigin,
    this.chapterLanguage,
    this.cropEnabled = false,
    this.cropAuto = true,
    this.cropMargin = 0.0,
    this.smartWebtoon = false,
    this.regionMode = false,
    this.onRegionSelected,
  });

  final String unitId;
  final MediaResource resource;
  final String sourceId;
  final int index;
  final int total;
  final bool continuous;
  final ReaderFit fit;
  final ReaderColorFilter colorFilter;
  final double viewportScale;
  final bool inputLocked;
  final Offset zoomFocal;
  final double manualScroll;
  final bool active;
  final String? seriesId;
  final String? seriesOrigin;
  final String? chapterLanguage;
  final bool cropEnabled;
  final bool cropAuto;
  final double cropMargin;
  final bool smartWebtoon;
  final bool regionMode;
  final void Function(Rect normalized, Uint8List? bytes)? onRegionSelected;

  @override
  ConsumerState<_ResourcePage> createState() => _ResourcePageState();
}

class _ResourcePageState extends ConsumerState<_ResourcePage> {
  final ScrollController _widthController = ScrollController();
  final GlobalKey _imageKey = GlobalKey();
  double _pendingWidthAdjustment = 0;
  bool _widthAdjustmentScheduled = false;
  ReaderCropFractions _crop = const ReaderCropFractions.none();
  String? _cropSignatureDone;

  /// Bytes for an image page: the extension host's signed response, or the
  /// shared disk cache for an ordinary source. Null for files and videos.
  Future<Uint8List?>? _bytes;

  /// Present when the shared page cache already holds this page in memory.
  /// Painting it synchronously removes the flash on a mode switch.
  Uint8List? _memoryBytes;

  /// Bumped by a retry so a failed network page is requested again instead of
  /// replaying the failed image from the flutter image cache.
  int _attempt = 0;

  /// A transient failure gets one quiet retry before the reader is asked to
  /// act. More than one would hammer a source that is genuinely down.
  /// True when an image's natural aspect ratio is a tall webtoon strip
  /// (`height / width > 2.2`). In Paged mode such strips are rendered
  /// `fitWidth` inside a vertical scroll viewport instead of shrinking into
  /// a 40–60 px noodle.
  bool _isTallStrip = false;
  bool _aspectChecked = false;
  bool _autoRetried = false;
  Timer? _retryTimer;

  @override
  void initState() {
    super.initState();
    _loadSignedImage();
    _probeTallStripIfNeeded();
  }

  String get _aspectKey => '${widget.unitId}:${widget.index}';

  void _probeTallStripIfNeeded() {
    if (_aspectChecked) return;
    _aspectChecked = true;
    unawaited(() async {
      final bytes = await _getImageBytes();
      if (!mounted || bytes == null || bytes.isEmpty) return;
      try {
        final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        final width = descriptor.width;
        final height = descriptor.height;
        descriptor.dispose();
        buffer.dispose();
        _rememberWebtoonAspect(_aspectKey, width, height);
        if (!mounted || width <= 0 || widget.continuous) return;
        final tall = (height / width) > 2.2;
        if (tall != _isTallStrip) {
          setState(() => _isTallStrip = tall);
        }
      } catch (_) {}
    }());
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _widthController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_ResourcePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.continuous &&
        widget.fit == ReaderFit.width &&
        oldWidget.fit == ReaderFit.width &&
        widget.active &&
        oldWidget.active) {
      final focalAdjustment =
          widget.zoomFocal.dy *
          (1 / oldWidget.viewportScale - 1 / widget.viewportScale);
      _adjustWidthScroll(
        focalAdjustment + widget.manualScroll - oldWidget.manualScroll,
      );
    }
    if (oldWidget.continuous && !widget.continuous && !_aspectChecked) {
      _probeTallStripIfNeeded();
    }
    if (oldWidget.resource != widget.resource ||
        oldWidget.sourceId != widget.sourceId) {
      _retryTimer?.cancel();
      _autoRetried = false;
      _isTallStrip = false;
      _aspectChecked = false;
      _attempt++;
      _bytes = null;
      _memoryBytes = null;
      _crop = const ReaderCropFractions.none();
      _cropSignatureDone = null;
      _loadSignedImage();
      _probeTallStripIfNeeded();
    }
  }

  String get _cropSignature =>
      '${widget.index}|${widget.cropAuto}|${widget.smartWebtoon}|'
      '${widget.cropMargin.toStringAsFixed(3)}';

  /// Schedules a crop pass when the crop controls or page change. Runs in the
  /// frame rather than during build so detection can call setState.
  void _scheduleCropDetection() {
    if (!widget.cropEnabled) {
      _crop = const ReaderCropFractions.none();
      _cropSignatureDone = null;
      return;
    }
    final signature = _cropSignature;
    if (_cropSignatureDone == signature) return;
    _cropSignatureDone = signature;
    if (!widget.cropAuto && !widget.smartWebtoon) {
      _crop = ReaderCropFractions.uniform(widget.cropMargin);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_detectCrop(signature));
    });
  }

  Future<void> _detectCrop(String signature) async {
    if (!mounted || _cropSignatureDone != signature) return;
    final bytes = await _getImageBytes();
    if (!mounted || _cropSignatureDone != signature) return;
    ReaderCropFractions? detected;
    if (bytes != null && bytes.isNotEmpty) {
      if (widget.smartWebtoon) {
        detected = await detectVerticalBands(bytes);
      } else if (widget.cropAuto) {
        final insets = await detectAutoCrop(bytes);
        if (insets != null) {
          detected = ReaderCropFractions(
            left: insets.left.toDouble(),
            top: insets.top.toDouble(),
            right: insets.right.toDouble(),
            bottom: insets.bottom.toDouble(),
          );
        }
      }
    }
    if (!mounted || _cropSignatureDone != signature) return;
    if (detected == null) {
      if (_crop.isEmpty) return;
      setState(() => _crop = const ReaderCropFractions.none());
      return;
    }
    final limited = detected.limited(
      widget.cropMargin.clamp(0.02, 0.18).toDouble(),
    );
    final next = limited.isEmpty ? const ReaderCropFractions.none() : limited;
    setState(() => _crop = next);
  }

  Future<void> _handleRegionSelected(Rect normalized) async {
    final callback = widget.onRegionSelected;
    if (callback == null) return;
    final bytes = await _getImageBytes();
    if (!mounted) return;
    callback(normalized, bytes);
  }

  void _adjustWidthScroll(double adjustment) {
    if (adjustment.abs() < 0.001) return;
    _pendingWidthAdjustment += adjustment;
    if (_widthAdjustmentScheduled) return;
    _widthAdjustmentScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _widthAdjustmentScheduled = false;
      if (!mounted || !_widthController.hasClients) return;
      final offset = _widthController.offset + _pendingWidthAdjustment;
      _pendingWidthAdjustment = 0;
      _widthController.jumpTo(
        offset
            .clamp(
              _widthController.position.minScrollExtent,
              _widthController.position.maxScrollExtent,
            )
            .toDouble(),
      );
    });
  }

  void _handleImageError() {
    if (_autoRetried) return;
    _autoRetried = true;
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) _retry();
    });
  }

  void _loadSignedImage() {
    _memoryBytes = null;
    final resource = widget.resource;
    if (resource is FileResource) {
      // Keep FileImage's decoded scan alive when switching layouts. A repair
      // evicts it explicitly in _retry before reading the path again.
      return;
    }
    if (resource is! ImageResource) return;
    final cache = ref.read(pageImageCacheProvider);
    _memoryBytes = cache.memoryBytes(resource);
    final source = extensionSourceIdOf(widget.sourceId);
    if (source != null) {
      // Extension pages are signed by the host, so cache the bytes it returned
      // rather than issuing a second request with the wrong signature.
      final host = ref.read(extensionHostProvider);
      _bytes = cache.loadWith(
        resource,
        () => host.imageBytes(source, resource.url, headers: resource.headers),
      );
    } else {
      // Ordinary pages share a disk cache keyed by URL and headers, so a
      // reopened chapter paints from storage instead of the network.
      _bytes = cache.load(resource);
    }
  }

  Future<Uint8List?> _getImageBytes() async {
    final resource = widget.resource;
    if (resource is ImageResource) {
      if (_bytes != null) {
        final b = await _bytes;
        if (b != null && b.isNotEmpty) return b;
      }
      try {
        final res = await ref
            .read(httpClientProvider)
            .get(
              Uri.parse(resource.url),
              headers: resource.headers.isEmpty ? null : resource.headers,
            );
        if (res.statusCode == 200) return res.bodyBytes;
      } catch (_) {}
    } else if (resource is FileResource) {
      try {
        return await File(resource.path).readAsBytes();
      } catch (_) {}
    }
    return null;
  }

  bool get _fitsWidth =>
      widget.continuous || widget.fit == ReaderFit.width || _isTallStrip;

  BoxFit get _imageFit {
    if (_fitsWidth) return BoxFit.fitWidth;
    if (widget.fit == ReaderFit.height) return BoxFit.fitHeight;
    if (widget.fit == ReaderFit.original) return BoxFit.none;
    return BoxFit.contain;
  }

  double? get _imageWidth => _fitsWidth ? double.infinity : null;

  void _retry() {
    _retryTimer?.cancel();
    final resource = widget.resource;
    unawaited(() async {
      // A retry after a decode failure must not read the same damaged file
      // again. Drop it before asking the source for a fresh copy, including
      // extension pages that now live in the shared cache.
      if (resource is ImageResource) {
        await ref.read(pageImageCacheProvider).evict(resource);
      } else if (resource is FileResource) {
        // The file was repaired in place; FileImage does not include bytes or
        // mtime in its key, so drop the decoded copy before reading it again.
        PaintingBinding.instance.imageCache.evict(
          FileImage(File(resource.path)),
        );
      }
      if (!mounted) return;
      setState(() {
        _attempt++;
        _bytes = null;
        _memoryBytes = null;
        _cropSignatureDone = null;
        _loadSignedImage();
      });
    }());
  }

  /// One decode width for the life of the page, independent of pinch scale.
  /// Two screen widths, capped at 1600 pixels, keep a 2× zoom reasonably sharp
  /// on a weak phone without swapping the provider (and flashing a loading
  /// card) mid-gesture.
  int? get _cacheWidth => computeReaderDecodeWidth(
    context,
    fit: widget.fit,
    continuous: widget.continuous,
    prefs: ref.read(preferencesProvider),
  );

  /// Pinch belongs to the viewport in every mode. At fit width the inner scroll
  /// view keeps native vertical dragging; original size retains its intrinsic
  /// pan surface, but cannot fight the viewport's pinch or zoomed panning.
  Widget _pageBody(Widget child) {
    final withOcr = _OcrPageOverlay(
      unitId: widget.unitId,
      index: widget.index,
      getBytes: _getImageBytes,
      continuous: _fitsWidth,
      seriesId: widget.seriesId,
      seriesOrigin: widget.seriesOrigin,
      chapterLanguage: widget.chapterLanguage,
      child: child,
    );
    final withFilter = ReaderColorFilterOverlay(
      filter: widget.colorFilter,
      child: withOcr,
    );
    final framed = ReaderCropFrame(
      fractions: widget.regionMode ? const ReaderCropFractions.none() : _crop,
      child: withFilter,
    );
    if (widget.continuous) return framed;
    if (_isTallStrip) {
      return LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            controller: _widthController,
            physics: widget.inputLocked
                ? const NeverScrollableScrollPhysics()
                : const ClampingScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Align(alignment: Alignment.topCenter, child: framed),
            ),
          );
        },
      );
    }
    return switch (widget.fit) {
      ReaderFit.width => LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            controller: _widthController,
            physics: widget.inputLocked
                ? const NeverScrollableScrollPhysics()
                : const ClampingScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(child: framed),
            ),
          );
        },
      ),
      ReaderFit.height => LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: widget.inputLocked || widget.viewportScale > 1.001
                ? const NeverScrollableScrollPhysics()
                : const ClampingScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: constraints.maxWidth,
                maxHeight: constraints.maxHeight,
              ),
              child: SizedBox(
                height: constraints.maxHeight,
                child: FittedBox(fit: BoxFit.fitHeight, child: framed),
              ),
            ),
          );
        },
      ),
      ReaderFit.original => InteractiveViewer(
        constrained: false,
        scaleEnabled: false,
        panEnabled: !widget.inputLocked && widget.viewportScale <= 1.001,
        // Start at the top of the scan, not its middle: a page taller than
        // the screen must open where reading starts.
        alignment: Alignment.topCenter,
        boundaryMargin: const EdgeInsets.all(80),
        minScale: 1,
        maxScale: 1,
        child: framed,
      ),
      ReaderFit.screen => Center(child: framed),
    };
  }

  /// Stable, filename-safe cache key for the native tile files. FNV-1a keeps
  /// the key identical across launches without trusting `String.hashCode`.
  String get _slicePageId {
    var hash = 2166136261;
    for (final code in '${widget.unitId}:${widget.index}'.codeUnits) {
      hash ^= code;
      hash = (hash * 16777619) & 0xFFFFFFFF;
    }
    return '${widget.index}_${hash.toRadixString(16)}';
  }

  Widget _byteImage(Uint8List bytes, {required int? cacheWidth}) {
    final image = _plainByteImage(bytes, cacheWidth: cacheWidth);
    if (!widget.continuous) return image;
    return _WebtoonSliceImage(
      key: ValueKey('slices-${widget.unitId}-${widget.index}-$_attempt'),
      bytes: bytes,
      pageId: _slicePageId,
      aspectKey: _aspectKey,
      fallback: image,
      index: widget.index,
      total: widget.total,
      cacheWidth: cacheWidth,
    );
  }

  Widget _fileImage(String path, {required int? cacheWidth}) {
    final image = RepaintBoundary(
      child: ValueListenableBuilder<FilterQuality>(
        valueListenable: _readerScrollFilterQuality,
        builder: (context, quality, _) => Image.file(
          File(path),
          key: ValueKey('file-$path-$_attempt'),
          width: _imageWidth,
          fit: _imageFit,
          cacheWidth: cacheWidth,
          filterQuality: quality,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
              _pageFrame(
                context,
                child,
                frame,
                wasSynchronouslyLoaded,
                reserveHeight: _fitsWidth,
                index: widget.index,
                total: widget.total,
                aspectRatio: _webtoonAspectCache[_aspectKey],
              ),
          errorBuilder:
              (BuildContext context, Object error, StackTrace? stack) {
                _handleImageError();
                return _PageError(
                  message: '$error',
                  onRetry: _retry,
                  index: widget.index,
                  total: widget.total,
                );
              },
        ),
      ),
    );
    if (!widget.continuous) return image;
    return _WebtoonSliceImage(
      key: ValueKey('file-slices-$path-$_attempt'),
      filePath: path,
      pageId: _slicePageId,
      aspectKey: _aspectKey,
      fallback: image,
      index: widget.index,
      total: widget.total,
      cacheWidth: cacheWidth,
    );
  }

  Widget _plainByteImage(Uint8List bytes, {required int? cacheWidth}) {
    return RepaintBoundary(
      child: ValueListenableBuilder<FilterQuality>(
        valueListenable: _readerScrollFilterQuality,
        builder: (context, quality, _) => Image.memory(
          bytes,
          width: _imageWidth,
          fit: _imageFit,
          cacheWidth: cacheWidth,
          filterQuality: quality,
          gaplessPlayback: true,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
              _pageFrame(
                context,
                child,
                frame,
                wasSynchronouslyLoaded,
                reserveHeight: _fitsWidth,
                index: widget.index,
                total: widget.total,
                aspectRatio: _webtoonAspectCache[_aspectKey],
              ),
          errorBuilder:
              (BuildContext context, Object error, StackTrace? stack) {
                _handleImageError();
                return _PageError(
                  message: '$error',
                  onRetry: _retry,
                  index: widget.index,
                  total: widget.total,
                );
              },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _scheduleCropDetection();
    final resource = widget.resource;
    final retry = _retry;
    final cacheWidth = _cacheWidth;
    final content = switch (resource) {
      ImageResource(:final url, :final headers) => _pageBody(
        Center(
          child: KeyedSubtree(
            key: _imageKey,
            child: _bytes == null
                ? _networkImage(
                    url,
                    headers,
                    fit: _imageFit,
                    width: _imageWidth,
                    cacheWidth: cacheWidth,
                    key: ValueKey('network-$url-$_attempt'),
                    onRetry: retry,
                    onError: _handleImageError,
                    reserveHeight: _fitsWidth,
                    index: widget.index,
                    total: widget.total,
                  )
                : _memoryBytes != null
                ? _byteImage(_memoryBytes!, cacheWidth: cacheWidth)
                : FutureBuilder<Uint8List?>(
                    key: ValueKey('bytes-$_attempt'),
                    future: _bytes,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        _handleImageError();
                        return _PageError(
                          message: '${snapshot.error}',
                          onRetry: retry,
                          index: widget.index,
                          total: widget.total,
                        );
                      }
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return _PageLoading(
                          index: widget.index,
                          total: widget.total,
                          fill: !_fitsWidth,
                          aspectRatio: _webtoonAspectCache[_aspectKey],
                        );
                      }
                      final bytes = snapshot.data;
                      if (bytes == null || bytes.isEmpty) {
                        // The host is absent (tests, desktop) or declined.
                        return _networkImage(
                          url,
                          headers,
                          fit: _imageFit,
                          width: _imageWidth,
                          cacheWidth: cacheWidth,
                          key: ValueKey('fallback-$url-$_attempt'),
                          onRetry: retry,
                          onError: _handleImageError,
                          reserveHeight: _fitsWidth,
                          index: widget.index,
                          total: widget.total,
                        );
                      }
                      return _byteImage(bytes, cacheWidth: cacheWidth);
                    },
                  ),
          ),
        ),
      ),
      FileResource(:final path) => _pageBody(
        Center(
          child: KeyedSubtree(
            key: _imageKey,
            child: _fileImage(path, cacheWidth: cacheWidth),
          ),
        ),
      ),
      SyntheticPage(index: final pageIndex, label: final label) =>
        widget.continuous
            ? AspectRatio(
                aspectRatio: 3 / 4,
                child: _SyntheticPageView(
                  page: pageIndex,
                  label: label,
                  position: widget.index,
                  total: widget.total,
                ),
              )
            : _SyntheticPageView(
                page: pageIndex,
                label: label,
                position: widget.index,
                total: widget.total,
              ),
      VideoResource() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.play_circle_outline,
                color: Colors.white54,
                size: 56,
              ),
              const SizedBox(height: 16),
              Text(
                AppLocalizations.of(context).videoInPlayer,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, height: 1.5),
              ),
            ],
          ),
        ),
      ),
    };
    if (!widget.regionMode) return content;
    return _RegionSelector(
      imageKey: _imageKey,
      onSelected: _handleRegionSelected,
      child: content,
    );
  }
}

/// A generated guide page. It is drawn, not downloaded, so the reader is fully
/// usable offline and the app never pretends a placeholder is licensed art.
class _SyntheticPageView extends StatelessWidget {
  const _SyntheticPageView({
    required this.page,
    required this.label,
    required this.position,
    required this.total,
  });

  final int page;
  final String label;
  final int position;
  final int total;

  static const List<List<Color>> _palettes = [
    [Color(0xFF15121B), Color(0xFF3A2233)],
    [Color(0xFF101A18), Color(0xFF1F4038)],
    [Color(0xFF1B1610), Color(0xFF4A3320)],
    [Color(0xFF111823), Color(0xFF233A52)],
  ];

  @override
  Widget build(BuildContext context) {
    final palette = _palettes[page % _palettes.length];

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: palette,
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Center(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                height: 1.25,
                fontWeight: FontWeight.w800,
                letterSpacing: 0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lets the reader drag a rectangle over a page image and reports the
/// selection as fractions of the actual rendered image box.
class _RegionSelector extends StatefulWidget {
  const _RegionSelector({
    required this.imageKey,
    required this.onSelected,
    required this.child,
  });

  final GlobalKey imageKey;
  final ValueChanged<Rect> onSelected;
  final Widget child;

  @override
  State<_RegionSelector> createState() => _RegionSelectorState();
}

class _RegionSelectorState extends State<_RegionSelector> {
  Offset? _start;
  Offset? _current;

  void _onPanStart(DragStartDetails details) {
    setState(() {
      _start = details.localPosition;
      _current = details.localPosition;
    });
  }

  void _onPanUpdate(DragUpdateDetails details) {
    setState(() => _current = details.localPosition);
  }

  void _onPanEnd(DragEndDetails details) {
    final start = _start;
    final end = _current;
    setState(() {
      _start = null;
      _current = null;
    });
    if (start == null || end == null) return;
    final root = context.findRenderObject();
    final image = widget.imageKey.currentContext?.findRenderObject();
    if (root is! RenderBox ||
        !root.hasSize ||
        image is! RenderBox ||
        !image.hasSize ||
        image.size.width <= 0 ||
        image.size.height <= 0) {
      return;
    }
    final imageOrigin =
        image.localToGlobal(Offset.zero) - root.localToGlobal(Offset.zero);
    final imageRect = Offset.zero & image.size;
    final selection = Rect.fromPoints(
      start,
      end,
    ).intersect(imageRect.shift(imageOrigin));
    if (selection.width < 12 || selection.height < 12) return;
    final normalized = Rect.fromLTRB(
      ((selection.left - imageOrigin.dx) / imageRect.width).clamp(0.0, 1.0),
      ((selection.top - imageOrigin.dy) / imageRect.height).clamp(0.0, 1.0),
      ((selection.right - imageOrigin.dx) / imageRect.width).clamp(0.0, 1.0),
      ((selection.bottom - imageOrigin.dy) / imageRect.height).clamp(0.0, 1.0),
    );
    if (normalized.width < 0.02 || normalized.height < 0.02) return;
    widget.onSelected(normalized);
  }

  @override
  Widget build(BuildContext context) {
    final start = _start;
    final current = _current;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: GestureDetector(
            key: const ValueKey('reader-region-selector'),
            behavior: HitTestBehavior.opaque,
            onPanStart: _onPanStart,
            onPanUpdate: _onPanUpdate,
            onPanEnd: _onPanEnd,
            child: CustomPaint(
              painter: _RegionSelectionPainter(
                selection: start == null || current == null
                    ? null
                    : Rect.fromPoints(start, current),
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RegionSelectionPainter extends CustomPainter {
  const _RegionSelectionPainter({required this.selection, required this.color});

  final Rect? selection;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = selection;
    if (rect == null || rect.isEmpty) return;
    final bounds = Offset.zero & size;
    final shaded = Path.combine(
      PathOperation.difference,
      Path()..addRect(bounds),
      Path()..addRect(rect),
    );
    canvas.drawPath(
      shaded,
      Paint()..color = Colors.black.withValues(alpha: 0.34),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color,
    );
    final handle = Paint()..color = color;
    for (final corner in <Offset>[
      rect.topLeft,
      rect.topRight,
      rect.bottomLeft,
      rect.bottomRight,
    ]) {
      canvas.drawCircle(corner, 4, handle);
    }
  }

  @override
  bool shouldRepaint(_RegionSelectionPainter oldDelegate) =>
      oldDelegate.selection != selection || oldDelegate.color != color;
}

/// Floating status pill shown while selected-region translation is active.
class _RegionBanner extends StatelessWidget {
  const _RegionBanner({
    required this.busy,
    required this.label,
    required this.closeLabel,
    required this.onClose,
  });

  final bool busy;
  final String label;
  final String closeLabel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        key: const ValueKey('reader-region-banner'),
        color: const Color(0xE60E1420),
        shape: StadiumBorder(
          side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 4, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              else
                const Icon(
                  Icons.crop_free_rounded,
                  size: 16,
                  color: Colors.white,
                ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('reader-region-close'),
                tooltip: closeLabel,
                onPressed: onClose,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: BestLayout.minTouch,
                  height: BestLayout.minTouch,
                ),
                color: Colors.white,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
