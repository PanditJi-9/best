import 'dart:io';

import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// How old a row must be before the cleanup tool offers it.
const Duration downloadOldFinishedAge = Duration(days: 30);
const Duration downloadOldUnfinishedAge = Duration(days: 7);

/// Preview of what the storage cleanup tool can safely remove (M49). Sizes are
/// measured from disk without deleting anything.
class StorageCleanupReport {
  const StorageCleanupReport({
    required this.tempBytes,
    required this.tempItems,
    required this.orphanBytes,
    required this.orphanFolders,
    required this.oldBytes,
    required this.oldTasks,
  });

  final int tempBytes;
  final int tempItems;
  final int orphanBytes;
  final List<String> orphanFolders;
  final int oldBytes;
  final List<DownloadTask> oldTasks;

  bool get isEmpty =>
      tempItems == 0 && orphanFolders.isEmpty && oldTasks.isEmpty;
}

class StorageCleanupOutcome {
  const StorageCleanupOutcome({
    required this.freedBytes,
    required this.removedItems,
    required this.failures,
  });

  final int freedBytes;
  final int removedItems;
  final int failures;
}

Future<Directory?> _appTempDirectory() async {
  try {
    return await getTemporaryDirectory();
  } catch (_) {
    // Without a platform temp directory there is nothing safe to offer for
    // temporary-file cleanup; the rest of the report still works.
    return null;
  }
}

String _normalizePath(String path) => p.normalize(p.absolute(path));

Future<int> _entitySize(FileSystemEntity entity) async {
  try {
    if (entity is File) return await entity.length();
    if (entity is Directory) return await _directorySize(entity);
  } on FileSystemException {
    // A file may vanish while scanning; count it as zero rather than failing.
  }
  return 0;
}

Future<int> _directorySize(Directory directory) async {
  var total = 0;
  try {
    if (!await directory.exists()) return 0;
    await for (final entity
        in directory.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      try {
        total += await entity.length();
      } on FileSystemException {
        // Skip files removed while scanning.
      }
    }
  } on FileSystemException {
    // Directory may be deleted by the queue mid-scan.
  }
  return total;
}

bool _isInside(String root, String path) {
  if (root == path) return false;
  return p.isWithin(root, path);
}

/// Scans the app temp directory, the download root and stored task rows.
///
/// Only direct children of the app temp directory are considered, the download
/// root itself is never counted as temp, and orphan folders are only direct
/// children of the download root that no stored task references.
Future<StorageCleanupReport> scanDownloadStorage({
  required Directory downloadRoot,
  required List<DownloadTask> tasks,
  DateTime? now,
  Directory? tempDirectory,
}) async {
  final moment = now ?? DateTime.now();
  final rootPath = _normalizePath(downloadRoot.path);
  final tempRoot = tempDirectory ?? await _appTempDirectory();

  var tempBytes = 0;
  var tempItems = 0;
  if (tempRoot != null) {
    final tempPath = _normalizePath(tempRoot.path);
    try {
      if (await tempRoot.exists() && tempPath != rootPath) {
        await for (final entity in tempRoot.list(followLinks: false)) {
          final entryPath = _normalizePath(entity.path);
          if (entryPath == rootPath ||
              _isInside(rootPath, entryPath) ||
              _isInside(entryPath, rootPath)) {
            continue;
          }
          final size = await _entitySize(entity);
          if (entity is File || size > 0) {
            tempBytes += size;
            tempItems++;
          }
        }
      }
    } on FileSystemException {
      // An unreadable temp folder leaves the count at zero.
    }
  }

  final referenced = <String>{
    for (final task in tasks)
      if (task.directory != null && task.directory!.isNotEmpty)
        _normalizePath(task.directory!),
  };
  final orphans = <String>[];
  var orphanBytes = 0;
  try {
    if (await downloadRoot.exists()) {
      await for (final entity in downloadRoot.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final path = _normalizePath(entity.path);
        if (!_isInside(rootPath, path) || referenced.contains(path)) continue;
        orphans.add(path);
        orphanBytes += await _directorySize(Directory(path));
      }
    }
  } on FileSystemException {
    // A missing root means no orphan folders to report.
  }

  final oldTasks = <DownloadTask>[];
  var oldBytes = 0;
  for (final task in tasks) {
    if (task.updatedAt <= 0) continue;
    final age = moment.difference(
      DateTime.fromMillisecondsSinceEpoch(task.updatedAt),
    );
    final isOld = (task.isFinished && age >= downloadOldFinishedAge) ||
        ((task.isPaused || task.isFailed) && age >= downloadOldUnfinishedAge);
    if (!isOld) continue;
    oldTasks.add(task);
    if (task.bytes > 0) oldBytes += task.bytes;
  }

  return StorageCleanupReport(
    tempBytes: tempBytes,
    tempItems: tempItems,
    orphanBytes: orphanBytes,
    orphanFolders: List.unmodifiable(orphans),
    oldBytes: oldBytes,
    oldTasks: List.unmodifiable(oldTasks),
  );
}

/// Deletes only the categories the person checked in the preview dialog.
///
/// Orphan paths are re-validated to be inside [downloadRoot], temp entries
/// inside the app temp directory, and old downloads go through the manager so
/// their rows and bytes are removed together.
Future<StorageCleanupOutcome> deleteSelectedStorage({
  required StorageCleanupReport report,
  required bool temp,
  required bool orphans,
  required bool old,
  required Directory downloadRoot,
  required DownloadManager manager,
  Directory? tempDirectory,
}) async {
  var freedBytes = 0;
  var removedItems = 0;
  var failures = 0;

  if (temp) {
    final tempRoot = tempDirectory ?? await _appTempDirectory();
    if (tempRoot != null) {
      final rootPath = _normalizePath(downloadRoot.path);
      final tempPath = _normalizePath(tempRoot.path);
      if (tempPath != rootPath) {
        try {
          if (await tempRoot.exists()) {
            await for (final entity in tempRoot.list(followLinks: false)) {
              final entryPath = _normalizePath(entity.path);
              if (entryPath == rootPath ||
                  _isInside(rootPath, entryPath) ||
                  _isInside(entryPath, rootPath)) {
                continue;
              }
              final size = await _entitySize(entity);
              try {
                await entity.delete(recursive: entity is Directory);
                freedBytes += size;
                removedItems++;
              } on FileSystemException {
                failures++;
              }
            }
          }
        } on FileSystemException {
          failures++;
        }
      }
    }
  }

  if (orphans) {
    final rootPath = _normalizePath(downloadRoot.path);
    for (final path in report.orphanFolders) {
      final normalized = _normalizePath(path);
      if (!_isInside(rootPath, normalized)) {
        failures++;
        continue;
      }
      final directory = Directory(normalized);
      try {
        if (!await directory.exists()) continue;
        final size = await _directorySize(directory);
        await directory.delete(recursive: true);
        freedBytes += size;
        removedItems++;
      } on FileSystemException {
        failures++;
      }
    }
  }

  if (old) {
    for (final task in report.oldTasks) {
      try {
        await manager.cancel(task.unitId);
        freedBytes += task.bytes > 0 ? task.bytes : 0;
        removedItems++;
      } catch (_) {
        failures++;
      }
    }
  }

  return StorageCleanupOutcome(
    freedBytes: freedBytes,
    removedItems: removedItems,
    failures: failures,
  );
}
