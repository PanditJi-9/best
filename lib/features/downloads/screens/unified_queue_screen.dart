import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../controllers/queue_controller.dart';
import '../models/queue_models.dart';

/// Unified Queue Tab grouping Downloads, Translation/OCR, and Optional Night-Read jobs.
class UnifiedQueueScreen extends ConsumerWidget {
  const UnifiedQueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final List<UnifiedQueueItem> items = ref.watch(unifiedQueueProvider);
    final QueueController ctrl = ref.read(unifiedQueueProvider.notifier);
    final bool wifiOnly = ref.watch(wifiOnlyDownloadsProvider);

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.isArabic ? 'التنزيل عبر Wi-Fi فقط' : 'Wi-Fi only',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              Switch(
                value: wifiOnly,
                onChanged: (bool value) =>
                    ref.read(wifiOnlyDownloadsProvider.notifier).state = value,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(Icons.downloading_outlined, size: 52),
                        const SizedBox(height: 12),
                        Text(
                          l10n.queueEmptyTitle,
                          style: Theme.of(context).textTheme.titleLarge,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.queueEmptyBody,
                          style: Theme.of(context).textTheme.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  separatorBuilder: (BuildContext _, int _) =>
                      const SizedBox(height: 10),
                  itemBuilder: (BuildContext context, int index) {
                    final UnifiedQueueItem item = items[index];
                    final bool isPaused = item.status == QueueJobStatus.paused;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Icon(_iconForKind(item.kind), size: 18),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${item.seriesTitle} — ${item.chapterTitle}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ),
                                IconButton(
                                  tooltip: l10n.isArabic
                                      ? 'أولوية قصوى'
                                      : 'Prioritize next',
                                  onPressed: () => ctrl.prioritizeNext(item.id),
                                  icon: const Icon(Icons.vertical_align_top),
                                ),
                                IconButton(
                                  tooltip: isPaused
                                      ? (l10n.isArabic ? 'استئناف' : 'Resume')
                                      : (l10n.isArabic
                                            ? 'إيقاف مؤقت'
                                            : 'Pause'),
                                  onPressed: () => isPaused
                                      ? ctrl.resume(item.id)
                                      : ctrl.pause(item.id),
                                  icon: Icon(
                                    isPaused ? Icons.play_arrow : Icons.pause,
                                  ),
                                ),
                                IconButton(
                                  tooltip: l10n.isArabic ? 'إلغاء' : 'Cancel',
                                  onPressed: () => ctrl.cancel(item.id),
                                  icon: const Icon(Icons.close),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            LinearProgressIndicator(value: item.progress),
                            const SizedBox(height: 6),
                            Text(
                              item.pauseReason ??
                                  '${item.completedUnits} / ${item.totalUnits}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  IconData _iconForKind(QueueJobKind kind) {
    return switch (kind) {
      QueueJobKind.download => Icons.download_outlined,
      QueueJobKind.translation => Icons.translate_outlined,
      QueueJobKind.nightRead => Icons.dark_mode_outlined,
    };
  }
}
