import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/catalog_models.dart';

/// Restored declarative JSON Source Pack loader (no arbitrary code execution).
class SourcePackAdapter {
  SourcePackAdapter({
    required this.packId,
    required this.manifestUrl,
    required http.Client client,
  }) : _client = client;

  static const int maxBytes = 8 * 1024 * 1024;
  final String packId;
  final String manifestUrl;
  final http.Client _client;

  Future<List<MangaSeries>> fetchCatalog() async {
    final Uri uri = Uri.parse(manifestUrl);
    final http.Response res = await _client
        .get(uri)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Source pack HTTP ${res.statusCode}');
    }
    if (res.bodyBytes.length > maxBytes) {
      throw Exception('Source pack exceeded 8 MB safety limit');
    }
    final dynamic decoded = jsonDecode(res.body);
    final List<dynamic> items = decoded is List
        ? decoded
        : (decoded is Map<String, dynamic>
              ? (decoded['items'] as List<dynamic>? ??
                    decoded['data'] as List<dynamic>? ??
                    <dynamic>[])
              : <dynamic>[]);
    return items
        .whereType<Map<String, dynamic>>()
        .map((Map<String, dynamic> m) {
          final String remoteId = m['id']?.toString() ?? '';
          return MangaSeries(
            id: 'pack:$packId:$remoteId',
            sourceId: 'pack:$packId',
            remoteId: remoteId,
            title: m['title']?.toString() ?? 'Untitled',
            coverUrl: m['cover'] as String? ?? m['coverUrl'] as String?,
            synopsis: m['synopsis'] as String? ?? m['description'] as String?,
            author: m['author'] as String?,
            sourceBaseUrl: manifestUrl,
          );
        })
        .toList(growable: false);
  }
}
