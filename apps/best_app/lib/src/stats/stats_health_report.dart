import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../providers.dart';

/// One tested source row in the health report.
class SourceHealthSummary {
  const SourceHealthSummary({required this.sourceId, required this.health});

  final String sourceId;
  final SourceHealth health;
}

/// The health evidence the app already stores: last source outcomes, stored
/// latency and downloads that ended in failure.
class HealthReport {
  const HealthReport({
    this.entries = const <SourceHealthSummary>[],
    this.failedDownloads = const <DownloadTask>[],
    this.averageLatencyMs = 0,
    this.failedSources = 0,
    this.okSources = 0,
  });

  final List<SourceHealthSummary> entries;
  final List<DownloadTask> failedDownloads;
  final int averageLatencyMs;
  final int failedSources;
  final int okSources;

  bool get hasIssues => failedSources > 0 || failedDownloads.isNotEmpty;

  bool get hasData =>
      entries.isNotEmpty || failedDownloads.isNotEmpty || okSources > 0;
}

HealthReport buildHealthReport({
  required Map<String, SourceHealth> health,
  required List<DownloadTask> downloads,
}) {
  final entries = <SourceHealthSummary>[];
  var latencySum = 0;
  var latencyCount = 0;
  var ok = 0;
  var failed = 0;
  final sorted = health.entries.toList()
    ..sort((a, b) {
      final aRank = a.value.failed ? 0 : 1;
      final bRank = b.value.failed ? 0 : 1;
      if (aRank != bRank) return aRank.compareTo(bRank);
      return b.value.lastFailureAt.compareTo(a.value.lastFailureAt);
    });
  for (final item in sorted) {
    final value = item.value;
    if (!value.tested) continue;
    entries.add(SourceHealthSummary(sourceId: item.key, health: value));
    if (value.failed) {
      failed++;
    } else {
      ok++;
      if (value.lastLatencyMs > 0) {
        latencySum += value.lastLatencyMs;
        latencyCount++;
      }
    }
  }
  final failedDownloads = [
    for (final task in downloads)
      if (task.status == DownloadStatus.failed) task,
  ];
  return HealthReport(
    entries: List<SourceHealthSummary>.unmodifiable(entries),
    failedDownloads: List<DownloadTask>.unmodifiable(failedDownloads),
    averageLatencyMs: latencyCount == 0
        ? 0
        : (latencySum / latencyCount).round(),
    failedSources: failed,
    okSources: ok,
  );
}

final FutureProvider<HealthReport> statsHealthReportProvider =
    FutureProvider<HealthReport>((ref) async {
      final health = ref.watch(sourceHealthProvider);
      final downloads = await ref.watch(downloadsProvider.future);
      return buildHealthReport(health: health, downloads: downloads);
    });

/// Source display name with the raw id as an honest fallback.
String statsSourceName(WidgetRef ref, String sourceId) {
  final source = ref.watch(sourceRegistryProvider).byId(sourceId);
  final name = source?.name.trim() ?? '';
  return name.isEmpty ? sourceId : name;
}

/// M100: last source errors, failed downloads and average response time, with
/// quick recheck and retry actions. Shared by the Stats and News screens.
class AppHealthReportCard extends ConsumerStatefulWidget {
  const AppHealthReportCard({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<AppHealthReportCard> createState() =>
      _AppHealthReportCardState();
}

class _AppHealthReportCardState extends ConsumerState<AppHealthReportCard> {
  bool _checking = false;
  bool _retryingDownloads = false;

  Future<void> _recheck(List<String> sourceIds) async {
    if (_checking) return;
    setState(() => _checking = true);
    final registry = ref.read(sourceRegistryProvider);
    try {
      await Future.wait([
        for (final id in sourceIds)
          () async {
            final source = registry.byId(id);
            if (source == null) return;
            final stopwatch = Stopwatch()..start();
            try {
              await source.popular().timeout(const Duration(seconds: 15));
              stopwatch.stop();
              ref
                  .read(sourceHealthProvider.notifier)
                  .recordSuccess(source.id, stopwatch.elapsed);
            } on TimeoutException {
              stopwatch.stop();
              ref
                  .read(sourceHealthProvider.notifier)
                  .recordFailure(
                    source.id,
                    TimeoutException('No answer in 15s'),
                  );
            } catch (error) {
              stopwatch.stop();
              ref
                  .read(sourceHealthProvider.notifier)
                  .recordFailure(source.id, error);
            }
          }(),
      ]);
    } finally {
      if (mounted) setState(() => _checking = false);
      ref.invalidate(statsHealthReportProvider);
    }
  }

  Future<void> _retryDownloads(List<DownloadTask> tasks) async {
    if (_retryingDownloads || tasks.isEmpty) return;
    setState(() => _retryingDownloads = true);
    try {
      final manager = ref.read(downloadManagerProvider);
      for (final task in tasks) {
        await manager.retry(task.unitId);
      }
    } finally {
      if (mounted) setState(() => _retryingDownloads = false);
      ref.invalidate(downloadsProvider);
      ref.invalidate(statsHealthReportProvider);
    }
  }

  Future<void> _refreshShelf() async {
    await ref.read(libraryAutoRefreshProvider.notifier).refreshNow();
    if (!mounted) return;
    ref.invalidate(statsHealthReportProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final reportAsync = ref.watch(statsHealthReportProvider);

    return Container(
      key: const ValueKey('stats-health-card'),
      padding: const EdgeInsets.all(BestSpace.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: reportAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (error, _) => Text(
          '$error',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
        data: (report) => _body(context, l10n, theme, report),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    HealthReport report,
  ) {
    final failedIds = [
      for (final entry in report.entries)
        if (entry.health.failed) entry.sourceId,
    ];
    final allTestedIds = [for (final entry in report.entries) entry.sourceId];
    final recheckIds = failedIds.isNotEmpty ? failedIds : allTestedIds;
    final statusColor = report.hasIssues
        ? theme.colorScheme.error
        : report.hasData
        ? BestColors.jade
        : theme.colorScheme.outline;
    final sourceRows = widget.compact
        ? report.entries.take(3).toList(growable: false)
        : report.entries;
    final registry = sourceRows.isEmpty
        ? null
        : ref.watch(sourceRegistryProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              report.hasIssues
                  ? Icons.monitor_heart_outlined
                  : Icons.health_and_safety_outlined,
              size: 20,
              color: statusColor,
            ),
            const SizedBox(width: BestSpace.sm),
            Expanded(
              child: Text(
                l10n.statsHealthTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: BestSpace.xs),
            TextButton.icon(
              key: const ValueKey('stats-health-recheck'),
              onPressed: _checking ? null : () => _recheck(recheckIds),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: BestSpace.sm),
              ),
              icon: _checking
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 18),
              label: Text(
                _checking ? l10n.statsHealthChecking : l10n.statsHealthRecheck,
              ),
            ),
          ],
        ),
        const SizedBox(height: BestSpace.xs),
        Text(
          !report.hasData
              ? l10n.statsHealthNeverTested
              : report.hasIssues
              ? l10n.statsHealthIssues
              : l10n.statsHealthHealthy,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.45,
          ),
        ),
        const SizedBox(height: BestSpace.md),
        Row(
          children: [
            Expanded(
              child: _HealthMetric(
                label: l10n.statsHealthAverageLatency,
                value: report.averageLatencyMs > 0
                    ? '${report.averageLatencyMs} ${l10n.statsHealthMs}'
                    : '—',
              ),
            ),
            Expanded(
              child: _HealthMetric(
                label: l10n.statsHealthSourceErrors,
                value:
                    '${report.failedSources} ${l10n.statsHealthFailedCount} · '
                    '${report.okSources} ${l10n.statsHealthOkCount}',
              ),
            ),
            Expanded(
              child: _HealthMetric(
                label: l10n.statsHealthDownloadFailures,
                value: '${report.failedDownloads.length}',
              ),
            ),
          ],
        ),
        if (sourceRows.isNotEmpty) ...[
          const SizedBox(height: BestSpace.md),
          for (final entry in sourceRows)
            _HealthSourceRow(
              sourceName: _sourceName(registry, entry.sourceId),
              health: entry.health,
              checking: _checking,
              onRetry: () => _recheck([entry.sourceId]),
            ),
        ],
        if (report.failedDownloads.isNotEmpty) ...[
          const SizedBox(height: BestSpace.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.statsHealthDownloadFailures,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('stats-health-retry-downloads'),
                onPressed: _retryingDownloads
                    ? null
                    : () => _retryDownloads(report.failedDownloads),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                child: Text(
                  _retryingDownloads
                      ? l10n.statsHealthChecking
                      : l10n.statsHealthRetryAll,
                ),
              ),
            ],
          ),
          for (final task in report.failedDownloads.take(
            widget.compact ? 3 : 20,
          ))
            _FailedDownloadRow(
              task: task,
              retrying: _retryingDownloads,
              onRetry: () => _retryDownloads([task]),
            ),
        ],
        if (!widget.compact) ...[
          const SizedBox(height: BestSpace.md),
          Wrap(
            spacing: BestSpace.sm,
            runSpacing: BestSpace.sm,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('stats-health-refresh-shelf'),
                onPressed: _refreshShelf,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.sync_rounded, size: 18),
                label: Text(l10n.statsHealthRefreshShelf),
              ),
              OutlinedButton.icon(
                onPressed: _checking
                    ? null
                    : () => _recheck(
                        report.entries
                            .map((entry) => entry.sourceId)
                            .toList(growable: false),
                      ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.network_check_rounded, size: 18),
                label: Text(l10n.statsHealthRecheck),
              ),
            ],
          ),
          const SizedBox(height: BestSpace.sm),
          Text(
            l10n.statsHealthDownloadNote,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _HealthMetric extends StatelessWidget {
  const _HealthMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontFamily: BestFontFamily.mono,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 10.5,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _HealthSourceRow extends StatelessWidget {
  const _HealthSourceRow({
    required this.sourceName,
    required this.health,
    required this.checking,
    required this.onRetry,
  });

  final String sourceName;
  final SourceHealth health;
  final bool checking;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final name = sourceName;
    final status = health.failed
        ? l10n.sourceHealthFailed(shortDateTime(health.lastFailureAt))
        : health.slow
        ? l10n.sourceHealthSlow('${health.lastLatencyMs} ${l10n.statsHealthMs}')
        : l10n.sourceHealthOk(shortDateTime(health.lastSuccessAt));
    final error = health.lastError;
    return Padding(
      padding: const EdgeInsets.only(bottom: BestSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: health.failed
                      ? theme.colorScheme.error
                      : health.slow
                      ? BestColors.gold
                      : BestColors.jade,
                ),
              ),
              const SizedBox(width: BestSpace.sm),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (health.lastLatencyMs > 0)
                Padding(
                  padding: const EdgeInsets.only(left: BestSpace.sm),
                  child: Text(
                    '${health.lastLatencyMs} ${l10n.statsHealthMs}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFamily: BestFontFamily.mono,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (health.failed)
                TextButton(
                  onPressed: checking ? null : onRetry,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: BestSpace.sm,
                    ),
                  ),
                  child: Text(l10n.statsHealthRetry),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 16),
            child: Text(
              status,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: health.failed
                    ? theme.colorScheme.error
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (health.failed && error != null && error.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 16,
                top: 2,
                end: BestSpace.xs,
              ),
              child: Text(
                '${l10n.statsHealthLastError}: $error',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _sourceName(SourceRegistry? registry, String sourceId) {
  final name = registry?.byId(sourceId)?.name.trim() ?? '';
  return name.isEmpty ? sourceId : name;
}

class _FailedDownloadRow extends StatelessWidget {
  const _FailedDownloadRow({
    required this.task,
    required this.retrying,
    required this.onRetry,
  });

  final DownloadTask task;
  final bool retrying;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final title = task.unitTitle.isEmpty ? task.mediaTitle : task.unitTitle;
    return Padding(
      padding: const EdgeInsets.only(bottom: BestSpace.sm),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: theme.colorScheme.error,
          ),
          const SizedBox(width: BestSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (task.error != null && task.error!.trim().isNotEmpty)
                  Text(
                    task.error!.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          TextButton(
            onPressed: retrying ? null : onRetry,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: BestSpace.sm),
            ),
            child: Text(l10n.statsHealthRetry),
          ),
        ],
      ),
    );
  }
}
