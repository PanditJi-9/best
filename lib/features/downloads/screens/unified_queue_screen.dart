import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/services/engine_interfaces.dart';
import '../../reader/widgets/reader_viewport.dart';
import '../../sources/models/catalog_models.dart';
import '../controllers/queue_controller.dart';
import '../models/queue_models.dart';

/// Unified Downloads & Offline Chapters screen backed by real SQLite `downloaded_chapters`
/// and live in-flight queue progress.
class UnifiedQueueScreen extends ConsumerWidget {
  const UnifiedQueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final List<UnifiedQueueItem> activeItems = ref.watch(unifiedQueueProvider);
    final QueueController ctrl = ref.read(unifiedQueueProvider.notifier);
    ref.watch(downloadsVersionProvider);
    final LibraryRepository repo = ref.read(libraryRepositoryProvider);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        if (activeItems.isNotEmpty) ...<Widget>[
          Text(
            l10n.isArabic ? 'التنزيلات الجارية' : 'Active Downloads',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          ...activeItems.map((UnifiedQueueItem item) {
            final bool isPaused = item.status == QueueJobStatus.paused;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${item.seriesTitle} — ${item.chapterTitle}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        IconButton(
                          onPressed: () => isPaused
                              ? ctrl.resume(item.id)
                              : ctrl.pause(item.id),
                          icon: Icon(isPaused ? Icons.play_arrow : Icons.pause),
                        ),
                        IconButton(
                          onPressed: () => ctrl.cancel(item.id),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: item.progress),
                    const SizedBox(height: 4),
                    Text('${item.completedUnits} / ${item.totalUnits}'),
                  ],
                ),
              ),
            );
          }),
          const Divider(height: 24),
        ],
        Text(
          l10n.isArabic ? 'الفصول المحفوظة أوفلاين' : 'Downloaded Chapters',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<DownloadedChapterRecord>>(
          future: repo.listDownloads(),
          builder:
              (
                BuildContext context,
                AsyncSnapshot<List<DownloadedChapterRecord>> snap,
              ) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final List<DownloadedChapterRecord> dls = snap.data!;
                if (dls.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Column(
                        children: <Widget>[
                          const Icon(
                            Icons.download_for_offline_outlined,
                            size: 48,
                          ),
                          const SizedBox(height: 10),
                          Text(l10n.queueEmptyTitle),
                          const SizedBox(height: 4),
                          Text(
                            l10n.isArabic
                                ? 'افتح أي سلسلة واضغط أيقونة التنزيل بجانب الفصل.'
                                : 'Open any series and tap Download beside a chapter.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return Column(
                  children: dls
                      .map((DownloadedChapterRecord d) {
                        final String mb = (d.byteSize / (1024 * 1024))
                            .toStringAsFixed(1);
                        return Card(
                          child: ListTile(
                            leading: const Icon(Icons.offline_pin_outlined),
                            title: Text('${d.seriesTitle} — ${d.chapterTitle}'),
                            subtitle: Text('${d.pageCount} pages • $mb MB'),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                final Directory dir = Directory(d.localDir);
                                if (await dir.exists()) {
                                  await dir.delete(recursive: true);
                                }
                                await repo.deleteDownload(d.chapterId);
                                ref
                                    .read(downloadsVersionProvider.notifier)
                                    .state++;
                              },
                            ),
                            onTap: () async {
                              final Directory dir = Directory(d.localDir);
                              if (!await dir.exists()) return;
                              final List<File> files =
                                  (await dir.list().toList())
                                      .whereType<File>()
                                      .where(
                                        (File f) => f.path.endsWith('.img'),
                                      )
                                      .toList()
                                    ..sort(
                                      (File a, File b) =>
                                          a.path.compareTo(b.path),
                                    );
                              final List<ChapterPage> pages =
                                  List<ChapterPage>.generate(
                                    files.length,
                                    (int i) => ChapterPage(
                                      index: i,
                                      localFilePath: files[i].path,
                                    ),
                                  );
                              if (!context.mounted) return;
                              await Navigator.of(context).push<void>(
                                MaterialPageRoute<void>(
                                  builder: (BuildContext _) => ReaderScreen(
                                    series: MangaSeries(
                                      id: d.seriesId,
                                      sourceId: 'offline',
                                      remoteId: d.seriesId,
                                      title: d.seriesTitle,
                                    ),
                                    chapter: MangaChapter(
                                      id: d.chapterId,
                                      seriesId: d.seriesId,
                                      title: d.chapterTitle,
                                      localDir: d.localDir,
                                    ),
                                    chapterPages: pages,
                                  ),
                                ),
                              );
                            },
                          ),
                        );
                      })
                      .toList(growable: false),
                );
              },
        ),
      ],
    );
  }
}
