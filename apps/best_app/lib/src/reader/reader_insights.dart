import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import '../widgets/reader_settings_sheet.dart';
import 'reader_extras.dart';

/// One day's reading counters stored in the local insights history.
class ReaderDayStats {
  const ReaderDayStats({this.pages = 0, this.seconds = 0});

  final int pages;
  final int seconds;

  bool get hasActivity => pages > 0 || seconds > 0;
}

/// Local daily reading history and goals for the reader-only insights sheet.
///
/// Everything here is device-local: one JSON map keyed by `YYYY-MM-DD`, plus
/// the two daily goal integers. No personal content is stored.
abstract final class ReaderInsightsStore {
  static const String dailyPagesGoalKey = 'reader_daily_pages_goal_v1';
  static const String dailyMinutesGoalKey = 'reader_daily_minutes_goal_v1';
  static const String historyKey = 'reader_history_v1';
  static const int defaultPagesGoal = 20;
  static const int defaultMinutesGoal = 15;
  static const int maxHistoryDays = 400;

  static Future<void> _writeQueue = Future<void>.value();

  static Future<void> _serialized(Future<void> Function() action) {
    final next = _writeQueue.then(
      (_) => action(),
      onError: (_) => action(),
    );
    _writeQueue = next.catchError((_) {});
    return next;
  }

  static String dayKey(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  static int dailyPagesGoal(SharedPreferences? prefs) {
    final value = prefs?.getInt(dailyPagesGoalKey) ?? defaultPagesGoal;
    return value.clamp(5, 500).toInt();
  }

  static int dailyMinutesGoal(SharedPreferences? prefs) {
    final value = prefs?.getInt(dailyMinutesGoalKey) ?? defaultMinutesGoal;
    return value.clamp(5, 240).toInt();
  }

  static Map<String, ReaderDayStats> loadHistory(SharedPreferences? prefs) {
    final raw = prefs?.getString(historyKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, ReaderDayStats>{};
      decoded.forEach((key, value) {
        if (key is! String || value is! Map) return;
        result[key] = ReaderDayStats(
          pages: (value['pages'] as num?)?.toInt() ?? 0,
          seconds: (value['seconds'] as num?)?.toInt() ?? 0,
        );
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  static Future<void> _saveHistory(
    SharedPreferences? prefs,
    Map<String, ReaderDayStats> history,
  ) async {
    if (prefs == null) return;
    final keys = history.keys.toList()..sort();
    final kept = keys.length > maxHistoryDays
        ? keys.sublist(keys.length - maxHistoryDays)
        : keys;
    final encoded = <String, Object>{
      for (final key in kept)
        key: {
          'pages': history[key]!.pages,
          'seconds': history[key]!.seconds,
        },
    };
    await prefs.setString(historyKey, jsonEncode(encoded));
  }

  static ReaderDayStats today(SharedPreferences? prefs, [DateTime? now]) {
    final key = dayKey(now ?? DateTime.now());
    return loadHistory(prefs)[key] ?? const ReaderDayStats();
  }

  static Future<void> addPages(SharedPreferences? prefs, int pages) {
    if (prefs == null || pages <= 0) return Future<void>.value();
    return _serialized(() async {
      final history = loadHistory(prefs);
      final key = dayKey(DateTime.now());
      final current = history[key] ?? const ReaderDayStats();
      history[key] = ReaderDayStats(
        pages: current.pages + pages,
        seconds: current.seconds,
      );
      await _saveHistory(prefs, history);
    });
  }

  static Future<void> addSeconds(
    SharedPreferences? prefs,
    int seconds,
  ) {
    if (prefs == null || seconds <= 0) return Future<void>.value();
    return _serialized(() async {
      final history = loadHistory(prefs);
      final key = dayKey(DateTime.now());
      final current = history[key] ?? const ReaderDayStats();
      history[key] = ReaderDayStats(
        pages: current.pages,
        seconds: current.seconds + seconds,
      );
      await _saveHistory(prefs, history);
    });
  }

  static Future<void> resetToday(
    SharedPreferences? prefs, [
    DateTime? now,
  ]) {
    if (prefs == null) return Future<void>.value();
    return _serialized(() async {
      final history = loadHistory(prefs);
      history.remove(dayKey(now ?? DateTime.now()));
      await _saveHistory(prefs, history);
    });
  }

  static int currentStreak(SharedPreferences? prefs, [DateTime? now]) {
    final base = now ?? DateTime.now();
    final history = loadHistory(prefs);
    var cursor = DateTime(base.year, base.month, base.day);
    ReaderDayStats at(DateTime day) =>
        history[dayKey(day)] ?? const ReaderDayStats();
    if (!at(cursor).hasActivity) {
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
    }
    var streak = 0;
    while (streak < 3660 && at(cursor).hasActivity) {
      streak++;
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
    }
    return streak;
  }
}

/// Reader-only insights: daily progress, goals, chapter milestones, reading
/// aids, tuning and quick navigation in a single responsive sheet.
class ReaderInsightsSheet extends ConsumerStatefulWidget {
  const ReaderInsightsSheet({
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
  ConsumerState<ReaderInsightsSheet> createState() =>
      _ReaderInsightsSheetState();
}

class _ReaderInsightsSheetState extends ConsumerState<ReaderInsightsSheet> {
  SharedPreferences? get _prefs => ref.read(preferencesProvider);

  ReaderSettingsController get _controller =>
      ref.read(readerSettingsControllerProvider(widget.media.id));

  bool _boolPref(String key, bool fallback) =>
      _prefs?.getBool(key) ?? fallback;

  String _stringPref(String key, String fallback) =>
      _prefs?.getString(key) ?? fallback;

  int _intPref(String key, int fallback) => _prefs?.getInt(key) ?? fallback;

  double _doublePref(String key, double fallback) =>
      _prefs?.getDouble(key) ?? fallback;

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

  void _refresh() {
    if (mounted) setState(() {});
    widget.onChanged?.call();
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

  void _jumpToMilestone(int percent) {
    if (widget.totalPages <= 0) return;
    final target = ((widget.totalPages - 1) * percent / 100).round();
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

  void _adjustGoal({
    required String key,
    required int delta,
    required int min,
    required int max,
  }) {
    final current = _intPref(key, min);
    final next = (current + delta).clamp(min, max).toInt();
    _setIntPref(key, next);
  }

  void _resetToday() {
    unawaited(ReaderInsightsStore.resetToday(_prefs));
    _refresh();
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.readerInsightsResetDone),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _resetGoals() {
    _putInt(
      ReaderInsightsStore.dailyPagesGoalKey,
      ReaderInsightsStore.defaultPagesGoal,
    );
    _putInt(
      ReaderInsightsStore.dailyMinutesGoalKey,
      ReaderInsightsStore.defaultMinutesGoal,
    );
    _refresh();
  }

  Future<void> _copyText(String text, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _shareSummary() async {
    final l10n = AppLocalizations.of(context);
    final text = _buildSummary(l10n);
    try {
      await SharePlus.instance.share(
        ShareParams(text: text, subject: l10n.readerInsightsSummaryTitle),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.readerInsightsShareFailed),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _buildSummary(AppLocalizations l10n) {
    final prefs = _prefs;
    final today = ReaderInsightsStore.today(prefs);
    final pagesGoal = ReaderInsightsStore.dailyPagesGoal(prefs);
    final minutesGoal = ReaderInsightsStore.dailyMinutesGoal(prefs);
    final streak = ReaderInsightsStore.currentStreak(prefs);
    final total = widget.totalPages;
    final current = _clampPage(widget.currentPage);
    final chapterPercent = total > 0
        ? ((current + 1) * 100 / total).round()
        : 0;
    final goalPercent = pagesGoal > 0
        ? (today.pages * 100 / pagesGoal).round()
        : 0;
    return [
      '${l10n.readerInsightsSummaryTitle} — ${widget.media.displayTitle}',
      '${widget.unit.title} · ${current + 1} / $total',
      '${l10n.readerInsightsTodayPages}: ${today.pages}',
      '${l10n.readerInsightsTodayMinutes}: ${today.seconds ~/ 60}',
      '${l10n.readerInsightsStreak}: $streak ${l10n.readerInsightsStreakDays}',
      '${l10n.readerInsightsDailyPagesGoal}: $pagesGoal',
      '${l10n.readerInsightsDailyMinutesGoal}: $minutesGoal',
      '${l10n.readerInsightsChapterProgress}: $chapterPercent%',
      '${l10n.readerInsightsGoalProgress}: $goalPercent%',
    ].join('\n');
  }

  String _formatDuration(int seconds, AppLocalizations l10n) {
    if (seconds <= 0) return '0${l10n.readerInsightsSecondShort}';
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final remaining = seconds % 60;
    if (hours > 0) {
      return '$hours${l10n.readerInsightsHourShort} '
          '$minutes${l10n.readerInsightsMinuteShort}';
    }
    if (minutes > 0) {
      return '$minutes${l10n.readerInsightsMinuteShort}';
    }
    return '$remaining${l10n.readerInsightsSecondShort}';
  }

  String _percentText(double ratio) => '${(ratio * 100).round()}%';

  String _goalLabel(AppLocalizations l10n, int option) {
    return switch (option) {
      0 => l10n.readerControlGoalOff,
      10 => l10n.readerControlGoal10,
      20 => l10n.readerControlGoal20,
      30 => l10n.readerControlGoal30,
      50 => l10n.readerControlGoal50,
      100 => l10n.readerControlGoal100,
      _ => '$option',
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = ref.watch(readerSettingsForProvider(widget.media.id));
    final prefs = _prefs;
    final today = ReaderInsightsStore.today(prefs);
    final pagesGoal = ReaderInsightsStore.dailyPagesGoal(prefs);
    final minutesGoal = ReaderInsightsStore.dailyMinutesGoal(prefs);
    final streak = ReaderInsightsStore.currentStreak(prefs);
    final current = _clampPage(widget.currentPage);
    final total = widget.totalPages;
    final chapterLeft = total > 0 ? math.max(0, total - current - 1) : 0;
    final chapterProgress = total > 0 ? (current + 1) / total : 0.0;
    final todayMinutes = today.seconds ~/ 60;
    final pagesLeftToday = math.max(0, pagesGoal - today.pages);
    final minutesLeftToday = math.max(0, minutesGoal - todayMinutes);
    final goalProgress = pagesGoal > 0 ? today.pages / pagesGoal : 0.0;
    final avgSeconds =
        widget.sessionPagesRead > 0 && widget.sessionElapsedSeconds > 0
        ? widget.sessionElapsedSeconds / widget.sessionPagesRead
        : (today.pages > 0 ? today.seconds / today.pages : 0.0);
    final pagesPerHour = avgSeconds > 0 ? (3600 / avgSeconds).round() : 0;
    final chapterEta = avgSeconds > 0
        ? _formatDuration((chapterLeft * avgSeconds).round(), l10n)
        : '—';
    final goalEta = pagesLeftToday == 0
        ? l10n.readerInsightsGoalReached
        : (avgSeconds > 0
              ? _formatDuration((pagesLeftToday * avgSeconds).round(), l10n)
              : '—');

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
    final spreadOverride = _stringPref(
      ReaderPrefKeys.spreadOverride,
      ReaderPrefKeys.spreadAuto,
    );
    final bubbleScale = _doublePref(
      ReaderPrefKeys.bubbleTextScale,
      ReaderPrefKeys.bubbleScaleMedium,
    );
    final bubbleOpacity = _doublePref(
      ReaderPrefKeys.bubbleOpacity,
      ReaderPrefKeys.bubbleOpacityHigh,
    );
    final sessionGoal = _intPref(ReaderPrefKeys.sessionGoalPages, 0);
    final smartWebtoon = ReaderExtrasStore.prefBool(
      prefs,
      ReaderExtrasStore.smartWebtoonKey,
      fallback: false,
    );
    final cropEnabled = ReaderExtrasStore.prefBool(
      prefs,
      ReaderExtrasStore.cropEnabledKey,
      fallback: false,
    );
    final autoCrop = ReaderExtrasStore.prefBool(
      prefs,
      ReaderExtrasStore.autoCropKey,
      fallback: false,
    );
    final currentTitle = widget.unit.title.trim().isEmpty
        ? widget.unit.url
        : widget.unit.title;
    final height = (MediaQuery.sizeOf(context).height * 0.86).clamp(
      320.0,
      780.0,
    );

    final overview = <Widget>[
      _section(theme, l10n.readerInsightsOverview),
      Text(
        l10n.readerInsightsBody,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: BestSpace.sm),
      _statGrid([
        _stat(
          theme,
          key: const ValueKey('reader-insights-today-pages'),
          label: l10n.readerInsightsTodayPages,
          value: '${today.pages} / $pagesGoal',
        ),
        _stat(
          theme,
          key: const ValueKey('reader-insights-today-minutes'),
          label: l10n.readerInsightsTodayMinutes,
          value:
              '$todayMinutes ${l10n.readerInsightsMinutesShort} / $minutesGoal',
        ),
        _stat(
          theme,
          key: const ValueKey('reader-insights-streak'),
          label: l10n.readerInsightsStreak,
          value: '$streak ${l10n.readerInsightsStreakDays}',
        ),
        _stat(
          theme,
          label: l10n.readerInsightsGoalProgress,
          value: pagesLeftToday == 0
              ? l10n.readerInsightsGoalReached
              : _percentText(goalProgress),
        ),
        _stat(
          theme,
          label: l10n.readerInsightsPagesLeftToday,
          value: '$pagesLeftToday',
        ),
        _stat(
          theme,
          label: l10n.readerInsightsMinutesLeftToday,
          value: '$minutesLeftToday ${l10n.readerInsightsMinutesShort}',
        ),
        _stat(
          theme,
          label: l10n.readerInsightsChapterProgress,
          value: _percentText(chapterProgress),
        ),
        _stat(
          theme,
          label: l10n.readerInsightsChapterLeft,
          value: '$chapterLeft',
        ),
        _stat(
          theme,
          label: l10n.readerInsightsPagesPerHour,
          value: '$pagesPerHour',
        ),
        _stat(
          theme,
          label: l10n.readerInsightsChapterEta,
          value: chapterEta,
        ),
        _stat(
          theme,
          label: l10n.readerInsightsGoalEta,
          value: goalEta,
        ),
        _stat(
          theme,
          label: l10n.readerInsightsDailyPagesGoal,
          value: '$pagesGoal',
        ),
        _stat(
          theme,
          label: l10n.readerInsightsDailyMinutesGoal,
          value: '$minutesGoal ${l10n.readerInsightsMinutesShort}',
        ),
        _stat(
          theme,
          label: l10n.readerSessionPagesLabel,
          value: '${widget.sessionPagesRead}',
        ),
        _stat(
          theme,
          label: l10n.readerSessionTimeLabel,
          value: _formatDuration(widget.sessionElapsedSeconds, l10n),
        ),
        _stat(
          theme,
          label: l10n.readerSessionAvgPage,
          value: avgSeconds > 0
              ? _formatDuration(avgSeconds.round(), l10n)
              : '—',
        ),
      ]),
      const SizedBox(height: BestSpace.xs),
      ClipRRect(
        borderRadius: BorderRadius.circular(BestRadius.sm),
        child: LinearProgressIndicator(
          minHeight: 6,
          value: math.min(1.0, math.max(0.0, goalProgress)),
        ),
      ),
    ];

    final milestones = <Widget>[
      _section(theme, l10n.readerInsightsMilestones),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (var percent = 0; percent <= 100; percent += 5)
            _stepButton(
              key: ValueKey('reader-insights-milestone-$percent'),
              label: '$percent%',
              onPressed: total > 0
                  ? () => _jumpToMilestone(percent)
                  : null,
            ),
        ],
      ),
    ];

    final quickNav = <Widget>[
      _section(theme, l10n.readerInsightsQuickNav),
      _subLabel(theme, l10n.readerControlPageSteps),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final step in const [1, 5, 10, 25, 50, 100]) ...[
            _stepButton(
              key: ValueKey('reader-insights-minus-$step'),
              label: '-$step',
              onPressed: () => _jumpBy(-step),
            ),
            _stepButton(
              key: ValueKey('reader-insights-plus-$step'),
              label: '+$step',
              onPressed: () => _jumpBy(step),
            ),
          ],
        ],
      ),
      const SizedBox(height: BestSpace.sm),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-insights-first'),
          icon: Icons.first_page_rounded,
          label: l10n.readerJumpFirstPage,
          onPressed: total > 0 ? () => _jumpTo(0) : null,
        ),
        _actionButton(
          key: const ValueKey('reader-insights-last'),
          icon: Icons.last_page_rounded,
          label: l10n.readerJumpLastPage,
          onPressed: total > 0 ? () => _jumpTo(_lastIndex) : null,
        ),
        _actionButton(
          key: const ValueKey('reader-insights-prev-unit'),
          icon: Icons.skip_previous_rounded,
          label: l10n.readerControlUnitPrev,
          onPressed: widget.hasPreviousUnit
              ? () => _closeThen(widget.onPreviousUnit)
              : null,
        ),
        _actionButton(
          key: const ValueKey('reader-insights-next-unit'),
          icon: Icons.skip_next_rounded,
          label: l10n.readerControlUnitNext,
          onPressed: widget.hasNextUnit
              ? () => _closeThen(widget.onNextUnit)
              : null,
        ),
        _actionButton(
          key: const ValueKey('reader-insights-open-jump'),
          icon: Icons.my_location_rounded,
          label: l10n.readerControlQuickJump,
          onPressed: () => _closeThen(widget.onOpenJump),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-open-grid'),
          icon: Icons.grid_view_rounded,
          label: l10n.readerPageGrid,
          onPressed: () => _closeThen(widget.onOpenPageGrid),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-open-bookmarks'),
          icon: Icons.bookmarks_outlined,
          label: l10n.readerBookmarks,
          onPressed: () => _closeThen(widget.onOpenBookmarks),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-open-chapters'),
          icon: Icons.menu_book_rounded,
          label: l10n.readerJumpChapters,
          onPressed: () => _closeThen(widget.onOpenChapters),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-open-notes'),
          icon: Icons.sticky_note_2_outlined,
          label: l10n.readerNotesTitle,
          onPressed: () => _closeThen(widget.onOpenNotes),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-open-extras'),
          icon: Icons.auto_awesome_rounded,
          label: l10n.readerExtras,
          onPressed: () => _closeThen(widget.onOpenExtras),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-open-settings'),
          icon: Icons.tune_rounded,
          label: l10n.readerSettings,
          onPressed: () => _closeThen(widget.onOpenSettings),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-open-shortcuts'),
          icon: Icons.keyboard_alt_outlined,
          label: l10n.readerShortcuts,
          onPressed: () => _closeThen(widget.onOpenShortcuts),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-open-color-filter'),
          icon: Icons.filter_vintage_outlined,
          label: l10n.readerColorFilter,
          onPressed: () => _closeThen(widget.onOpenColorFilter),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-toggle-bookmark'),
          icon: widget.bookmarked
              ? Icons.bookmark_remove_rounded
              : Icons.bookmark_add_outlined,
          label: widget.bookmarked
              ? l10n.readerBookmarkRemove
              : l10n.readerBookmarkAdd,
          onPressed: () => _closeThen(widget.onToggleBookmark),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-share-page'),
          icon: Icons.share_rounded,
          label: l10n.readerSharePage,
          onPressed: () => _closeThen(widget.onSharePage),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-read-aloud'),
          icon: Icons.record_voice_over_outlined,
          label: l10n.readerReadAloud,
          onPressed: () => _closeThen(widget.onReadAloud),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-retranslate'),
          icon: Icons.translate_rounded,
          label: l10n.readerControlRetranslate,
          onPressed: widget.onRetranslate == null
              ? null
              : () => _closeThen(widget.onRetranslate!),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-reset-zoom'),
          icon: Icons.zoom_out_map_rounded,
          label: l10n.readerZoomReset,
          onPressed: () => _closeThen(widget.onResetZoom),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-toggle-mode'),
          icon: Icons.view_agenda_outlined,
          label: l10n.readerControlToggleMode,
          onPressed: () => _closeThen(widget.onToggleMode),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-toggle-direction'),
          icon: Icons.swap_horiz_rounded,
          label: l10n.readerControlToggleDirection,
          onPressed: () => _closeThen(widget.onToggleDirection),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-toggle-auto-scroll'),
          icon: widget.autoScrolling
              ? Icons.pause_rounded
              : Icons.swipe_down_alt_rounded,
          label: widget.autoScrolling
              ? l10n.readerAutoScrollPause
              : l10n.readerAutoScroll,
          onPressed: () => _closeThen(widget.onToggleAutoScroll),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-cycle-speed'),
          icon: Icons.speed_rounded,
          label: widget.autoScrollSpeedLabel == null
              ? l10n.readerControlCycleSpeed
              : '${l10n.readerControlCycleSpeed} · '
                    '${widget.autoScrollSpeedLabel}',
          onPressed: () => _closeThen(widget.onCycleAutoScrollSpeed),
        ),
      ]),
    ];

    final goals = <Widget>[
      _section(theme, l10n.readerInsightsGoalPresets),
      _subLabel(theme, l10n.readerInsightsDailyPagesGoal),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [5, 10, 15, 20, 25, 30, 40, 50, 75, 100, 150, 200])
            _choice(
              key: ValueKey('reader-insights-goal-pages-$option'),
              label: '$option',
              selected: pagesGoal == option,
              onSelected: () => _setIntPref(
                ReaderInsightsStore.dailyPagesGoalKey,
                option,
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerInsightsMinutePresets),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [5, 10, 15, 20, 30, 45, 60, 90])
            _choice(
              key: ValueKey('reader-insights-goal-minutes-$option'),
              label: '$option',
              selected: minutesGoal == option,
              onSelected: () => _setIntPref(
                ReaderInsightsStore.dailyMinutesGoalKey,
                option,
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerInsightsGoalAdjust),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-insights-goal-pages-minus'),
          icon: Icons.remove_rounded,
          label: l10n.readerInsightsGoalPagesMinus,
          onPressed: () => _adjustGoal(
            key: ReaderInsightsStore.dailyPagesGoalKey,
            delta: -5,
            min: 5,
            max: 500,
          ),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-goal-pages-plus'),
          icon: Icons.add_rounded,
          label: l10n.readerInsightsGoalPagesPlus,
          onPressed: () => _adjustGoal(
            key: ReaderInsightsStore.dailyPagesGoalKey,
            delta: 5,
            min: 5,
            max: 500,
          ),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-goal-minutes-minus'),
          icon: Icons.remove_circle_outline_rounded,
          label: l10n.readerInsightsGoalMinutesMinus,
          onPressed: () => _adjustGoal(
            key: ReaderInsightsStore.dailyMinutesGoalKey,
            delta: -5,
            min: 5,
            max: 240,
          ),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-goal-minutes-plus'),
          icon: Icons.add_circle_outline_rounded,
          label: l10n.readerInsightsGoalMinutesPlus,
          onPressed: () => _adjustGoal(
            key: ReaderInsightsStore.dailyMinutesGoalKey,
            delta: 5,
            min: 5,
            max: 240,
          ),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-reset-goals'),
          icon: Icons.restart_alt_rounded,
          label: l10n.readerInsightsResetGoals,
          onPressed: _resetGoals,
        ),
        _actionButton(
          key: const ValueKey('reader-insights-reset-today'),
          icon: Icons.today_outlined,
          label: l10n.readerInsightsResetToday,
          onPressed: _resetToday,
        ),
      ]),
    ];

    final aids = <Widget>[
      _section(theme, l10n.readerControlAids),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-data-saver'),
        title: l10n.readerDataSaver,
        value: dataSaver,
        onChanged: (value) => _togglePref(ReaderPrefKeys.dataSaver, value),
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-hud-visible'),
        title: l10n.readerControlHudVisible,
        value: hudVisible,
        onChanged: (value) => _togglePref(ReaderPrefKeys.hudVisible, value),
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-hud-progress'),
        title: l10n.readerControlHudProgress,
        value: hudProgress,
        onChanged: (value) => _togglePref(ReaderPrefKeys.hudProgress, value),
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-immersive-progress'),
        title: l10n.readerControlImmersiveProgress,
        value: immersiveProgress,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.immersiveProgress, value),
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-zoom-indicator'),
        title: l10n.readerControlZoomIndicator,
        value: zoomIndicator,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.zoomIndicator, value),
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-ocr-prefetch'),
        title: l10n.readerControlOcrPrefetch,
        value: ocrPrefetch,
        onChanged: (value) => _togglePref(ReaderPrefKeys.ocrPrefetch, value),
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-page-immediate'),
        title: l10n.readerPageTurnImmediate,
        value: pageImmediate,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.pageTurnImmediate, value),
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-page-haptic'),
        title: l10n.readerPageTurnHaptic,
        value: pageHaptic,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.pageTurnHaptic, value),
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-volume-keys'),
        title: l10n.readerVolumeKeys,
        value: volumeKeys,
        onChanged: (value) => _togglePref(ReaderPrefKeys.volumeKeys, value),
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-preload'),
        title: l10n.readerPreload,
        value: settings.readerPreload,
        onChanged: (value) {
          _controller.setReaderPreload(value);
          _refresh();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-keep-awake'),
        title: l10n.readerKeepAwake,
        value: settings.readerKeepAwake,
        onChanged: (value) {
          _controller.setReaderKeepAwake(value);
          _refresh();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-auto-advance'),
        title: l10n.readerAutoAdvance,
        value: settings.readerAutoAdvance,
        onChanged: (value) {
          ref.read(settingsProvider.notifier).setReaderAutoAdvance(value);
          _refresh();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-ocr'),
        title: l10n.readerControlOcr,
        value: settings.ocrTranslationEnabled,
        onChanged: (value) {
          _controller.setOcrTranslationEnabled(value);
          _refresh();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-smart-webtoon'),
        title: l10n.readerSmartWebtoon,
        value: smartWebtoon,
        onChanged: (value) {
          _togglePref(ReaderExtrasStore.smartWebtoonKey, value);
        },
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-crop'),
        title: l10n.readerCropEnable,
        value: cropEnabled,
        onChanged: (value) {
          _togglePref(ReaderExtrasStore.cropEnabledKey, value);
        },
      ),
      _switchTile(
        key: const ValueKey('reader-insights-toggle-auto-crop'),
        title: l10n.readerCropAuto,
        value: autoCrop,
        onChanged: (value) {
          _togglePref(ReaderExtrasStore.autoCropKey, value);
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
            key: const ValueKey('reader-insights-depth-near'),
            label: l10n.readerControlDepthNear,
            selected: depth == ReaderPrefKeys.depthNear,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.prefetchDepth,
              ReaderPrefKeys.depthNear,
            ),
          ),
          _choice(
            key: const ValueKey('reader-insights-depth-balanced'),
            label: l10n.readerControlDepthBalanced,
            selected: depth == ReaderPrefKeys.depthBalanced,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.prefetchDepth,
              ReaderPrefKeys.depthBalanced,
            ),
          ),
          _choice(
            key: const ValueKey('reader-insights-depth-wide'),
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
            key: const ValueKey('reader-insights-decode-balanced'),
            label: l10n.readerControlDecodeBalanced,
            selected: decode == ReaderPrefKeys.decodeBalanced,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.decodeQuality,
              ReaderPrefKeys.decodeBalanced,
            ),
          ),
          _choice(
            key: const ValueKey('reader-insights-decode-sharp'),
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
            key: const ValueKey('reader-insights-debounce-fast'),
            label: l10n.readerControlDebounceFast,
            selected: debounce == ReaderPrefKeys.debounceFast,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.saveDebounce,
              ReaderPrefKeys.debounceFast,
            ),
          ),
          _choice(
            key: const ValueKey('reader-insights-debounce-balanced'),
            label: l10n.readerControlDebounceBalanced,
            selected: debounce == ReaderPrefKeys.debounceBalanced,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.saveDebounce,
              ReaderPrefKeys.debounceBalanced,
            ),
          ),
          _choice(
            key: const ValueKey('reader-insights-debounce-relaxed'),
            label: l10n.readerControlDebounceRelaxed,
            selected: debounce == ReaderPrefKeys.debounceRelaxed,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.saveDebounce,
              ReaderPrefKeys.debounceRelaxed,
            ),
          ),
        ],
      ),
      _subLabel(theme, l10n.readerSpreadOverride),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-insights-spread-auto'),
            label: l10n.readerSpreadOverrideAuto,
            selected: spreadOverride == ReaderPrefKeys.spreadAuto,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.spreadOverride,
              ReaderPrefKeys.spreadAuto,
            ),
          ),
          _choice(
            key: const ValueKey('reader-insights-spread-single'),
            label: l10n.readerSpreadOverrideSingle,
            selected: spreadOverride == ReaderPrefKeys.spreadSingle,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.spreadOverride,
              ReaderPrefKeys.spreadSingle,
            ),
          ),
          _choice(
            key: const ValueKey('reader-insights-spread-double'),
            label: l10n.readerSpreadOverrideDouble,
            selected: spreadOverride == ReaderPrefKeys.spreadDouble,
            onSelected: () => _setStringPref(
              ReaderPrefKeys.spreadOverride,
              ReaderPrefKeys.spreadDouble,
            ),
          ),
        ],
      ),
      _subLabel(theme, l10n.readerBubbleTextSize),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-insights-bubble-small'),
            label: l10n.readerControlSmall,
            selected:
                (bubbleScale - ReaderPrefKeys.bubbleScaleSmall).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleTextScale,
              ReaderPrefKeys.bubbleScaleSmall,
            ),
          ),
          _choice(
            key: const ValueKey('reader-insights-bubble-medium'),
            label: l10n.readerControlMedium,
            selected:
                (bubbleScale - ReaderPrefKeys.bubbleScaleMedium).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleTextScale,
              ReaderPrefKeys.bubbleScaleMedium,
            ),
          ),
          _choice(
            key: const ValueKey('reader-insights-bubble-large'),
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
            key: const ValueKey('reader-insights-bubble-opacity-low'),
            label: l10n.readerControlLow,
            selected:
                (bubbleOpacity - ReaderPrefKeys.bubbleOpacityLow).abs() < 0.02,
            onSelected: () => _setDoublePref(
              ReaderPrefKeys.bubbleOpacity,
              ReaderPrefKeys.bubbleOpacityLow,
            ),
          ),
          _choice(
            key: const ValueKey('reader-insights-bubble-opacity-medium'),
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
            key: const ValueKey('reader-insights-bubble-opacity-high'),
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
      _subLabel(theme, l10n.readerControlGoal),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [0, 10, 20, 30, 50, 100])
            _choice(
              key: ValueKey('reader-insights-goal-$option'),
              label: _goalLabel(l10n, option),
              selected: sessionGoal == option,
              onSelected: () => _setIntPref(
                ReaderPrefKeys.sessionGoalPages,
                option,
              ),
            ),
        ],
      ),
    ];

    final summary = <Widget>[
      _section(theme, l10n.readerInsightsSummaryTitle),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-insights-copy-summary'),
          icon: Icons.copy_rounded,
          label: l10n.readerInsightsCopySummary,
          onPressed: () => unawaited(
            _copyText(
              _buildSummary(l10n),
              l10n.readerInsightsSummaryCopied,
            ),
          ),
        ),
        _actionButton(
          key: const ValueKey('reader-insights-share-summary'),
          icon: Icons.ios_share_rounded,
          label: l10n.readerInsightsShareSummary,
          onPressed: () => unawaited(_shareSummary()),
        ),
      ]),
    ];

    return SafeArea(
      key: const ValueKey('reader-insights-sheet'),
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
                          l10n.readerInsightsTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.media.displayTitle} · $currentTitle · '
                          '${current + 1} / $total',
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
                    key: const ValueKey('reader-insights-close'),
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
                    ...overview,
                    ...milestones,
                    ...quickNav,
                    ...goals,
                    ...aids,
                    ...tuning,
                    ...summary,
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

  Widget _stat(
    ThemeData theme, {
    Key? key,
    required String label,
    required String value,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.all(BestSpace.sm),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(BestRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _statGrid(List<Widget> cards) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = BestSpace.sm;
        final width = ((constraints.maxWidth - gap) / 2).clamp(120.0, 360.0);
        return Wrap(
          spacing: gap,
          runSpacing: BestSpace.xs,
          children: [
            for (final card in cards) SizedBox(width: width, child: card),
          ],
        );
      },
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
        const gap = BestSpace.sm;
        final width = ((constraints.maxWidth - gap) / 2).clamp(120.0, 360.0);
        return Wrap(
          spacing: gap,
          runSpacing: BestSpace.xs,
          children: [
            for (final button in buttons) SizedBox(width: width, child: button),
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
}
