import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../services/engine_interfaces.dart';

/// Real SQLite implementation (`best_v2.db`, WAL mode) implementing [LibraryRepository].
/// Can later be swapped for Rust `best_store` without touching UI screens.
class SqfliteLibraryRepository implements LibraryRepository {
  SqfliteLibraryRepository({Database? database}) : _db = database;

  Database? _db;

  Future<Database> _database() async {
    if (_db != null) return _db!;
    final String dir = await getDatabasesPath();
    final String dbPath = p.join(dir, 'best_v2.db');
    _db = await openDatabase(
      dbPath,
      version: 1,
      onConfigure: (Database db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        try {
          await db.rawQuery('PRAGMA journal_mode = WAL');
        } catch (_) {
          // Some older Android devices reject WAL on certain mounts; ignore.
        }
      },
      onCreate: (Database db, int version) async {
        await db.execute('''
          CREATE TABLE library_series (
            id TEXT PRIMARY KEY,
            source_id TEXT NOT NULL,
            remote_id TEXT NOT NULL,
            title TEXT NOT NULL,
            alt_title TEXT,
            cover_url TEXT,
            cover_local_path TEXT,
            synopsis TEXT,
            author TEXT,
            status TEXT,
            added_at_ms INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL,
            local_archive_path TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE reading_progress (
            series_id TEXT PRIMARY KEY,
            chapter_id TEXT NOT NULL,
            chapter_title TEXT NOT NULL,
            page_index INTEGER NOT NULL,
            page_count INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE reading_history (
            id TEXT PRIMARY KEY,
            series_id TEXT NOT NULL,
            source_id TEXT NOT NULL,
            remote_series_id TEXT NOT NULL,
            series_title TEXT NOT NULL,
            cover_url TEXT,
            chapter_id TEXT NOT NULL,
            chapter_title TEXT NOT NULL,
            page_index INTEGER NOT NULL,
            page_count INTEGER NOT NULL,
            read_at_ms INTEGER NOT NULL,
            local_archive_path TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE downloaded_chapters (
            chapter_id TEXT PRIMARY KEY,
            series_id TEXT NOT NULL,
            series_title TEXT NOT NULL,
            chapter_title TEXT NOT NULL,
            local_dir TEXT NOT NULL,
            page_count INTEGER NOT NULL,
            byte_size INTEGER NOT NULL,
            downloaded_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE translation_cache (
            cache_key TEXT PRIMARY KEY,
            payload_json TEXT NOT NULL,
            updated_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE reading_sessions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            day_key TEXT NOT NULL,
            series_id TEXT NOT NULL,
            chapter_id TEXT NOT NULL,
            duration_seconds INTEGER NOT NULL,
            pages_read INTEGER NOT NULL,
            ended_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE token_usage (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            provider TEXT NOT NULL,
            model TEXT NOT NULL,
            prompt_tokens INTEGER NOT NULL,
            completion_tokens INTEGER NOT NULL,
            recorded_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE custom_sources (
            id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            name TEXT NOT NULL,
            url TEXT NOT NULL,
            added_at_ms INTEGER NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  static String _dayKey(DateTime dt) {
    final DateTime utc = dt.toUtc();
    final String m = utc.month.toString().padLeft(2, '0');
    final String d = utc.day.toString().padLeft(2, '0');
    return '${utc.year}-$m-$d';
  }

  @override
  Future<void> upsertSeries(LibrarySeriesRecord series) async {
    final Database db = await _database();
    await db.insert(
      'library_series',
      series.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> removeSeries(String seriesId) async {
    final Database db = await _database();
    await db.delete(
      'library_series',
      where: 'id = ?',
      whereArgs: <Object?>[seriesId],
    );
  }

  @override
  Future<List<LibrarySeriesRecord>> listLibrary() async {
    final Database db = await _database();
    final List<Map<String, Object?>> rows = await db.query(
      'library_series',
      orderBy: 'updated_at_ms DESC',
    );
    return rows.map(LibrarySeriesRecord.fromMap).toList(growable: false);
  }

  @override
  Future<bool> isInLibrary(String seriesId) async {
    final Database db = await _database();
    final List<Map<String, Object?>> rows = await db.query(
      'library_series',
      columns: <String>['id'],
      where: 'id = ?',
      whereArgs: <Object?>[seriesId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  @override
  Future<void> saveProgress(ReadingProgressRecord progress) async {
    final Database db = await _database();
    await db.insert(
      'reading_progress',
      progress.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<ReadingProgressRecord?> getProgress(String seriesId) async {
    final Database db = await _database();
    final List<Map<String, Object?>> rows = await db.query(
      'reading_progress',
      where: 'series_id = ?',
      whereArgs: <Object?>[seriesId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ReadingProgressRecord.fromMap(rows.first);
  }

  @override
  Future<void> recordHistory(HistoryEntryRecord entry) async {
    final Database db = await _database();
    await db.insert(
      'reading_history',
      entry.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<HistoryEntryRecord>> listHistory({int limit = 100}) async {
    final Database db = await _database();
    final List<Map<String, Object?>> rows = await db.query(
      'reading_history',
      orderBy: 'read_at_ms DESC',
      limit: limit,
    );
    return rows.map(HistoryEntryRecord.fromMap).toList(growable: false);
  }

  @override
  Future<void> clearHistory() async {
    final Database db = await _database();
    await db.delete('reading_history');
  }

  @override
  Future<void> recordDownload(DownloadedChapterRecord record) async {
    final Database db = await _database();
    await db.insert(
      'downloaded_chapters',
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<DownloadedChapterRecord>> listDownloads() async {
    final Database db = await _database();
    final List<Map<String, Object?>> rows = await db.query(
      'downloaded_chapters',
      orderBy: 'downloaded_at_ms DESC',
    );
    return rows.map(DownloadedChapterRecord.fromMap).toList(growable: false);
  }

  @override
  Future<DownloadedChapterRecord?> getDownload(String chapterId) async {
    final Database db = await _database();
    final List<Map<String, Object?>> rows = await db.query(
      'downloaded_chapters',
      where: 'chapter_id = ?',
      whereArgs: <Object?>[chapterId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DownloadedChapterRecord.fromMap(rows.first);
  }

  @override
  Future<void> deleteDownload(String chapterId) async {
    final Database db = await _database();
    await db.delete(
      'downloaded_chapters',
      where: 'chapter_id = ?',
      whereArgs: <Object?>[chapterId],
    );
  }

  @override
  Future<List<TranslatedBubble>?> getPageTranslation(String cacheKey) async {
    final Database db = await _database();
    final List<Map<String, Object?>> rows = await db.query(
      'translation_cache',
      where: 'cache_key = ?',
      whereArgs: <Object?>[cacheKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final String raw = rows.first['payload_json'] as String? ?? '[]';
    final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(
          (Map<String, dynamic> m) =>
              TranslatedBubble.fromJson(Map<String, Object?>.from(m)),
        )
        .toList(growable: false);
  }

  @override
  Future<void> savePageTranslation(
    String cacheKey,
    List<TranslatedBubble> bubbles,
  ) async {
    final Database db = await _database();
    final String payload = jsonEncode(
      bubbles.map((TranslatedBubble b) => b.toJson()).toList(growable: false),
    );
    await db.insert('translation_cache', <String, Object?>{
      'cache_key': cacheKey,
      'payload_json': payload,
      'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> recordReadingSession({
    required String seriesId,
    required String chapterId,
    required int durationSeconds,
    required int pagesRead,
    required DateTime endedAt,
  }) async {
    if (durationSeconds <= 0 && pagesRead <= 0) return;
    final Database db = await _database();
    await db.insert('reading_sessions', <String, Object?>{
      'day_key': _dayKey(endedAt),
      'series_id': seriesId,
      'chapter_id': chapterId,
      'duration_seconds': durationSeconds,
      'pages_read': pagesRead,
      'ended_at_ms': endedAt.millisecondsSinceEpoch,
    });
  }

  @override
  Future<List<DailyReadingStat>> getDailyStats({int days = 28}) async {
    final Database db = await _database();
    final List<Map<String, Object?>> rows = await db.rawQuery(
      '''
      SELECT day_key,
             SUM(duration_seconds) AS total_sec,
             SUM(pages_read) AS total_pages,
             COUNT(DISTINCT chapter_id) AS total_chapters
      FROM reading_sessions
      GROUP BY day_key
      ORDER BY day_key DESC
      LIMIT ?
    ''',
      <Object?>[days],
    );
    return rows
        .map(
          (Map<String, Object?> r) => DailyReadingStat(
            dayKey: r['day_key'] as String? ?? '',
            durationSeconds: (r['total_sec'] as num?)?.toInt() ?? 0,
            pagesRead: (r['total_pages'] as num?)?.toInt() ?? 0,
            chaptersTouched: (r['total_chapters'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<void> recordTokenUsage(TokenUsageRecord usage) async {
    final Database db = await _database();
    await db.insert('token_usage', usage.toMap());
  }

  @override
  Future<List<TokenUsageRecord>> listTokenUsage() async {
    final Database db = await _database();
    final List<Map<String, Object?>> rows = await db.query(
      'token_usage',
      orderBy: 'recorded_at_ms DESC',
    );
    return rows.map(TokenUsageRecord.fromMap).toList(growable: false);
  }

  @override
  Future<List<CustomSourceRecord>> listCustomSources() async {
    final Database db = await _database();
    final List<Map<String, Object?>> rows = await db.query(
      'custom_sources',
      orderBy: 'added_at_ms DESC',
    );
    return rows.map(CustomSourceRecord.fromMap).toList(growable: false);
  }

  @override
  Future<void> upsertCustomSource(CustomSourceRecord source) async {
    final Database db = await _database();
    await db.insert(
      'custom_sources',
      source.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteCustomSource(String id) async {
    final Database db = await _database();
    await db.delete(
      'custom_sources',
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  @override
  Future<Map<String, Object?>> exportSnapshotJson() async {
    final List<LibrarySeriesRecord> lib = await listLibrary();
    final List<HistoryEntryRecord> history = await listHistory(limit: 500);
    final List<CustomSourceRecord> sources = await listCustomSources();
    final Database db = await _database();
    final List<Map<String, Object?>> progressRows = await db.query(
      'reading_progress',
    );
    // API keys are strictly excluded from backups by default.
    return <String, Object?>{
      'format': 'best.backup.v2',
      'exported_at_ms': DateTime.now().millisecondsSinceEpoch,
      'library': lib.map((LibrarySeriesRecord s) => s.toMap()).toList(),
      'progress': progressRows,
      'history': history.map((HistoryEntryRecord h) => h.toMap()).toList(),
      'custom_sources': sources
          .map((CustomSourceRecord c) => c.toMap())
          .toList(),
    };
  }

  @override
  Future<void> importSnapshotJson(Map<String, Object?> snapshot) async {
    final Database db = await _database();
    await db.transaction((Transaction txn) async {
      final List<dynamic> lib =
          snapshot['library'] as List<dynamic>? ?? <dynamic>[];
      for (final dynamic item in lib) {
        if (item is Map) {
          await txn.insert(
            'library_series',
            Map<String, Object?>.from(item),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
      final List<dynamic> prog =
          snapshot['progress'] as List<dynamic>? ?? <dynamic>[];
      for (final dynamic item in prog) {
        if (item is Map) {
          await txn.insert(
            'reading_progress',
            Map<String, Object?>.from(item),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
      final List<dynamic> hist =
          snapshot['history'] as List<dynamic>? ?? <dynamic>[];
      for (final dynamic item in hist) {
        if (item is Map) {
          await txn.insert(
            'reading_history',
            Map<String, Object?>.from(item),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
      final List<dynamic> srcs =
          snapshot['custom_sources'] as List<dynamic>? ?? <dynamic>[];
      for (final dynamic item in srcs) {
        if (item is Map) {
          await txn.insert(
            'custom_sources',
            Map<String, Object?>.from(item),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
    });
  }
}

/// Deterministic in-memory repository used only inside unit/widget tests.
class InMemoryLibraryRepository implements LibraryRepository {
  final Map<String, LibrarySeriesRecord> _library =
      <String, LibrarySeriesRecord>{};
  final Map<String, ReadingProgressRecord> _progress =
      <String, ReadingProgressRecord>{};
  final List<HistoryEntryRecord> _history = <HistoryEntryRecord>[];
  final Map<String, DownloadedChapterRecord> _downloads =
      <String, DownloadedChapterRecord>{};
  final Map<String, List<TranslatedBubble>> _translations =
      <String, List<TranslatedBubble>>{};
  final List<({String dayKey, String chapterId, int sec, int pages})>
  _sessions = <({String dayKey, String chapterId, int sec, int pages})>[];
  final List<TokenUsageRecord> _tokens = <TokenUsageRecord>[];
  final Map<String, CustomSourceRecord> _sources =
      <String, CustomSourceRecord>{};

  @override
  Future<void> upsertSeries(LibrarySeriesRecord series) async =>
      _library[series.id] = series;

  @override
  Future<void> removeSeries(String seriesId) async => _library.remove(seriesId);

  @override
  Future<List<LibrarySeriesRecord>> listLibrary() async =>
      _library.values.toList(growable: false);

  @override
  Future<bool> isInLibrary(String seriesId) async =>
      _library.containsKey(seriesId);

  @override
  Future<void> saveProgress(ReadingProgressRecord progress) async =>
      _progress[progress.seriesId] = progress;

  @override
  Future<ReadingProgressRecord?> getProgress(String seriesId) async =>
      _progress[seriesId];

  @override
  Future<void> recordHistory(HistoryEntryRecord entry) async {
    _history.removeWhere((HistoryEntryRecord h) => h.id == entry.id);
    _history.insert(0, entry);
  }

  @override
  Future<List<HistoryEntryRecord>> listHistory({int limit = 100}) async =>
      _history.take(limit).toList(growable: false);

  @override
  Future<void> clearHistory() async => _history.clear();

  @override
  Future<void> recordDownload(DownloadedChapterRecord record) async =>
      _downloads[record.chapterId] = record;

  @override
  Future<List<DownloadedChapterRecord>> listDownloads() async =>
      _downloads.values.toList(growable: false);

  @override
  Future<DownloadedChapterRecord?> getDownload(String chapterId) async =>
      _downloads[chapterId];

  @override
  Future<void> deleteDownload(String chapterId) async =>
      _downloads.remove(chapterId);

  @override
  Future<List<TranslatedBubble>?> getPageTranslation(String cacheKey) async =>
      _translations[cacheKey];

  @override
  Future<void> savePageTranslation(
    String cacheKey,
    List<TranslatedBubble> bubbles,
  ) async => _translations[cacheKey] = bubbles;

  @override
  Future<void> recordReadingSession({
    required String seriesId,
    required String chapterId,
    required int durationSeconds,
    required int pagesRead,
    required DateTime endedAt,
  }) async {
    final DateTime utc = endedAt.toUtc();
    final String key =
        '${utc.year}-${utc.month.toString().padLeft(2, '0')}-${utc.day.toString().padLeft(2, '0')}';
    _sessions.add((
      dayKey: key,
      chapterId: chapterId,
      sec: durationSeconds,
      pages: pagesRead,
    ));
  }

  @override
  Future<List<DailyReadingStat>> getDailyStats({int days = 28}) async {
    final Map<String, ({int sec, int pages, Set<String> chapters})> agg =
        <String, ({int sec, int pages, Set<String> chapters})>{};
    for (final ({String dayKey, String chapterId, int sec, int pages}) s
        in _sessions) {
      final ({int sec, int pages, Set<String> chapters}) prev =
          agg[s.dayKey] ?? (sec: 0, pages: 0, chapters: <String>{});
      prev.chapters.add(s.chapterId);
      agg[s.dayKey] = (
        sec: prev.sec + s.sec,
        pages: prev.pages + s.pages,
        chapters: prev.chapters,
      );
    }
    return agg.entries
        .map(
          (MapEntry<String, ({int sec, int pages, Set<String> chapters})> e) =>
              DailyReadingStat(
                dayKey: e.key,
                durationSeconds: e.value.sec,
                pagesRead: e.value.pages,
                chaptersTouched: e.value.chapters.length,
              ),
        )
        .take(days)
        .toList(growable: false);
  }

  @override
  Future<void> recordTokenUsage(TokenUsageRecord usage) async =>
      _tokens.add(usage);

  @override
  Future<List<TokenUsageRecord>> listTokenUsage() async =>
      List<TokenUsageRecord>.unmodifiable(_tokens);

  @override
  Future<List<CustomSourceRecord>> listCustomSources() async =>
      _sources.values.toList(growable: false);

  @override
  Future<void> upsertCustomSource(CustomSourceRecord source) async =>
      _sources[source.id] = source;

  @override
  Future<void> deleteCustomSource(String id) async => _sources.remove(id);

  @override
  Future<Map<String, Object?>> exportSnapshotJson() async => <String, Object?>{
    'format': 'best.backup.v2',
    'library': _library.values
        .map((LibrarySeriesRecord s) => s.toMap())
        .toList(),
    'progress': _progress.values
        .map((ReadingProgressRecord p) => p.toMap())
        .toList(),
    'history': _history.map((HistoryEntryRecord h) => h.toMap()).toList(),
    'custom_sources': _sources.values
        .map((CustomSourceRecord c) => c.toMap())
        .toList(),
  };

  @override
  Future<void> importSnapshotJson(Map<String, Object?> snapshot) async {
    final List<dynamic> lib =
        snapshot['library'] as List<dynamic>? ?? <dynamic>[];
    for (final dynamic item in lib) {
      if (item is Map) {
        final LibrarySeriesRecord s = LibrarySeriesRecord.fromMap(
          Map<String, Object?>.from(item),
        );
        _library[s.id] = s;
      }
    }
  }
}
