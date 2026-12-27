import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../download/download_usage.dart';
import '../labels.dart';
import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// Shows local download bytes per day and source with a month-over-month
/// comparison. Nothing here leaves the device.
Future<void> showDownloadDataUsageDialog(BuildContext context) =>
    showDialog<void>(
      context: context,
      builder: (_) => const _DownloadDataUsageDialog(),
    );

class _DownloadDataUsageDialog extends ConsumerWidget {
  const _DownloadDataUsageDialog();

  String _sourceName(WidgetRef ref, String sourceId) {
    try {
      final source = ref.watch(sourceRegistryProvider).byId(sourceId);
      final name = source?.name.trim() ?? '';
      return name.isEmpty ? sourceId : name;
    } catch (_) {
      return sourceId;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final usage = ref.watch(downloadUsageProvider);
    final summary = summarizeDownloadUsage(usage, now: DateTime.now());
    final change = summary.monthChange;

    return AlertDialog(
      key: const ValueKey('download-usage-dialog'),
      title: Text(l10n.downloadUsageTitle),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.downloadUsageBody,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 12),
              if (summary.totalBytes == 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    l10n.downloadUsageEmpty,
                    style: theme.textTheme.bodyMedium,
                  ),
                )
              else ...[
                _StatLine(
                  label: l10n.downloadUsageToday,
                  value: formatBytes(summary.todayBytes),
                ),
                _StatLine(
                  label: l10n.downloadUsageThisMonth,
                  value: formatBytes(summary.monthBytes),
                ),
                _StatLine(
                  label: l10n.downloadUsageLastMonth,
                  value: formatBytes(summary.lastMonthBytes),
                ),
                if (change == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 4),
                    child: Text(
                      l10n.downloadUsageNoComparison,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  _StatLine(
                    label: l10n.downloadUsageCompared,
                    value: '${change >= 0 ? '+' : '−'}'
                        '${(change.abs() * 100).round()}%',
                  ),
                if (summary.sources.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    l10n.downloadUsageBySource,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final source in summary.sources)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _sourceName(ref, source.sourceId),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${l10n.downloadUsageThisMonth} '
                            '${formatBytes(source.monthBytes)} · '
                            '${l10n.downloadUsageToday} '
                            '${formatBytes(source.todayBytes)}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                if (summary.recentDays.any((day) => day.bytes > 0)) ...[
                  const SizedBox(height: 12),
                  Text(
                    l10n.downloadUsageRecentDays,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final day in summary.recentDays)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              day.day,
                              textDirection: TextDirection.ltr,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          Text(
                            formatBytes(day.bytes),
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('download-usage-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.done),
        ),
      ],
    );
  }
}

class _StatLine extends StatelessWidget {
  const _StatLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
