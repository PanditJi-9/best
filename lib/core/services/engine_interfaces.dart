import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// Persisted series record stored in SQLite (or future Rust `best_store`).
@immutable
class LibrarySeriesRecord {
  const LibrarySeriesRecord({
    required this.id,
    required this.sourceId,
    required this.remoteId,
    required this.title,
    this.altTitle,
    this.coverUrl,
    this.coverLocalPath,
    this.synopsis,
    this.author,
    this.status,
    required this.addedAtMs,
    this.updatedAtMs,
    this.localArchivePath,
  });

  final String id;
  final String sourceId;
  final String remoteId;
  final String title;
  final String? altTitle;
  final String? coverUrl;
  final String? coverLocalPath;
  final String? synopsis;
  final String? author;
  final String? status;
  final int addedAtMs;
  final int? updatedAtMs;
  final String? localArchivePath;

  Map<String, Object?> toMap() => <String, Object?>{
    'id': id,
    'source_id': sourceId,
    'remote_id': remoteId,
    'title': title,
    'alt_title': altTitle,
    'cover_url': coverUrl,
    'cover_local_path': coverLocalPath,
    'synopsis': synopsis,
    'author': author,
    'status': status,
    'added_at_ms': addedAtMs,
    'updated_at_ms': updatedAtMs ?? addedAtMs,
    'local_archive_path': localArchivePath,
  };

  factory LibrarySeriesRecord.fromMap(Map<String, Object?> m) =>
      LibrarySeriesRecord(
        id: m['id'] as String? ?? '',
        sourceId: m['source_id'] as String? ?? '',
        remoteId: m['remote_id'] as String? ?? '',
        title: m['title'] as String? ?? '',
        altTitle: m['alt_title'] as String?,
        coverUrl: m['cover_url'] as String?,
        coverLocalPath: m['cover_local_path'] as String?,
        synopsis: m['synopsis'] as String?,
        author: m['author'] as String?,
        status: m['status'] as String?,
        addedAtMs: (m['added_at_ms'] as num?)?.toInt() ?? 0,
        updatedAtMs: (m['updated_at_ms'] as num?)?.toInt(),
        localArchivePath: m['local_archive_path'] as String?,
      );
}

@immutable
class ReadingProgressRecord {
  const ReadingProgressRecord({
    required this.seriesId,
    required this.chapterId,
    required this.chapterTitle,
    required this.pageIndex,
    required this.pageCount,
    required this.updatedAtMs,
  });

  final String seriesId;
  final String chapterId;
  final String chapterTitle;
  final int pageIndex;
  final int pageCount;
  final int updatedAtMs;

  Map<String, Object?> toMap() => <String, Object?>{
    'series_id': seriesId,
    'chapter_id': chapterId,
    'chapter_title': chapterTitle,
    'page_index': pageIndex,
    'page_count': pageCount,
    'updated_at_ms': updatedAtMs,
  };

  factory ReadingProgressRecord.fromMap(Map<String, Object?> m) =>
      ReadingProgressRecord(
        seriesId: m['series_id'] as String? ?? '',
        chapterId: m['chapter_id'] as String? ?? '',
        chapterTitle: m['chapter_title'] as String? ?? '',
        pageIndex: (m['page_index'] as num?)?.toInt() ?? 0,
        pageCount: (m['page_count'] as num?)?.toInt() ?? 0,
        updatedAtMs: (m['updated_at_ms'] as num?)?.toInt() ?? 0,
      );
}

@immutable
class HistoryEntryRecord {
  const HistoryEntryRecord({
    required this.id,
    required this.seriesId,
    required this.sourceId,
    required this.remoteSeriesId,
    required this.seriesTitle,
    this.coverUrl,
    required this.chapterId,
    required this.chapterTitle,
    required this.pageIndex,
    required this.pageCount,
    required this.readAtMs,
    this.localArchivePath,
  });

  final String id;
  final String seriesId;
  final String sourceId;
  final String remoteSeriesId;
  final String seriesTitle;
  final String? coverUrl;
  final String chapterId;
  final String chapterTitle;
  final int pageIndex;
  final int pageCount;
  final int readAtMs;
  final String? localArchivePath;

  Map<String, Object?> toMap() => <String, Object?>{
    'id': id,
    'series_id': seriesId,
    'source_id': sourceId,
    'remote_series_id': remoteSeriesId,
    'series_title': seriesTitle,
    'cover_url': coverUrl,
    'chapter_id': chapterId,
    'chapter_title': chapterTitle,
    'page_index': pageIndex,
    'page_count': pageCount,
    'read_at_ms': readAtMs,
    'local_archive_path': localArchivePath,
  };

  factory HistoryEntryRecord.fromMap(Map<String, Object?> m) =>
      HistoryEntryRecord(
        id: m['id'] as String? ?? '',
        seriesId: m['series_id'] as String? ?? '',
        sourceId: m['source_id'] as String? ?? '',
        remoteSeriesId: m['remote_series_id'] as String? ?? '',
        seriesTitle: m['series_title'] as String? ?? '',
        coverUrl: m['cover_url'] as String?,
        chapterId: m['chapter_id'] as String? ?? '',
        chapterTitle: m['chapter_title'] as String? ?? '',
        pageIndex: (m['page_index'] as num?)?.toInt() ?? 0,
        pageCount: (m['page_count'] as num?)?.toInt() ?? 0,
        readAtMs: (m['read_at_ms'] as num?)?.toInt() ?? 0,
        localArchivePath: m['local_archive_path'] as String?,
      );
}

@immutable
class DownloadedChapterRecord {
  const DownloadedChapterRecord({
    required this.chapterId,
    required this.seriesId,
    required this.seriesTitle,
    required this.chapterTitle,
    required this.localDir,
    required this.pageCount,
    required this.byteSize,
    required this.downloadedAtMs,
  });

  final String chapterId;
  final String seriesId;
  final String seriesTitle;
  final String chapterTitle;
  final String localDir;
  final int pageCount;
  final int byteSize;
  final int downloadedAtMs;

  Map<String, Object?> toMap() => <String, Object?>{
    'chapter_id': chapterId,
    'series_id': seriesId,
    'series_title': seriesTitle,
    'chapter_title': chapterTitle,
    'local_dir': localDir,
    'page_count': pageCount,
    'byte_size': byteSize,
    'downloaded_at_ms': downloadedAtMs,
  };

  factory DownloadedChapterRecord.fromMap(Map<String, Object?> m) =>
      DownloadedChapterRecord(
        chapterId: m['chapter_id'] as String? ?? '',
        seriesId: m['series_id'] as String? ?? '',
        seriesTitle: m['series_title'] as String? ?? '',
        chapterTitle: m['chapter_title'] as String? ?? '',
        localDir: m['local_dir'] as String? ?? '',
        pageCount: (m['page_count'] as num?)?.toInt() ?? 0,
        byteSize: (m['byte_size'] as num?)?.toInt() ?? 0,
        downloadedAtMs: (m['downloaded_at_ms'] as num?)?.toInt() ?? 0,
      );
}

@immutable
class DailyReadingStat {
  const DailyReadingStat({
    required this.dayKey,
    required this.durationSeconds,
    required this.pagesRead,
    required this.chaptersTouched,
  });

  final String dayKey;
  final int durationSeconds;
  final int pagesRead;
  final int chaptersTouched;
}

@immutable
class TokenUsageRecord {
  const TokenUsageRecord({
    required this.provider,
    required this.model,
    required this.promptTokens,
    required this.completionTokens,
    required this.recordedAtMs,
  });

  final String provider;
  final String model;
  final int promptTokens;
  final int completionTokens;
  final int recordedAtMs;

  Map<String, Object?> toMap() => <String, Object?>{
    'provider': provider,
    'model': model,
    'prompt_tokens': promptTokens,
    'completion_tokens': completionTokens,
    'recorded_at_ms': recordedAtMs,
  };

  factory TokenUsageRecord.fromMap(Map<String, Object?> m) => TokenUsageRecord(
    provider: m['provider'] as String? ?? '',
    model: m['model'] as String? ?? '',
    promptTokens: (m['prompt_tokens'] as num?)?.toInt() ?? 0,
    completionTokens: (m['completion_tokens'] as num?)?.toInt() ?? 0,
    recordedAtMs: (m['recorded_at_ms'] as num?)?.toInt() ?? 0,
  );
}

@immutable
class CustomSourceRecord {
  const CustomSourceRecord({
    required this.id,
    required this.kind, // 'suwayomi' | 'source_pack'
    required this.name,
    required this.url,
    required this.addedAtMs,
  });

  final String id;
  final String kind;
  final String name;
  final String url;
  final int addedAtMs;

  Map<String, Object?> toMap() => <String, Object?>{
    'id': id,
    'kind': kind,
    'name': name,
    'url': url,
    'added_at_ms': addedAtMs,
  };

  factory CustomSourceRecord.fromMap(Map<String, Object?> m) =>
      CustomSourceRecord(
        id: m['id'] as String? ?? '',
        kind: m['kind'] as String? ?? 'source_pack',
        name: m['name'] as String? ?? '',
        url: m['url'] as String? ?? '',
        addedAtMs: (m['added_at_ms'] as num?)?.toInt() ?? 0,
      );
}

/// Real OCR bounding box returned by Android ML Kit (or future Rust `best_vision`).
@immutable
class OcrTextRegion {
  const OcrTextRegion({
    required this.text,
    required this.xNorm,
    required this.yNorm,
    required this.wNorm,
    required this.hNorm,
  });

  final String text;
  final double xNorm;
  final double yNorm;
  final double wNorm;
  final double hNorm;
}

/// Translated bubble stored in SQLite `translation_cache` & rendered over the page.
@immutable
class TranslatedBubble {
  const TranslatedBubble({
    required this.id,
    required this.xNorm,
    required this.yNorm,
    required this.wNorm,
    required this.hNorm,
    required this.sourceText,
    required this.translatedText,
    required this.isRtl,
  });

  final String id;
  final double xNorm;
  final double yNorm;
  final double wNorm;
  final double hNorm;
  final String sourceText;
  final String translatedText;
  final bool isRtl;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'x': xNorm,
    'y': yNorm,
    'w': wNorm,
    'h': hNorm,
    'source': sourceText,
    'translation': translatedText,
    'rtl': isRtl,
  };

  factory TranslatedBubble.fromJson(Map<String, Object?> m) => TranslatedBubble(
    id: m['id'] as String? ?? 'b',
    xNorm: (m['x'] as num?)?.toDouble() ?? 0.1,
    yNorm: (m['y'] as num?)?.toDouble() ?? 0.1,
    wNorm: (m['w'] as num?)?.toDouble() ?? 0.3,
    hNorm: (m['h'] as num?)?.toDouble() ?? 0.12,
    sourceText: m['source'] as String? ?? '',
    translatedText: m['translation'] as String? ?? '',
    isRtl: m['rtl'] as bool? ?? true,
  );
}

enum TranslationPathMode { ocrPlusTextLlm, multimodalVision }

enum TranslationProviderKind { deepseek, gemini, openai, openrouter, custom }

@immutable
class TranslationConfig {
  const TranslationConfig({
    this.provider = TranslationProviderKind.deepseek,
    this.pathMode = TranslationPathMode.ocrPlusTextLlm,
    this.ocrScript = 'latin',
    this.model = 'deepseek-chat',
    this.customBaseUrl = '',
    this.apiKey = '',
    this.targetLanguage = 'ar',
    this.cloudConsentGranted = false,
  });

  final TranslationProviderKind provider;
  final TranslationPathMode pathMode;
  final String ocrScript;
  final String model;
  final String customBaseUrl;
  final String apiKey;
  final String targetLanguage;
  final bool cloudConsentGranted;
}

@immutable
class TranslationPageResult {
  const TranslationPageResult({
    required this.bubbles,
    required this.provider,
    required this.model,
    required this.promptTokens,
    required this.completionTokens,
  });

  final List<TranslatedBubble> bubbles;
  final String provider;
  final String model;
  final int promptTokens;
  final int completionTokens;
}

/// Clean repository abstraction — backed by `sqflite` today, swappable with Rust `best_store`.
abstract interface class LibraryRepository {
  Future<void> upsertSeries(LibrarySeriesRecord series);
  Future<void> removeSeries(String seriesId);
  Future<List<LibrarySeriesRecord>> listLibrary();
  Future<bool> isInLibrary(String seriesId);

  Future<void> saveProgress(ReadingProgressRecord progress);
  Future<ReadingProgressRecord?> getProgress(String seriesId);

  Future<void> recordHistory(HistoryEntryRecord entry);
  Future<List<HistoryEntryRecord>> listHistory({int limit = 100});
  Future<void> clearHistory();

  Future<void> recordDownload(DownloadedChapterRecord record);
  Future<List<DownloadedChapterRecord>> listDownloads();
  Future<DownloadedChapterRecord?> getDownload(String chapterId);
  Future<void> deleteDownload(String chapterId);

  Future<List<TranslatedBubble>?> getPageTranslation(String cacheKey);
  Future<void> savePageTranslation(
    String cacheKey,
    List<TranslatedBubble> bubbles,
  );

  Future<void> recordReadingSession({
    required String seriesId,
    required String chapterId,
    required int durationSeconds,
    required int pagesRead,
    required DateTime endedAt,
  });
  Future<List<DailyReadingStat>> getDailyStats({int days = 28});

  Future<void> recordTokenUsage(TokenUsageRecord usage);
  Future<List<TokenUsageRecord>> listTokenUsage();

  Future<List<CustomSourceRecord>> listCustomSources();
  Future<void> upsertCustomSource(CustomSourceRecord source);
  Future<void> deleteCustomSource(String id);

  Future<Map<String, Object?>> exportSnapshotJson();
  Future<void> importSnapshotJson(Map<String, Object?> snapshot);
}

/// Clean image cache abstraction — backed by `PageImageCache` today, swappable with Rust `best_image`.
abstract interface class ImageCacheEngine {
  Future<Uint8List?> load(String url, {Map<String, String>? headers});
  Uint8List? memoryBytes(String url, {Map<String, String>? headers});
  Future<File?> cachedFile(String url, {Map<String, String>? headers});
  Future<int> diskUsageBytes();
  Future<void> clear();
}

/// Clean OCR abstraction — backed by Android ML Kit today, swappable with Rust `best_vision`.
abstract interface class OcrEngine {
  Future<List<OcrTextRegion>> recognizeBlocks(
    File imageFile, {
    required String script,
  });
}

/// Clean translation abstraction — swappable with Rust `best_translate`.
abstract interface class TranslationEngine {
  Future<TranslationPageResult> translatePage({
    required File? imageFile,
    required Uint8List? imageBytes,
    required String cacheKey,
    required TranslationConfig config,
  });
}
