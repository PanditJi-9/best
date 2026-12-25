import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/providers/app_providers.dart';
import '../../core/services/engine_interfaces.dart';
import '../sources/models/catalog_models.dart';
import 'controllers/queue_controller.dart';
import 'models/queue_models.dart';

/// Real chapter downloader writing page images to `<appDocs>/downloads/<seriesId>/<chapterId>/`.
class ChapterDownloadService {
  ChapterDownloadService(this._ref);
  final Ref _ref;

  String _safeDirName(String raw) =>
      raw.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

  Future<void> downloadChapter({
    required MangaSeries series,
    required MangaChapter chapter,
    required List<ChapterPage> pages,
  }) async {
    if (pages.isEmpty) return;
    final QueueController queue = _ref.read(unifiedQueueProvider.notifier);
    final ImageCacheEngine cache = _ref.read(pageImageCacheProvider);
    final LibraryRepository repo = _ref.read(libraryRepositoryProvider);
    final String jobId = chapter.id;

    queue.enqueue(
      UnifiedQueueItem(
        id: jobId,
        seriesTitle: series.title,
        chapterTitle: chapter.title,
        kind: QueueJobKind.download,
        status: QueueJobStatus.running,
        completedUnits: 0,
        totalUnits: pages.length,
      ),
    );

    final Directory docs = await getApplicationDocumentsDirectory();
    final Directory targetDir = Directory(
      p.join(
        docs.path,
        'downloads',
        _safeDirName(series.id),
        _safeDirName(chapter.id),
      ),
    );
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    int totalBytes = 0;
    int savedCount = 0;
    for (int i = 0; i < pages.length; i++) {
      final ChapterPage page = pages[i];
      if (page.remoteUrl == null) continue;
      final Uint8List? bytes = await cache.load(
        page.remoteUrl!,
        headers: page.headers,
      );
      if (bytes == null || bytes.isEmpty) continue;
      final String fileName = '${(i + 1).toString().padLeft(4, '0')}.img';
      final File out = File(p.join(targetDir.path, fileName));
      await out.writeAsBytes(bytes, flush: true);
      totalBytes += bytes.length;
      savedCount++;
      queue.updateProgress(jobId, savedCount);
    }

    await repo.recordDownload(
      DownloadedChapterRecord(
        chapterId: chapter.id,
        seriesId: series.id,
        seriesTitle: series.title,
        chapterTitle: chapter.title,
        localDir: targetDir.path,
        pageCount: savedCount,
        byteSize: totalBytes,
        downloadedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    queue.complete(jobId);
    _ref.read(downloadsVersionProvider.notifier).state++;
  }
}

final Provider<ChapterDownloadService> chapterDownloadServiceProvider =
    Provider<ChapterDownloadService>((Ref ref) => ChapterDownloadService(ref));
