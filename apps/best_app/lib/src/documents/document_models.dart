import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;

/// Kind of a local document supported by the EPUB / CBZ / local bookshelf.
enum LocalDocKind { epub, cbz, txt }

LocalDocKind? localDocKindFromPath(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.epub')) return LocalDocKind.epub;
  if (lower.endsWith('.cbz') || lower.endsWith('.zip')) {
    return LocalDocKind.cbz;
  }
  if (lower.endsWith('.txt')) return LocalDocKind.txt;
  return null;
}

LocalDocKind? localDocKindFromName(String? name) {
  if (name == null) return null;
  for (final kind in LocalDocKind.values) {
    if (kind.name == name) return kind;
  }
  return null;
}

/// CBZ page layout, persisted per book.
enum CbzLayoutMode { single, twoPage, continuous, widthFit }

CbzLayoutMode cbzLayoutFromName(String? name) {
  for (final mode in CbzLayoutMode.values) {
    if (mode.name == name) return mode;
  }
  return CbzLayoutMode.single;
}

/// Stable, preference-key-safe identifier for a local file path.
String documentIdForPath(String path) =>
    crypto.sha1.convert(utf8.encode(path)).toString();

int _entryCounter = 0;

String newDocumentEntryId() =>
    '${DateTime.now().microsecondsSinceEpoch}_${_entryCounter++}';

int _asInt(Object? value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

double _asDouble(Object? value, [double fallback = 0]) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? fallback;
  return fallback;
}

String _asString(Object? value, [String fallback = '']) {
  if (value == null) return fallback;
  return value.toString();
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        entry.key.toString(): entry.value,
    };
  }
  return <String, dynamic>{};
}

List<dynamic> _asList(Object? value) {
  if (value is List) return value;
  return const <dynamic>[];
}

/// A named, colored reading bookmark.
class DocumentBookmark {
  const DocumentBookmark({
    required this.id,
    required this.name,
    required this.color,
    required this.position,
    this.fraction = 0,
    this.chapterTitle = '',
    this.createdAt = 0,
  });

  final String id;
  final String name;

  /// ARGB color value chosen from the bookmark palette.
  final int color;

  /// Chapter index for EPUB/TXT, page index for CBZ.
  final int position;

  /// Scroll fraction inside the chapter (EPUB/TXT).
  final double fraction;

  final String chapterTitle;
  final int createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'color': color,
        'position': position,
        'fraction': fraction,
        'chapterTitle': chapterTitle,
        'createdAt': createdAt,
      };

  static DocumentBookmark fromJson(Map<String, dynamic> json) =>
      DocumentBookmark(
        id: _asString(json['id'], newDocumentEntryId()),
        name: _asString(json['name']),
        color: _asInt(json['color'], 0xFFF25B4C),
        position: _asInt(json['position']),
        fraction: _asDouble(json['fraction']).clamp(0.0, 1.0).toDouble(),
        chapterTitle: _asString(json['chapterTitle']),
        createdAt: _asInt(json['createdAt']),
      );
}

/// A highlight / note attached to a chapter paragraph or a CBZ page.
class DocumentNote {
  const DocumentNote({
    required this.id,
    required this.text,
    required this.color,
    required this.position,
    this.quote = '',
    this.paragraphIndex = -1,
    this.fraction = 0,
    this.chapterTitle = '',
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  final String id;
  final String text;
  final int color;

  /// Chapter index for EPUB/TXT, page index for CBZ.
  final int position;

  /// Highlighted / selected text, or empty for a plain note.
  final String quote;

  /// Paragraph index for EPUB/TXT; -1 for CBZ page notes.
  final int paragraphIndex;

  final double fraction;
  final String chapterTitle;
  final int createdAt;
  final int updatedAt;

  bool get isPageNote => paragraphIndex < 0;

  DocumentNote copyWith({
    String? text,
    int? color,
    String? quote,
    String? chapterTitle,
    int? updatedAt,
  }) =>
      DocumentNote(
        id: id,
        text: text ?? this.text,
        color: color ?? this.color,
        position: position,
        quote: quote ?? this.quote,
        paragraphIndex: paragraphIndex,
        fraction: fraction,
        chapterTitle: chapterTitle ?? this.chapterTitle,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'text': text,
        'color': color,
        'position': position,
        'quote': quote,
        'paragraphIndex': paragraphIndex,
        'fraction': fraction,
        'chapterTitle': chapterTitle,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  static DocumentNote fromJson(Map<String, dynamic> json) => DocumentNote(
        id: _asString(json['id'], newDocumentEntryId()),
        text: _asString(json['text']),
        color: _asInt(json['color'], 0xFFF25B4C),
        position: _asInt(json['position']),
        quote: _asString(json['quote']),
        paragraphIndex: _asInt(json['paragraphIndex'], -1),
        fraction: _asDouble(json['fraction']).clamp(0.0, 1.0).toDouble(),
        chapterTitle: _asString(json['chapterTitle']),
        createdAt: _asInt(json['createdAt']),
        updatedAt: _asInt(json['updatedAt']),
      );
}

/// Persisted reading state for one local document.
class DocumentState {
  const DocumentState({
    this.position = 0,
    this.fraction = 0,
    this.bookmarks = const <DocumentBookmark>[],
    this.notes = const <DocumentNote>[],
    this.layout,
    this.updatedAt = 0,
    this.textAlign,
    this.textWidth,
  });

  static const DocumentState empty = DocumentState();

  /// Chapter index (EPUB/TXT) or page index (CBZ).
  final int position;
  final double fraction;
  final List<DocumentBookmark> bookmarks;
  final List<DocumentNote> notes;

  /// [CbzLayoutMode.name] for CBZ books.
  final String? layout;
  final int updatedAt;

  /// TXT text alignment: `start` or `justify`.
  final String? textAlign;

  /// TXT max text width in logical pixels.
  final double? textWidth;

  bool get hasSavedState => updatedAt > 0;

  DocumentState copyWith({
    int? position,
    double? fraction,
    List<DocumentBookmark>? bookmarks,
    List<DocumentNote>? notes,
    String? layout,
    int? updatedAt,
    String? textAlign,
    double? textWidth,
  }) =>
      DocumentState(
        position: position ?? this.position,
        fraction: fraction ?? this.fraction,
        bookmarks: bookmarks ?? this.bookmarks,
        notes: notes ?? this.notes,
        layout: layout ?? this.layout,
        updatedAt: updatedAt ?? this.updatedAt,
        textAlign: textAlign ?? this.textAlign,
        textWidth: textWidth ?? this.textWidth,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'position': position,
        'fraction': fraction,
        'bookmarks': bookmarks.map((DocumentBookmark b) => b.toJson()).toList(),
        'notes': notes.map((DocumentNote n) => n.toJson()).toList(),
        'layout': layout,
        'updatedAt': updatedAt,
        'textAlign': textAlign,
        'textWidth': textWidth,
      };

  static DocumentState fromJson(Map<String, dynamic> json) => DocumentState(
        position: _asInt(json['position']),
        fraction: _asDouble(json['fraction']).clamp(0.0, 1.0).toDouble(),
        bookmarks: <DocumentBookmark>[
          for (final Object? raw in _asList(json['bookmarks']))
            if (raw is Map) DocumentBookmark.fromJson(_asMap(raw)),
        ],
        notes: <DocumentNote>[
          for (final Object? raw in _asList(json['notes']))
            if (raw is Map) DocumentNote.fromJson(_asMap(raw)),
        ],
        layout: json['layout']?.toString(),
        updatedAt: _asInt(json['updatedAt']),
        textAlign: json['textAlign']?.toString(),
        textWidth: json['textWidth'] == null
            ? null
            : _asDouble(json['textWidth'], 720),
      );
}

/// A local EPUB / CBZ / TXT file registered on the local bookshelf.
class LocalDocument {
  const LocalDocument({
    required this.id,
    required this.path,
    required this.kind,
    required this.title,
    this.author,
    this.sizeBytes = 0,
    this.addedAt = 0,
    this.lastOpenedAt,
    this.totalUnits,
  });

  final String id;
  final String path;
  final LocalDocKind kind;
  final String title;
  final String? author;
  final int sizeBytes;
  final int addedAt;
  final int? lastOpenedAt;

  /// Page count for CBZ or chapter count for EPUB/TXT when known.
  final int? totalUnits;

  LocalDocument copyWith({
    String? title,
    String? author,
    int? sizeBytes,
    int? addedAt,
    int? lastOpenedAt,
    int? totalUnits,
  }) =>
      LocalDocument(
        id: id,
        path: path,
        kind: kind,
        title: title ?? this.title,
        author: author ?? this.author,
        sizeBytes: sizeBytes ?? this.sizeBytes,
        addedAt: addedAt ?? this.addedAt,
        lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
        totalUnits: totalUnits ?? this.totalUnits,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'path': path,
        'kind': kind.name,
        'title': title,
        'author': author,
        'sizeBytes': sizeBytes,
        'addedAt': addedAt,
        'lastOpenedAt': lastOpenedAt,
        'totalUnits': totalUnits,
      };

  static LocalDocument? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = _asMap(raw);
    final path = _asString(json['path']);
    if (path.isEmpty) return null;
    final kind =
        localDocKindFromName(json['kind']?.toString()) ?? localDocKindFromPath(path);
    if (kind == null) return null;
    return LocalDocument(
      id: _asString(json['id'], documentIdForPath(path)),
      path: path,
      kind: kind,
      title: _asString(json['title'], path.split('/').last),
      author: json['author']?.toString(),
      sizeBytes: _asInt(json['sizeBytes']),
      addedAt: _asInt(json['addedAt']),
      lastOpenedAt: json['lastOpenedAt'] == null
          ? null
          : _asInt(json['lastOpenedAt']),
      totalUnits:
          json['totalUnits'] == null ? null : _asInt(json['totalUnits']),
    );
  }
}

/// A linked local folder whose new books are imported automatically.
class LinkedFolder {
  const LinkedFolder({required this.path, this.lastScanAt = 0});

  final String path;
  final int lastScanAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'path': path,
        'lastScanAt': lastScanAt,
      };

  static LinkedFolder? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = _asMap(raw);
    final path = _asString(json['path']);
    if (path.isEmpty) return null;
    return LinkedFolder(
      path: path,
      lastScanAt: _asInt(json['lastScanAt']),
    );
  }
}

/// Result of importing a local library backup.
class LibraryImportResult {
  const LibraryImportResult({
    required this.documents,
    required this.bookmarks,
    required this.notes,
  });

  final int documents;
  final int bookmarks;
  final int notes;
}

/// Parses a JSON object safely.
Map<String, dynamic>? decodeJsonMap(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
  } catch (_) {}
  return null;
}
