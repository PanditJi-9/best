import 'package:sqflite_common/sqlite_api.dart';

/// Owns the schema and nothing else.
///
/// The factory is injected so the same schema runs on a phone (`sqflite`) and
/// in a plain Dart test (`sqflite_common_ffi`). This package never imports
/// Flutter, which keeps every storage rule testable on CI without a device.
class AppDatabase {
  AppDatabase._(this.db);

  static const int schemaVersion = 12;
  static const String fileName = 'best.db';

  final Database db;

  static Future<AppDatabase> open({
    required DatabaseFactory factory,
    required String path,
  }) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await _create(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await _createDownloads(db);
          }
          if (oldVersion < 3) {
            await _addDownloadBytes(db);
          }
          if (oldVersion < 4) {
            await _addShelfColumns(db);
            await _createActivity(db);
          }
          if (oldVersion < 5) {
            await _addUnitMemo(db);
          }
          if (oldVersion < 6) {
            await _addMediaMemo(db);
          }
          if (oldVersion < 7) {
            await _addMediaRating(db);
          }
          if (oldVersion < 8) {
            await _createOcrCache(db);
          }
          if (oldVersion < 9) {
            await _addProgressStarted(db);
          }
          if (oldVersion < 10) {
            await _addUnitFirstSeen(db);
          }
          if (oldVersion < 11) {
            await _addDownloadsMediaStatusIndex(db);
          }
          if (oldVersion < 12) {
            await _upgradeToV12(db);
          }
        },
      ),
    );
    return AppDatabase._(db);
  }

  static Future<void> _create(Database db) async {
    await db.execute('''
      CREATE TABLE media (
        id TEXT PRIMARY KEY,
        source_id TEXT NOT NULL,
        url TEXT NOT NULL,
        title TEXT NOT NULL,
        native_title TEXT,
        cover_url TEXT,
        synopsis TEXT,
        author TEXT,
        kind TEXT NOT NULL,
        status TEXT NOT NULL,
        year INTEGER,
        genres TEXT NOT NULL DEFAULT '[]',
        rating REAL,
        memo TEXT NOT NULL DEFAULT '',
        in_library INTEGER NOT NULL DEFAULT 0,
        favorite INTEGER NOT NULL DEFAULT 0,
        state TEXT NOT NULL DEFAULT 'none',
        tags TEXT NOT NULL DEFAULT '[]',
        added_at INTEGER NOT NULL DEFAULT 0,
        last_opened_at INTEGER NOT NULL DEFAULT 0,
        UNIQUE (source_id, url)
      )
    ''');

    await db.execute('''
      CREATE TABLE unit (
        id TEXT PRIMARY KEY,
        media_id TEXT NOT NULL REFERENCES media(id) ON DELETE CASCADE,
        url TEXT NOT NULL,
        kind TEXT NOT NULL,
        number REAL NOT NULL,
        title TEXT NOT NULL,
        published_at INTEGER NOT NULL DEFAULT 0,
        page_count INTEGER NOT NULL DEFAULT 0,
        memo TEXT NOT NULL DEFAULT '',
        first_seen_at INTEGER NOT NULL DEFAULT 0,
        language TEXT NOT NULL DEFAULT '',
        UNIQUE (media_id, url)
      )
    ''');

    await db.execute('''
      CREATE TABLE progress (
        unit_id TEXT PRIMARY KEY REFERENCES unit(id) ON DELETE CASCADE,
        position INTEGER NOT NULL DEFAULT 0,
        total INTEGER NOT NULL DEFAULT 0,
        completed INTEGER NOT NULL DEFAULT 0,
        started INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');

    await _createDownloads(db);
    await _createActivity(db);
    await _createOcrCache(db);

    await db.execute('CREATE INDEX media_library ON media (in_library, title)');
    await db.execute('CREATE INDEX unit_media ON unit (media_id, number)');
    await db.execute(
      'CREATE INDEX unit_first_seen ON unit (first_seen_at DESC)',
    );
    await db
        .execute('CREATE INDEX progress_recent ON progress (updated_at DESC)');
  }

  /// extensions-lib `memo` travels with a chapter so sources that keep their
  /// manga path there can build a page list from a stored chapter.
  ///
  /// Guarded because a partial or hand-made database may not have a `unit`
  /// table at all; a migration must not turn that into an open failure.
  static Future<void> _addUnitMemo(Database db) async {
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'unit'",
    );
    if (tables.isEmpty) return;
    final columns = await db.rawQuery('PRAGMA table_info(unit)');
    if (columns.any((row) => row['name'] == 'memo')) return;
    await db.execute(
      "ALTER TABLE unit ADD COLUMN memo TEXT NOT NULL DEFAULT ''",
    );
  }

  /// Version 10 marks chapters that appear after a work is already on the
  /// shelf. Existing rows stay at zero: an upgrade must not present a whole
  /// back catalogue as new.
  static Future<void> _addUnitFirstSeen(Database db) async {
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'unit'",
    );
    if (tables.isEmpty) return;
    final columns = await db.rawQuery('PRAGMA table_info(unit)');
    if (columns.any((row) => row['name'] == 'first_seen_at')) return;
    await db.execute(
      'ALTER TABLE unit ADD COLUMN first_seen_at INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS unit_first_seen '
      'ON unit (first_seen_at DESC)',
    );
  }

  static Future<void> _addProgressStarted(Database db) async {
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'progress'",
    );
    if (tables.isEmpty) return;
    final columns = await db.rawQuery('PRAGMA table_info(progress)');
    if (columns.any((row) => row['name'] == 'started')) return;
    await db.execute(
        'ALTER TABLE progress ADD COLUMN started INTEGER NOT NULL DEFAULT 0');
    await db.execute(
        'UPDATE progress SET started = 1 WHERE position > 0 OR completed = 1');
  }

  /// The work-level counterpart of `unit.memo`: Madara-derived sources keep the
  /// canonical manga path on the catalogue card and build chapter and page
  /// URLs from it, so it must outlive the catalogue screen.
  static Future<void> _addMediaMemo(Database db) async {
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'media'",
    );
    if (tables.isEmpty) return;
    final columns = await db.rawQuery('PRAGMA table_info(media)');
    if (columns.any((row) => row['name'] == 'memo')) return;
    await db.execute(
      "ALTER TABLE media ADD COLUMN memo TEXT NOT NULL DEFAULT ''",
    );
  }

  /// A source score on a 0–10 scale. `NULL` means the source does not rate
  /// works, which is different from a score of zero.
  static Future<void> _addMediaRating(Database db) async {
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'media'",
    );
    if (tables.isEmpty) return;
    final columns = await db.rawQuery('PRAGMA table_info(media)');
    if (columns.any((row) => row['name'] == 'rating')) return;
    await db.execute('ALTER TABLE media ADD COLUMN rating REAL');
  }

  static Future<void> _createDownloads(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS downloads (
        unit_id TEXT PRIMARY KEY,
        media_id TEXT NOT NULL,
        source_id TEXT NOT NULL,
        media_url TEXT NOT NULL,
        unit_url TEXT NOT NULL,
        media_title TEXT NOT NULL,
        unit_title TEXT NOT NULL,
        total INTEGER NOT NULL DEFAULT 0,
        completed INTEGER NOT NULL DEFAULT 0,
        bytes INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL,
        error TEXT,
        directory TEXT,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS downloads_recent ON downloads (updated_at DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS downloads_media_status ON downloads (media_id, status)',
    );
  }

  static Future<void> _addDownloadsMediaStatusIndex(Database db) async {
    final tables = await db.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'downloads' LIMIT 1",
    );
    if (tables.isEmpty) {
      return;
    }
    await db.execute(
      'CREATE INDEX IF NOT EXISTS downloads_media_status ON downloads (media_id, status)',
    );
  }

  /// Version 12 records source chapter language on `unit` and clears legacy
  /// OCR cache rows created by older destructive cleanup/polisher rules.
  static Future<void> _upgradeToV12(Database db) async {
    final unitTables = await db.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'unit' LIMIT 1",
    );
    if (unitTables.isNotEmpty) {
      final columns = await db.rawQuery('PRAGMA table_info(unit)');
      if (!columns.any((column) => column['name'] == 'language')) {
        await db.execute(
          "ALTER TABLE unit ADD COLUMN language TEXT NOT NULL DEFAULT ''",
        );
      }
    }
    final ocrTables = await db.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'ocr_cache' LIMIT 1",
    );
    if (ocrTables.isNotEmpty) {
      await db.execute('DELETE FROM ocr_cache');
    }
  }

  /// Version 4 adds the person's own plan and lists to a work.
  static Future<void> _addShelfColumns(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(media)');
    final names = columns.map((column) => column['name']).toSet();
    if (!names.contains('state')) {
      await db.execute(
        "ALTER TABLE media ADD COLUMN state TEXT NOT NULL DEFAULT 'none'",
      );
    }
    if (!names.contains('tags')) {
      await db.execute(
        "ALTER TABLE media ADD COLUMN tags TEXT NOT NULL DEFAULT '[]'",
      );
    }
  }

  /// One row per local day of reading. Small enough to keep forever: a year of
  /// daily use is a few hundred rows.
  static Future<void> _createActivity(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS activity (
        day TEXT PRIMARY KEY,
        pages INTEGER NOT NULL DEFAULT 0,
        minutes INTEGER NOT NULL DEFAULT 0,
        units INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  /// Version 2 shipped without byte accounting. A fresh install already has
  /// the column; an upgrade adds it in place.
  static Future<void> _addDownloadBytes(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(downloads)');
    final hasBytes = columns.any((column) => column['name'] == 'bytes');
    if (!hasBytes) {
      await db.execute(
        'ALTER TABLE downloads ADD COLUMN bytes INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  static Future<void> _createOcrCache(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ocr_cache (
        unit_id TEXT NOT NULL,
        page_index INTEGER NOT NULL,
        page_url TEXT,
        image_width INTEGER NOT NULL DEFAULT 0,
        image_height INTEGER NOT NULL DEFAULT 0,
        bubbles_json TEXT NOT NULL,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (unit_id, page_index)
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS ocr_cache_unit ON ocr_cache (unit_id, page_index)',
    );
  }

  Future<void> close() => db.close();
}
