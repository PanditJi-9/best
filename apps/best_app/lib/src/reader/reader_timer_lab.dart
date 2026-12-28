import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// Persisted reader-only timer lab settings under the `reader_timer_lab_*`
/// namespace plus pure countdown helpers.
abstract final class ReaderTimerLabStore {
  static const String goalKey = 'reader_timer_lab_goal_v1';
  static const String breakKey = 'reader_timer_lab_break_v1';
  static const String sleepKey = 'reader_timer_lab_sleep_v1';
  static const String dimOnSleepKey = 'reader_timer_lab_dim_on_sleep_v1';
  static const String pauseWhenHiddenKey =
      'reader_timer_lab_pause_hidden_v1';
  static const String showSessionChipKey =
      'reader_timer_lab_show_chip_v1';
  static const String softBreakPromptKey =
      'reader_timer_lab_soft_break_v1';
  static const String autoMarkBreakKey =
      'reader_timer_lab_auto_ack_break_v1';

  static const List<int> goalOptions = <int>[0, 10, 20, 30, 45, 60];
  static const List<int> breakOptions = <int>[0, 5, 10, 15, 30];
  static const List<int> sleepOptions = <int>[0, 5, 10, 15, 30];

  static const int defaultGoalMinutes = 20;
  static const int defaultBreakMinutes = 0;
  static const int defaultSleepMinutes = 0;
  static const bool defaultDimOnSleep = true;
  static const bool defaultPauseWhenHidden = true;
  static const bool defaultShowSessionChip = true;
  static const bool defaultSoftBreakPrompt = false;
  static const bool defaultAutoMarkBreak = false;

  static const List<String> _allKeys = <String>[
    goalKey,
    breakKey,
    sleepKey,
    dimOnSleepKey,
    pauseWhenHiddenKey,
    showSessionChipKey,
    softBreakPromptKey,
    autoMarkBreakKey,
  ];

  static int _readChoice(
    SharedPreferences? prefs,
    String key,
    List<int> options,
    int fallback,
  ) {
    final raw = prefs?.getInt(key);
    if (raw == null || !options.contains(raw)) return fallback;
    return raw;
  }

  static int goalMinutes(SharedPreferences? prefs) =>
      _readChoice(prefs, goalKey, goalOptions, defaultGoalMinutes);

  static int breakMinutes(SharedPreferences? prefs) =>
      _readChoice(prefs, breakKey, breakOptions, defaultBreakMinutes);

  static int sleepMinutes(SharedPreferences? prefs) =>
      _readChoice(prefs, sleepKey, sleepOptions, defaultSleepMinutes);

  static bool dimOnSleep(SharedPreferences? prefs) =>
      prefs?.getBool(dimOnSleepKey) ?? defaultDimOnSleep;

  static bool pauseWhenHidden(SharedPreferences? prefs) =>
      prefs?.getBool(pauseWhenHiddenKey) ?? defaultPauseWhenHidden;

  static bool showSessionChip(SharedPreferences? prefs) =>
      prefs?.getBool(showSessionChipKey) ?? defaultShowSessionChip;

  static bool softBreakPrompt(SharedPreferences? prefs) =>
      prefs?.getBool(softBreakPromptKey) ?? defaultSoftBreakPrompt;

  static bool autoMarkBreakAcknowledged(SharedPreferences? prefs) =>
      prefs?.getBool(autoMarkBreakKey) ?? defaultAutoMarkBreak;

  static Future<void> setGoalMinutes(SharedPreferences? prefs, int value) async {
    if (prefs == null || !goalOptions.contains(value)) return;
    await prefs.setInt(goalKey, value);
  }

  static Future<void> setBreakMinutes(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !breakOptions.contains(value)) return;
    await prefs.setInt(breakKey, value);
  }

  static Future<void> setSleepMinutes(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !sleepOptions.contains(value)) return;
    await prefs.setInt(sleepKey, value);
  }

  static Future<void> setDimOnSleep(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(dimOnSleepKey, value);
  }

  static Future<void> setPauseWhenHidden(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(pauseWhenHiddenKey, value);
  }

  static Future<void> setShowSessionChip(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(showSessionChipKey, value);
  }

  static Future<void> setSoftBreakPrompt(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(softBreakPromptKey, value);
  }

  static Future<void> setAutoMarkBreakAcknowledged(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(autoMarkBreakKey, value);
  }

  static Future<void> clear(SharedPreferences? prefs) async {
    if (prefs == null) return;
    for (final key in _allKeys) {
      await prefs.remove(key);
    }
  }

  static Future<void> resetAll(SharedPreferences? prefs) async {
    if (prefs == null) return;
    await clear(prefs);
    await prefs.setInt(goalKey, defaultGoalMinutes);
    await prefs.setInt(breakKey, defaultBreakMinutes);
    await prefs.setInt(sleepKey, defaultSleepMinutes);
    await prefs.setBool(dimOnSleepKey, defaultDimOnSleep);
    await prefs.setBool(pauseWhenHiddenKey, defaultPauseWhenHidden);
    await prefs.setBool(showSessionChipKey, defaultShowSessionChip);
    await prefs.setBool(softBreakPromptKey, defaultSoftBreakPrompt);
    await prefs.setBool(autoMarkBreakKey, defaultAutoMarkBreak);
  }

  static String exportSummary(SharedPreferences? prefs, AppLocalizations l10n) {
    String onOff(bool value) =>
        value ? l10n.readerControlOn : l10n.readerControlOff;
    String minutes(int value) =>
        value <= 0 ? l10n.readerTimerLabOff : '$value ${l10n.readerTimerLabMinutes}';
    return [
      l10n.readerTimerLabTitle,
      '${l10n.readerTimerLabSessionGoal}: ${minutes(goalMinutes(prefs))}',
      '${l10n.readerTimerLabBreakReminder}: ${minutes(breakMinutes(prefs))}',
      '${l10n.readerTimerLabSleepTimer}: ${minutes(sleepMinutes(prefs))}',
      '${l10n.readerTimerLabDimOnSleep}: ${onOff(dimOnSleep(prefs))}',
      '${l10n.readerTimerLabPauseHidden}: ${onOff(pauseWhenHidden(prefs))}',
      '${l10n.readerTimerLabShowChip}: ${onOff(showSessionChip(prefs))}',
      '${l10n.readerTimerLabSoftPrompt}: ${onOff(softBreakPrompt(prefs))}',
      '${l10n.readerTimerLabAutoAck}: '
          '${onOff(autoMarkBreakAcknowledged(prefs))}',
    ].join('\n');
  }

  /// Formats [remaining] as `mm:ss`, clamped at zero and capped at `99:59`.
  static String formatCountdown(Duration remaining) {
    const int capSeconds = 99 * 60 + 59;
    final int seconds = remaining.inSeconds.clamp(0, capSeconds);
    final int minutes = seconds ~/ 60;
    final int secs = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}';
  }

  /// Time left until [target], never negative.
  static Duration remainingUntil(DateTime target, DateTime now) {
    final difference = target.difference(now);
    return difference.isNegative ? Duration.zero : difference;
  }

  /// Whether a break is due after [breakMinutes] from [sessionStart].
  static bool breakDue({
    required DateTime sessionStart,
    required DateTime now,
    required int breakMinutes,
  }) {
    if (breakMinutes <= 0) return false;
    final elapsed = now.difference(sessionStart);
    if (elapsed.isNegative) return false;
    return elapsed.inSeconds >= breakMinutes * 60;
  }

  /// Session progress in the `0..1` range for [goalMinutes].
  static double sessionProgress({
    required DateTime sessionStart,
    required DateTime now,
    required int goalMinutes,
  }) {
    if (goalMinutes <= 0) return 0;
    final elapsedMs = now.difference(sessionStart).inMilliseconds;
    if (elapsedMs <= 0) return 0;
    final totalMs = goalMinutes * 60 * 1000;
    return (elapsedMs / totalMs).clamp(0.0, 1.0);
  }

  /// Absolute end time of a sleep timer, or null when disabled.
  static DateTime? sleepEndsAt({
    required DateTime startedAt,
    required int sleepMinutes,
  }) {
    if (sleepMinutes <= 0) return null;
    return startedAt.add(Duration(minutes: sleepMinutes));
  }
}

/// Compact live session, break and sleep countdown card.
///
/// The ticker only runs while the session is running; widget tests must use
/// explicit `pump(Duration(...))` instead of `pumpAndSettle` while ticking.
class ReaderSessionTimerCard extends ConsumerStatefulWidget {
  const ReaderSessionTimerCard({super.key, this.clock, this.onChanged});

  final DateTime Function()? clock;
  final VoidCallback? onChanged;

  @override
  ConsumerState<ReaderSessionTimerCard> createState() =>
      _ReaderSessionTimerCardState();
}

class _ReaderSessionTimerCardState
    extends ConsumerState<ReaderSessionTimerCard> {
  Timer? _ticker;
  DateTime? _runStartedAt;
  Duration _elapsedBase = Duration.zero;
  DateTime? _sleepStartedAt;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  bool get _running => _runStartedAt != null;

  @override
  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
    });
  }

  void _start() {
    if (_running) return;
    final now = _now();
    final prefs = ref.read(preferencesProvider);
    setState(() {
      _runStartedAt = now;
      if (_sleepStartedAt == null &&
          ReaderTimerLabStore.sleepMinutes(prefs) > 0) {
        _sleepStartedAt = now;
      }
    });
    _startTicker();
    widget.onChanged?.call();
  }

  void _pause() {
    final startedAt = _runStartedAt;
    if (startedAt == null) return;
    final now = _now();
    final ran = now.difference(startedAt);
    setState(() {
      if (!ran.isNegative) _elapsedBase += ran;
      _runStartedAt = null;
    });
    _ticker?.cancel();
    _ticker = null;
    widget.onChanged?.call();
  }

  void _reset() {
    _ticker?.cancel();
    _ticker = null;
    setState(() {
      _runStartedAt = null;
      _elapsedBase = Duration.zero;
      _sleepStartedAt = null;
    });
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = ref.watch(preferencesProvider);
    final goalMinutes = ReaderTimerLabStore.goalMinutes(prefs);
    final breakMinutes = ReaderTimerLabStore.breakMinutes(prefs);
    final sleepMinutes = ReaderTimerLabStore.sleepMinutes(prefs);
    final now = _now();
    final running = _running;
    final elapsedRaw =
        _elapsedBase + (running ? now.difference(_runStartedAt!) : Duration.zero);
    final elapsed = elapsedRaw.isNegative ? Duration.zero : elapsedRaw;
    final goalDuration = Duration(minutes: goalMinutes);
    final remainingRaw = goalDuration - elapsed;
    final remaining = remainingRaw.isNegative
        ? Duration.zero
        : remainingRaw;
    final sessionStart = now.subtract(elapsed);
    final due = ReaderTimerLabStore.breakDue(
      sessionStart: sessionStart,
      now: now,
      breakMinutes: breakMinutes,
    );
    final status = running
        ? l10n.readerTimerLabRunning
        : elapsed > Duration.zero
        ? l10n.readerTimerLabPaused
        : l10n.readerTimerLabIdle;
    final remainingLabel = goalMinutes <= 0
        ? l10n.readerTimerLabOff
        : ReaderTimerLabStore.formatCountdown(remaining);
    final breakLabel = breakMinutes <= 0
        ? l10n.readerTimerLabOff
        : due
        ? l10n.readerTimerLabBreakDue
        : ReaderTimerLabStore.formatCountdown(
            Duration(minutes: breakMinutes) - elapsed,
          );
    final sleepEnds = _sleepStartedAt == null
        ? null
        : ReaderTimerLabStore.sleepEndsAt(
            startedAt: _sleepStartedAt!,
            sleepMinutes: sleepMinutes,
          );
    final sleepRemaining = sleepMinutes <= 0
        ? Duration.zero
        : sleepEnds == null
        ? Duration(minutes: sleepMinutes)
        : ReaderTimerLabStore.remainingUntil(sleepEnds, now);
    final sleepLabel = sleepMinutes <= 0
        ? l10n.readerTimerLabOff
        : sleepRemaining <= Duration.zero
        ? l10n.readerTimerLabSleepDone
        : ReaderTimerLabStore.formatCountdown(sleepRemaining);

    final smallStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );

    return Container(
      key: const ValueKey('reader-timer-card'),
      padding: const EdgeInsets.all(BestSpace.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(BestRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.readerTimerLabLive,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: BestSpace.sm),
              Flexible(
                child: Text(
                  status,
                  style: smallStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: BestSpace.xs),
          Text(l10n.readerTimerLabRemaining, style: smallStyle),
          Text(
            remainingLabel,
            key: const ValueKey('reader-timer-remaining'),
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: BestSpace.xs),
          Text(
            '${l10n.readerTimerLabNextBreak}: $breakLabel',
            key: const ValueKey('reader-timer-break'),
            style: smallStyle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (sleepMinutes > 0) ...[
            const SizedBox(height: BestSpace.xxs),
            Text(
              '${l10n.readerTimerLabSleepIn}: $sleepLabel',
              key: const ValueKey('reader-timer-sleep'),
              style: smallStyle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: BestSpace.sm),
          Wrap(
            spacing: BestSpace.xs,
            runSpacing: BestSpace.xs,
            children: [
              FilledButton.icon(
                key: const ValueKey('reader-timer-start'),
                onPressed: running ? null : _start,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: Text(
                  l10n.readerTimerLabStart,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              OutlinedButton.icon(
                key: const ValueKey('reader-timer-pause'),
                onPressed: running ? _pause : null,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: const Icon(Icons.pause_rounded, size: 18),
                label: Text(
                  l10n.readerTimerLabPause,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              OutlinedButton.icon(
                key: const ValueKey('reader-timer-reset'),
                onPressed: _reset,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: Text(
                  l10n.readerTimerLabReset,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Reader-only session timer, break reminder and sleep countdown lab sheet.
class ReaderTimerLabSheet extends ConsumerStatefulWidget {
  const ReaderTimerLabSheet({
    super.key,
    required this.media,
    this.onChanged,
    this.clock,
  });

  final Media media;
  final VoidCallback? onChanged;
  final DateTime Function()? clock;

  @override
  ConsumerState<ReaderTimerLabSheet> createState() => _ReaderTimerLabSheetState();
}

class _ReaderTimerLabSheetState extends ConsumerState<ReaderTimerLabSheet> {
  void _refresh() {
    if (!mounted) return;
    setState(() {});
    widget.onChanged?.call();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _setGoal(int value) async {
    await ReaderTimerLabStore.setGoalMinutes(
      ref.read(preferencesProvider),
      value,
    );
    _refresh();
  }

  Future<void> _setBreak(int value) async {
    await ReaderTimerLabStore.setBreakMinutes(
      ref.read(preferencesProvider),
      value,
    );
    _refresh();
  }

  Future<void> _setSleep(int value) async {
    await ReaderTimerLabStore.setSleepMinutes(
      ref.read(preferencesProvider),
      value,
    );
    _refresh();
  }

  Future<void> _setToggle(String key, bool value) async {
    final prefs = ref.read(preferencesProvider);
    switch (key) {
      case 'dim':
        await ReaderTimerLabStore.setDimOnSleep(prefs, value);
        break;
      case 'hidden':
        await ReaderTimerLabStore.setPauseWhenHidden(prefs, value);
        break;
      case 'chip':
        await ReaderTimerLabStore.setShowSessionChip(prefs, value);
        break;
      case 'soft':
        await ReaderTimerLabStore.setSoftBreakPrompt(prefs, value);
        break;
      case 'auto':
        await ReaderTimerLabStore.setAutoMarkBreakAcknowledged(prefs, value);
        break;
      default:
        return;
    }
    _refresh();
  }

  Future<void> _copySummary() async {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.read(preferencesProvider);
    await Clipboard.setData(
      ClipboardData(text: ReaderTimerLabStore.exportSummary(prefs, l10n)),
    );
    if (!mounted) return;
    _snack(l10n.readerTimerLabCopied);
  }

  Future<void> _resetAll() async {
    final l10n = AppLocalizations.of(context);
    await ReaderTimerLabStore.resetAll(ref.read(preferencesProvider));
    _refresh();
    _snack(l10n.readerTimerLabResetDone);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = ref.watch(preferencesProvider);
    final goal = ReaderTimerLabStore.goalMinutes(prefs);
    final breakMins = ReaderTimerLabStore.breakMinutes(prefs);
    final sleep = ReaderTimerLabStore.sleepMinutes(prefs);
    final dim = ReaderTimerLabStore.dimOnSleep(prefs);
    final pauseHidden = ReaderTimerLabStore.pauseWhenHidden(prefs);
    final showChip = ReaderTimerLabStore.showSessionChip(prefs);
    final soft = ReaderTimerLabStore.softBreakPrompt(prefs);
    final autoAck = ReaderTimerLabStore.autoMarkBreakAcknowledged(prefs);
    final height = (MediaQuery.sizeOf(context).height * 0.86)
        .clamp(320.0, 780.0)
        .toDouble();

    String minutesLabel(int value) =>
        value <= 0 ? l10n.readerTimerLabOff : '$value ${l10n.readerTimerLabMinutes}';

    return SafeArea(
      key: const ValueKey('reader-timer-lab-sheet'),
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
                          l10n.readerTimerLabTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.media.displayTitle,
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
                    key: const ValueKey('reader-timer-lab-close'),
                    tooltip: l10n.readerTimerLabClose,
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
                    Padding(
                      padding: const EdgeInsets.only(
                        top: BestSpace.sm,
                        bottom: BestSpace.sm,
                      ),
                      child: Text(
                        l10n.readerTimerLabSubtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    ReaderSessionTimerCard(
                      clock: widget.clock,
                      onChanged: widget.onChanged,
                    ),
                    _section(theme, l10n.readerTimerLabSessionGoal),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option in ReaderTimerLabStore.goalOptions)
                          _choice(
                            key: ValueKey('reader-timer-goal-$option'),
                            label: minutesLabel(option),
                            selected: goal == option,
                            onSelected: () => unawaited(_setGoal(option)),
                          ),
                      ],
                    ),
                    _section(theme, l10n.readerTimerLabBreakReminder),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderTimerLabStore.breakOptions)
                          _choice(
                            key: ValueKey('reader-timer-break-$option'),
                            label: minutesLabel(option),
                            selected: breakMins == option,
                            onSelected: () => unawaited(_setBreak(option)),
                          ),
                      ],
                    ),
                    _section(theme, l10n.readerTimerLabSleepTimer),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderTimerLabStore.sleepOptions)
                          _choice(
                            key: ValueKey('reader-timer-sleep-$option'),
                            label: minutesLabel(option),
                            selected: sleep == option,
                            onSelected: () => unawaited(_setSleep(option)),
                          ),
                      ],
                    ),
                    _section(theme, l10n.readerTimerLabOptions),
                    _switchTile(
                      key: const ValueKey('reader-timer-toggle-dim'),
                      title: l10n.readerTimerLabDimOnSleep,
                      value: dim,
                      onChanged: (value) => unawaited(_setToggle('dim', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-timer-toggle-hidden'),
                      title: l10n.readerTimerLabPauseHidden,
                      value: pauseHidden,
                      onChanged: (value) =>
                          unawaited(_setToggle('hidden', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-timer-toggle-chip'),
                      title: l10n.readerTimerLabShowChip,
                      value: showChip,
                      onChanged: (value) =>
                          unawaited(_setToggle('chip', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-timer-toggle-soft'),
                      title: l10n.readerTimerLabSoftPrompt,
                      value: soft,
                      onChanged: (value) => unawaited(_setToggle('soft', value)),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-timer-toggle-auto'),
                      title: l10n.readerTimerLabAutoAck,
                      value: autoAck,
                      onChanged: (value) => unawaited(_setToggle('auto', value)),
                    ),
                    _section(theme, l10n.readerTimerLabActions),
                    Wrap(
                      spacing: BestSpace.sm,
                      runSpacing: BestSpace.xs,
                      children: [
                        _actionButton(
                          key: const ValueKey('reader-timer-copy'),
                          icon: Icons.copy_rounded,
                          label: l10n.readerTimerLabCopy,
                          onPressed: () => unawaited(_copySummary()),
                        ),
                        _actionButton(
                          key: const ValueKey('reader-timer-reset-all'),
                          icon: Icons.restart_alt_rounded,
                          label: l10n.readerTimerLabResetAll,
                          onPressed: () => unawaited(_resetAll()),
                        ),
                      ],
                    ),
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

  Widget _actionButton({
    required Key key,
    required IconData icon,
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
          Icon(icon, size: 16),
          const SizedBox(width: BestSpace.xs),
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}
