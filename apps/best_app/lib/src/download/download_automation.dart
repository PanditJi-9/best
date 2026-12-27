import 'dart:async';
import 'dart:convert';

import 'package:best_domain/best_domain.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../network.dart';
import '../providers.dart';
import 'download_rules.dart';
import 'download_usage.dart';

/// Session view of the automation loops so the Downloads screen can show a
/// retry count, a scheduled hold and a reconnect notice without reading prefs
/// on every build.
class DownloadAutomationState {
  const DownloadAutomationState({
    this.attempts = const <String, int>{},
    this.nextRetryAt = const <String, int>{},
    this.retryEnabled = true,
    this.scheduleEnabled = false,
    this.scheduleActive = false,
    this.nextScheduleAt,
    this.heldCount = 0,
    this.resumedAfterReconnect = false,
    this.autoQueued = 0,
    this.autoDeleteDays = 0,
    this.autoDeleteCap = 0,
    this.autoDeleteRead = false,
  });

  /// Automatic retries already scheduled for a failed chapter.
  final Map<String, int> attempts;

  /// When the next automatic retry fires, epoch milliseconds, per chapter.
  final Map<String, int> nextRetryAt;
  final bool retryEnabled;
  final bool scheduleEnabled;

  /// True while the scheduled window is open.
  final bool scheduleActive;
  final DateTime? nextScheduleAt;

  /// Queued chapters paused because the scheduled window has not opened.
  final int heldCount;

  /// True after a connectivity recovery retried failed chapters. Dismissed by
  /// the person or cleared on the next reconnect cycle.
  final bool resumedAfterReconnect;

  /// New chapters queued by the auto-download rule this session.
  final int autoQueued;
  final int autoDeleteDays;
  final int autoDeleteCap;
  final bool autoDeleteRead;

  bool get hasAutoDelete =>
      autoDeleteRead || autoDeleteDays > 0 || autoDeleteCap > 0;

  bool get isHoldingForSchedule =>
      scheduleEnabled && !scheduleActive && heldCount > 0;

  DownloadAutomationState copyWith({
    Map<String, int>? attempts,
    Map<String, int>? nextRetryAt,
    bool? retryEnabled,
    bool? scheduleEnabled,
    bool? scheduleActive,
    DateTime? nextScheduleAt,
    bool clearNextScheduleAt = false,
    int? heldCount,
    bool? resumedAfterReconnect,
    int? autoQueued,
    int? autoDeleteDays,
    int? autoDeleteCap,
    bool? autoDeleteRead,
  }) =>
      DownloadAutomationState(
        attempts: attempts ?? this.attempts,
        nextRetryAt: nextRetryAt ?? this.nextRetryAt,
        retryEnabled: retryEnabled ?? this.retryEnabled,
        scheduleEnabled: scheduleEnabled ?? this.scheduleEnabled,
        scheduleActive: scheduleActive ?? this.scheduleActive,
        nextScheduleAt:
            clearNextScheduleAt ? null : (nextScheduleAt ?? this.nextScheduleAt),
        heldCount: heldCount ?? this.heldCount,
        resumedAfterReconnect:
            resumedAfterReconnect ?? this.resumedAfterReconnect,
        autoQueued: autoQueued ?? this.autoQueued,
        autoDeleteDays: autoDeleteDays ?? this.autoDeleteDays,
        autoDeleteCap: autoDeleteCap ?? this.autoDeleteCap,
        autoDeleteRead: autoDeleteRead ?? this.autoDeleteRead,
      );
}

/// Runs the persisted Downloads rules while the app is open: scheduled start,
/// auto-delete, graduated retries, auto-download of new chapters, reconnect
/// resume and the local data-usage ledger.
///
/// There is no background plugin here. Timers only exist while this provider
/// is alive (the Downloads screen watches it); they are cancelled on dispose.
class DownloadAutomationController extends Notifier<DownloadAutomationState> {
  static const String _seenBytesKey = 'downloads_usage_seen_v1';

  DownloadRules _rules = const DownloadRules();
  final Set<String> _held = <String>{};
  final Set<String> _overridden = <String>{};
  Timer? _scheduleTimer;
  Timer? _retryTimer;
  Timer? _autoSeriesDebounce;
  Timer? _autoDeleteDebounce;
  bool _autoSeriesRunning = false;
  bool _autoDeleting = false;
  bool _disposed = false;
  bool _initialized = false;

  @override
  DownloadAutomationState build() {
    _rules = DownloadRules.read(ref.read(preferencesProvider));
    ref.onDispose(() {
      _disposed = true;
      _scheduleTimer?.cancel();
      _retryTimer?.cancel();
      _autoSeriesDebounce?.cancel();
      _autoDeleteDebounce?.cancel();
    });
    ref.listen<AsyncValue<List<DownloadTask>>>(
      downloadsProvider,
      (previous, next) {
        final tasks = next.value;
        if (tasks != null) _onTasks(tasks);
      },
    );
    ref.listen<AsyncValue<NetworkKind>>(
      networkProvider,
      (previous, next) => _onNetwork(previous?.value, next.value),
    );
    ref.listen<RefreshProgress>(libraryRefreshProvider, (previous, next) {
      if (next.finished &&
          next.total > 0 &&
          !(previous?.finished ?? false)) {
        _scheduleAutoSeriesCheck();
      }
    });
    ref.listen<AsyncValue<List<LibraryUpdate>>>(
      libraryUpdatesProvider,
      (previous, next) {
        if (_rules.autoSeriesEnabled && (next.value?.isNotEmpty ?? false)) {
          _scheduleAutoSeriesCheck();
        }
      },
    );
    ref.listen<AsyncValue<int>>(libraryChangesProvider, (previous, next) {
      if (!_rules.hasAutoDelete) return;
      if (next.hasValue && next.value != previous?.value) {
        _scheduleAutoDeleteCheck();
      }
    });
    final now = DateTime.now();
    final initial = DownloadAutomationState(
      retryEnabled: _rules.retryEnabled,
      scheduleEnabled: _rules.scheduleEnabled,
      scheduleActive: !_rules.scheduleEnabled ||
          downloadScheduleIsActive(now, _rules.scheduleMinute),
      nextScheduleAt: _rules.scheduleEnabled
          ? downloadNextScheduleStart(now, _rules.scheduleMinute)
          : null,
      autoDeleteDays: _rules.autoDeleteDays,
      autoDeleteCap: _rules.autoDeleteCap,
      autoDeleteRead: _rules.autoDeleteRead,
    );
    unawaited(Future<void>.microtask(_initialize));
    return initial;
  }

  void _initialize() {
    if (_disposed || _initialized) return;
    _initialized = true;
    _armSchedule();
    final tasks = ref.read(downloadsProvider).value;
    if (tasks != null) _onTasks(tasks);
    if (_rules.autoSeriesEnabled) _scheduleAutoSeriesCheck();
    if (_rules.hasAutoDelete) _scheduleAutoDeleteCheck();
  }

  /// Re-runs the rules after the conditions sheet changed a preference.
  Future<void> rulesChanged([DownloadRules? next]) async {
    if (_disposed) return;
    _rules = next ?? DownloadRules.read(ref.read(preferencesProvider));
    _emit(
      retryEnabled: _rules.retryEnabled,
      scheduleEnabled: _rules.scheduleEnabled,
      autoDeleteDays: _rules.autoDeleteDays,
      autoDeleteCap: _rules.autoDeleteCap,
      autoDeleteRead: _rules.autoDeleteRead,
    );
    if (!_rules.scheduleEnabled) {
      _scheduleTimer?.cancel();
      _scheduleTimer = null;
    } else {
      _armSchedule();
    }
    if (!_rules.retryEnabled) {
      _retryTimer?.cancel();
      _retryTimer = null;
      _emit(attempts: const <String, int>{}, nextRetryAt: const <String, int>{});
    }
    if (!_rules.hasAutoDelete) {
      _autoDeleteDebounce?.cancel();
      _autoDeleteDebounce = null;
    }
    if (!_rules.autoSeriesEnabled) {
      _autoSeriesDebounce?.cancel();
      _autoSeriesDebounce = null;
    }
    final tasks = await ref.read(repositoryProvider).downloads();
    if (_disposed) return;
    _applyScheduleHold(tasks);
    _onTasks(tasks);
    if (_rules.autoSeriesEnabled) _scheduleAutoSeriesCheck();
    if (_rules.hasAutoDelete) _scheduleAutoDeleteCheck();
  }

  /// Called when the Downloads screen opens or refreshes.
  void refreshTriggers() {
    if (_disposed) return;
    final tasks = ref.read(downloadsProvider).value;
    if (tasks != null) _onTasks(tasks);
    _armSchedule();
    if (_rules.autoSeriesEnabled) _scheduleAutoSeriesCheck();
    if (_rules.hasAutoDelete) _scheduleAutoDeleteCheck();
  }

  /// Clears the failure streak so a manual retry gets the full retry policy
  /// again.
  Future<void> manualRetry(String unitId) async {
    final attempts = Map<String, int>.from(state.attempts)..remove(unitId);
    final next = Map<String, int>.from(state.nextRetryAt)..remove(unitId);
    _emit(attempts: attempts, nextRetryAt: next);
    _armRetryTimer();
    await ref.read(downloadManagerProvider).retry(unitId);
  }

  void dismissReconnectNotice() {
    if (_disposed || !state.resumedAfterReconnect) return;
    _emit(resumedAfterReconnect: false);
  }

  void _emit({
    Map<String, int>? attempts,
    Map<String, int>? nextRetryAt,
    bool? retryEnabled,
    bool? scheduleEnabled,
    bool? scheduleActive,
    DateTime? nextScheduleAt,
    bool clearNextScheduleAt = false,
    int? heldCount,
    bool? resumedAfterReconnect,
    int? autoQueued,
    int? autoDeleteDays,
    int? autoDeleteCap,
    bool? autoDeleteRead,
  }) {
    if (_disposed) return;
    state = state.copyWith(
      attempts: attempts,
      nextRetryAt: nextRetryAt,
      retryEnabled: retryEnabled,
      scheduleEnabled: scheduleEnabled,
      scheduleActive: scheduleActive,
      nextScheduleAt: nextScheduleAt,
      clearNextScheduleAt: clearNextScheduleAt,
      heldCount: heldCount,
      resumedAfterReconnect: resumedAfterReconnect,
      autoQueued: autoQueued,
      autoDeleteDays: autoDeleteDays,
      autoDeleteCap: autoDeleteCap,
      autoDeleteRead: autoDeleteRead,
    );
  }

  void _onTasks(List<DownloadTask>? tasks) {
    if (_disposed || tasks == null) return;
    _recordUsage(tasks);
    _scheduleRetries(tasks);
    _applyScheduleHold(tasks);
    if (_rules.hasAutoDelete) _scheduleAutoDeleteCheck();
    if (_rules.autoSeriesEnabled) _scheduleAutoSeriesCheck();
  }

  // ---------------------------------------------------------------------
  // M41 scheduled start
  // ---------------------------------------------------------------------

  void _armSchedule() {
    _scheduleTimer?.cancel();
    _scheduleTimer = null;
    if (_disposed || !_rules.scheduleEnabled) return;
    final now = DateTime.now();
    final next = downloadScheduleIsActive(now, _rules.scheduleMinute)
        ? downloadScheduleWindowEnd(now, _rules.scheduleMinute)
        : downloadNextScheduleStart(now, _rules.scheduleMinute);
    final wait = next.difference(now);
    _scheduleTimer = Timer(
      wait.isNegative ? const Duration(minutes: 1) : wait,
      _onScheduleTick,
    );
  }

  Future<void> _onScheduleTick() async {
    _scheduleTimer = null;
    if (_disposed || !_rules.scheduleEnabled) return;
    _armSchedule();
    final tasks = await ref.read(repositoryProvider).downloads();
    if (_disposed) return;
    _applyScheduleHold(tasks);
  }

  bool _networkAllowsScheduledStart(NetworkKind? network) {
    if (!_rules.scheduleWifiOnly) return network != NetworkKind.none;
    // Unknown never blocks: a platform without connectivity information
    // should not make the schedule look broken forever.
    return network == NetworkKind.wifi || network == NetworkKind.unknown || network == null;
  }

  void _releaseHeld() {
    if (_held.isEmpty) return;
    final released = _held.toList();
    _held.clear();
    _overridden.clear();
    for (final unitId in released) {
      unawaited(_resumeIfPaused(unitId));
    }
    if (!_disposed) {
      unawaited(
        ref.read(downloadManagerProvider).pump().catchError((Object _) {}),
      );
    }
  }

  Future<void> _resumeIfPaused(String unitId) async {
    try {
      final task = await ref.read(repositoryProvider).downloadFor(unitId);
      if (task != null && task.isPaused) {
        await ref.read(downloadManagerProvider).resume(unitId);
      }
    } catch (_) {
      // A removed row or a busy manager simply skips this resume.
    }
  }

  Future<void> _pauseQuietly(String unitId) async {
    try {
      await ref.read(downloadManagerProvider).pause(unitId);
    } catch (_) {
      _held.remove(unitId);
    }
  }

  void _applyScheduleHold(List<DownloadTask> tasks) {
    if (_disposed) return;
    final rules = _rules;
    if (!rules.scheduleEnabled) {
      if (_held.isNotEmpty) {
        _releaseHeld();
      }
      _overridden.clear();
      if (state.scheduleEnabled ||
          state.heldCount != 0 ||
          state.nextScheduleAt != null) {
        _emit(
          scheduleEnabled: false,
          scheduleActive: true,
          heldCount: 0,
          clearNextScheduleAt: true,
        );
      }
      return;
    }
    final now = DateTime.now();
    final inWindow = downloadScheduleIsActive(now, rules.scheduleMinute);
    final networkAllows = !rules.scheduleWifiOnly ||
        _networkAllowsScheduledStart(ref.read(networkProvider).value);
    final allowed = inWindow && networkAllows;
    final next = downloadNextScheduleStart(now, rules.scheduleMinute);
    if (allowed) {
      _overridden.clear();
      if (_held.isNotEmpty) {
        _releaseHeld();
      }
      if (!state.scheduleEnabled ||
          !state.scheduleActive ||
          state.heldCount != 0 ||
          state.nextScheduleAt != next) {
        _emit(
          scheduleEnabled: true,
          scheduleActive: true,
          heldCount: 0,
          nextScheduleAt: next,
        );
      }
      return;
    }
    final byId = <String, DownloadTask>{
      for (final task in tasks) task.unitId: task,
    };
    for (final unitId in _held.toList()) {
      final task = byId[unitId];
      if (task == null) {
        _held.remove(unitId);
        continue;
      }
      // A person resuming a held chapter before the window is a manual
      // override: never fight them by pausing it again in this window.
      if (task.status == DownloadStatus.queued ||
          task.status == DownloadStatus.running) {
        _held.remove(unitId);
        _overridden.add(unitId);
      }
    }
    _overridden.removeWhere((unitId) => !byId.containsKey(unitId));
    for (final task in tasks) {
      if (task.updatedAt <= 0) continue;
      if (task.status != DownloadStatus.queued &&
          task.status != DownloadStatus.running) {
        continue;
      }
      if (_held.contains(task.unitId) || _overridden.contains(task.unitId)) {
        continue;
      }
      _held.add(task.unitId);
      unawaited(_pauseQuietly(task.unitId));
    }
    if (!state.scheduleEnabled ||
        state.scheduleActive ||
        state.heldCount != _held.length ||
        state.nextScheduleAt != next) {
      _emit(
        scheduleEnabled: true,
        scheduleActive: false,
        heldCount: _held.length,
        nextScheduleAt: next,
      );
    }
  }

  // ---------------------------------------------------------------------
  // M43 graduated automatic retries
  // ---------------------------------------------------------------------

  void _scheduleRetries(List<DownloadTask> tasks) {
    final attempts = Map<String, int>.from(state.attempts);
    final next = Map<String, int>.from(state.nextRetryAt);
    final ids = <String>{for (final task in tasks) task.unitId};
    var changed = false;
    for (final key in attempts.keys.toList()) {
      if (!ids.contains(key)) {
        attempts.remove(key);
        next.remove(key);
        changed = true;
      }
    }
    for (final key in next.keys.toList()) {
      if (!ids.contains(key)) {
        next.remove(key);
        changed = true;
      }
    }
    for (final task in tasks) {
      if (task.isFinished) {
        if (attempts.remove(task.unitId) != null) changed = true;
        if (next.remove(task.unitId) != null) changed = true;
        continue;
      }
      if (!task.isFailed) continue;
      // Rows without a timestamp predate retry tracking (and test fixtures);
      // they wait for an explicit tap instead of a phantom timer.
      if (task.updatedAt <= 0) continue;
      if (next.containsKey(task.unitId)) continue;
      final done = attempts[task.unitId] ?? 0;
      if (!_rules.retryEnabled || done >= downloadMaxRetryAttempts) continue;
      next[task.unitId] = DateTime.now()
          .add(downloadRetryDelay(done))
          .millisecondsSinceEpoch;
      attempts[task.unitId] = done + 1;
      changed = true;
    }
    if (changed ||
        attempts.length != state.attempts.length ||
        next.length != state.nextRetryAt.length) {
      _emit(attempts: attempts, nextRetryAt: next);
    }
    _armRetryTimer();
  }

  void _armRetryTimer() {
    _retryTimer?.cancel();
    _retryTimer = null;
    if (_disposed || state.nextRetryAt.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    var earliest = state.nextRetryAt.values.first;
    for (final at in state.nextRetryAt.values) {
      if (at < earliest) earliest = at;
    }
    final wait = earliest <= now
        ? const Duration(milliseconds: 200)
        : Duration(milliseconds: earliest - now);
    _retryTimer = Timer(wait, () => unawaited(_fireDueRetries()));
  }

  Future<void> _fireDueRetries() async {
    _retryTimer = null;
    if (_disposed || state.nextRetryAt.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final due = <String>[
      for (final entry in state.nextRetryAt.entries)
        if (entry.value <= now) entry.key,
    ];
    if (due.isEmpty) {
      _armRetryTimer();
      return;
    }
    final next = Map<String, int>.from(state.nextRetryAt);
    for (final unitId in due) {
      next.remove(unitId);
    }
    _emit(nextRetryAt: next);
    final repository = ref.read(repositoryProvider);
    final manager = ref.read(downloadManagerProvider);
    for (final unitId in due) {
      if (_disposed) return;
      final task = await repository.downloadFor(unitId);
      if (_disposed) return;
      if (task == null || !task.isFailed) continue;
      try {
        await manager.retry(unitId);
      } catch (_) {
        // The next failure snapshot reschedules it while attempts remain.
      }
    }
    if (!_disposed) _armRetryTimer();
  }

  // ---------------------------------------------------------------------
  // M42 auto-delete rules
  // ---------------------------------------------------------------------

  void _scheduleAutoDeleteCheck() {
    if (_disposed || !_rules.hasAutoDelete) return;
    if (_autoDeleteDebounce != null) return;
    _autoDeleteDebounce = Timer(const Duration(milliseconds: 600), () {
      _autoDeleteDebounce = null;
      unawaited(_applyAutoDelete());
    });
  }

  Future<void> _applyAutoDelete() async {
    if (_disposed || _autoDeleting || !_rules.hasAutoDelete) return;
    _autoDeleting = true;
    try {
      final repository = ref.read(repositoryProvider);
      final rules = _rules;
      final tasks = await repository.downloads();
      if (_disposed) return;
      final finished = tasks.where((task) => task.isFinished).toList();
      final remove = <String>{};
      final now = DateTime.now();
      for (final task in finished) {
        if (task.updatedAt <= 0) continue;
        if (rules.autoDeleteRead) {
          final progress = await repository.progressFor(task.unitId);
          final read = progress != null &&
              (progress.completed ||
                  (progress.total > 0 && progress.position >= progress.total));
          if (read) {
            remove.add(task.unitId);
            continue;
          }
        }
        if (rules.autoDeleteDays > 0) {
          final age = now.difference(
            DateTime.fromMillisecondsSinceEpoch(task.updatedAt),
          );
          if (age.inDays >= rules.autoDeleteDays) {
            remove.add(task.unitId);
            continue;
          }
        }
      }
      if (rules.autoDeleteCap > 0) {
        final byWork = <String, List<DownloadTask>>{};
        for (final task in finished) {
          if (remove.contains(task.unitId) || task.updatedAt <= 0) continue;
          byWork.putIfAbsent(task.mediaId, () => <DownloadTask>[]).add(task);
        }
        for (final group in byWork.values) {
          if (group.length <= rules.autoDeleteCap) continue;
          group.sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
          final excess = group.length - rules.autoDeleteCap;
          for (final task in group.take(excess)) {
            remove.add(task.unitId);
          }
        }
      }
      if (remove.isEmpty || _disposed) return;
      final manager = ref.read(downloadManagerProvider);
      for (final unitId in remove) {
        if (_disposed) return;
        try {
          await manager.cancel(unitId);
        } catch (_) {
          // A row removed elsewhere is already the goal.
        }
      }
    } finally {
      _autoDeleting = false;
    }
  }

  // ---------------------------------------------------------------------
  // M44 auto-download new chapters of shelf works
  // ---------------------------------------------------------------------

  void _scheduleAutoSeriesCheck() {
    if (_disposed || !_rules.autoSeriesEnabled) return;
    if (_autoSeriesDebounce != null || _autoSeriesRunning) return;
    _autoSeriesDebounce = Timer(const Duration(milliseconds: 800), () {
      _autoSeriesDebounce = null;
      unawaited(_runAutoSeries());
    });
  }

  Future<void> _runAutoSeries() async {
    if (_disposed || _autoSeriesRunning || !_rules.autoSeriesEnabled) return;
    _autoSeriesRunning = true;
    try {
      final network = ref.read(networkProvider).value ?? NetworkKind.unknown;
      if (network == NetworkKind.none) return;
      final settings = ref.read(settingsProvider);
      if (settings.wifiOnly && network == NetworkKind.mobile) return;
      final repository = ref.read(repositoryProvider);
      final registry = ref.read(sourceRegistryProvider);
      final manager = ref.read(downloadManagerProvider);
      final updates = await repository.libraryUpdates(limit: 100);
      if (_disposed || updates.isEmpty) return;
      final known = <String>{
        for (final task in await repository.downloads()) task.unitId,
      };
      final perWork = <String, int>{};
      var queued = 0;
      for (final update in updates) {
        if (_disposed) return;
        final media = update.media;
        if (registry.byId(media.ref.sourceId) == null) continue;
        if (known.contains(update.unit.id)) continue;
        final count = perWork[media.id] ?? 0;
        if (count >= _rules.autoSeriesCap) continue;
        try {
          await manager.enqueue(media, update.unit);
          known.add(update.unit.id);
          perWork[media.id] = count + 1;
          queued++;
        } catch (_) {
          // A chapter that cannot be queued now is retried on the next refresh.
        }
      }
      if (!_disposed && queued > 0) {
        _emit(autoQueued: state.autoQueued + queued);
      }
    } finally {
      _autoSeriesRunning = false;
    }
  }

  // ---------------------------------------------------------------------
  // M48 smart resume after connectivity loss
  // ---------------------------------------------------------------------

  void _onNetwork(NetworkKind? previous, NetworkKind? next) {
    if (_disposed || next == null) return;
    if (_rules.scheduleEnabled && previous != next) {
      unawaited(_reapplySchedule());
    }
    if (previous != NetworkKind.none || next == NetworkKind.none) return;
    if (!_rules.resumeOnReconnect) return;
    unawaited(_resumeAfterReconnect());
  }

  /// A network change can open or close a Wi-Fi-guarded schedule window, so
  /// re-apply the hold instead of waiting for the next timer tick.
  Future<void> _reapplySchedule() async {
    if (_disposed || !_rules.scheduleEnabled) return;
    try {
      final tasks = await ref.read(repositoryProvider).downloads();
      if (!_disposed) _applyScheduleHold(tasks);
    } catch (_) {
      // Keep the last hold state if the queue cannot be read right now.
    }
  }

  Future<void> _resumeAfterReconnect() async {
    final repository = ref.read(repositoryProvider);
    final manager = ref.read(downloadManagerProvider);
    final tasks = await repository.downloads();
    if (_disposed) return;
    final retryIds = <String>[];
    final next = Map<String, int>.from(state.nextRetryAt);
    final attempts = Map<String, int>.from(state.attempts);
    for (final task in tasks) {
      if (!task.isFailed) continue;
      if (!downloadErrorLooksLikeConnectivity(task.error)) continue;
      retryIds.add(task.unitId);
      next.remove(task.unitId);
      attempts.remove(task.unitId);
    }
    if (retryIds.isNotEmpty) {
      _emit(attempts: attempts, nextRetryAt: next);
      for (final unitId in retryIds) {
        if (_disposed) return;
        try {
          await manager.retry(unitId);
        } catch (_) {
          // The row may have been removed while reconnecting.
        }
      }
    }
    try {
      await manager.pump();
    } catch (_) {
      // Per-task failures are reported on the row, not as a crash.
    }
    if (_disposed) return;
    final hasQueued =
        tasks.any((task) => task.status == DownloadStatus.queued);
    if (retryIds.isNotEmpty || hasQueued) {
      _emit(resumedAfterReconnect: true);
    }
    _armRetryTimer();
  }

  // ---------------------------------------------------------------------
  // M47 local data-usage ledger
  // ---------------------------------------------------------------------

  Map<String, int> _readSeen(SharedPreferences? preferences) {
    final raw = preferences?.getString(_seenBytesKey);
    if (raw == null || raw.isEmpty) return <String, int>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, int>{};
      final result = <String, int>{};
      decoded.forEach((key, value) {
        if (key is String && value is int && value >= 0) result[key] = value;
      });
      return result;
    } catch (_) {
      return <String, int>{};
    }
  }

  void _recordUsage(List<DownloadTask> tasks) {
    final preferences = ref.read(preferencesProvider);
    final seen = _readSeen(preferences);
    final ids = <String>{for (final task in tasks) task.unitId};
    seen.removeWhere((unitId, _) => !ids.contains(unitId));
    final usage = ref.read(downloadUsageProvider.notifier);
    var changed = false;
    for (final task in tasks) {
      final known = seen[task.unitId] ?? 0;
      if (task.bytes > known) {
        final delta = task.bytes - known;
        seen[task.unitId] = task.bytes;
        final when = task.updatedAt > 0
            ? DateTime.fromMillisecondsSinceEpoch(task.updatedAt)
            : DateTime.now();
        usage.record(task.sourceId, delta, at: when);
        changed = true;
      } else if (!seen.containsKey(task.unitId)) {
        seen[task.unitId] = task.bytes;
        changed = true;
      }
    }
    if (changed && preferences != null) {
      unawaited(preferences.setString(_seenBytesKey, jsonEncode(seen)));
    }
  }
}

final downloadAutomationProvider =
    NotifierProvider<DownloadAutomationController, DownloadAutomationState>(
      DownloadAutomationController.new,
    );
