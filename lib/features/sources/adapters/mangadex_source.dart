import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../models/catalog_models.dart';

/// Restored real MangaDex API adapter (`api.mangadex.org` + `assets/curated.json`).
/// Returns real covers, metadata, Arabic/English chapters, and `at-home/server` page URLs.
class MangaDexSource {
  MangaDexSource({required http.Client client}) : _client = client;

  static const String sourceId = 'mangadex';
  static const String _host = 'api.mangadex.org';
  static const String _uploads = 'https://uploads.mangadex.org';

  static const Map<String, String> headers = <String, String>{
    'User-Agent': 'Best/2.0 (https://github.com/PanditJi-9/best)',
    'Accept': 'application/json',
  };

  final http.Client _client;

  Future<List<MangaSeries>> popular({
    int page = 1,
    List<String> languages = const <String>['ar', 'en'],
  }) => _list(page: page, order: 'followedCount', languages: languages);

  Future<List<MangaSeries>> latest({
    int page = 1,
    List<String> languages = const <String>['ar', 'en'],
  }) => _list(page: page, order: 'latestUploadedChapter', languages: languages);

  Future<List<MangaSeries>> topRated({
    int page = 1,
    List<String> languages = const <String>['ar', 'en'],
  }) => _list(page: page, order: 'rating', languages: languages);

  Future<List<MangaSeries>> search(
    String query, {
    int page = 1,
    List<String> languages = const <String>['ar', 'en'],
  }) => _list(query: query, page: page, languages: languages);

  Future<List<MangaSeries>> curated() async {
    try {
      final String raw = await rootBundle.loadString('assets/curated.json');
      final Map<String, dynamic> doc = jsonDecode(raw) as Map<String, dynamic>;
      final List<dynamic> picks = doc['picks'] as List<dynamic>? ?? <dynamic>[];
      final List<String> ids = picks
          .whereType<Map<String, dynamic>>()
          .where((Map<String, dynamic> m) => m['sourceId'] == sourceId)
          .map((Map<String, dynamic> m) => m['id'] as String? ?? '')
          .where((String id) => id.isNotEmpty)
          .take(24)
          .toList(growable: false);
      if (ids.isEmpty) return await popular();

      final Map<String, dynamic> params = <String, dynamic>{
        'limit': '${ids.length}',
        'ids[]': ids,
        'includes[]': <String>['cover_art', 'author'],
        'contentRating[]': <String>['safe', 'suggestive'],
      };
      final Uri uri = Uri.https(_host, '/manga', params);
      return await _fetchSeriesList(uri);
    } catch (_) {
      return popular();
    }
  }

  Future<List<MangaSeries>> _list({
    String? query,
    int page = 1,
    String order = 'followedCount',
    List<String> languages = const <String>['ar', 'en'],
  }) async {
    final int offset = ((page - 1).clamp(0, 500)) * 20;
    final Map<String, dynamic> params = <String, dynamic>{
      'limit': '20',
      'offset': '$offset',
      'includes[]': <String>['cover_art', 'author'],
      'contentRating[]': <String>['safe', 'suggestive'],
      'order[$order]': 'desc',
      if (languages.isNotEmpty) 'availableTranslatedLanguage[]': languages,
      if (query != null && query.trim().isNotEmpty) 'title': query.trim(),
    };
    final Uri uri = Uri.https(_host, '/manga', params);
    return _fetchSeriesList(uri);
  }

  Future<List<MangaSeries>> _fetchSeriesList(Uri uri) async {
    final http.Response res = await _client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('MangaDex HTTP ${res.statusCode}');
    }
    final Map<String, dynamic> body =
        jsonDecode(res.body) as Map<String, dynamic>;
    final List<dynamic> data = body['data'] as List<dynamic>? ?? <dynamic>[];
    return data
        .whereType<Map<String, dynamic>>()
        .map(_parseSeries)
        .toList(growable: false);
  }

  MangaSeries _parseSeries(Map<String, dynamic> item) {
    final String remoteId = item['id'] as String? ?? '';
    final Map<String, dynamic> attrs =
        item['attributes'] as Map<String, dynamic>? ?? <String, dynamic>{};
    final Map<String, dynamic> titleMap =
        attrs['title'] as Map<String, dynamic>? ?? <String, dynamic>{};
    final List<dynamic> altTitles =
        attrs['altTitles'] as List<dynamic>? ?? <dynamic>[];

    String? arTitle;
    String? enTitle;
    for (final dynamic t in altTitles) {
      if (t is Map<String, dynamic>) {
        if (arTitle == null && t['ar'] is String) arTitle = t['ar'] as String;
        if (enTitle == null && t['en'] is String) enTitle = t['en'] as String;
      }
    }
    final String primaryTitle =
        arTitle ??
        (titleMap['ar'] as String?) ??
        (titleMap['en'] as String?) ??
        enTitle ??
        (titleMap.values.isNotEmpty
            ? titleMap.values.first.toString()
            : 'Untitled');

    final Map<String, dynamic> descMap =
        attrs['description'] as Map<String, dynamic>? ?? <String, dynamic>{};
    final String? synopsis =
        (descMap['ar'] as String?) ??
        (descMap['en'] as String?) ??
        (descMap.values.isNotEmpty ? descMap.values.first.toString() : null);

    String? coverFile;
    String? author;
    final List<dynamic> rels =
        item['relationships'] as List<dynamic>? ?? <dynamic>[];
    for (final dynamic rel in rels) {
      if (rel is! Map<String, dynamic>) continue;
      final String type = rel['type'] as String? ?? '';
      final Map<String, dynamic> relAttrs =
          rel['attributes'] as Map<String, dynamic>? ?? <String, dynamic>{};
      if (type == 'cover_art' && relAttrs['fileName'] is String) {
        coverFile = relAttrs['fileName'] as String;
      } else if (type == 'author' && relAttrs['name'] is String) {
        author ??= relAttrs['name'] as String;
      }
    }

    return MangaSeries(
      id: '$sourceId:$remoteId',
      sourceId: sourceId,
      remoteId: remoteId,
      title: primaryTitle,
      altTitle: titleMap['en'] as String? ?? enTitle,
      coverUrl: coverFile != null
          ? '$_uploads/covers/$remoteId/$coverFile.512.jpg'
          : null,
      synopsis: synopsis,
      author: author,
      status: attrs['status'] as String?,
    );
  }

  Future<List<MangaChapter>> chapters(
    String remoteMangaId, {
    List<String> languages = const <String>['ar', 'en'],
  }) async {
    final Map<String, dynamic> params = <String, dynamic>{
      'limit': '100',
      'offset': '0',
      'order[chapter]': 'desc',
      'includes[]': <String>['scanlation_group'],
      if (languages.isNotEmpty) 'translatedLanguage[]': languages,
      'contentRating[]': <String>['safe', 'suggestive'],
    };
    final Uri uri = Uri.https(_host, '/manga/$remoteMangaId/feed', params);
    final http.Response res = await _client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('MangaDex chapters HTTP ${res.statusCode}');
    }
    final Map<String, dynamic> body =
        jsonDecode(res.body) as Map<String, dynamic>;
    final List<dynamic> data = body['data'] as List<dynamic>? ?? <dynamic>[];
    final List<MangaChapter> result = <MangaChapter>[];

    for (final dynamic item in data) {
      if (item is! Map<String, dynamic>) continue;
      final String id = item['id'] as String? ?? '';
      final Map<String, dynamic> attrs =
          item['attributes'] as Map<String, dynamic>? ?? <String, dynamic>{};
      final String? number = attrs['chapter'] as String?;
      final String? rawTitle = attrs['title'] as String?;
      final String lang = attrs['translatedLanguage'] as String? ?? 'en';
      final String displayTitle =
          (rawTitle != null && rawTitle.trim().isNotEmpty)
          ? (number != null ? 'Ch. $number — $rawTitle' : rawTitle)
          : (number != null ? 'Chapter $number' : 'Chapter');
      String? groupName;
      final List<dynamic> rels =
          item['relationships'] as List<dynamic>? ?? <dynamic>[];
      for (final dynamic rel in rels) {
        if (rel is Map<String, dynamic> && rel['type'] == 'scanlation_group') {
          final Map<String, dynamic> g =
              rel['attributes'] as Map<String, dynamic>? ?? <String, dynamic>{};
          groupName = g['name'] as String?;
        }
      }
      final String? pub = attrs['publishAt'] as String?;
      result.add(
        MangaChapter(
          id: id,
          seriesId: '$sourceId:$remoteMangaId',
          title: displayTitle,
          number: number,
          language: lang,
          groupName: groupName,
          publishedAtMs: pub != null
              ? DateTime.tryParse(pub)?.millisecondsSinceEpoch
              : null,
        ),
      );
    }
    return result;
  }

  Future<List<ChapterPage>> pages(
    String chapterId, {
    bool dataSaver = false,
  }) async {
    final Uri uri = Uri.https(_host, '/at-home/server/$chapterId');
    final http.Response res = await _client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('MangaDex pages HTTP ${res.statusCode}');
    }
    final Map<String, dynamic> body =
        jsonDecode(res.body) as Map<String, dynamic>;
    final String baseUrl = body['baseUrl'] as String? ?? '';
    final Map<String, dynamic> chapter =
        body['chapter'] as Map<String, dynamic>? ?? <String, dynamic>{};
    final String hash = chapter['hash'] as String? ?? '';
    final String bucket = dataSaver ? 'data-saver' : 'data';
    final List<dynamic> files =
        (dataSaver ? chapter['dataSaver'] : chapter['data'])
            as List<dynamic>? ??
        <dynamic>[];

    final List<ChapterPage> pages = <ChapterPage>[];
    for (int i = 0; i < files.length; i++) {
      final String name = files[i].toString();
      pages.add(
        ChapterPage(
          index: i,
          remoteUrl: '$baseUrl/$bucket/$hash/$name',
          headers: headers,
        ),
      );
    }
    return pages;
  }
}
