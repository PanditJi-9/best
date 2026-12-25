import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/catalog_models.dart';

/// Restored real Suwayomi-Server REST adapter (`/api/v1/*`).
class SuwayomiSource {
  SuwayomiSource({required this.baseUrl, required http.Client client})
    : _client = client;

  final String baseUrl;
  final http.Client _client;

  Uri _uri(String path, [Map<String, String>? query]) {
    final String clean = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final Uri base = Uri.parse('$clean$path');
    return query == null ? base : base.replace(queryParameters: query);
  }

  Future<List<Map<String, String>>> listSources() async {
    final http.Response res = await _client
        .get(_uri('/api/v1/source/list'))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Suwayomi HTTP ${res.statusCode}');
    }
    final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(
          (Map<String, dynamic> m) => <String, String>{
            'id': m['id']?.toString() ?? '',
            'name': m['name']?.toString() ?? 'Source',
            'lang': m['lang']?.toString() ?? '',
          },
        )
        .toList(growable: false);
  }

  Future<List<MangaSeries>> browseSource(
    String suwayomiSourceId, {
    int page = 1,
    String? query,
  }) async {
    final Uri uri = (query != null && query.trim().isNotEmpty)
        ? _uri('/api/v1/source/$suwayomiSourceId/search', <String, String>{
            'searchTerm': query.trim(),
            'pageNum': '$page',
          })
        : _uri('/api/v1/source/$suwayomiSourceId/popular/$page');
    final http.Response res = await _client
        .get(uri)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Suwayomi browse HTTP ${res.statusCode}');
    }
    final Map<String, dynamic> body =
        jsonDecode(res.body) as Map<String, dynamic>;
    final List<dynamic> list =
        body['mangaList'] as List<dynamic>? ?? <dynamic>[];
    final String cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return list
        .whereType<Map<String, dynamic>>()
        .map((Map<String, dynamic> m) {
          final String id = m['id']?.toString() ?? '';
          final String? thumb = m['thumbnailUrl'] as String?;
          return MangaSeries(
            id: 'suwayomi:$id',
            sourceId: 'suwayomi',
            remoteId: id,
            title: m['title']?.toString() ?? 'Untitled',
            coverUrl: thumb != null && thumb.startsWith('/')
                ? '$cleanBase$thumb'
                : thumb,
            author: m['author'] as String?,
            synopsis: m['description'] as String?,
            status: m['status'] as String?,
            sourceBaseUrl: cleanBase,
          );
        })
        .toList(growable: false);
  }

  Future<List<MangaChapter>> chapters(String mangaId) async {
    final http.Response res = await _client
        .get(_uri('/api/v1/manga/$mangaId/chapters'))
        .timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Suwayomi chapters HTTP ${res.statusCode}');
    }
    final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map((Map<String, dynamic> m) {
          final int idx = (m['index'] as num?)?.toInt() ?? 0;
          return MangaChapter(
            id: 'suwayomi:$mangaId:$idx',
            seriesId: 'suwayomi:$mangaId',
            title: m['name']?.toString() ?? 'Chapter $idx',
            number: m['chapterNumber']?.toString(),
            publishedAtMs: (m['uploadDate'] as num?)?.toInt(),
          );
        })
        .toList(growable: false);
  }

  Future<List<ChapterPage>> pages(String mangaId, int chapterIndex) async {
    final http.Response metaRes = await _client
        .get(_uri('/api/v1/manga/$mangaId/chapter/$chapterIndex'))
        .timeout(const Duration(seconds: 20));
    if (metaRes.statusCode < 200 || metaRes.statusCode >= 300) {
      throw Exception('Suwayomi chapter HTTP ${metaRes.statusCode}');
    }
    final Map<String, dynamic> meta =
        jsonDecode(metaRes.body) as Map<String, dynamic>;
    final int count = (meta['pageCount'] as num?)?.toInt() ?? 0;
    final String cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return List<ChapterPage>.generate(
      count,
      (int i) => ChapterPage(
        index: i,
        remoteUrl:
            '$cleanBase/api/v1/manga/$mangaId/chapter/$chapterIndex/page/$i',
      ),
    );
  }
}
