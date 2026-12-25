import 'package:flutter/foundation.dart';

/// Real series/manga item returned from MangaDex, Suwayomi, JSON Source Packs, or local CBZ.
@immutable
class MangaSeries {
  const MangaSeries({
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
    this.localArchivePath,
    this.sourceBaseUrl,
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
  final String? localArchivePath;
  final String? sourceBaseUrl;
}

/// Real chapter item returned from a source or local CBZ.
@immutable
class MangaChapter {
  const MangaChapter({
    required this.id,
    required this.seriesId,
    required this.title,
    this.number,
    this.language = 'en',
    this.publishedAtMs,
    this.groupName,
    this.localDir,
    this.localArchivePath,
  });

  final String id;
  final String seriesId;
  final String title;
  final String? number;
  final String language;
  final int? publishedAtMs;
  final String? groupName;
  final String? localDir;
  final String? localArchivePath;
}

/// Real page descriptor backed by network URL, downloaded local file, or CBZ entry name.
@immutable
class ChapterPage {
  const ChapterPage({
    required this.index,
    this.remoteUrl,
    this.localFilePath,
    this.archivePath,
    this.archiveEntryName,
    this.headers = const <String, String>{},
  });

  final int index;
  final String? remoteUrl;
  final String? localFilePath;
  final String? archivePath;
  final String? archiveEntryName;
  final Map<String, String> headers;
}
