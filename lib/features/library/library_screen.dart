import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/engine_interfaces.dart';
import '../../modules/insights/insights_screen.dart';
import '../history/history_screen.dart';
import '../reader/widgets/cached_manga_image.dart';
import '../series/series_detail_screen.dart';
import '../sources/adapters/local_cbz_importer.dart';
import '../sources/models/catalog_models.dart';
import '../sources/screens/browse_screen.dart';

/// Real SQLite-backed Library screen (zero fake/hardcoded items).
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    ref.watch(libraryVersionProvider);
    final LibraryRepository repo = ref.read(libraryRepositoryProvider);

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('library_search_field'),
                  onChanged: (String value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    hintText: l10n.isArabic
                        ? 'بحث في المكتبة...'
                        : 'Search library...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.outlined(
                tooltip: l10n.isArabic ? 'سجل القراءة' : 'History',
                onPressed: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) => const HistoryScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.history),
              ),
              const SizedBox(width: 6),
              IconButton.outlined(
                tooltip: l10n.isArabic ? 'الإحصاءات' : 'Insights',
                onPressed: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) => const InsightsScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.insights_outlined),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<LibrarySeriesRecord>>(
            future: repo.listLibrary(),
            builder:
                (
                  BuildContext context,
                  AsyncSnapshot<List<LibrarySeriesRecord>> snap,
                ) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final String q = _query.trim().toLowerCase();
                  final List<LibrarySeriesRecord> items = snap.data!
                      .where(
                        (LibrarySeriesRecord s) =>
                            q.isEmpty ||
                            s.title.toLowerCase().contains(q) ||
                            (s.altTitle?.toLowerCase().contains(q) ?? false),
                      )
                      .toList(growable: false);

                  if (items.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(
                              Icons.collections_bookmark_outlined,
                              size: 52,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              l10n.isArabic
                                  ? 'مكتبتك فارغة حاليًا'
                                  : 'Your library is empty',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              l10n.isArabic
                                  ? 'تصفّح MangaDex أو استورد ملف CBZ/ZIP محليًا.'
                                  : 'Browse MangaDex or import a local CBZ/ZIP archive.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: <Widget>[
                                FilledButton.icon(
                                  onPressed: () {
                                    Navigator.of(context).push<void>(
                                      MaterialPageRoute<void>(
                                        builder: (BuildContext _) => Scaffold(
                                          appBar: AppBar(
                                            title: Text(
                                              l10n.isArabic
                                                  ? 'تصفّح'
                                                  : 'Browse',
                                            ),
                                          ),
                                          body: const BrowseScreen(),
                                        ),
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.explore),
                                  label: Text(
                                    l10n.isArabic
                                        ? 'تصفّح MangaDex'
                                        : 'Browse MangaDex',
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    final MangaSeries? imported =
                                        await LocalCbzImporter.pickAndImportCbz(
                                          repo,
                                        );
                                    if (imported != null && context.mounted) {
                                      ref
                                          .read(libraryVersionProvider.notifier)
                                          .state++;
                                    }
                                  },
                                  icon: const Icon(Icons.folder_zip_outlined),
                                  label: Text(
                                    l10n.isArabic
                                        ? 'استيراد CBZ/ZIP'
                                        : 'Import CBZ/ZIP',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 160,
                          childAspectRatio: 0.64,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 12,
                        ),
                    itemCount: items.length,
                    itemBuilder: (BuildContext context, int i) {
                      final LibrarySeriesRecord rec = items[i];
                      final MangaSeries series = MangaSeries(
                        id: rec.id,
                        sourceId: rec.sourceId,
                        remoteId: rec.remoteId,
                        title: rec.title,
                        altTitle: rec.altTitle,
                        coverUrl: rec.coverUrl,
                        coverLocalPath: rec.coverLocalPath,
                        synopsis: rec.synopsis,
                        author: rec.author,
                        status: rec.status,
                        localArchivePath: rec.localArchivePath,
                      );
                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (BuildContext _) =>
                                  SeriesDetailScreen(series: series),
                            ),
                          );
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: CachedMangaImage(
                                  remoteUrl: rec.coverUrl,
                                  localFilePath: rec.coverLocalPath,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              rec.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
          ),
        ),
      ],
    );
  }
}
