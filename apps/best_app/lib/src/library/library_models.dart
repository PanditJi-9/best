import 'dart:convert';

import 'package:best_domain/best_domain.dart';

import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../providers.dart';

/// The three ways the shelf can show its works: poster grid, row cards and the
/// information-only compact list.
enum LibraryViewMode { grid, list, compact }

/// How a work's custom cover should be drawn. The source is a local file path
/// or an http(s) image URL; focus and zoom pick the crop window, and [ratio]
/// is the cover's width divided by its height.
class CoverConfig {
  const CoverConfig({
    this.source = '',
    this.focusX = 0.5,
    this.focusY = 0.5,
    this.zoom = 1,
    this.ratio = 2 / 3,
  });

  final String source;
  final double focusX;
  final double focusY;
  final double zoom;
  final double ratio;

  bool get hasSource => source.trim().isNotEmpty;

  CoverConfig copyWith({
    String? source,
    double? focusX,
    double? focusY,
    double? zoom,
    double? ratio,
  }) {
    return CoverConfig(
      source: source ?? this.source,
      focusX: (focusX ?? this.focusX).clamp(0.0, 1.0).toDouble(),
      focusY: (focusY ?? this.focusY).clamp(0.0, 1.0).toDouble(),
      zoom: (zoom ?? this.zoom).clamp(1.0, 3.0).toDouble(),
      ratio: (ratio ?? this.ratio).clamp(0.35, 3.0).toDouble(),
    );
  }

  Map<String, Object?> toJson() => {
        'source': source,
        'focusX': focusX,
        'focusY': focusY,
        'zoom': zoom,
        'ratio': ratio,
      };

  static CoverConfig? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final source = (map['source'] as String?)?.trim() ?? '';
    if (source.isEmpty) return null;
    return CoverConfig(
      source: source,
      focusX: _doubleOf(map['focusX'], 0.5).clamp(0.0, 1.0).toDouble(),
      focusY: _doubleOf(map['focusY'], 0.5).clamp(0.0, 1.0).toDouble(),
      zoom: _doubleOf(map['zoom'], 1).clamp(1.0, 3.0).toDouble(),
      ratio: _doubleOf(map['ratio'], 2 / 3).clamp(0.35, 3.0).toDouble(),
    );
  }
}

/// What a smart shelf collects. Every set field must match, so adding a source
/// to a category rule narrows it instead of widening it.
class SmartShelfRule {
  const SmartShelfRule({
    this.sourceId,
    this.tag,
    this.state,
    this.status,
    this.year,
    this.favoritesOnly = false,
  });

  final String? sourceId;
  final String? tag;
  final ReadingState? state;
  final MediaStatus? status;
  final int? year;
  final bool favoritesOnly;

  bool get isEmpty =>
      sourceId == null &&
      tag == null &&
      state == null &&
      status == null &&
      year == null &&
      !favoritesOnly;

  bool matches(LibraryEntry entry) {
    final media = entry.media;
    if (!media.inLibrary) return false;
    if (sourceId != null && media.ref.sourceId != sourceId) return false;
    if (tag != null && !_hasTag(media.tags, tag!)) return false;
    if (state != null && media.state != state) return false;
    if (status != null && media.status != status) return false;
    if (year != null && media.year != year) return false;
    if (favoritesOnly && !media.favorite) return false;
    return true;
  }

  Map<String, Object?> toJson() => {
        if (sourceId != null) 'sourceId': sourceId,
        if (tag != null) 'tag': tag,
        if (state != null) 'state': state!.name,
        if (status != null) 'status': status!.name,
        if (year != null) 'year': year,
        if (favoritesOnly) 'favoritesOnly': true,
      };

  static SmartShelfRule fromJson(Object? raw) {
    if (raw is! Map) return const SmartShelfRule();
    final map = Map<String, dynamic>.from(raw);
    final state = mediaStateByName(map['state']);
    final status = mediaStatusByName(map['status']);
    return SmartShelfRule(
      sourceId: _nonEmpty(map['sourceId']),
      tag: _nonEmpty(map['tag']),
      state: state == ReadingState.none ? null : state,
      status: status == MediaStatus.unknown ? null : status,
      year: _intOrNull(map['year']),
      favoritesOnly: map['favoritesOnly'] == true,
    );
  }

  String describe(
    AppLocalizations l10n, {
    String Function(String sourceId)? sourceName,
  }) {
    final parts = <String>[];
    if (sourceId != null) parts.add(sourceName?.call(sourceId!) ?? sourceId!);
    if (tag != null) parts.add(tag!);
    if (state != null) parts.add(stateLabel(l10n, state!));
    if (status != null) parts.add(statusLabel(l10n, status!));
    if (year != null) parts.add('$year');
    if (favoritesOnly) parts.add(l10n.filterFavorites);
    return parts.join(' · ');
  }
}

class SmartShelf {
  const SmartShelf({required this.id, required this.name, required this.rule});

  final String id;
  final String name;
  final SmartShelfRule rule;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'rule': rule.toJson(),
      };

  static SmartShelf? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final id = _nonEmpty(map['id']);
    final name = _nonEmpty(map['name']);
    if (id == null || name == null) return null;
    return SmartShelf(
      id: id,
      name: name,
      rule: SmartShelfRule.fromJson(map['rule']),
    );
  }
}

bool _hasTag(List<String> tags, String wanted) {
  for (final tag in tags) {
    if (tag == wanted) return true;
    if (tag.startsWith('$wanted/')) return true;
  }
  return false;
}

ReadingState mediaStateByName(Object? raw) {
  final name = raw is String ? raw : '';
  for (final state in ReadingState.values) {
    if (state.name == name) return state;
  }
  return ReadingState.none;
}

MediaStatus mediaStatusByName(Object? raw) {
  final name = raw is String ? raw : '';
  for (final status in MediaStatus.values) {
    if (status.name == name) return status;
  }
  return MediaStatus.unknown;
}

MediaKind mediaKindByName(Object? raw) {
  final name = raw is String ? raw : '';
  for (final kind in MediaKind.values) {
    if (kind.name == name) return kind;
  }
  return MediaKind.manga;
}

/// A category node in the path-based hierarchy. A category named
/// `Parent/Child` is a child of `Parent`; intermediate levels need no separate
/// stored category, so adding one child never creates an empty tab.
class CategoryNode {
  CategoryNode({
    required this.label,
    required this.path,
    required this.depth,
    this.summary,
  });

  final String label;
  final String path;
  final int depth;
  CategorySummary? summary;
  final List<CategoryNode> children = <CategoryNode>[];

  bool get hasChildren => children.isNotEmpty;

  String get categoryName => summary?.name ?? path;

  bool get hidden => summary?.hidden ?? false;

  int get totalCount {
    var total = summary?.count ?? 0;
    for (final child in children) {
      total += child.totalCount;
    }
    return total;
  }
}

List<CategoryNode> buildCategoryTree(List<CategorySummary> categories) {
  final roots = <CategoryNode>[];
  final byPath = <String, CategoryNode>{};
  for (final category in categories) {
    final segments = category.name
        .split('/')
        .map((segment) => segment.trim())
        .where((segment) => segment.isNotEmpty)
        .toList(growable: false);
    if (segments.isEmpty) continue;
    CategoryNode? parent;
    var path = '';
    for (var i = 0; i < segments.length; i++) {
      path = path.isEmpty ? segments[i] : '$path/${segments[i]}';
      var node = byPath[path];
      if (node == null) {
        node = CategoryNode(
          label: segments[i],
          path: path,
          depth: i,
          summary: i == segments.length - 1 ? category : null,
        );
        byPath[path] = node;
        if (parent == null) {
          roots.add(node);
        } else {
          parent.children.add(node);
        }
      } else if (i == segments.length - 1) {
        node.summary = category;
      }
      parent = node;
    }
  }
  return roots;
}

/// Flattens the visible part of the tree: a collapsed node keeps its row and
/// hides its descendants.
List<CategoryNode> visibleCategoryNodes(
  List<CategoryNode> roots,
  Set<String> collapsed,
) {
  final visible = <CategoryNode>[];
  void visit(CategoryNode node) {
    visible.add(node);
    if (collapsed.contains(node.path)) return;
    for (final child in node.children) {
      visit(child);
    }
  }

  for (final root in roots) {
    visit(root);
  }
  return visible;
}

/// One planned metadata change for the selected works. Unset flags mean the
/// field is left alone; a set rating with a null value clears the rating.
class BulkEditPlan {
  const BulkEditPlan({
    this.setState = false,
    this.state = ReadingState.none,
    this.setFavorite = false,
    this.favorite = false,
    this.addTags = const <String>[],
    this.removeTags = const <String>[],
    this.setRating = false,
    this.rating,
  });

  final bool setState;
  final ReadingState state;
  final bool setFavorite;
  final bool favorite;
  final List<String> addTags;
  final List<String> removeTags;
  final bool setRating;
  final int? rating;

  bool get isEmpty =>
      !setState &&
      !setFavorite &&
      addTags.isEmpty &&
      removeTags.isEmpty &&
      !setRating;

  List<String> applyTags(List<String> current) {
    final result = <String>[
      for (final tag in current)
        if (!removeTags.contains(tag)) tag,
    ];
    for (final tag in addTags) {
      if (!result.contains(tag)) result.add(tag);
    }
    return result;
  }

  List<String> describe(AppLocalizations l10n) {
    final parts = <String>[];
    if (setState) {
      parts.add(
        state == ReadingState.none
            ? '${l10n.bulkEditState}: ${l10n.bulkStateClear}'
            : '${l10n.bulkEditState}: ${stateLabel(l10n, state)}',
      );
    }
    if (setFavorite) {
      parts.add(
        favorite ? l10n.bulkEditFavoriteYes : l10n.bulkEditFavoriteNo,
      );
    }
    for (final tag in addTags) {
      parts.add('${l10n.bulkEditAddCategory}: $tag');
    }
    for (final tag in removeTags) {
      parts.add('${l10n.bulkEditRemoveCategory}: $tag');
    }
    if (setRating) {
      parts.add(
        rating == null
            ? l10n.ratingClear
            : '${l10n.ratingSheetTitle}: $rating ★',
      );
    }
    return parts.join('\n');
  }
}

/// A shared work shape for JSON and CSV exports. Light by design: titles,
/// status, progress and personal metadata, never the reading log or page marks.
class LibraryExportWork {
  const LibraryExportWork({
    required this.title,
    required this.sourceId,
    required this.sourceUrl,
    required this.kind,
    required this.status,
    required this.state,
    required this.favorite,
    required this.tags,
    required this.addedAt,
    required this.lastOpenedAt,
    required this.totalUnits,
    required this.completedUnits,
    this.author,
    this.personalRating,
  });

  final String title;
  final String? author;
  final String sourceId;
  final String sourceUrl;
  final MediaKind kind;
  final MediaStatus status;
  final ReadingState state;
  final bool favorite;
  final List<String> tags;
  final int addedAt;
  final int lastOpenedAt;
  final int totalUnits;
  final int completedUnits;
  final int? personalRating;

  factory LibraryExportWork.fromEntry(
    LibraryEntry entry, {
    int? personalRating,
  }) {
    final media = entry.media;
    return LibraryExportWork(
      title: media.displayTitle,
      author: media.author,
      sourceId: media.ref.sourceId,
      sourceUrl: media.ref.url,
      kind: media.kind,
      status: media.status,
      state: media.state,
      favorite: media.favorite,
      tags: List<String>.unmodifiable(media.tags),
      addedAt: media.addedAt,
      lastOpenedAt: media.lastOpenedAt,
      totalUnits: entry.totalUnits,
      completedUnits: entry.completedUnits,
      personalRating: personalRating,
    );
  }

  Map<String, Object?> toJson() => {
        'title': title,
        if (author != null && author!.trim().isNotEmpty) 'author': author,
        'sourceId': sourceId,
        'sourceUrl': sourceUrl,
        'kind': kind.name,
        'status': status.name,
        'readingState': state.name,
        'favorite': favorite,
        'tags': tags,
        'addedAt': addedAt,
        'lastOpenedAt': lastOpenedAt,
        'totalUnits': totalUnits,
        'completedUnits': completedUnits,
        if (personalRating != null) 'personalRating': personalRating,
      };

  static LibraryExportWork? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final title = _nonEmpty(map['title']);
    if (title == null) return null;
    final sourceId = _safeSourceId(map['sourceId']);
    final sourceUrl = _safeSourceUrl(map['sourceUrl'], title);
    final tags = <String>[];
    final rawTags = map['tags'];
    if (rawTags is List) {
      for (final item in rawTags) {
        final tag = _nonEmpty(item);
        if (tag != null && !tags.contains(tag)) tags.add(tag);
      }
    } else if (rawTags is String) {
      for (final tag in rawTags.split('|')) {
        final clean = tag.trim();
        if (clean.isNotEmpty && !tags.contains(clean)) tags.add(clean);
      }
    }
    final rating = _intOrNull(map['personalRating']);
    return LibraryExportWork(
      title: title,
      author: _nonEmpty(map['author']),
      sourceId: sourceId,
      sourceUrl: sourceUrl,
      kind: mediaKindByName(map['kind']),
      status: mediaStatusByName(map['status']),
      state: mediaStateByName(map['readingState'] ?? map['state']),
      favorite: map['favorite'] == true || map['favorite'] == 'true',
      tags: List.unmodifiable(tags),
      addedAt: (_intOrNull(map['addedAt']) ?? 0).clamp(0, 1 << 62).toInt(),
      lastOpenedAt: (_intOrNull(map['lastOpenedAt']) ?? 0).clamp(0, 1 << 62).toInt(),
      totalUnits: (_intOrNull(map['totalUnits']) ?? 0).clamp(0, 1000000).toInt(),
      completedUnits: (_intOrNull(map['completedUnits']) ?? 0).clamp(0, 1000000).toInt(),
      personalRating: rating == null ? null : rating.clamp(1, 5).toInt(),
    );
  }
}

String encodeLibraryJson(
  List<LibraryExportWork> works, {
  DateTime? now,
}) {
  final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  return const JsonEncoder.withIndent('  ').convert({
    'format': 'best-library',
    'version': 1,
    'exportedAt': stamp,
    'works': [for (final work in works) work.toJson()],
  });
}

const String libraryCsvHeader =
    'title,author,sourceId,sourceUrl,kind,status,readingState,favorite,tags,addedAt,lastOpenedAt,totalUnits,completedUnits,personalRating';

String encodeLibraryCsv(List<LibraryExportWork> works) {
  final buffer = StringBuffer()..writeln(libraryCsvHeader);
  for (final work in works) {
    buffer.writeln([
      _csvField(work.title),
      _csvField(work.author ?? ''),
      _csvField(work.sourceId),
      _csvField(work.sourceUrl),
      _csvField(work.kind.name),
      _csvField(work.status.name),
      _csvField(work.state.name),
      _csvField(work.favorite ? 'true' : 'false'),
      _csvField(work.tags.join('|')),
      _csvField('${work.addedAt}'),
      _csvField('${work.lastOpenedAt}'),
      _csvField('${work.totalUnits}'),
      _csvField('${work.completedUnits}'),
      _csvField(work.personalRating == null ? '' : '${work.personalRating}'),
    ].join(','));
  }
  return buffer.toString();
}

String _csvField(String value) {
  if (value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

class LibraryImportResult {
  const LibraryImportResult(this.works, {this.valid = true});

  final List<LibraryExportWork> works;
  final bool valid;

  bool get isEmpty => works.isEmpty;
}

/// Reads either a JSON export (object with `works`, or a bare list) or the CSV
/// format exported by [encodeLibraryCsv].
LibraryImportResult decodeLibraryImport(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return const LibraryImportResult(<LibraryExportWork>[]);
  if (text.startsWith('{') || text.startsWith('[')) {
    try {
      final decoded = jsonDecode(text);
      final list = decoded is Map
          ? decoded['works']
          : decoded;
      if (list is! List) {
        return const LibraryImportResult(<LibraryExportWork>[], valid: false);
      }
      final works = <LibraryExportWork>[];
      for (final item in list) {
        final work = LibraryExportWork.fromJson(item);
        if (work != null) works.add(work);
      }
      return LibraryImportResult(List.unmodifiable(works));
    } catch (_) {
      return const LibraryImportResult(<LibraryExportWork>[], valid: false);
    }
  }
  try {
    final rows = _parseCsv(text);
    if (rows.isEmpty) {
      return const LibraryImportResult(<LibraryExportWork>[], valid: false);
    }
    final header = rows.first
        .map((cell) => cell.trim().toLowerCase())
        .toList(growable: false);
    final titleIndex = header.indexOf('title');
    if (titleIndex < 0) {
      return const LibraryImportResult(<LibraryExportWork>[], valid: false);
    }
    final index = <String, int>{
      for (var i = 0; i < header.length; i++) header[i]: i,
    };
    String cell(List<String> row, String name) {
      final at = index[name];
      if (at == null || at < 0 || at >= row.length) return '';
      return row[at].trim();
    }

    final works = <LibraryExportWork>[];
    for (final row in rows.skip(1)) {
      final title = cell(row, 'title');
      if (title.isEmpty) continue;
      final tags = <String>{
        for (final tag in cell(row, 'tags').split('|'))
          if (tag.trim().isNotEmpty) tag.trim(),
      };
      final favorite = cell(row, 'favorite').toLowerCase();
      final rating = int.tryParse(cell(row, 'personalrating'));
      works.add(
        LibraryExportWork.fromJson({
          'title': title,
          'author': cell(row, 'author'),
          'sourceId': cell(row, 'sourceid'),
          'sourceUrl': cell(row, 'sourceurl'),
          'kind': cell(row, 'kind'),
          'status': cell(row, 'status'),
          'readingState': cell(row, 'readingstate'),
          'favorite': favorite == 'true' || favorite == 'yes' || favorite == '1',
          'tags': tags.toList(growable: false),
          'addedAt': int.tryParse(cell(row, 'addedat')) ?? 0,
          'lastOpenedAt': int.tryParse(cell(row, 'lastopenedat')) ?? 0,
          'totalUnits': int.tryParse(cell(row, 'totalunits')) ?? 0,
          'completedUnits': int.tryParse(cell(row, 'completedunits')) ?? 0,
          'personalRating': rating,
        })!,
      );
    }
    return LibraryImportResult(List.unmodifiable(works));
  } catch (_) {
    return const LibraryImportResult(<LibraryExportWork>[], valid: false);
  }
}

List<List<String>> _parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var index = 0;
  while (index < text.length) {
    final char = text[index];
    if (inQuotes) {
      if (char == '"') {
        if (index + 1 < text.length && text[index + 1] == '"') {
          field.write('"');
          index += 2;
          continue;
        }
        inQuotes = false;
      } else {
        field.write(char);
      }
      index++;
      continue;
    }
    if (char == '"') {
      inQuotes = true;
      index++;
      continue;
    }
    if (char == ',') {
      row.add(field.toString());
      field.clear();
      index++;
      continue;
    }
    if (char == '\r' || char == '\n') {
      if (char == '\r' &&
          index + 1 < text.length &&
          text[index + 1] == '\n') {
        index++;
      }
      row.add(field.toString());
      field.clear();
      if (row.any((value) => value.isNotEmpty)) rows.add(row);
      row = <String>[];
      index++;
      continue;
    }
    field.write(char);
    index++;
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    if (row.any((value) => value.isNotEmpty)) rows.add(row);
  }
  return rows;
}

String relativeLibraryDate(
  AppLocalizations l10n,
  int epochMillis, {
  DateTime? now,
}) {
  if (epochMillis <= 0) return '';
  final current = now ?? DateTime.now();
  final date = DateTime.fromMillisecondsSinceEpoch(epochMillis);
  final days = DateTime.utc(current.year, current.month, current.day)
      .difference(DateTime.utc(date.year, date.month, date.day))
      .inDays;
  if (days <= 0) return l10n.historyToday;
  if (days == 1) return l10n.historyYesterday;
  if (days < 30) return l10n.historyDaysAgo(days);
  return shortDate(epochMillis);
}

String _safeSourceId(Object? raw) {
  final value = raw is String ? raw.trim() : '';
  if (value.isEmpty || value.contains('::')) return 'imported';
  return value;
}

String _safeSourceUrl(Object? raw, String title) {
  final value = raw is String ? raw.trim() : '';
  if (value.isNotEmpty) return value;
  return 'imported://${Uri.encodeComponent(title)}';
}

String? _nonEmpty(Object? raw) {
  if (raw is! String) return null;
  final clean = raw.trim();
  return clean.isEmpty ? null : clean;
}

int? _intOrNull(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

double _doubleOf(Object? raw, double fallback) {
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw) ?? fallback;
  return fallback;
}


/// Keeps only the works a smart shelf's rule matches.
List<LibraryEntry> filterSmartShelf(
  List<LibraryEntry> entries,
  SmartShelf? shelf,
) {
  if (shelf == null) return entries;
  return entries
      .where((entry) => shelf.rule.matches(entry))
      .toList(growable: false);
}

/// Rating filter: null = any, 0 = unrated, 1–5 = at least that many stars.
List<LibraryEntry> filterByPersonalRating(
  List<LibraryEntry> entries,
  Map<String, int> ratings,
  int? minimum,
) {
  if (minimum == null) return entries;
  if (minimum <= 0) {
    return entries
        .where((entry) => !ratings.containsKey(entry.media.id))
        .toList(growable: false);
  }
  return entries
      .where((entry) => (ratings[entry.media.id] ?? 0) >= minimum)
      .toList(growable: false);
}

/// Stable personal-rating order; ties keep their previous shelf order.
List<LibraryEntry> sortByPersonalRating(
  List<LibraryEntry> entries,
  Map<String, int> ratings, {
  required bool descending,
}) {
  final order = <String, int>{
    for (var i = 0; i < entries.length; i++) entries[i].media.id: i,
  };
  final sorted = List<LibraryEntry>.of(entries);
  sorted.sort((a, b) {
    final ra = ratings[a.media.id] ?? 0;
    final rb = ratings[b.media.id] ?? 0;
    final byRating = descending ? rb.compareTo(ra) : ra.compareTo(rb);
    if (byRating != 0) return byRating;
    return (order[a.media.id] ?? 0).compareTo(order[b.media.id] ?? 0);
  });
  return sorted;
}

bool isFinishedEntry(LibraryEntry entry) =>
    entry.totalUnits > 0 && entry.completedUnits >= entry.totalUnits;

/// A single uppercase/digit index letter for a title, or `#` when the work has
/// no usable leading letter.
String libraryIndexLetter(String title) {
  final clean = title.trim();
  if (clean.isEmpty) return '#';
  final first = String.fromCharCode(clean.runes.first).toUpperCase();
  final code = first.runes.first;
  final isAsciiLetter = (code >= 65 && code <= 90);
  final isArabicLetter = (code >= 0x0621 && code <= 0x064A);
  if (isAsciiLetter || isArabicLetter) return first;
  if (code >= 48 && code <= 57) return '#';
  return '#';
}

/// First index for each index letter in display order.
Map<String, int> libraryIndexPositions(List<LibraryEntry> entries) {
  final positions = <String, int>{};
  for (var i = 0; i < entries.length; i++) {
    final letter = libraryIndexLetter(entries[i].media.displayTitle);
    positions.putIfAbsent(letter, () => i);
  }
  return positions;
}
