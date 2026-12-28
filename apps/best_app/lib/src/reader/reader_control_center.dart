import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import '../widgets/reader_settings_sheet.dart';
import 'reader_a11y.dart';
import 'reader_comfort.dart';
import 'reader_data_lab.dart';
import 'reader_extras.dart';
import 'reader_gesture_lab.dart';
import 'reader_insights.dart';
import 'reader_cleanup_lab.dart';
import 'reader_nav_lab.dart';
import 'reader_page_lab.dart';
import 'reader_perf_lab.dart';
import 'reader_sync_lab.dart';
import 'reader_text_lab.dart';
import 'reader_timer_lab.dart';
import 'reader_typography_lab.dart';

/// Reader-only control center: quick page jumps, chapter moves, appearance
/// chips, presets, device tuning, diagnostics and session goal controls.
class ReaderControlCenterSheet extends ConsumerStatefulWidget {
  const ReaderControlCenterSheet({
    super.key,
    required this.media,
    required this.unit,
    required this.currentPage,
    required this.totalPages,
    required this.bookmarked,
    required this.autoScrolling,
    required this.autoScrollSpeedLabel,
    required this.sessionElapsedSeconds,
    required this.sessionPagesRead,
    required this.hasPreviousUnit,
    required this.hasNextUnit,
    required this.onJump,
    required this.onPreviousUnit,
    required this.onNextUnit,
    required this.onOpenJump,
    required this.onOpenPageGrid,
    required this.onOpenBookmarks,
    required this.onOpenChapters,
    required this.onOpenNotes,
    required this.onOpenExtras,
    required this.onOpenSettings,
    required this.onOpenShortcuts,
    required this.onOpenColorFilter,
    required this.onToggleBookmark,
    required this.onToggleMode,
    required this.onToggleDirection,
    required this.onToggleAutoScroll,
    required this.onCycleAutoScrollSpeed,
    required this.onResetZoom,
    required this.onSharePage,
    required this.onReadAloud,
    this.onRetranslate,
    this.onChanged,
  });

  final Media media;
  final MediaUnit unit;
  final int currentPage;
  final int totalPages;
  final bool bookmarked;
  final bool autoScrolling;
  final String? autoScrollSpeedLabel;
  final int sessionElapsedSeconds;
  final int sessionPagesRead;
  final bool hasPreviousUnit;
  final bool hasNextUnit;
  final ValueChanged<int> onJump;
  final VoidCallback onPreviousUnit;
  final VoidCallback onNextUnit;
  final VoidCallback onOpenJump;
  final VoidCallback onOpenPageGrid;
  final VoidCallback onOpenBookmarks;
  final VoidCallback onOpenChapters;
  final VoidCallback onOpenNotes;
  final VoidCallback onOpenExtras;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenShortcuts;
  final VoidCallback onOpenColorFilter;
  final VoidCallback onToggleBookmark;
  final VoidCallback onToggleMode;
  final VoidCallback onToggleDirection;
  final VoidCallback onToggleAutoScroll;
  final VoidCallback onCycleAutoScrollSpeed;
  final VoidCallback onResetZoom;
  final VoidCallback onSharePage;
  final VoidCallback onReadAloud;
  final VoidCallback? onRetranslate;
  final VoidCallback? onChanged;

  @override
  ConsumerState<ReaderControlCenterSheet> createState() =>
      _ReaderControlCenterSheetState();
}

class _ReaderControlCenterSheetState
    extends ConsumerState<ReaderControlCenterSheet> {
  SharedPreferences? get _prefs => ref.read(preferencesProvider);

  bool _boolPref(String key, bool fallback) =>
      _prefs?.getBool(key) ?? fallback;
  String _stringPref(String key, String fallback) =>
      _prefs?.getString(key) ?? fallback;
  int _intPref(String key, int fallback) => _prefs?.getInt(key) ?? fallback;

  void _putBool(String key, bool value) {
    unawaited(_prefs?.setBool(key, value));
  }

  void _putString(String key, String value) {
    unawaited(_prefs?.setString(key, value));
  }

  void _putInt(String key, int value) {
    unawaited(_prefs?.setInt(key, value));
  }

  void _putDouble(String key, double value) {
    unawaited(_prefs?.setDouble(key, value));
  }

  void _notify() {
    widget.onChanged?.call();
  }

  void _refresh() {
    if (mounted) setState(() {});
    _notify();
  }

  void _closeThen(VoidCallback action) {
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) => action());
  }

  int get _lastIndex => widget.totalPages > 0 ? widget.totalPages - 1 : 0;

  int _clampPage(int page) {
    if (widget.totalPages <= 0) return 0;
    return page.clamp(0, _lastIndex).toInt();
  }

  void _jumpTo(int page) {
    final target = _clampPage(page);
    _closeThen(() => widget.onJump(target));
  }

  void _jumpBy(int delta) => _jumpTo(widget.currentPage + delta);

  void _jumpPercent(int percent) {
    if (widget.totalPages <= 0) return;
    final target = ((widget.totalPages * percent) / 100).floor();
    _jumpTo(target);
  }

  void _togglePref(String key, bool value) {
    _putBool(key, value);
    _refresh();
  }

  void _setStringPref(String key, String value) {
    _putString(key, value);
    _refresh();
  }

  void _setIntPref(String key, int value) {
    _putInt(key, value);
    _refresh();
  }

  void _setDoublePref(String key, double value) {
    _putDouble(key, value);
    _refresh();
  }

  void _resetTuning() {
    _putBool(ReaderPrefKeys.hudVisible, true);
    _putBool(ReaderPrefKeys.hudProgress, true);
    _putBool(ReaderPrefKeys.immersiveProgress, true);
    _putBool(ReaderPrefKeys.zoomIndicator, true);
    _putBool(ReaderPrefKeys.ocrPrefetch, true);
    _putString(ReaderPrefKeys.prefetchDepth, ReaderPrefKeys.depthBalanced);
    _putString(ReaderPrefKeys.decodeQuality, ReaderPrefKeys.decodeBalanced);
    _putString(ReaderPrefKeys.saveDebounce, ReaderPrefKeys.debounceBalanced);
    _putInt(ReaderPrefKeys.sessionGoalPages, 0);
    _putDouble(
      ReaderPrefKeys.bubbleTextScale,
      ReaderPrefKeys.bubbleScaleMedium,
    );
    _putDouble(ReaderPrefKeys.bubbleOpacity, ReaderPrefKeys.bubbleOpacityHigh);
    _refresh();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context).readerControlResetDone),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _openInsights() {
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
      builder: (_) => ReaderInsightsSheet(
        media: widget.media,
        unit: widget.unit,
        currentPage: widget.currentPage,
        totalPages: widget.totalPages,
        bookmarked: widget.bookmarked,
        autoScrolling: widget.autoScrolling,
        autoScrollSpeedLabel: widget.autoScrollSpeedLabel,
        sessionElapsedSeconds: widget.sessionElapsedSeconds,
        sessionPagesRead: widget.sessionPagesRead,
        hasPreviousUnit: widget.hasPreviousUnit,
        hasNextUnit: widget.hasNextUnit,
        onJump: widget.onJump,
        onPreviousUnit: widget.onPreviousUnit,
        onNextUnit: widget.onNextUnit,
        onOpenJump: widget.onOpenJump,
        onOpenPageGrid: widget.onOpenPageGrid,
        onOpenBookmarks: widget.onOpenBookmarks,
        onOpenChapters: widget.onOpenChapters,
        onOpenNotes: widget.onOpenNotes,
        onOpenExtras: widget.onOpenExtras,
        onOpenSettings: widget.onOpenSettings,
        onOpenShortcuts: widget.onOpenShortcuts,
        onOpenColorFilter: widget.onOpenColorFilter,
        onToggleBookmark: widget.onToggleBookmark,
        onToggleMode: widget.onToggleMode,
        onToggleDirection: widget.onToggleDirection,
        onToggleAutoScroll: widget.onToggleAutoScroll,
        onCycleAutoScrollSpeed: widget.onCycleAutoScrollSpeed,
        onResetZoom: widget.onResetZoom,
        onSharePage: widget.onSharePage,
        onReadAloud: widget.onReadAloud,
        onRetranslate: widget.onRetranslate,
        onChanged: widget.onChanged,
      ),
    ).whenComplete(() {
      if (mounted) setState(() {});
    });
  }

  void _openComfort() {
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
      builder: (_) => ReaderComfortSheet(
        media: widget.media,
        onOpenColorFilter: widget.onOpenColorFilter,
        onChanged: widget.onChanged,
      ),
    ).whenComplete(() {
      if (mounted) setState(() {});
    });
  }

  void _openA11y() {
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
      builder: (_) => ReaderA11ySheet(
        media: widget.media,
        onChanged: widget.onChanged,
      ),
    ).whenComplete(() {
      if (mounted) setState(() {});
    });
  }

  void _openLab(Widget Function() builder) {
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
      builder: (_) => builder(),
    ).whenComplete(() {
      if (mounted) setState(() {});
    });
  }

  void _openDataLab() => _openLab(
    () => ReaderDataLabSheet(
      media: widget.media,
      onChanged: widget.onChanged,
    ),
  );

  void _openGestureLab() => _openLab(
    () => ReaderGestureSheet(
      media: widget.media,
      onChanged: widget.onChanged,
    ),
  );

  void _openPageLab() => _openLab(
    () => ReaderPageLabSheet(
      media: widget.media,
      onChanged: widget.onChanged,
    ),
  );

  void _openTypoLab() => _openLab(
    () => ReaderTypographyLabSheet(
      media: widget.media,
      onChanged: widget.onChanged,
    ),
  );

  void _openTimerLab() => _openLab(
    () => ReaderTimerLabSheet(
      media: widget.media,
      onChanged: widget.onChanged,
    ),
  );

  void _openPerfLab() => _openLab(
    () => ReaderPerfLabSheet(
      media: widget.media,
      onChanged: widget.onChanged,
    ),
  );

  void _openTextLab() => _openLab(
    () => ReaderTextLabSheet(
      media: widget.media,
      onChanged: widget.onChanged,
    ),
  );

  void _openCleanupLab() => _openLab(
    () => ReaderCleanupLabSheet(
      media: widget.media,
      onChanged: widget.onChanged,
    ),
  );

  void _openNavLab() => _openLab(
    () => ReaderNavLabSheet(
      media: widget.media,
      onChanged: widget.onChanged,
    ),
  );

  void _openSyncLab() => _openLab(
    () => ReaderSyncLabSheet(
      media: widget.media,
      onChanged: widget.onChanged,
    ),
  );

  ReaderSettingsController get _controller =>
      ref.read(readerSettingsControllerProvider(widget.media.id));

  void _applyPreset(VoidCallback apply) {
    apply();
    _refresh();
  }

  void _applyManga(ReaderDirection direction) {
    final c = _controller;
    c.setReaderMode(ReaderMode.paged);
    c.setReaderDirection(direction);
    c.setReaderFit(ReaderFit.screen);
    c.setReaderBackground(ReaderBackground.black);
    c.setReaderSpreadMode(ReaderSpreadMode.single);
    c.setReaderWebtoonGap(0);
    c.setReaderTapZones(true);
    c.setReaderTapZoneSize(ReaderTapZoneSize.medium);
  }

  void _applyWebtoon(ReaderBackground background, int gap) {
    final c = _controller;
    c.setReaderMode(ReaderMode.vertical);
    c.setReaderBackground(background);
    c.setReaderFit(ReaderFit.width);
    c.setReaderWebtoonGap(gap);
  }

  String _percent(AppLocalizations l10n) {
    if (widget.totalPages <= 0) return '0%';
    final current = _clampPage(widget.currentPage) + 1;
    final percent = ((current / widget.totalPages) * 100).round();
    return '${percent.clamp(0, 100)}%';
  }

  String _positionText(AppLocalizations l10n) {
    final current = _clampPage(widget.currentPage) + 1;
    return '${l10n.readerControlPosition}: $current / '
        '${widget.totalPages} · ${_percent(l10n)}';
  }

  String _modeLabel(AppLocalizations l10n, ReaderMode mode) =>
      mode == ReaderMode.vertical
          ? l10n.readerModeVertical
          : l10n.readerModePaged;

  String _directionLabel(AppLocalizations l10n, ReaderDirection direction) =>
      direction.isRtl ? l10n.readerDirectionRtl : l10n.readerDirectionLtr;

  String _fitLabel(AppLocalizations l10n, ReaderFit fit) => switch (fit) {
    ReaderFit.width => l10n.readerFitWidth,
    ReaderFit.height => l10n.readerFitHeight,
    ReaderFit.original => l10n.readerFitOriginal,
    ReaderFit.screen => l10n.readerFitScreen,
  };

  String _backgroundLabel(
    AppLocalizations l10n,
    ReaderBackground background,
  ) => switch (background) {
    ReaderBackground.charcoal => l10n.readerBackgroundCharcoal,
    ReaderBackground.sepia => l10n.readerBackgroundSepia,
    ReaderBackground.white => l10n.readerBackgroundWhite,
    ReaderBackground.black => l10n.readerBackgroundBlack,
  };

  String _spreadLabel(AppLocalizations l10n, ReaderSpreadMode spread) =>
      switch (spread) {
        ReaderSpreadMode.adaptive => l10n.readerSpreadAdaptive,
        ReaderSpreadMode.doublePage => l10n.readerSpreadDouble,
        ReaderSpreadMode.single => l10n.readerSpreadSingle,
      };

  String _tapSizeLabel(
    AppLocalizations l10n,
    ReaderTapZoneSize size,
  ) => switch (size) {
    ReaderTapZoneSize.small => l10n.readerControlSmall,
    ReaderTapZoneSize.large => l10n.readerControlLarge,
    ReaderTapZoneSize.medium => l10n.readerControlMedium,
  };

  String _gapLabel(AppLocalizations l10n, int gap) {
    if (gap == 8) return l10n.readerGapSmall;
    if (gap == 16) return l10n.readerGapLarge;
    if (gap == 0) return l10n.readerGapNone;
    return '$gap';
  }

  String _onOff(AppLocalizations l10n, bool value) =>
      value ? l10n.readerControlOn : l10n.readerControlOff;

  String _depthLabel(AppLocalizations l10n, String value) => switch (value) {
    ReaderPrefKeys.depthNear => l10n.readerControlDepthNear,
    ReaderPrefKeys.depthWide => l10n.readerControlDepthWide,
    _ => l10n.readerControlDepthBalanced,
  };

  String _decodeLabel(AppLocalizations l10n, String value) =>
      value == ReaderPrefKeys.decodeSharp
          ? l10n.readerControlDecodeSharp
          : l10n.readerControlDecodeBalanced;

  String _debounceLabel(AppLocalizations l10n, String value) => switch (value) {
    ReaderPrefKeys.debounceFast => l10n.readerControlDebounceFast,
    ReaderPrefKeys.debounceRelaxed => l10n.readerControlDebounceRelaxed,
    _ => l10n.readerControlDebounceBalanced,
  };

  String _goalLabel(AppLocalizations l10n, int goal) => switch (goal) {
    10 => l10n.readerControlGoal10,
    20 => l10n.readerControlGoal20,
    30 => l10n.readerControlGoal30,
    50 => l10n.readerControlGoal50,
    100 => l10n.readerControlGoal100,
    _ => l10n.readerControlGoalOff,
  };

  String _settingsSummary(AppLocalizations l10n, AppSettings settings) {
    final depth = _stringPref(
      ReaderPrefKeys.prefetchDepth,
      ReaderPrefKeys.depthBalanced,
    );
    final decode = _stringPref(
      ReaderPrefKeys.decodeQuality,
      ReaderPrefKeys.decodeBalanced,
    );
    final debounce = _stringPref(
      ReaderPrefKeys.saveDebounce,
      ReaderPrefKeys.debounceBalanced,
    );
    return [
      '${l10n.readerModeTitle}: ${_modeLabel(l10n, settings.readerMode)}',
      '${l10n.readerDirection}: '
          '${_directionLabel(l10n, settings.readerDirection)}',
      '${l10n.readerFit}: ${_fitLabel(l10n, settings.readerFit)}',
      '${l10n.readerBackground}: '
          '${_backgroundLabel(l10n, settings.readerBackground)}',
      '${l10n.readerSpread}: '
          '${_spreadLabel(l10n, settings.readerSpreadMode)}',
      '${l10n.readerTapZones}: ${_onOff(l10n, settings.readerTapZones)}',
      '${l10n.readerTapZoneSize}: '
          '${_tapSizeLabel(l10n, settings.readerTapZoneSize)}',
      '${l10n.readerWebtoonGap}: '
          '${_gapLabel(l10n, settings.readerWebtoonGap)}',
      '${l10n.readerPreload}: ${_onOff(l10n, settings.readerPreload)}',
      '${l10n.readerKeepAwake}: ${_onOff(l10n, settings.readerKeepAwake)}',
      '${l10n.readerAutoAdvance}: ${_onOff(l10n, settings.readerAutoAdvance)}',
      '${l10n.readerControlOcr}: '
          '${_onOff(l10n, settings.ocrTranslationEnabled)}',
      '${l10n.readerDataSaver}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.dataSaver, false))}',
      '${l10n.readerControlHudVisible}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.hudVisible, true))}',
      '${l10n.readerControlHudProgress}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.hudProgress, true))}',
      '${l10n.readerControlImmersiveProgress}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.immersiveProgress, true))}',
      '${l10n.readerControlZoomIndicator}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.zoomIndicator, true))}',
      '${l10n.readerControlOcrPrefetch}: '
          '${_onOff(l10n, _boolPref(ReaderPrefKeys.ocrPrefetch, true))}',
      '${l10n.readerControlPrefetchDepth}: '
          '${_depthLabel(l10n, depth)}',
      '${l10n.readerControlDecodeQuality}: '
          '${_decodeLabel(l10n, decode)}',
      '${l10n.readerControlSaveDebounce}: '
          '${_debounceLabel(l10n, debounce)}',
      '${l10n.readerControlGoal}: '
          '${_goalLabel(l10n, _intPref(ReaderPrefKeys.sessionGoalPages, 0))}',
    ].join('\n');
  }

  String _diagnosticsText(
    AppLocalizations l10n,
    AppSettings settings,
    int notes,
    int recents,
    int bookmarks,
  ) {
    return [
      _positionText(l10n),
      _settingsSummary(l10n, settings),
      '${l10n.readerNotesTitle}: $notes',
      '${l10n.readerJumpRecent}: $recents',
      '${l10n.readerBookmarks}: $bookmarks',
      '${l10n.readerSessionPagesLabel}: ${widget.sessionPagesRead}',
      '${l10n.readerSessionTimeLabel}: '
          '${ReaderExtrasStore.formatClock(widget.sessionElapsedSeconds)}',
    ].join('\n');
  }

  Future<void> _copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).readerControlCopied),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = ref.watch(readerSettingsForProvider(widget.media.id));
    final bookmarks =
        ref.watch(readerBookmarksProvider)[widget.unit.id] ?? const <int>[];
    final prefs = ref.read(preferencesProvider);
    final notes = prefs == null
        ? 0
        : ReaderExtrasStore.loadNotes(prefs, widget.media.id).length;
    final recents = prefs == null
        ? 0
        : ReaderExtrasStore.loadRecents(prefs, widget.media.id).length;
    final height = (MediaQuery.sizeOf(context).height * 0.82)
        .clamp(320.0, 760.0)
        .toDouble();
    final hudVisible = _boolPref(ReaderPrefKeys.hudVisible, true);
    final hudProgress = _boolPref(ReaderPrefKeys.hudProgress, true);
    final immersiveProgress = _boolPref(
      ReaderPrefKeys.immersiveProgress,
      true,
    );
    final zoomIndicator = _boolPref(ReaderPrefKeys.zoomIndicator, true);
    final ocrPrefetch = _boolPref(ReaderPrefKeys.ocrPrefetch, true);
    final dataSaver = _boolPref(ReaderPrefKeys.dataSaver, false);
    final pageImmediate = _boolPref(
      ReaderPrefKeys.pageTurnImmediate,
      false,
    );
    final pageHaptic = _boolPref(ReaderPrefKeys.pageTurnHaptic, true);
    final volumeKeys = _boolPref(ReaderPrefKeys.volumeKeys, false);
    final depth = _stringPref(
      ReaderPrefKeys.prefetchDepth,
      ReaderPrefKeys.depthBalanced,
    );
    final decode = _stringPref(
      ReaderPrefKeys.decodeQuality,
      ReaderPrefKeys.decodeBalanced,
    );
    final debounce = _stringPref(
      ReaderPrefKeys.saveDebounce,
      ReaderPrefKeys.debounceBalanced,
    );
    final goal = _intPref(ReaderPrefKeys.sessionGoalPages, 0);
    final bubbleScale =
        _prefs?.getDouble(ReaderPrefKeys.bubbleTextScale) ??
        ReaderPrefKeys.bubbleScaleMedium;
    final bubbleOpacity =
        _prefs?.getDouble(ReaderPrefKeys.bubbleOpacity) ??
        ReaderPrefKeys.bubbleOpacityHigh;
    final currentTitle = widget.unit.title;

    final quickJump = <Widget>[
      _section(theme, l10n.readerControlQuickJump),
      _subLabel(theme, l10n.readerControlPageSteps),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final step in const [1, 2, 5, 10, 25, 50]) ...[
            _stepButton(
              key: ValueKey('reader-control-minus-$step'),
              label: '-$step',
              onPressed: () => _jumpBy(-step),
            ),
            _stepButton(
              key: ValueKey('reader-control-plus-$step'),
              label: '+$step',
              onPressed: () => _jumpBy(step),
            ),
          ],
        ],
      ),
      const SizedBox(height: BestSpace.sm),
      Row(
        children: [
          Expanded(
            child: _actionButton(
              key: const ValueKey('reader-control-first'),
              icon: Icons.first_page_rounded,
              label: l10n.readerJumpFirstPage,
              onPressed: widget.totalPages > 0 ? () => _jumpTo(0) : null,
            ),
          ),
          const SizedBox(width: BestSpace.sm),
          Expanded(
            child: _actionButton(
              key: const ValueKey('reader-control-last'),
              icon: Icons.last_page_rounded,
              label: l10n.readerJumpLastPage,
              onPressed: widget.totalPages > 0
                  ? () => _jumpTo(_lastIndex)
                  : null,
            ),
          ),
        ],
      ),
      const SizedBox(height: BestSpace.xs),
      Row(
        children: [
          Expanded(
            child: _actionButton(
              key: const ValueKey('reader-control-prev-unit'),
              icon: Icons.skip_previous_rounded,
              label: l10n.readerControlUnitPrev,
              onPressed: widget.hasPreviousUnit ? widget.onPreviousUnit : null,
            ),
          ),
          const SizedBox(width: BestSpace.sm),
          Expanded(
            child: _actionButton(
              key: const ValueKey('reader-control-next-unit'),
              icon: Icons.skip_next_rounded,
              label: l10n.readerControlUnitNext,
              onPressed: widget.hasNextUnit ? widget.onNextUnit : null,
            ),
          ),
        ],
      ),
      const SizedBox(height: BestSpace.sm),
      _subLabel(theme, l10n.readerControlPercents),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final percent in const [10, 25, 50, 75, 90])
            _stepButton(
              key: ValueKey('reader-control-percent-$percent'),
              label: '$percent%',
              onPressed: widget.totalPages > 0
                  ? () => _jumpPercent(percent)
                  : null,
            ),
        ],
      ),
      const SizedBox(height: BestSpace.sm),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-control-open-jump'),
          icon: Icons.my_location_rounded,
          label: l10n.readerJumpTitle,
          onPressed: () => _closeThen(widget.onOpenJump),
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-grid'),
          icon: Icons.grid_view_rounded,
          label: l10n.readerPageGrid,
          onPressed: () => _closeThen(widget.onOpenPageGrid),
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-bookmarks'),
          icon: Icons.bookmarks_rounded,
          label: l10n.readerBookmarks,
          onPressed: () => _closeThen(widget.onOpenBookmarks),
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-notes'),
          icon: Icons.sticky_note_2_outlined,
          label: l10n.readerNotesTitle,
          onPressed: () => _closeThen(widget.onOpenNotes),
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-chapters'),
          icon: Icons.format_list_numbered_rounded,
          label: l10n.chapters,
          onPressed: () => _closeThen(widget.onOpenChapters),
        ),
      ]),
    ];

    final actions = <Widget>[
      _section(theme, l10n.readerControlActions),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-control-bookmark'),
          icon: widget.bookmarked
              ? Icons.bookmark_remove_rounded
              : Icons.bookmark_add_outlined,
          label: widget.bookmarked
              ? l10n.readerBookmarkRemove
              : l10n.readerBookmarkAdd,
          onPressed: () => _closeThen(widget.onToggleBookmark),
        ),
        _actionButton(
          key: const ValueKey('reader-control-share-page'),
          icon: Icons.share_rounded,
          label: l10n.readerSharePage,
          onPressed: () => _closeThen(widget.onSharePage),
        ),
        _actionButton(
          key: const ValueKey('reader-control-read-aloud'),
          icon: Icons.record_voice_over_outlined,
          label: l10n.readerReadAloud,
          onPressed: () => _closeThen(widget.onReadAloud),
        ),
        _actionButton(
          key: const ValueKey('reader-control-retranslate'),
          icon: Icons.translate_rounded,
          label: l10n.readerControlRetranslate,
          onPressed: widget.onRetranslate == null
              ? null
              : () => _closeThen(widget.onRetranslate!),
        ),
        _actionButton(
          key: const ValueKey('reader-control-reset-zoom'),
          icon: Icons.zoom_out_map_rounded,
          label: l10n.readerZoomReset,
          onPressed: () => _closeThen(widget.onResetZoom),
        ),
        _actionButton(
          key: const ValueKey('reader-control-toggle-mode'),
          icon: Icons.view_agenda_outlined,
          label: l10n.readerControlToggleMode,
          onPressed: () => _closeThen(widget.onToggleMode),
        ),
        _actionButton(
          key: const ValueKey('reader-control-toggle-direction'),
          icon: Icons.swap_horiz_rounded,
          label: l10n.readerControlToggleDirection,
          onPressed: () => _closeThen(widget.onToggleDirection),
        ),
        _actionButton(
          key: const ValueKey('reader-control-auto-scroll'),
          icon: widget.autoScrolling
              ? Icons.pause_rounded
              : Icons.swipe_down_alt_rounded,
          label: widget.autoScrolling
              ? l10n.readerAutoScrollPause
              : l10n.readerAutoScroll,
          onPressed: () => _closeThen(widget.onToggleAutoScroll),
        ),
        _actionButton(
          key: const ValueKey('reader-control-cycle-speed'),
          icon: Icons.speed_rounded,
          label: widget.autoScrollSpeedLabel == null
              ? l10n.readerControlCycleSpeed
              : '${l10n.readerControlCycleSpeed} · '
                    '${widget.autoScrollSpeedLabel}',
          onPressed: () => _closeThen(widget.onCycleAutoScrollSpeed),
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-extras'),
          icon: Icons.auto_awesome_rounded,
          label: l10n.readerExtras,
          onPressed: () => _closeThen(widget.onOpenExtras),
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-settings'),
          icon: Icons.tune_rounded,
          label: l10n.readerSettings,
          onPressed: () => _closeThen(widget.onOpenSettings),
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-shortcuts'),
          icon: Icons.keyboard_alt_outlined,
          label: l10n.readerShortcuts,
          onPressed: () => _closeThen(widget.onOpenShortcuts),
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-color-filter'),
          icon: Icons.filter_vintage_outlined,
          label: l10n.readerColorFilter,
          onPressed: () => _closeThen(widget.onOpenColorFilter),
        ),
      ]),
    ];

    final appearance = <Widget>[
      _section(theme, l10n.readerSettings),
      _subLabel(theme, l10n.readerModeTitle),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-control-mode-paged'),
            label: l10n.readerModePaged,
            selected: settings.readerMode == ReaderMode.paged,
            onSelected: () {
              _controller.setReaderMode(ReaderMode.paged);
              _notify();
            },
          ),
          _choice(
            key: const ValueKey('reader-control-mode-vertical'),
            label: l10n.readerModeVertical,
            selected: settings.readerMode == ReaderMode.vertical,
            onSelected: () {
              _controller.setReaderMode(ReaderMode.vertical);
              _notify();
            },
          ),
        ],
      ),
      _subLabel(theme, l10n.readerDirection),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-control-direction-ltr'),
            label: l10n.readerDirectionLtr,
            selected: settings.readerDirection == ReaderDirection.ltr,
            onSelected: () {
              _controller.setReaderDirection(ReaderDirection.ltr);
              _notify();
            },
          ),
          _choice(
            key: const ValueKey('reader-control-direction-rtl'),
            label: l10n.readerDirectionRtl,
            selected: settings.readerDirection == ReaderDirection.rtl,
            onSelected: () {
              _controller.setReaderDirection(ReaderDirection.rtl);
              _notify();
            },
          ),
        ],
      ),
      _subLabel(theme, l10n.readerFit),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final fit in ReaderFit.values)
            _choice(
              key: ValueKey('reader-control-fit-${fit.name}'),
              label: _fitLabel(l10n, fit),
              selected: settings.readerFit == fit,
              onSelected: () {
                _controller.setReaderFit(fit);
                _notify();
              },
            ),
        ],
      ),
      _subLabel(theme, l10n.readerBackground),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final background in ReaderBackground.values)
            _choice(
              key: ValueKey('reader-control-bg-${background.name}'),
              label: _backgroundLabel(l10n, background),
              selected: settings.readerBackground == background,
              onSelected: () {
                _controller.setReaderBackground(background);
                _notify();
              },
            ),
        ],
      ),
      _subLabel(theme, l10n.readerSpread),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final spread in ReaderSpreadMode.values)
            _choice(
              key: ValueKey('reader-control-spread-${spread.name}'),
              label: _spreadLabel(l10n, spread),
              selected: settings.readerSpreadMode == spread,
              onSelected: () {
                _controller.setReaderSpreadMode(spread);
                _notify();
              },
            ),
        ],
      ),
      _subLabel(theme, l10n.readerTapZoneSize),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final size in ReaderTapZoneSize.values)
            _choice(
              key: ValueKey('reader-control-tap-size-${size.name}'),
              label: _tapSizeLabel(l10n, size),
              selected: settings.readerTapZoneSize == size,
              onSelected: () {
                _controller.setReaderTapZoneSize(size);
                _notify();
              },
            ),
        ],
      ),
      _subLabel(theme, l10n.readerWebtoonGap),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final gap in const [0, 8, 16])
            _choice(
              key: ValueKey(
                gap == 0
                    ? 'reader-control-gap-none'
                    : gap == 8
                    ? 'reader-control-gap-small'
                    : 'reader-control-gap-large',
              ),
              label: _gapLabel(l10n, gap),
              selected: settings.readerWebtoonGap == gap,
              onSelected: () {
                _controller.setReaderWebtoonGap(gap);
                _notify();
              },
            ),
        ],
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-cover-alone'),
        title: l10n.readerCoverAlone,
        value: settings.readerCoverAlone,
        onChanged: (value) {
          _controller.setReaderCoverAlone(value);
          _notify();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-tap-zones'),
        title: l10n.readerTapZones,
        value: settings.readerTapZones,
        onChanged: (value) {
          _controller.setReaderTapZones(value);
          _notify();
        },
      ),
    ];

    final presets = <Widget>[
      _section(theme, l10n.readerControlPresets),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _preset(
            'manga-rtl',
            l10n.readerPresetMangaRtl,
            () => _applyManga(ReaderDirection.rtl),
          ),
          _preset(
            'manga-ltr',
            l10n.readerPresetMangaLtr,
            () => _applyManga(ReaderDirection.ltr),
          ),
          _preset(
            'webtoon-dark',
            l10n.readerPresetWebtoonDark,
            () => _applyWebtoon(ReaderBackground.black, 0),
          ),
          _preset(
            'webtoon-spaced',
            l10n.readerPresetWebtoonSpaced,
            () => _applyWebtoon(ReaderBackground.charcoal, 8),
          ),
          _preset(
            'webtoon-airy',
            l10n.readerPresetWebtoonAiry,
            () => _applyWebtoon(ReaderBackground.black, 16),
          ),
          _preset(
            'paper-white',
            l10n.readerPresetPaperWhite,
            () {
              _controller.setReaderBackground(ReaderBackground.white);
              _controller.setReaderFilter(mode: 'none', brightness: 0);
            },
          ),
          _preset(
            'sepia',
            l10n.readerPresetSepia,
            () {
              _controller.setReaderBackground(ReaderBackground.sepia);
              _controller.setReaderFilter(mode: 'none', brightness: 0);
            },
          ),
          _preset(
            'charcoal',
            l10n.readerPresetCharcoal,
            () => _controller.setReaderBackground(ReaderBackground.charcoal),
          ),
          _preset(
            'width-scroll',
            l10n.readerPresetWidthScroll,
            () {
              _controller.setReaderMode(ReaderMode.vertical);
              _controller.setReaderFit(ReaderFit.width);
            },
          ),
          _preset(
            'height-fit',
            l10n.readerPresetHeightFit,
            () {
              _controller.setReaderMode(ReaderMode.paged);
              _controller.setReaderFit(ReaderFit.height);
            },
          ),
          _preset(
            'original',
            l10n.readerPresetOriginal,
            () {
              _controller.setReaderMode(ReaderMode.paged);
              _controller.setReaderFit(ReaderFit.original);
            },
          ),
          _preset(
            'auto-spreads',
            l10n.readerPresetAutoSpreads,
            () {
              _controller.setReaderMode(ReaderMode.paged);
              _controller.setReaderFit(ReaderFit.screen);
              _controller.setReaderSpreadMode(ReaderSpreadMode.adaptive);
            },
          ),
          _preset(
            'double-spread',
            l10n.readerPresetDoubleSpread,
            () {
              _controller.setReaderMode(ReaderMode.paged);
              _controller.setReaderFit(ReaderFit.screen);
              _controller.setReaderSpreadMode(ReaderSpreadMode.doublePage);
            },
          ),
          _preset(
            'single',
            l10n.readerPresetSingle,
            () {
              _controller.setReaderMode(ReaderMode.paged);
              _controller.setReaderFit(ReaderFit.screen);
              _controller.setReaderSpreadMode(ReaderSpreadMode.single);
            },
          ),
          _preset(
            'wide-tap',
            l10n.readerPresetWideTap,
            () {
              _controller.setReaderTapZones(true);
              _controller.setReaderTapZoneSize(ReaderTapZoneSize.large);
            },
          ),
          _preset(
            'quiet',
            l10n.readerPresetQuiet,
            () {
              _putBool(ReaderPrefKeys.hudVisible, false);
              _putBool(ReaderPrefKeys.hudProgress, false);
              _putBool(ReaderPrefKeys.zoomIndicator, false);
              _putBool(ReaderPrefKeys.pageTurnHaptic, false);
              _putBool(ReaderPrefKeys.immersiveProgress, true);
            },
          ),
          _preset(
            'data-saver',
            l10n.readerDataSaver,
            () {
              _putBool(ReaderPrefKeys.dataSaver, true);
              _putBool(ReaderPrefKeys.ocrPrefetch, false);
              _putString(
                ReaderPrefKeys.prefetchDepth,
                ReaderPrefKeys.depthNear,
              );
            },
          ),
          _preset(
            'full-quality',
            l10n.readerPresetFullQuality,
            () {
              _putBool(ReaderPrefKeys.dataSaver, false);
              _putBool(ReaderPrefKeys.ocrPrefetch, true);
              _putString(
                ReaderPrefKeys.decodeQuality,
                ReaderPrefKeys.decodeSharp,
              );
              _putString(
                ReaderPrefKeys.prefetchDepth,
                ReaderPrefKeys.depthBalanced,
              );
            },
          ),
          _preset(
            'fast-turns',
            l10n.readerPresetFastTurns,
            () {
              _putBool(ReaderPrefKeys.pageTurnImmediate, true);
              _putBool(ReaderPrefKeys.pageTurnHaptic, false);
              _putString(
                ReaderPrefKeys.saveDebounce,
                ReaderPrefKeys.debounceFast,
              );
            },
          ),
          _preset(
            'smooth-turns',
            l10n.readerPresetSmoothTurns,
            () {
              _putBool(ReaderPrefKeys.pageTurnImmediate, false);
              _putBool(ReaderPrefKeys.pageTurnHaptic, true);
              _putString(
                ReaderPrefKeys.saveDebounce,
                ReaderPrefKeys.debounceRelaxed,
              );
            },
          ),
          _preset(
            'auto-advance',
            l10n.readerPresetAutoAdvance,
            () => ref
                .read(settingsProvider.notifier)
                .setReaderAutoAdvance(true),
          ),
          _preset(
            'manual-advance',
            l10n.readerPresetManualAdvance,
            () => ref
                .read(settingsProvider.notifier)
                .setReaderAutoAdvance(false),
          ),
          _preset(
            'ocr-on',
            l10n.readerPresetOcrOn,
            () => _controller.setOcrTranslationEnabled(true),
          ),
          _preset(
            'ocr-off',
            l10n.readerPresetOcrOff,
            () => _controller.setOcrTranslationEnabled(false),
          ),
          _preset(
            'keep-awake',
            l10n.readerPresetKeepAwake,
            () => _controller.setReaderKeepAwake(true),
          ),
          _preset(
            'allow-sleep',
            l10n.readerPresetAllowSleep,
            () => _controller.setReaderKeepAwake(false),
          ),
        ],
      ),
    ];

    final aids = <Widget>[
      _section(theme, l10n.readerControlAids),
      _switchTile(
        key: const ValueKey('reader-control-toggle-hud-visible'),
        title: l10n.readerControlHudVisible,
        value: hudVisible,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.hudVisible, value),
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-hud-progress'),
        title: l10n.readerControlHudProgress,
        value: hudProgress,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.hudProgress, value),
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-immersive-progress'),
        title: l10n.readerControlImmersiveProgress,
        value: immersiveProgress,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.immersiveProgress, value),
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-zoom-indicator'),
        title: l10n.readerControlZoomIndicator,
        value: zoomIndicator,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.zoomIndicator, value),
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-ocr-prefetch'),
        title: l10n.readerControlOcrPrefetch,
        value: ocrPrefetch,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.ocrPrefetch, value),
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-page-immediate'),
        title: l10n.readerPageTurnImmediate,
        value: pageImmediate,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.pageTurnImmediate, value),
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-page-haptic'),
        title: l10n.readerPageTurnHaptic,
        value: pageHaptic,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.pageTurnHaptic, value),
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-volume-keys'),
        title: l10n.readerVolumeKeys,
        value: volumeKeys,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.volumeKeys, value),
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-data-saver'),
        title: l10n.readerDataSaver,
        value: dataSaver,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.dataSaver, value),
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-preload'),
        title: l10n.readerPreload,
        value: settings.readerPreload,
        onChanged: (value) {
          _controller.setReaderPreload(value);
          _notify();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-keep-awake'),
        title: l10n.readerKeepAwake,
        value: settings.readerKeepAwake,
        onChanged: (value) {
          _controller.setReaderKeepAwake(value);
          _notify();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-auto-advance'),
        title: l10n.readerAutoAdvance,
        value: settings.readerAutoAdvance,
        onChanged: (value) {
          ref.read(settingsProvider.notifier).setReaderAutoAdvance(value);
          _notify();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-control-toggle-ocr'),
        title: l10n.readerControlOcr,
        value: settings.ocrTranslationEnabled,
        onChanged: (value) {
          _controller.setOcrTranslationEnabled(value);
          _notify();
        },
      ),
    ];

    final tuning = <Widget>[
      _section(theme, l10n.readerControlTuning),
      _subLabel(theme, l10n.readerControlPrefetchDepth),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-control-depth-near'),
            label: l10n.readerControlDepthNear,
            selected: depth == ReaderPrefKeys.depthNear,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.prefetchDepth,
              ReaderPrefKeys.depthNear,
            ),
          ),
          _choice(
            key: const ValueKey('reader-control-depth-balanced'),
            label: l10n.readerControlDepthBalanced,
            selected: depth == ReaderPrefKeys.depthBalanced,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.prefetchDepth,
              ReaderPrefKeys.depthBalanced,
            ),
          ),
          _choice(
            key: const ValueKey('reader-control-depth-wide'),
            label: l10n.readerControlDepthWide,
            selected: depth == ReaderPrefKeys.depthWide,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.prefetchDepth,
              ReaderPrefKeys.depthWide,
            ),
          ),
        ],
      ),
      _subLabel(theme, l10n.readerControlDecodeQuality),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-control-decode-balanced'),
            label: l10n.readerControlDecodeBalanced,
            selected: decode == ReaderPrefKeys.decodeBalanced,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.decodeQuality,
              ReaderPrefKeys.decodeBalanced,
            ),
          ),
          _choice(
            key: const ValueKey('reader-control-decode-sharp'),
            label: l10n.readerControlDecodeSharp,
            selected: decode == ReaderPrefKeys.decodeSharp,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.decodeQuality,
              ReaderPrefKeys.decodeSharp,
            ),
          ),
        ],
      ),
      _subLabel(theme, l10n.readerControlSaveDebounce),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-control-debounce-fast'),
            label: l10n.readerControlDebounceFast,
            selected: debounce == ReaderPrefKeys.debounceFast,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.saveDebounce,
              ReaderPrefKeys.debounceFast,
            ),
          ),
          _choice(
            key: const ValueKey('reader-control-debounce-balanced'),
            label: l10n.readerControlDebounceBalanced,
            selected: debounce == ReaderPrefKeys.debounceBalanced,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.saveDebounce,
              ReaderPrefKeys.debounceBalanced,
            ),
          ),
          _choice(
            key: const ValueKey('reader-control-debounce-relaxed'),
            label: l10n.readerControlDebounceRelaxed,
            selected: debounce == ReaderPrefKeys.debounceRelaxed,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.saveDebounce,
              ReaderPrefKeys.debounceRelaxed,
            ),
          ),
        ],
      ),
      _subLabel(theme, l10n.readerControlGoal),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [0, 10, 20, 30, 50, 100])
            _choice(
              key: ValueKey('reader-control-goal-$option'),
              label: _goalLabel(l10n, option),
              selected: goal == option,
              onSelected: () =>
                  _setIntPref(ReaderPrefKeys.sessionGoalPages, option),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerBubbleTextSize),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-control-bubble-small'),
            label: l10n.readerControlSmall,
            selected:
                (bubbleScale - ReaderPrefKeys.bubbleScaleSmall).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleTextScale,
              ReaderPrefKeys.bubbleScaleSmall,
            ),
          ),
          _choice(
            key: const ValueKey('reader-control-bubble-medium'),
            label: l10n.readerControlMedium,
            selected:
                (bubbleScale - ReaderPrefKeys.bubbleScaleMedium).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleTextScale,
              ReaderPrefKeys.bubbleScaleMedium,
            ),
          ),
          _choice(
            key: const ValueKey('reader-control-bubble-large'),
            label: l10n.readerControlLarge,
            selected:
                (bubbleScale - ReaderPrefKeys.bubbleScaleLarge).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleTextScale,
              ReaderPrefKeys.bubbleScaleLarge,
            ),
          ),
        ],
      ),
      _subLabel(theme, l10n.readerBubbleOpacity),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-control-bubble-opacity-low'),
            label: l10n.readerControlLow,
            selected:
                (bubbleOpacity - ReaderPrefKeys.bubbleOpacityLow).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleOpacity,
              ReaderPrefKeys.bubbleOpacityLow,
            ),
          ),
          _choice(
            key: const ValueKey('reader-control-bubble-opacity-medium'),
            label: l10n.readerControlMedium,
            selected:
                (bubbleOpacity - ReaderPrefKeys.bubbleOpacityMedium).abs() <
                0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleOpacity,
              ReaderPrefKeys.bubbleOpacityMedium,
            ),
          ),
          _choice(
            key: const ValueKey('reader-control-bubble-opacity-high'),
            label: l10n.readerControlLarge,
            selected:
                (bubbleOpacity - ReaderPrefKeys.bubbleOpacityHigh).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleOpacity,
              ReaderPrefKeys.bubbleOpacityHigh,
            ),
          ),
        ],
      ),
    ];

    final diagnostics = <Widget>[
      _section(theme, l10n.readerControlDiagnostics),
      Text(
        _positionText(l10n),
        key: const ValueKey('reader-control-position-text'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: BestSpace.xs),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(BestSpace.sm),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(BestRadius.md),
        ),
        child: SelectableText(
          _diagnosticsText(l10n, settings, notes, recents, bookmarks.length),
          key: const ValueKey('reader-control-diagnostics-text'),
          style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
        ),
      ),
      const SizedBox(height: BestSpace.sm),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-control-copy-diagnostics'),
          icon: Icons.copy_rounded,
          label: l10n.readerControlCopyDiagnostics,
          onPressed: () => unawaited(
            _copyText(
              _diagnosticsText(l10n, settings, notes, recents, bookmarks.length),
            ),
          ),
        ),
        _actionButton(
          key: const ValueKey('reader-control-copy-position'),
          icon: Icons.my_location_rounded,
          label: l10n.readerControlCopyPosition,
          onPressed: () => unawaited(_copyText(_positionText(l10n))),
        ),
        _actionButton(
          key: const ValueKey('reader-control-copy-settings'),
          icon: Icons.settings_outlined,
          label: l10n.readerControlCopySettings,
          onPressed: () => unawaited(_copyText(_settingsSummary(l10n, settings))),
        ),
        _actionButton(
          key: const ValueKey('reader-control-reset-tuning'),
          icon: Icons.restart_alt_rounded,
          label: l10n.readerControlResetTuning,
          onPressed: _resetTuning,
        ),
      ]),
    ];

    final labs = <Widget>[
      _section(theme, l10n.readerControlLabs),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-control-open-comfort'),
          icon: Icons.auto_awesome_rounded,
          label: l10n.readerControlOpenComfort,
          onPressed: _openComfort,
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-a11y'),
          icon: Icons.accessibility_new_rounded,
          label: l10n.readerControlOpenA11y,
          onPressed: _openA11y,
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-data'),
          icon: Icons.storage_rounded,
          label: l10n.readerDataLabTitle,
          onPressed: _openDataLab,
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-gesture'),
          icon: Icons.gesture_rounded,
          label: l10n.readerGestureLabTitle,
          onPressed: _openGestureLab,
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-page'),
          icon: Icons.animation_rounded,
          label: l10n.readerPageLabTitle,
          onPressed: _openPageLab,
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-typo'),
          icon: Icons.text_fields_rounded,
          label: l10n.readerTypoLabTitle,
          onPressed: _openTypoLab,
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-timer'),
          icon: Icons.timer_outlined,
          label: l10n.readerTimerLabTitle,
          onPressed: _openTimerLab,
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-perf'),
          icon: Icons.speed_rounded,
          label: l10n.readerPerfLabTitle,
          onPressed: _openPerfLab,
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-text'),
          icon: Icons.translate_rounded,
          label: l10n.readerTextLabTitle,
          onPressed: _openTextLab,
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-cleanup'),
          icon: Icons.auto_fix_high_rounded,
          label: l10n.readerCleanupLabTitle,
          onPressed: _openCleanupLab,
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-nav'),
          icon: Icons.explore_rounded,
          label: l10n.readerNavLabTitle,
          onPressed: _openNavLab,
        ),
        _actionButton(
          key: const ValueKey('reader-control-open-sync'),
          icon: Icons.sync_rounded,
          label: l10n.readerSyncLabTitle,
          onPressed: _openSyncLab,
        ),
      ]),
    ];

    return SafeArea(
      key: const ValueKey('reader-control-center'),
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                BestSpace.xl,
                BestSpace.sm,
                BestSpace.sm,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.readerControlCenter,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.media.displayTitle} · $currentTitle · '
                          '${_clampPage(widget.currentPage) + 1} / '
                          '${widget.totalPages}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('reader-control-insights-open'),
                    tooltip: l10n.readerInsightsTitle,
                    onPressed: _openInsights,
                    icon: const Icon(Icons.insights_rounded),
                  ),
                  IconButton(
                    key: const ValueKey('reader-control-close'),
                    tooltip: l10n.readerControlClose,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  BestSpace.xl,
                  BestSpace.xs,
                  BestSpace.xl,
                  BestSpace.xl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ...quickJump,
                    ...actions,
                    ...appearance,
                    ...presets,
                    ...aids,
                    ...tuning,
                    ...labs,
                    _section(theme, l10n.readerSessionTitle),
                    Container(
                      key: const ValueKey('reader-control-session-timer'),
                      child: const ReaderSessionTimerCard(),
                    ),
                    ...diagnostics,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.lg, bottom: BestSpace.sm),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _subLabel(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.xs, bottom: BestSpace.xs),
      child: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _stepButton({
    required Key key,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(54, 48),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }

  Widget _actionButton({
    Key? key,
    IconData? icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16),
            const SizedBox(width: BestSpace.xs),
          ],
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Widget _buttonGrid(List<Widget> buttons) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final gap = BestSpace.sm;
        final width = ((constraints.maxWidth - gap) / 2).clamp(120.0, 360.0);
        return Wrap(
          spacing: gap,
          runSpacing: BestSpace.xs,
          children: [
            for (final button in buttons)
              SizedBox(width: width, child: button),
          ],
        );
      },
    );
  }

  Widget _choice({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    return ChoiceChip(
      key: key,
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onSelected(),
    );
  }

  Widget _switchTile({
    required Key key,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile.adaptive(
      key: key,
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: onChanged,
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _preset(String name, String label, VoidCallback onApply) {
    return ActionChip(
      key: ValueKey('reader-control-preset-$name'),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      onPressed: () => _applyPreset(onApply),
    );
  }
}
