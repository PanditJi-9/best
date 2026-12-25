import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/engine_interfaces.dart';
import '../reader/widgets/cached_manga_image.dart';
import '../series/series_detail_screen.dart';
import '../sources/models/catalog_models.dart';

/// Restored real Reading History screen reading directly from SQLite `reading_history`.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    ref.watch(historyVersionProvider);
    final LibraryRepository repo = ref.read(libraryRepositoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.isArabic ? 'سجل القراءة' : 'Reading History'),
        actions: <Widget>[
          IconButton(
            tooltip: l10n.isArabic ? 'مسح السجل' : 'Clear history',
            onPressed: () async {
              await repo.clearHistory();
              ref.read(historyVersionProvider.notifier).state++;
            },
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: FutureBuilder<List<HistoryEntryRecord>>(
        future: repo.listHistory(),
        builder:
            (
              BuildContext context,
              AsyncSnapshot<List<HistoryEntryRecord>> snap,
            ) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final List<HistoryEntryRecord> items = snap.data!;
              if (items.isEmpty) {
                return Center(
                  child: Text(
                    l10n.isArabic
                        ? 'سجل القراءة فارغ حاليًا.'
                        : 'No reading history yet.',
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: items.length,
                separatorBuilder: (BuildContext _, int _) =>
                    const SizedBox(height: 8),
                itemBuilder: (BuildContext context, int i) {
                  final HistoryEntryRecord h = items[i];
                  return Card(
                    child: ListTile(
                      leading: SizedBox(
                        width: 46,
                        height: 64,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: CachedMangaImage(
                            remoteUrl: h.coverUrl,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      title: Text(h.seriesTitle),
                      subtitle: Text(
                        '${h.chapterTitle} • ${h.pageIndex + 1}/${h.pageCount}',
                      ),
                      onTap: () {
                        Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (BuildContext _) => SeriesDetailScreen(
                              series: MangaSeries(
                                id: h.seriesId,
                                sourceId: h.sourceId,
                                remoteId: h.remoteSeriesId,
                                title: h.seriesTitle,
                                coverUrl: h.coverUrl,
                                localArchivePath: h.localArchivePath,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              );
            },
      ),
    );
  }
}
