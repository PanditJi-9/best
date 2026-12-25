import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/l10n/app_localizations.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/engine_interfaces.dart';
import '../downloads/download_service.dart';
import '../reader/widgets/cached_manga_image.dart';
import '../reader/widgets/reader_viewport.dart';
import '../sources/adapters/local_cbz_importer.dart';
import '../sources/adapters/suwayomi_source.dart';
import '../sources/models/catalog_models.dart';

/// Real Series Detail screen with cover, metadata, Add/Remove Library (SQLite),
/// Continue Reading, real chapters list, and per-chapter Offline Download.
class SeriesDetailScreen extends ConsumerStatefulWidget {
  const SeriesDetailScreen({super.key, required this.series});

  final MangaSeries series;

  @override
  ConsumerState<SeriesDetailScreen> createState() => _SeriesDetailScreenState();
}

class _SeriesDetailScreenState extends ConsumerState<SeriesDetailScreen> {
  bool _inLibrary = false;
  bool _loadingChapters = true;
  String? _error;
  List<MangaChapter> _chapters = const <MangaChapter>[];
  ReadingProgressRecord? _progress;
  Set<String> _downloadedIds = <String>{};

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loadingChapters = true;
      _error = null;
    });
    final LibraryRepository repo = ref.read(libraryRepositoryProvider);
    final bool saved = await repo.isInLibrary(widget.series.id);
    final ReadingProgressRecord? prog = await repo.getProgress(
      widget.series.id,
    );
    final List<DownloadedChapterRecord> dls = await repo.listDownloads();

    List<MangaChapter> chapters = const <MangaChapter>[];
    String? err;
    try {
      if (widget.series.localArchivePath != null) {
        chapters = <MangaChapter>[
          MangaChapter(
            id: widget.series.id,
            seriesId: widget.series.id,
            title: widget.series.title,
            language: 'local',
            localArchivePath: widget.series.localArchivePath,
          ),
        ];
      } else if (widget.series.sourceId == 'mangadex') {
        chapters = await ref
            .read(mangaDexSourceProvider)
            .chapters(widget.series.remoteId);
      } else if (widget.series.sourceId == 'suwayomi' &&
          widget.series.sourceBaseUrl != null) {
        chapters = await SuwayomiSource(
          baseUrl: widget.series.sourceBaseUrl!,
          client: ref.read(httpClientProvider),
        ).chapters(widget.series.remoteId);
      }
    } catch (e) {
      err = '$e';
    }

    if (!mounted) return;
    setState(() {
      _inLibrary = saved;
      _progress = prog;
      _downloadedIds = dls
          .where((DownloadedChapterRecord d) => d.seriesId == widget.series.id)
          .map((DownloadedChapterRecord d) => d.chapterId)
          .toSet();
      _chapters = chapters;
      _error = err;
      _loadingChapters = false;
    });
  }

  Future<void> _toggleLibrary() async {
    final LibraryRepository repo = ref.read(libraryRepositoryProvider);
    if (_inLibrary) {
      await repo.removeSeries(widget.series.id);
    } else {
      final int now = DateTime.now().millisecondsSinceEpoch;
      await repo.upsertSeries(
        LibrarySeriesRecord(
          id: widget.series.id,
          sourceId: widget.series.sourceId,
          remoteId: widget.series.remoteId,
          title: widget.series.title,
          altTitle: widget.series.altTitle,
          coverUrl: widget.series.coverUrl,
          coverLocalPath: widget.series.coverLocalPath,
          synopsis: widget.series.synopsis,
          author: widget.series.author,
          status: widget.series.status,
          addedAtMs: now,
          updatedAtMs: now,
          localArchivePath: widget.series.localArchivePath,
        ),
      );
    }
    ref.read(libraryVersionProvider.notifier).state++;
    if (!mounted) return;
    setState(() => _inLibrary = !_inLibrary);
  }

  Future<List<ChapterPage>> _resolvePages(MangaChapter chapter) async {
    final LibraryRepository repo = ref.read(libraryRepositoryProvider);
    final DownloadedChapterRecord? dl = await repo.getDownload(chapter.id);
    if (dl != null) {
      final Directory dir = Directory(dl.localDir);
      if (await dir.exists()) {
        final List<File> files =
            (await dir.list().toList())
                .whereType<File>()
                .where((File f) => f.path.endsWith('.img'))
                .toList()
              ..sort(
                (File a, File b) =>
                    p.basename(a.path).compareTo(p.basename(b.path)),
              );
        if (files.isNotEmpty) {
          return List<ChapterPage>.generate(
            files.length,
            (int i) => ChapterPage(index: i, localFilePath: files[i].path),
          );
        }
      }
    }

    if (chapter.localArchivePath != null) {
      return LocalCbzImporter.pagesFromArchive(chapter.localArchivePath!);
    }
    if (widget.series.sourceId == 'mangadex') {
      return ref.read(mangaDexSourceProvider).pages(chapter.id);
    }
    if (widget.series.sourceId == 'suwayomi' &&
        widget.series.sourceBaseUrl != null) {
      final int idx = int.tryParse(chapter.id.split(':').last) ?? 0;
      return SuwayomiSource(
        baseUrl: widget.series.sourceBaseUrl!,
        client: ref.read(httpClientProvider),
      ).pages(widget.series.remoteId, idx);
    }
    return const <ChapterPage>[];
  }

  Future<void> _openChapter(MangaChapter chapter, {int startPage = 0}) async {
    try {
      final List<ChapterPage> pages = await _resolvePages(chapter);
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => ReaderScreen(
            series: widget.series,
            chapter: chapter,
            chapterPages: pages,
            initialPage: startPage,
          ),
        ),
      );
      await _loadAll();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _downloadChapter(MangaChapter chapter) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    try {
      final List<ChapterPage> pages = await _resolvePages(chapter);
      if (pages.isEmpty) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.isArabic
                ? 'بدأ تنزيل ${chapter.title} (${pages.length} صفحة)'
                : 'Downloading ${chapter.title} (${pages.length} pages)',
          ),
        ),
      );
      await ref
          .read(chapterDownloadServiceProvider)
          .downloadChapter(
            series: widget.series,
            chapter: chapter,
            pages: pages,
          );
      if (!mounted) return;
      setState(() => _downloadedIds.add(chapter.id));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.series.title)),
      body: RefreshIndicator(
        onRefresh: _loadAll,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: 108,
                  height: 156,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: CachedMangaImage(
                      remoteUrl: widget.series.coverUrl,
                      localFilePath: widget.series.coverLocalPath,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        widget.series.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (widget.series.author != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(widget.series.author!),
                        ),
                      if (widget.series.status != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text(widget.series.status!),
                          ),
                        ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          FilledButton.icon(
                            onPressed: _toggleLibrary,
                            icon: Icon(
                              _inLibrary
                                  ? Icons.bookmark
                                  : Icons.bookmark_add_outlined,
                            ),
                            label: Text(
                              _inLibrary
                                  ? (l10n.isArabic
                                        ? 'في المكتبة'
                                        : 'In Library')
                                  : (l10n.isArabic
                                        ? 'إضافة للمكتبة'
                                        : 'Add to Library'),
                            ),
                          ),
                          if (_chapters.isNotEmpty)
                            OutlinedButton.icon(
                              onPressed: () {
                                final MangaChapter target = _progress != null
                                    ? _chapters.firstWhere(
                                        (MangaChapter c) =>
                                            c.id == _progress!.chapterId,
                                        orElse: () => _chapters.last,
                                      )
                                    : _chapters.last;
                                _openChapter(
                                  target,
                                  startPage: _progress?.pageIndex ?? 0,
                                );
                              },
                              icon: const Icon(Icons.play_arrow),
                              label: Text(
                                _progress != null
                                    ? (l10n.isArabic ? 'متابعة' : 'Continue')
                                    : (l10n.isArabic ? 'اقرأ الآن' : 'Read'),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (widget.series.synopsis != null &&
                widget.series.synopsis!.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 14),
              Text(
                widget.series.synopsis!,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
            const Divider(height: 28),
            Text(
              l10n.isArabic
                  ? 'الفصول (${_chapters.length})'
                  : 'Chapters (${_chapters.length})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (_loadingChapters)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(_error!),
                ),
              )
            else if (_chapters.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  l10n.isArabic
                      ? 'لا توجد فصول متاحة باللغتين العربية أو الإنجليزية.'
                      : 'No Arabic/English chapters found.',
                ),
              )
            else
              ..._chapters.map((MangaChapter ch) {
                final bool isDownloaded = _downloadedIds.contains(ch.id);
                return Card(
                  child: ListTile(
                    title: Text(ch.title),
                    subtitle: Text(
                      '${ch.language.toUpperCase()}${ch.groupName != null ? ' • ${ch.groupName}' : ''}',
                    ),
                    trailing: ch.localArchivePath == null
                        ? IconButton(
                            tooltip: isDownloaded
                                ? (l10n.isArabic ? 'محمّل' : 'Downloaded')
                                : (l10n.isArabic
                                      ? 'تنزيل أوفلاين'
                                      : 'Download offline'),
                            onPressed: isDownloaded
                                ? null
                                : () => _downloadChapter(ch),
                            icon: Icon(
                              isDownloaded
                                  ? Icons.download_done
                                  : Icons.download_outlined,
                            ),
                          )
                        : const Icon(Icons.folder_zip_outlined),
                    onTap: () => _openChapter(ch),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
