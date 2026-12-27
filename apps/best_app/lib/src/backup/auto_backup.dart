import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Writes timestamped automatic backups into one folder and rotates old ones.
abstract final class AutoBackupStore {
  static const String _prefix = 'best-auto-';

  static Future<File> write(
    String document, {
    required Directory directory,
    int keep = 3,
  }) async {
    await directory.create(recursive: true);
    final stamp = DateTime.now().toUtc().millisecondsSinceEpoch;
    final file = File(p.join(directory.path, '$_prefix$stamp.json'));
    await file.writeAsString(document, flush: true);
    await rotate(directory, keep: keep);
    return file;
  }

  /// Keeps the newest [keep] files, deleting the rest. Never throws: a failed
  /// prune must not turn a finished backup into a failure.
  static Future<void> rotate(Directory directory, {required int keep}) async {
    final limit = keep < 1 ? 1 : keep;
    try {
      if (!await directory.exists()) return;
      final files = <File>[];
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name.startsWith(_prefix) && name.endsWith('.json')) {
          files.add(entity);
        }
      }
      files.sort((a, b) => b.path.compareTo(a.path));
      for (final file in files.skip(limit)) {
        try {
          await file.delete();
        } catch (_) {
          // Another writer may have rotated it already.
        }
      }
    } catch (_) {
      // Directory listing is best effort.
    }
  }

  static Future<DateTime?> newest(Directory directory) async {
    try {
      if (!await directory.exists()) return null;
      File? latest;
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (!name.startsWith(_prefix) || !name.endsWith('.json')) continue;
        if (latest == null || entity.path.compareTo(latest.path) > 0) {
          latest = entity;
        }
      }
      if (latest == null) return null;
      final stat = await latest.stat();
      return stat.modified;
    } catch (_) {
      return null;
    }
  }

  static String fileLabel(File file) => p.basename(file.path);
}

/// Reads/writes the small JSON object keeping the last auto-backup stamp.
abstract final class AutoBackupStamp {
  static int? read(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is int ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}
