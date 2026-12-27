import 'package:best_domain/best_domain.dart';

import '../meta/meta_models.dart';

/// Which kind of catalogue a filter panel is editing.
enum DiscoverFilterMode { meta, browse }

class DiscoverSourceOption {
  const DiscoverSourceOption(this.id, this.name);

  final String id;
  final String name;
}

/// Shared, serialisable advanced filter used by Browse, Database search and
/// saved searches. Empty strings mean "no restriction".
class DiscoverFilter {
  const DiscoverFilter({
    this.author = '',
    this.year,
    this.kind = '',
    this.source = '',
    this.status = '',
    this.genre = '',
  });

  final String author;
  final int? year;
  final String kind;
  final String source;
  final String status;
  final String genre;

  int get activeCount => [
        author.trim().isNotEmpty,
        year != null,
        kind.isNotEmpty,
        source.isNotEmpty,
        status.isNotEmpty,
        genre.trim().isNotEmpty,
      ].where((active) => active).length;

  bool get isActive => activeCount > 0;

  DiscoverFilter copyWith({
    String? author,
    int? year,
    bool clearYear = false,
    String? kind,
    String? source,
    String? status,
    String? genre,
  }) {
    return DiscoverFilter(
      author: author ?? this.author,
      year: clearYear ? null : (year ?? this.year),
      kind: kind ?? this.kind,
      source: source ?? this.source,
      status: status ?? this.status,
      genre: genre ?? this.genre,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'author': author,
        'year': year,
        'kind': kind,
        'source': source,
        'status': status,
        'genre': genre,
      };

  factory DiscoverFilter.fromJson(Map<String, dynamic> json) {
    return DiscoverFilter(
      author: json['author'] is String ? json['author'] as String : '',
      year: json['year'] is num ? (json['year'] as num).toInt() : null,
      kind: json['kind'] is String ? json['kind'] as String : '',
      source: json['source'] is String ? json['source'] as String : '',
      status: json['status'] is String ? json['status'] as String : '',
      genre: json['genre'] is String ? json['genre'] as String : '',
    );
  }

  bool matchesMeta(MetaWork work) {
    final authorQuery = author.trim().toLowerCase();
    if (authorQuery.isNotEmpty) {
      final credits = <String>[
        ...work.authors,
        ...work.artists,
        ...work.studios,
        ...work.publishers,
      ];
      if (!credits.any((name) => name.toLowerCase().contains(authorQuery))) {
        return false;
      }
    }
    if (year != null && work.year != year) return false;
    if (kind.isNotEmpty && work.kind.name != kind) return false;
    if (source.isNotEmpty && work.source.name != source) return false;
    if (status.isNotEmpty && metaStatusBucket(work.status) != status) {
      return false;
    }
    final genreQuery = genre.trim().toLowerCase();
    if (genreQuery.isNotEmpty) {
      final tags = <String>[
        ...work.genres,
        ...work.tags.map((tag) => tag.name),
      ];
      if (!tags.any((tag) => tag.toLowerCase().contains(genreQuery))) {
        return false;
      }
    }
    return true;
  }

  bool matchesMedia(Media media) {
    final authorQuery = author.trim().toLowerCase();
    if (authorQuery.isNotEmpty) {
      final value = media.author?.toLowerCase() ?? '';
      if (!value.contains(authorQuery)) return false;
    }
    if (year != null && media.year != year) return false;
    if (kind.isNotEmpty && media.kind.name != kind) return false;
    if (source.isNotEmpty && media.ref.sourceId != source) return false;
    if (status.isNotEmpty && mediaStatusBucket(media.status) != status) {
      return false;
    }
    final genreQuery = genre.trim().toLowerCase();
    if (genreQuery.isNotEmpty) {
      final tags = <String>[...media.genres, ...media.tags];
      if (!tags.any((tag) => tag.toLowerCase().contains(genreQuery))) {
        return false;
      }
    }
    return true;
  }
}

/// Provider status strings share one vocabulary in the filter panel, even
/// though AniList, MAL and hwa each publish their own words.
String metaStatusBucket(String? raw) {
  final value = raw?.trim().toLowerCase() ?? '';
  if (value.isEmpty) return '';
  if (value.contains('releasing') ||
      (value.contains('airing') && !value.contains('finished'))) {
    return 'ongoing';
  }
  if (value.contains('finished') || value.contains('complete')) {
    return 'completed';
  }
  if (value.contains('not_yet') ||
      value.contains('not yet') ||
      value.contains('upcoming') ||
      value.contains('announce')) {
    return 'upcoming';
  }
  if (value.contains('hiatus')) return 'hiatus';
  if (value.contains('cancel')) return 'cancelled';
  if (value.contains('ongoing')) return 'ongoing';
  return '';
}

String mediaStatusBucket(MediaStatus status) => switch (status) {
      MediaStatus.ongoing => 'ongoing',
      MediaStatus.completed => 'completed',
      MediaStatus.hiatus => 'hiatus',
      MediaStatus.cancelled => 'cancelled',
      MediaStatus.unknown => '',
    };

class SavedDiscoverSearch {
  const SavedDiscoverSearch({
    required this.id,
    required this.name,
    required this.query,
    required this.filter,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String query;
  final DiscoverFilter filter;
  final int createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'query': query,
        'filter': filter.toJson(),
        'createdAt': createdAt,
      };

  factory SavedDiscoverSearch.fromJson(Map<String, dynamic> json) {
    final rawFilter = json['filter'];
    return SavedDiscoverSearch(
      id: json['id'] is String ? json['id'] as String : '',
      name: json['name'] is String ? json['name'] as String : '',
      query: json['query'] is String ? json['query'] as String : '',
      filter: rawFilter is Map
          ? DiscoverFilter.fromJson(Map<String, dynamic>.from(rawFilter))
          : const DiscoverFilter(),
      createdAt: json['createdAt'] is num
          ? (json['createdAt'] as num).toInt()
          : 0,
    );
  }
}

enum WatchLaterKind { meta, media }

class WatchLaterEntry {
  const WatchLaterEntry({
    required this.id,
    required this.kind,
    required this.addedAt,
    this.meta,
    this.media,
  });

  final String id;
  final WatchLaterKind kind;
  final int addedAt;
  final MetaWork? meta;
  final Media? media;

  factory WatchLaterEntry.fromMeta(MetaWork work, int addedAt) =>
      WatchLaterEntry(
        id: 'meta:${work.source.name}:${work.id}',
        kind: WatchLaterKind.meta,
        addedAt: addedAt,
        meta: work,
      );

  factory WatchLaterEntry.fromMedia(Media media, int addedAt) =>
      WatchLaterEntry(
        id: 'media:${media.id}',
        kind: WatchLaterKind.media,
        addedAt: addedAt,
        media: media,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'kind': kind.name,
        'addedAt': addedAt,
        if (meta != null) 'work': metaWorkToJson(meta!),
        if (media != null) 'media': mediaToJson(media!),
      };

  static WatchLaterEntry? fromJson(Map<String, dynamic> json) {
    final id = _string(json, 'id');
    final kind = json['kind'] == WatchLaterKind.media.name
        ? WatchLaterKind.media
        : WatchLaterKind.meta;
    final addedAt =
        json['addedAt'] is num ? (json['addedAt'] as num).toInt() : 0;
    if (kind == WatchLaterKind.meta) {
      final raw = json['work'];
      if (raw is! Map) return null;
      final work = metaWorkFromJson(Map<String, dynamic>.from(raw));
      if (work.id.isEmpty || id.isEmpty) return null;
      return WatchLaterEntry(
        id: id,
        kind: WatchLaterKind.meta,
        addedAt: addedAt,
        meta: work,
      );
    }
    final raw = json['media'];
    if (raw is! Map) return null;
    final media = mediaFromJson(Map<String, dynamic>.from(raw));
    if (media.title.isEmpty || id.isEmpty) return null;
    return WatchLaterEntry(
      id: id,
      kind: WatchLaterKind.media,
      addedAt: addedAt,
      media: media,
    );
  }
}

bool isBlockedText(String? text, List<String> words) {
  if (text == null || words.isEmpty) return false;
  final lower = text.toLowerCase();
  for (final word in words) {
    final needle = word.trim().toLowerCase();
    if (needle.isNotEmpty && lower.contains(needle)) return true;
  }
  return false;
}

bool isBlockedMedia(Media media, List<String> words) {
  if (words.isEmpty) return false;
  if (isBlockedText(media.title, words) ||
      isBlockedText(media.nativeTitle, words) ||
      isBlockedText(media.author, words)) {
    return true;
  }
  for (final genre in media.genres) {
    if (isBlockedText(genre, words)) return true;
  }
  for (final tag in media.tags) {
    if (isBlockedText(tag, words)) return true;
  }
  return false;
}

bool isBlockedMeta(MetaWork work, List<String> words) {
  if (words.isEmpty) return false;
  for (final text in <String>[
    work.title,
    work.englishTitle ?? '',
    work.nativeTitle ?? '',
    ...work.authors,
    ...work.artists,
    ...work.studios,
    ...work.publishers,
    ...work.genres,
    ...work.tags.map((tag) => tag.name),
  ]) {
    if (isBlockedText(text, words)) return true;
  }
  return false;
}

/// Whether a creator page for [name] should include [work].
bool workMatchesCreator(MetaWork work, String name) {
  final query = name.trim().toLowerCase();
  if (query.length < 2) return false;
  final credits = <String>[
    ...work.authors,
    ...work.artists,
    ...work.studios,
    ...work.publishers,
  ];
  for (final credit in credits) {
    final value = credit.trim().toLowerCase();
    if (value == query || value.contains(query)) return true;
  }
  return false;
}

/// Shared genre/tag/credit count used by "More like this" on the detail page.
int metaSimilarityScore(MetaWork first, MetaWork second) {
  Set<String> lower(Iterable<String> values) => {
        for (final value in values)
          if (value.trim().isNotEmpty) value.trim().toLowerCase(),
      };
  final firstTags = lower([
    ...first.genres,
    ...first.tags.map((tag) => tag.name),
  ]);
  final secondTags = lower([
    ...second.genres,
    ...second.tags.map((tag) => tag.name),
  ]);
  final sharedTags = firstTags.intersection(secondTags).length;
  final firstCredits = lower([...first.authors, ...first.studios]);
  final secondCredits = lower([...second.authors, ...second.studios]);
  final sharedCredits = firstCredits.intersection(secondCredits).length;
  return sharedTags + sharedCredits * 3;
}

Map<String, dynamic> metaWorkToJson(MetaWork work) => <String, dynamic>{
      'id': work.id,
      'source': work.source.name,
      'title': work.title,
      'kind': work.kind.name,
      'englishTitle': work.englishTitle,
      'nativeTitle': work.nativeTitle,
      'coverUrl': work.coverUrl,
      'bannerUrl': work.bannerUrl,
      'synopsis': work.synopsis,
      'genres': work.genres,
      'score': work.score,
      'scoreSource': work.scoreSource,
      'votes': work.votes,
      'format': work.format,
      'status': work.status,
      'episodes': work.episodes,
      'chapters': work.chapters,
      'year': work.year,
      'siteUrl': work.siteUrl,
      'malId': work.malId,
      'anilistId': work.anilistId,
      'authors': work.authors,
      'artists': work.artists,
      'studios': work.studios,
      'publishers': work.publishers,
      'tags': [
        for (final tag in work.tags)
          <String, dynamic>{'name': tag.name, 'rank': tag.rank},
      ],
      'isAdult': work.isAdult,
    };

MetaWork metaWorkFromJson(Map<String, dynamic> json) {
  final sourceName = _string(json, 'source');
  final kindName = _string(json, 'kind');
  final source = MetaSource.values.firstWhere(
    (value) => value.name == sourceName,
    orElse: () => MetaSource.anilist,
  );
  final kind = MetaKind.values.firstWhere(
    (value) => value.name == kindName,
    orElse: () => MetaKind.unknown,
  );
  final rawTags = json['tags'];
  final tags = <MetaTag>[];
  if (rawTags is List) {
    for (final raw in rawTags) {
      if (raw is! Map) continue;
      final name = _string(Map<String, dynamic>.from(raw), 'name');
      if (name.isEmpty) continue;
      final rankRaw = raw['rank'];
      tags.add(
        MetaTag(
          name: name,
          rank: rankRaw is num ? rankRaw.toInt() : null,
        ),
      );
    }
  }
  return MetaWork(
    id: _string(json, 'id'),
    source: source,
    title: _string(json, 'title'),
    kind: kind,
    englishTitle: _stringOrNull(json, 'englishTitle'),
    nativeTitle: _stringOrNull(json, 'nativeTitle'),
    coverUrl: _stringOrNull(json, 'coverUrl'),
    bannerUrl: _stringOrNull(json, 'bannerUrl'),
    synopsis: _stringOrNull(json, 'synopsis'),
    genres: _stringList(json['genres']),
    score: _doubleOrNull(json, 'score'),
    scoreSource: _stringOrNull(json, 'scoreSource'),
    votes: _intOrNull(json, 'votes'),
    format: _stringOrNull(json, 'format'),
    status: _stringOrNull(json, 'status'),
    episodes: _intOrNull(json, 'episodes'),
    chapters: _intOrNull(json, 'chapters'),
    year: _intOrNull(json, 'year'),
    siteUrl: _stringOrNull(json, 'siteUrl'),
    malId: _intOrNull(json, 'malId'),
    anilistId: _intOrNull(json, 'anilistId'),
    authors: _stringList(json['authors']),
    artists: _stringList(json['artists']),
    studios: _stringList(json['studios']),
    publishers: _stringList(json['publishers']),
    tags: tags,
    isAdult: json['isAdult'] == true,
  );
}

Map<String, dynamic> mediaToJson(Media media) => <String, dynamic>{
      'sourceId': media.ref.sourceId,
      'url': media.ref.url,
      'title': media.title,
      'kind': media.kind.name,
      'nativeTitle': media.nativeTitle,
      'coverUrl': media.coverUrl,
      'synopsis': media.synopsis,
      'author': media.author,
      'year': media.year,
      'status': media.status.name,
      'genres': media.genres,
      'rating': media.rating,
      'tags': media.tags,
    };

Media mediaFromJson(Map<String, dynamic> json) {
  final kindName = _string(json, 'kind');
  final statusName = _string(json, 'status');
  return Media(
    ref: SourceRef(_string(json, 'sourceId'), _string(json, 'url')),
    title: _string(json, 'title'),
    kind: MediaKind.values.firstWhere(
      (value) => value.name == kindName,
      orElse: () => MediaKind.manga,
    ),
    nativeTitle: _stringOrNull(json, 'nativeTitle'),
    coverUrl: _stringOrNull(json, 'coverUrl'),
    synopsis: _stringOrNull(json, 'synopsis'),
    author: _stringOrNull(json, 'author'),
    year: _intOrNull(json, 'year'),
    status: MediaStatus.values.firstWhere(
      (value) => value.name == statusName,
      orElse: () => MediaStatus.unknown,
    ),
    genres: _stringList(json['genres']),
    rating: _doubleOrNull(json, 'rating'),
    tags: _stringList(json['tags']),
  );
}

String _string(Map<String, dynamic> json, String key) =>
    json[key] is String ? json[key] as String : '';

String? _stringOrNull(Map<String, dynamic> json, String key) =>
    json[key] is String ? json[key] as String : null;

int? _intOrNull(Map<String, dynamic> json, String key) =>
    json[key] is num ? (json[key] as num).toInt() : null;

double? _doubleOrNull(Map<String, dynamic> json, String key) =>
    json[key] is num ? (json[key] as num).toDouble() : null;

List<String> _stringList(Object? raw) {
  if (raw is! List) return const <String>[];
  return [
    for (final item in raw)
      if (item is String && item.trim().isNotEmpty) item,
  ];
}
