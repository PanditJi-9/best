import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'document_models.dart';

/// Persistent store for the local EPUB/CBZ/TXT bookshelf: book records,
/// reading positions, named bookmarks, highlights/notes, per-book layouts,
/// linked folder and JSON backup/restore. Every write is best-effort: a
/// missing preference store keeps the session in memory instead of failing.
class DocumentRepository {
  DocumentRepository.fromPrefs(this._prefs);

  static const String _docsKey = 'best_local_docs_v1';
  static const String _folderKey = 'best_local_folder_v1';
  static const String _statePrefix = 'best_local_doc_state_v1_';
  static const String backupFormat = 'best-local-library';
  static const int backupVersion = 1;

  final SharedPreferences? _prefs;
  final Map<String, LocalDocument> _docs = <String, LocalDocument>{};
  final Map<String, DocumentState> _states = <String, DocumentState>{};
  bool _docsLoaded = false;

  static Future<DocumentRepository> load() async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {
      prefs = null;
    }
    return DocumentRepository.fromPrefs(prefs);
  }

  bool get isPersistent => _prefs != null;

  void _ensureDocsLoaded() {
    if (_docsLoaded) return;
    _docsLoaded = true;
    final raw = _prefs?.getString(_docsKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final Object? item in decoded) {
          final doc = LocalDocument.fromJson(item);
          if (doc != null) _docs[doc.id] = doc;
        }
      }
    } catch (_) {
      // Corrupt index: start clean; book files and states stay untouched.
    }
  }

  Future<void> _saveDocs() async {
    final prefs = _prefs;
    if (prefs == null) return;
    final list = _docs.values.map((LocalDocument d) => d.toJson()).toList();
    await prefs.setString(_docsKey, jsonEncode(list));
  }

  List<LocalDocument> get documents {
    _ensureDocsLoaded();
    final list = _docs.values.toList();
    list.sort((LocalDocument a, LocalDocument b) {
      final aTime = a.lastOpenedAt ?? a.addedAt;
      final bTime = b.lastOpenedAt ?? b.addedAt;
      return bTime.compareTo(aTime);
    });
    return list;
  }

  LocalDocument? documentById(String id) {
    _ensureDocsLoaded();
    return _docs[id];
  }

  LocalDocument? documentByPath(String path) {
    _ensureDocsLoaded();
    final id = documentIdForPath(path);
    return _docs[id];
  }

  Future<void> upsertDocument(LocalDocument doc) async {
    _ensureDocsLoaded();
    _docs[doc.id] = doc;
    await _saveDocs();
  }

  Future<void> upsertDocuments(Iterable<LocalDocument> docs) async {
    _ensureDocsLoaded();
    for (final doc in docs) {
      _docs[doc.id] = doc;
    }
    await _saveDocs();
  }

  /// Registers or refreshes a document that was just opened.
  Future<LocalDocument> touchDocument({
    required String path,
    required LocalDocKind kind,
    String? title,
    String? author,
    int? totalUnits,
    int? sizeBytes,
  }) async {
    _ensureDocsLoaded();
    final id = documentIdForPath(path);
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = _docs[id];
    var measuredSize = sizeBytes;
    if (measuredSize == null) {
      try {
        measuredSize = File(path).lengthSync();
      } catch (_) {
        measuredSize = existing?.sizeBytes ?? 0;
      }
    }
    final fallbackTitle = title?.trim().isNotEmpty == true
        ? title!.trim()
        : path.split('/').last;
    final doc = LocalDocument(
      id: id,
      path: path,
      kind: kind,
      title: fallbackTitle,
      author: author ?? existing?.author,
      sizeBytes: measuredSize,
      addedAt: existing?.addedAt ?? now,
      lastOpenedAt: now,
      totalUnits: totalUnits ?? existing?.totalUnits,
    );
    _docs[id] = doc;
    await _saveDocs();
    return doc;
  }

  Future<void> removeDocument(String id) async {
    _ensureDocsLoaded();
    _docs.remove(id);
    await _saveDocs();
  }

  /// Reading state for [id]; an unsaved state returns [DocumentState.empty].
  DocumentState stateFor(String id) {
    final cached = _states[id];
    if (cached != null) return cached;
    final raw = _prefs?.getString('$_statePrefix$id');
    if (raw == null || raw.isEmpty) return DocumentState.empty;
    final map = decodeJsonMap(raw);
    if (map == null) return DocumentState.empty;
    final state = DocumentState.fromJson(map);
    _states[id] = state;
    return state;
  }

  Future<void> saveState(String id, DocumentState state) async {
    _states[id] = state;
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await prefs.setString('$_statePrefix$id', jsonEncode(state.toJson()));
    } catch (_) {}
  }

  LinkedFolder? get linkedFolder {
    final raw = _prefs?.getString(_folderKey);
    if (raw == null || raw.isEmpty) return null;
    final map = decodeJsonMap(raw);
    if (map == null) return null;
    return LinkedFolder.fromJson(map);
  }

  Future<void> setLinkedFolder(LinkedFolder? folder) async {
    final prefs = _prefs;
    if (prefs == null) return;
    if (folder == null) {
      await prefs.remove(_folderKey);
    } else {
      await prefs.setString(_folderKey, jsonEncode(folder.toJson()));
    }
  }

  Iterable<String> _allStateIds() sync* {
    final ids = <String>{..._docs.keys, ..._states.keys};
    final prefs = _prefs;
    if (prefs != null) {
      try {
        for (final key in prefs.getKeys()) {
          if (key.startsWith(_statePrefix)) {
            ids.add(key.substring(_statePrefix.length));
          }
        }
      } catch (_) {}
    }
    yield* ids;
  }

  Map<String, DocumentState> allStates() {
    final result = <String, DocumentState>{};
    for (final id in _allStateIds()) {
      final state = stateFor(id);
      if (state.hasSavedState ||
          state.bookmarks.isNotEmpty ||
          state.notes.isNotEmpty) {
        result[id] = state;
      }
    }
    return result;
  }

  bool get hasBackupContent {
    _ensureDocsLoaded();
    if (_docs.isNotEmpty) return true;
    return allStates().isNotEmpty;
  }

  /// Builds the local library backup document.
  String exportBackupJson() {
    _ensureDocsLoaded();
    final now = DateTime.now().millisecondsSinceEpoch;
    final states = allStates();
    final payload = <String, dynamic>{
      'format': backupFormat,
      'version': backupVersion,
      'exportedAt': now,
      'folder': linkedFolder?.toJson(),
      'documents': _docs.values.map((LocalDocument d) => d.toJson()).toList(),
      'states': <String, dynamic>{
        for (final entry in states.entries)
          entry.key: entry.value.toJson(),
      },
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Merges a backup JSON string. Newer positions win and bookmarks/notes
  /// are unioned by id; existing files on disk are never touched.
  Future<LibraryImportResult> importBackupJson(String raw) async {
    _ensureDocsLoaded();
    final map = decodeJsonMap(raw);
    if (map == null || map['format'] != backupFormat) {
      throw const FormatException('invalid backup');
    }
    final version = map['version'];
    if (version is! num || version.toInt() > backupVersion) {
      throw const FormatException('unsupported backup version');
    }
    var importedDocs = 0;
    var importedBookmarks = 0;
    var importedNotes = 0;
    final now = DateTime.now().millisecondsSinceEpoch;

    final rawDocs = map['documents'];
    if (rawDocs is List) {
      for (final Object? item in rawDocs) {
        final incoming = LocalDocument.fromJson(item);
        if (incoming == null) continue;
        final existing = _docs[incoming.id];
        if (existing == null) {
          _docs[incoming.id] = incoming.copyWith(
            addedAt: incoming.addedAt > 0 ? incoming.addedAt : now,
          );
          importedDocs++;
        } else {
          final existingTime = existing.lastOpenedAt ?? 0;
          final incomingTime = incoming.lastOpenedAt ?? 0;
          _docs[incoming.id] = existing.copyWith(
            title: existing.title.trim().isEmpty ? incoming.title : null,
            author: existing.author ?? incoming.author,
            sizeBytes: existing.sizeBytes > 0
                ? existing.sizeBytes
                : incoming.sizeBytes,
            totalUnits: existing.totalUnits ?? incoming.totalUnits,
            lastOpenedAt:
                incomingTime > existingTime ? incomingTime : existingTime,
          );
        }
      }
    }

    var mergedAnyState = false;
    final rawStates = map['states'];
    if (rawStates is Map) {
      for (final entry in rawStates.entries) {
        final id = entry.key.toString();
        final incomingMap = entry.value;
        if (incomingMap is! Map) continue;
        final incoming = DocumentState.fromJson(Map<String, dynamic>.from(
          incomingMap.map((Object? k, Object? v) => MapEntry(k.toString(), v)),
        ));
        final existing = stateFor(id);
        final merged = _mergeStates(existing, incoming);
        final existingNoteIds = existing.notes.map((DocumentNote n) => n.id).toSet();
        final existingBookmarkIds =
            existing.bookmarks.map((DocumentBookmark b) => b.id).toSet();
        final existingUpdated = existing.updatedAt;
        for (final note in merged.notes) {
          if (incoming.notes.any((DocumentNote n) => n.id == note.id) &&
              !existingNoteIds.contains(note.id)) {
            importedNotes++;
          }
        }
        for (final bookmark in merged.bookmarks) {
          if (incoming.bookmarks.any((DocumentBookmark b) => b.id == bookmark.id) &&
              !existingBookmarkIds.contains(bookmark.id)) {
            importedBookmarks++;
          }
        }
        if (merged.updatedAt != existingUpdated ||
            merged.bookmarks.length != existing.bookmarks.length ||
            merged.notes.length != existing.notes.length) {
          mergedAnyState = true;
          await saveState(id, merged);
        }
      }
    }

    final folder = LinkedFolder.fromJson(map['folder']);
    if (folder != null) {
      final current = linkedFolder;
      if (current == null || folder.lastScanAt > current.lastScanAt) {
        await setLinkedFolder(folder);
      }
    }

    await _saveDocs();
    return LibraryImportResult(
      documents: importedDocs,
      bookmarks: importedBookmarks,
      notes: importedNotes,
    );
  }

  DocumentState _mergeStates(DocumentState existing, DocumentState incoming) {
    final useIncomingProgress = incoming.updatedAt > existing.updatedAt;
    final bookmarkIds = <String>{
      ...existing.bookmarks.map((DocumentBookmark b) => b.id),
    };
    final bookmarks = <DocumentBookmark>[...existing.bookmarks];
    for (final bookmark in incoming.bookmarks) {
      if (!bookmarkIds.contains(bookmark.id)) {
        bookmarkIds.add(bookmark.id);
        bookmarks.add(bookmark);
      }
    }
    final noteIds = <String>{...existing.notes.map((DocumentNote n) => n.id)};
    final notes = <DocumentNote>[...existing.notes];
    for (final note in incoming.notes) {
      if (!noteIds.contains(note.id)) {
        noteIds.add(note.id);
        notes.add(note);
      } else {
        final index = notes.indexWhere((DocumentNote n) => n.id == note.id);
        final current = notes[index];
        final currentTime = current.updatedAt > 0
            ? current.updatedAt
            : current.createdAt;
        final incomingTime =
            note.updatedAt > 0 ? note.updatedAt : note.createdAt;
        if (incomingTime > currentTime) notes[index] = note;
      }
    }
    return DocumentState(
      position: useIncomingProgress ? incoming.position : existing.position,
      fraction: useIncomingProgress ? incoming.fraction : existing.fraction,
      bookmarks: bookmarks,
      notes: notes,
      layout: useIncomingProgress && incoming.layout != null
          ? incoming.layout
          : existing.layout ?? incoming.layout,
      updatedAt: useIncomingProgress ? incoming.updatedAt : existing.updatedAt,
      textAlign: useIncomingProgress && incoming.textAlign != null
          ? incoming.textAlign
          : existing.textAlign ?? incoming.textAlign,
      textWidth: useIncomingProgress && incoming.textWidth != null
          ? incoming.textWidth
          : existing.textWidth ?? incoming.textWidth,
    );
  }
}
