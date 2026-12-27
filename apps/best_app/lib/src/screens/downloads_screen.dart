import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/generated/app_localizations.dart';
import '../download/download_automation.dart';
import '../download/download_rules.dart';
import '../labels.dart';
import '../navigation.dart';
import '../network.dart';
import '../providers.dart';
import '../widgets/download_conditions.dart';
import '../widgets/download_delete_dialog.dart';
import '../widgets/download_integrity_dialog.dart';

/// Offline reading lives here, apart from the shelf.
///
/// The screen lists the transfers that have not finished (queued, running,
/// paused or failed), the recently completed chapters below them with a way to
/// open the full history, and queue-wide pause/resume plus a clear-finished
/// action in the header.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key, this.embedded = false});

  /// True when shown inside Activity (HistoryScreen)'s Downloads subtab.
  final bool embedded;

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  /// How many finished chapters the Completed section shows before "See all".
  static const int _recentCompletedLimit = 3;

  final Set<String> _busyTasks = {};

  /// True while a queue-wide action (pause/resume all, cancel all, clear
  /// finished) is running. Header actions are disabled and a small spinner
  /// replaces the pause/resume control so a second tap cannot start a second
  /// pass over the same queue.
  bool _bulkBusy = false;

  @override
  void initState() {
    super.initState();
    // Opening Downloads re-evaluates the persisted rules once the first frame
    // is up: new-chapter auto-download, auto-delete and the schedule hold.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(downloadAutomationProvider.notifier).refreshTriggers();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // A download finishing or failing while the screen is open gets one quiet
    // in-app notice. Initial rows are never announced; only transitions from
    // the previous snapshot are.
    ref.listen<AsyncValue<List<DownloadTask>>>(downloadsProvider, (
      previous,
      next,
    ) {
      final before = previous?.value;
      final after = next.value;
      if (before == null || after == null) return;
      final previousStatus = <String, DownloadStatus>{
        for (final task in before) task.unitId: task.status,
      };
      DownloadTask? completed;
      DownloadTask? failed;
      for (final task in after) {
        final was = previousStatus[task.unitId];
        if (was == null || was == task.status) continue;
        if (task.status == DownloadStatus.done) completed = task;
        if (task.status == DownloadStatus.failed) failed = task;
      }
      if (completed == null && failed == null) return;
      final finished = completed;
      final broken = failed;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _announce(finished, broken);
      });
    });
    final downloads = ref.watch(downloadsProvider);
    final current = downloads.value ?? const <DownloadTask>[];
    final active = current
        .where((task) => !task.isFinished)
        .toList(growable: false);
    final running = active
        .where((task) => task.isActive)
        .toList(growable: false);
    final paused = active
        .where((task) => task.isPaused)
        .toList(growable: false);
    final completed = current.where((task) => task.isFinished).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final recentCompleted = completed
        .take(_recentCompletedLimit)
        .toList(growable: false);
    // One card per work while downloading too: three chapters of the same
    // series must not repeat the work title three times.
    final activeGroups = <String, List<DownloadTask>>{};
    for (final task in active) {
      activeGroups.putIfAbsent(task.mediaId, () => <DownloadTask>[]).add(task);
    }
    final works = <String, Media>{
      for (final entry
          in ref.watch(allLibraryProvider).value ?? const <LibraryEntry>[])
        entry.media.id: entry.media,
    };
    final totalBytes = current.fold<int>(0, (sum, task) => sum + task.bytes);
    final completedBytes = completed.fold<int>(
      0,
      (sum, task) => sum + task.bytes,
    );
    final activeBytes = active.fold<int>(0, (sum, task) => sum + task.bytes);
    final settings = ref.watch(settingsProvider);
    final background = ref.watch(backgroundDownloadsProvider);
    final waitingForWifi =
        settings.wifiOnly &&
        ref.watch(networkProvider).value == NetworkKind.mobile;
    final automation = ref.watch(downloadAutomationProvider);
    final retryNotes = <String, String>{};
    for (final task in active) {
      if (!task.isFailed) continue;
      final attempt = automation.attempts[task.unitId] ?? 0;
      if (attempt <= 0) continue;
      if (automation.nextRetryAt.containsKey(task.unitId)) {
        retryNotes[task.unitId] =
            '${l10n.downloadRetryAuto} $attempt/$downloadMaxRetryAttempts';
      } else if (attempt >= downloadMaxRetryAttempts) {
        retryNotes[task.unitId] = l10n.downloadRetryExhausted;
      }
    }

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            20,
            widget.embedded ? 10 : 18,
            12,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: widget.embedded
                    ? Text(
                        totalBytes > 0
                            ? l10n.downloadsStorage(formatBytes(totalBytes))
                            : background.available
                            ? l10n.downloadsBackgroundNote
                            : l10n.downloadsNote,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.downloadsTitle,
                            style: BestType.pageTitle(context),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            totalBytes > 0
                                ? l10n.downloadsStorage(formatBytes(totalBytes))
                                : background.available
                                ? l10n.downloadsBackgroundNote
                                : l10n.downloadsNote,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
              ),
              if (_bulkBusy)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    key: ValueKey('downloads-bulk-progress'),
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  ),
                )
              else if (running.isNotEmpty)
                IconButton(
                  key: const ValueKey('downloads-pause-all'),
                  tooltip: l10n.downloadPauseAll,
                  onPressed: () => _runAllToggle(true, running),
                  icon: const Icon(Icons.pause_circle_outline_rounded),
                )
              else if (paused.isNotEmpty)
                IconButton(
                  key: const ValueKey('downloads-resume-all'),
                  tooltip: l10n.downloadResumeAll,
                  onPressed: () => _runAllToggle(false, paused),
                  icon: const Icon(Icons.play_circle_outline_rounded),
                ),
              IconButton(
                key: const ValueKey('downloads-conditions'),
                tooltip: l10n.downloadConditions,
                onPressed: _bulkBusy
                    ? null
                    : () => showDownloadConditionsSheet(context),
                icon: const Icon(Icons.tune_rounded),
              ),
              IconButton(
                key: const ValueKey('downloads-history'),
                tooltip: l10n.downloadsHistory,
                onPressed: _bulkBusy
                    ? null
                    : () => context.push(Routes.downloadsHistory),
                icon: const Icon(Icons.history_rounded),
              ),
            ],
          ),
        ),
        if (background.error != null)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 20, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(BestRadius.md),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.downloadsBackgroundFailed,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: downloads.when(
            loading: () => const SingleChildScrollView(
              physics: NeverScrollableScrollPhysics(),
              padding: EdgeInsets.all(BestLayout.gutter),
              child: RowListSkeleton(count: 4),
            ),
            error: (error, stack) => Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(BestLayout.gutter),
                child: EmptyState(
                  icon: Icons.error_outline,
                  title: l10n.sourceError,
                  body: l10n.sourceErrorBody,
                  action: FilledButton.icon(
                    onPressed: () => ref.invalidate(downloadsProvider),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(l10n.retry),
                  ),
                ),
              ),
            ),
            data: (tasks) {
              if (tasks.isEmpty) {
                return Center(
                  child: SingleChildScrollView(
                    child: EmptyState(
                      icon: Icons.download_for_offline_outlined,
                      eyebrow: l10n.navDownloads.toUpperCase(),
                      title: l10n.downloadsEmptyTitle,
                      body: l10n.downloadsEmptyBody,
                      action: FilledButton.icon(
                        onPressed: () => context.push(Routes.sources),
                        icon: const Icon(Icons.extension_outlined, size: 18),
                        label: Text(l10n.homeAddSources),
                      ),
                    ),
                  ),
                );
              }
              return ListView(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 28),
                children: [
                  if (totalBytes > 0)
                    _StorageBreakdownBar(
                      completedBytes: completedBytes,
                      activeBytes: activeBytes,
                      capBytes: settings.storageCapGb * 1024 * 1024 * 1024,
                      onClearCompleted: completed.isEmpty || _bulkBusy
                          ? null
                          : () => _clearCompleted(completed),
                    ),
                  if (active.isNotEmpty) ...[
                    if (automation.resumedAfterReconnect)
                      _NoticeBanner(
                        key: const ValueKey('downloads-reconnect-notice'),
                        icon: Icons.wifi_rounded,
                        text: l10n.downloadResumedNotice,
                        action: IconButton(
                          key: const ValueKey('downloads-reconnect-dismiss'),
                          tooltip: l10n.downloadNoticeDismiss,
                          onPressed: () => ref
                              .read(downloadAutomationProvider.notifier)
                              .dismissReconnectNotice(),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      ),
                    if (automation.isHoldingForSchedule)
                      _NoticeBanner(
                        key: const ValueKey('downloads-schedule-hold-banner'),
                        icon: Icons.schedule_rounded,
                        text:
                            '${l10n.downloadScheduleHolding} · '
                            '${automation.heldCount}',
                      ),
                    if (waitingForWifi && running.isNotEmpty)
                      _WifiBanner(text: l10n.wifiWaiting),
                    SectionHeader(
                      title: l10n.downloadsInProgress,
                      trailing: IconButton(
                        key: const ValueKey('downloads-cancel-all'),
                        tooltip: l10n.downloadCancelAll,
                        onPressed: _bulkBusy
                            ? null
                            : () => _confirmCancelAll(active),
                        icon: const Icon(Icons.cancel_outlined, size: 20),
                      ),
                    ),
                    for (final group in activeGroups.values)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _ActiveGroup(
                          tasks: group,
                          work: works[group.first.mediaId],
                          busyTasks: _busyTasks,
                          retryNotes: retryNotes,
                          onPause: (task) => _change(
                            task,
                            () => ref
                                .read(downloadManagerProvider)
                                .pause(task.unitId),
                          ),
                          onResume: (task) => _change(
                            task,
                            () => ref
                                .read(downloadManagerProvider)
                                .resume(task.unitId),
                          ),
                          onRetry: (task) => _change(
                            task,
                            () => ref
                                .read(downloadAutomationProvider.notifier)
                                .manualRetry(task.unitId),
                          ),
                          onCheck: (task) =>
                              showDownloadIntegrityDialog(context, task),
                          onDelete: (task) =>
                              showDownloadDeleteDialog(context, ref, task),
                        ),
                      ),
                  ],
                  if (recentCompleted.isNotEmpty) ...[
                    SectionHeader(
                      title: l10n.statusCompleted,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            key: const ValueKey('downloads-clear-completed'),
                            tooltip: l10n.downloadClearFinished,
                            onPressed: _bulkBusy
                                ? null
                                : () => _clearCompleted(completed),
                            icon: const Icon(
                              Icons.delete_sweep_outlined,
                              size: 20,
                            ),
                          ),
                          TextButton(
                            key: const ValueKey('downloads-completed-all'),
                            onPressed: () =>
                                context.push(Routes.downloadsHistory),
                            child: Text(l10n.seeAll),
                          ),
                        ],
                      ),
                    ),
                    for (final task in recentCompleted)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _DownloadTile(
                          key: ValueKey('download-completed-${task.unitId}'),
                          task: task,
                          busy: _busyTasks.contains(task.unitId),
                          onPause: () {},
                          onResume: () {},
                          onRetry: () {},
                          onCheck: () =>
                              showDownloadIntegrityDialog(context, task),
                          onDelete: () =>
                              showDownloadDeleteDialog(context, ref, task),
                          onOpen: () => context.push(
                            Routes.reader(
                              sourceId: task.sourceId,
                              url: task.mediaUrl,
                              unitUrl: task.unitUrl,
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );

    if (widget.embedded) return content;
    return SafeArea(bottom: false, child: content);
  }

  Future<void> _change(
    DownloadTask task,
    Future<void> Function() action,
  ) async {
    if (!_busyTasks.add(task.unitId)) return;
    setState(() {});
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).downloadFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _busyTasks.remove(task.unitId));
    }
  }

  /// Runs one controller call per task while one queue-wide pass is active,
  /// skipping rows already busy. Returns the tasks whose call succeeded and
  /// whether every call succeeded.
  Future<({List<DownloadTask> done, bool ok})> _runAll(
    Iterable<DownloadTask> tasks,
    Future<void> Function(String unitId) action,
  ) async {
    if (_bulkBusy) return (done: const <DownloadTask>[], ok: false);
    final pending = <DownloadTask>[];
    for (final task in tasks) {
      if (_busyTasks.add(task.unitId)) pending.add(task);
    }
    if (pending.isEmpty) return (done: const <DownloadTask>[], ok: false);
    setState(() => _bulkBusy = true);
    final done = <DownloadTask>[];
    var ok = true;
    try {
      for (final task in pending) {
        try {
          await action(task.unitId);
          done.add(task);
        } catch (_) {
          ok = false;
        }
      }
    } finally {
      _busyTasks.removeAll(pending.map((task) => task.unitId));
      if (mounted) setState(() => _bulkBusy = false);
    }
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).downloadFailed)),
      );
    }
    return (done: done, ok: ok);
  }

  /// Queue-wide pause or resume with an undo snackbar for the tasks that
  /// actually changed.
  Future<void> _runAllToggle(bool pause, List<DownloadTask> tasks) async {
    if (tasks.isEmpty || _bulkBusy) return;
    final manager = ref.read(downloadManagerProvider);
    final result = await _runAll(
      tasks,
      (unitId) => pause ? manager.pause(unitId) : manager.resume(unitId),
    );
    if (!mounted || result.done.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final undone = result.done;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          pause ? l10n.downloadPauseAllDone : l10n.downloadResumeAllDone,
        ),
        action: SnackBarAction(
          label: l10n.undo,
          onPressed: () => unawaited(_undoToggle(!pause, undone)),
        ),
      ),
    );
  }

  Future<void> _undoToggle(bool pause, List<DownloadTask> tasks) async {
    if (!mounted) return;
    final manager = ref.read(downloadManagerProvider);
    await _runAll(
      tasks,
      (unitId) => pause ? manager.pause(unitId) : manager.resume(unitId),
    );
  }

  /// In-app notice when a chapter finishes or fails while this screen is open.
  /// No system notification dependency: the SnackBar is enough for foreground
  /// feedback and can be undone or retried right here.
  void _announce(DownloadTask? completed, DownloadTask? failed) {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (completed != null) {
      final task = completed;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.downloadCompletedNotice(task.mediaTitle)),
          action: SnackBarAction(
            label: l10n.downloadOpen,
            onPressed: () {
              if (!mounted) return;
              context.push(
                Routes.reader(
                  sourceId: task.sourceId,
                  url: task.mediaUrl,
                  unitUrl: task.unitUrl,
                ),
              );
            },
          ),
        ),
      );
      return;
    }
    if (failed == null) return;
    final task = failed;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.downloadFailedNotice(task.mediaTitle)),
        action: SnackBarAction(
          label: l10n.retry,
          onPressed: () => unawaited(
            _change(
              task,
              () => ref
                  .read(downloadAutomationProvider.notifier)
                  .manualRetry(task.unitId),
            ),
          ),
        ),
      ),
    );
  }

  /// Asks once, then cancels and removes every unfinished download.
  Future<void> _confirmCancelAll(List<DownloadTask> tasks) async {
    if (tasks.isEmpty || _bulkBusy) return;
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.downloadCancelAllTitle),
        content: Text(l10n.downloadCancelAllBody(tasks.length)),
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
    if (confirmed != true || !mounted) return;
    final manager = ref.read(downloadManagerProvider);
    final result = await _runAll(tasks, manager.cancel);
    if (!result.ok || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.downloadCancelAllDone)));
  }

  /// Asks once, then cancels and removes every finished download.
  Future<void> _clearCompleted(List<DownloadTask> tasks) async {
    if (tasks.isEmpty || _bulkBusy) return;
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.downloadClearTitle),
        content: Text(l10n.downloadClearBody(tasks.length)),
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
    if (confirmed != true || !mounted) return;
    final manager = ref.read(downloadManagerProvider);
    final result = await _runAll(tasks, manager.cancel);
    if (!result.ok || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.downloadClearDone)));
  }
}

/// One work with its running downloads folded inside a single card.
///
/// The work title appears once, then each chapter is a row with its own
/// progress and controls. A queue of three chapters used to be three cards
/// that repeated the same title and cover.
class _ActiveGroup extends StatelessWidget {
  const _ActiveGroup({
    required this.tasks,
    required this.work,
    required this.busyTasks,
    required this.retryNotes,
    required this.onPause,
    required this.onResume,
    required this.onRetry,
    required this.onCheck,
    required this.onDelete,
  });

  final List<DownloadTask> tasks;
  final Media? work;
  final Set<String> busyTasks;
  final Map<String, String> retryNotes;
  final ValueChanged<DownloadTask> onPause;
  final ValueChanged<DownloadTask> onResume;
  final ValueChanged<DownloadTask> onRetry;
  final ValueChanged<DownloadTask> onCheck;
  final ValueChanged<DownloadTask> onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final bytes = tasks.fold<int>(0, (sum, task) => sum + task.bytes);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(BestRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(BestRadius.lg),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 44,
                      height: 60,
                      child: BestCover(
                        title: tasks.first.mediaTitle,
                        url: work?.coverUrl,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tasks.first.mediaTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: autoTextDirection(
                            tasks.first.mediaTitle,
                            Directionality.of(context),
                          ),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${l10n.downloadActiveCount(tasks.length)} · '
                          '${formatBytes(bytes)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            for (final task in tasks)
              _DownloadTile(
                key: ValueKey('download-${task.unitId}'),
                task: task,
                busy: busyTasks.contains(task.unitId),
                retryNote: retryNotes[task.unitId],
                embedded: true,
                onPause: () => onPause(task),
                onResume: () => onResume(task),
                onRetry: () => onRetry(task),
                onCheck: () => onCheck(task),
                onDelete: () => onDelete(task),
                onOpen: null,
              ),
          ],
        ),
      ),
    );
  }
}

class _DownloadTile extends StatelessWidget {
  const _DownloadTile({
    super.key,
    required this.task,
    required this.busy,
    required this.onPause,
    required this.onResume,
    required this.onRetry,
    required this.onDelete,
    required this.onOpen,
    required this.onCheck,
    this.retryNote,
    this.embedded = false,
  });

  final DownloadTask task;
  final bool busy;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onRetry;
  final VoidCallback onDelete;
  final VoidCallback? onOpen;
  final VoidCallback onCheck;

  /// Retry progress or exhaustion reason (M43) for a failed chapter.
  final String? retryNote;

  /// True when this tile is a row inside [_ActiveGroup], not a card of its own.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final done = task.isFinished;
    final failed = task.isFailed;

    return Material(
      color: embedded
          ? Colors.transparent
          : theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(BestRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Container(
          decoration: embedded
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(BestRadius.md),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
          padding: embedded
              ? const EdgeInsets.fromLTRB(12, 8, 4, 8)
              : const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: embedded ? 36 : 44,
                height: embedded ? 36 : 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: done
                      ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            BestColors.jade.withValues(alpha: 0.24),
                            BestColors.gold.withValues(alpha: 0.10),
                          ],
                        )
                      : null,
                  color: done ? null : theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(BestRadius.sm),
                ),
                child: done
                    ? IconButton(
                        key: ValueKey('download-check-${task.unitId}'),
                        tooltip: l10n.downloadCheck,
                        onPressed: busy ? null : onCheck,
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        constraints: BoxConstraints.tightFor(
                          width: embedded ? 36 : 44,
                          height: embedded ? 36 : 44,
                        ),
                        icon: Icon(
                          Icons.fact_check_outlined,
                          color: BestColors.jade,
                          size: embedded ? 20 : 22,
                        ),
                      )
                    : _StatusIcon(task: task),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!embedded) ...[
                      Text(
                        task.mediaTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                    ],
                    Text(
                      task.unitTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: autoTextDirection(
                        task.unitTitle,
                        Directionality.of(context),
                      ),
                      style: embedded
                          ? theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            )
                          : theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                    ),
                    SizedBox(height: embedded ? 6 : 9),
                    if (failed)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            downloadFailureLabel(l10n, task.error),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                              height: 1.4,
                            ),
                          ),
                          if (retryNote != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              retryNote!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      )
                    else ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(BestRadius.pill),
                        child: BestProgressRule(
                          value: done ? 1.0 : task.progress,
                          height: 4,
                          track: theme.colorScheme.outlineVariant.withValues(
                            alpha: 0.5,
                          ),
                          colors: done
                              ? const [BestColors.jade, BestColors.jade]
                              : null,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        _statusLabel(l10n),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: done
                              ? BestColors.jade
                              : theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 2),
              _Actions(
                task: task,
                busy: busy,
                compact: embedded,
                onPause: onPause,
                onResume: onResume,
                onRetry: onRetry,
                onDelete: onDelete,
                onCheck: onCheck,
                onOpen: onOpen,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Status plus the per-chapter detail the task model actually carries: pages
  /// written of the known total and the bytes saved so far. Speed and ETA are
  /// not tracked by the manager, so they are never guessed here.
  String _statusLabel(AppLocalizations l10n) {
    final pages = task.total > 0
        ? l10n.downloadProgress(task.completed, task.total)
        : null;
    final label = switch (task.status) {
      DownloadStatus.queued =>
        pages == null ? l10n.downloadQueued : '${l10n.downloadQueued} · $pages',
      DownloadStatus.running =>
        pages ?? l10n.downloadProgress(task.completed, task.total),
      DownloadStatus.paused =>
        pages == null ? l10n.downloadPaused : '${l10n.downloadPaused} · $pages',
      DownloadStatus.done =>
        pages == null ? l10n.downloadDone : '${l10n.downloadDone} · $pages',
      DownloadStatus.failed => l10n.downloadFailed,
    };
    if (task.bytes <= 0) return label;
    return '$label · ${formatBytes(task.bytes)}';
  }
}

class _StatusIcon extends StatelessWidget {
  const _StatusIcon({required this.task});

  final DownloadTask task;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return switch (task.status) {
      DownloadStatus.done => const Icon(
        Icons.download_done_rounded,
        color: BestColors.jade,
        size: 22,
      ),
      DownloadStatus.failed => Icon(
        Icons.error_outline,
        color: theme.colorScheme.error,
        size: 22,
      ),
      DownloadStatus.paused => Icon(
        Icons.pause_rounded,
        color: theme.colorScheme.onSurfaceVariant,
        size: 22,
      ),
      DownloadStatus.queued => Icon(
        Icons.schedule_rounded,
        color: theme.colorScheme.onSurfaceVariant,
        size: 21,
      ),
      DownloadStatus.running => SizedBox(
        width: 21,
        height: 21,
        child: CircularProgressIndicator(
          value: task.progress,
          strokeWidth: 2.4,
        ),
      ),
    };
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.task,
    required this.busy,
    required this.onPause,
    required this.onResume,
    required this.onRetry,
    required this.onDelete,
    required this.onCheck,
    required this.onOpen,
    this.compact = false,
  });

  final DownloadTask task;
  final bool busy;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onRetry;
  final VoidCallback onDelete;
  final VoidCallback onCheck;
  final VoidCallback? onOpen;

  /// Horizontal, tighter controls for a row inside [_ActiveGroup].
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    final IconButton primary;
    if (task.isFinished) {
      primary = IconButton(
        tooltip: l10n.downloadOpen,
        onPressed: busy ? null : onOpen,
        icon: const Icon(Icons.menu_book_outlined, size: 20),
      );
    } else if (task.isFailed) {
      primary = IconButton(
        tooltip: l10n.downloadRetry,
        onPressed: busy ? null : onRetry,
        icon: const Icon(Icons.refresh_rounded, size: 20),
      );
    } else if (task.isPaused) {
      primary = IconButton(
        tooltip: l10n.downloadResume,
        onPressed: busy ? null : onResume,
        icon: const Icon(Icons.play_arrow_rounded, size: 22),
      );
    } else {
      primary = IconButton(
        tooltip: l10n.downloadPause,
        onPressed: busy ? null : onPause,
        icon: const Icon(Icons.pause_rounded, size: 20),
      );
    }

    final menu = PopupMenuButton<_DownloadAction>(
      enabled: !busy,
      tooltip: l10n.more,
      iconSize: compact ? 20 : 24,
      padding: compact ? EdgeInsets.zero : const EdgeInsets.all(8),
      onSelected: (action) {
        switch (action) {
          case _DownloadAction.delete:
            onDelete();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: _DownloadAction.delete,
          child: Text(l10n.downloadDelete),
        ),
      ],
    );

    if (!compact) {
      return Column(mainAxisSize: MainAxisSize.min, children: [primary, menu]);
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: primary.tooltip,
          onPressed: primary.onPressed,
          icon: primary.icon,
          iconSize: 20,
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 38, height: 38),
        ),
        menu,
      ],
    );
  }
}

enum _DownloadAction { delete }

class _StorageBreakdownBar extends StatelessWidget {
  const _StorageBreakdownBar({
    required this.completedBytes,
    required this.activeBytes,
    required this.capBytes,
    this.onClearCompleted,
  });

  final int completedBytes;
  final int activeBytes;
  final int capBytes;
  final VoidCallback? onClearCompleted;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final totalBytes = completedBytes + activeBytes;
    final denominator = capBytes > totalBytes ? capBytes : totalBytes;
    if (denominator <= 0) return const SizedBox.shrink();
    final completedFlex = ((completedBytes / denominator) * 1000).round().clamp(
      0,
      1000,
    );
    final activeFlex = ((activeBytes / denominator) * 1000).round().clamp(
      0,
      1000 - completedFlex,
    );
    final freeFlex = (1000 - completedFlex - activeFlex).clamp(0, 1000);
    final rtl = Directionality.of(context) == TextDirection.rtl;

    return Container(
      key: const ValueKey('downloads-storage-bar'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BestRadius.md),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.storage_rounded,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  capBytes > 0
                      ? '${formatBytes(totalBytes)} / ${formatBytes(capBytes)}'
                      : l10n.downloadsStorage(formatBytes(totalBytes)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: BestType.tabularFigures,
                  ),
                ),
              ),
              if (onClearCompleted != null)
                TextButton.icon(
                  onPressed: onClearCompleted,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.cleaning_services_outlined, size: 14),
                  label: Text(
                    rtl ? 'مسح المكتمل' : l10n.downloadClearFinished,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(BestRadius.pill),
            child: SizedBox(
              height: 8,
              child: Row(
                children: [
                  if (completedFlex > 0)
                    Expanded(
                      flex: completedFlex,
                      child: const ColoredBox(color: BestColors.jade),
                    ),
                  if (activeFlex > 0)
                    Expanded(
                      flex: activeFlex,
                      child: ColoredBox(color: theme.colorScheme.primary),
                    ),
                  if (freeFlex > 0)
                    Expanded(
                      flex: freeFlex,
                      child: ColoredBox(
                        color: theme.colorScheme.outlineVariant.withValues(
                          alpha: 0.45,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _LegendDot(
                color: BestColors.jade,
                label:
                    '${l10n.statusCompleted} · ${formatBytes(completedBytes)}',
              ),
              if (activeBytes > 0)
                _LegendDot(
                  color: theme.colorScheme.primary,
                  label:
                      '${l10n.downloadsInProgress} · ${formatBytes(activeBytes)}',
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontFeatures: BestType.tabularFigures,
          ),
        ),
      ],
    );
  }
}

class _WifiBanner extends StatelessWidget {
  const _WifiBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(BestRadius.md),
        color: BestColors.jade.withValues(alpha: 0.12),
        border: Border.all(color: BestColors.jade.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.wifi_off_rounded, size: 16, color: BestColors.jade),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact notice banner with an optional trailing action (reconnect and
/// schedule holds). Uses the same tone as the Wi-Fi waiting banner.
class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({
    super.key,
    required this.icon,
    required this.text,
    this.action,
  });

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: EdgeInsets.fromLTRB(12, 10, action == null ? 12 : 4, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(BestRadius.md),
        color: BestColors.jade.withValues(alpha: 0.12),
        border: Border.all(color: BestColors.jade.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: BestColors.jade),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}
