import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'document_models.dart';
import 'document_parsers.dart';
import 'document_store.dart';
import 'zip_document.dart';

/// Resolves the user's Downloads folder without a platform file picker.
Future<String> defaultDownloadsPath() async {
  try {
    final dir = await getDownloadsDirectory();
    if (dir != null && dir.path.isNotEmpty) return dir.path;
  } catch (_) {}
  for (final candidate in <String>[
    '/storage/emulated/0/Download',
    '/sdcard/Download',
  ]) {
    if (Directory(candidate).existsSync()) return candidate;
  }
  return '/storage/emulated/0/Download';
}

/// Lists EPUB / CBZ / TXT files directly inside [folderPath], naturally sorted.
List<String> listDocumentFilesInFolder(
  String folderPath, {
  bool recursive = false,
  int maxFiles = 500,
}) {
  final dir = Directory(folderPath);
  if (!dir.existsSync()) return const <String>[];
  final result = <String>[];
  void visit(Directory current, int depth) {
    if (result.length >= maxFiles) return;
    List<FileSystemEntity> children;
    try {
      children = current.listSync(followLinks: false);
    } catch (_) {
      return;
    }
    children.sort(
      (FileSystemEntity a, FileSystemEntity b) =>
          naturalCompareStrings(a.path, b.path),
    );
    for (final entity in children) {
      if (result.length >= maxFiles) break;
      final name = entity.path.split('/').last;
      if (name.isEmpty || name.startsWith('.')) continue;
      if (entity is File) {
        if (localDocKindFromPath(entity.path) != null) {
          result.add(entity.path);
        }
      } else if (recursive && entity is Directory && depth < 2) {
        visit(entity, depth + 1);
      }
    }
  }

  visit(dir, 0);
  return result;
}

/// Registers every not-yet-known EPUB / CBZ / TXT file in [folderPath] onto
/// the local bookshelf. Returns the number of newly added documents.
Future<int> scanFolderIntoRepository(
  DocumentRepository repo,
  String folderPath, {
  bool updateFolder = false,
  bool recursive = false,
}) async {
  final files = listDocumentFilesInFolder(folderPath, recursive: recursive);
  final fresh = <LocalDocument>[];
  final now = DateTime.now().millisecondsSinceEpoch;
  for (final path in files) {
    if (repo.documentByPath(path) != null) continue;
    final kind = localDocKindFromPath(path);
    if (kind == null) continue;
    final meta = readLocalDocumentMetadataSync(path, kind);
    var size = 0;
    try {
      size = File(path).lengthSync();
    } catch (_) {
      size = 0;
    }
    fresh.add(
      LocalDocument(
        id: documentIdForPath(path),
        path: path,
        kind: kind,
        title: meta.title,
        author: meta.author,
        sizeBytes: size,
        addedAt: now,
      ),
    );
  }
  if (fresh.isNotEmpty) await repo.upsertDocuments(fresh);

  final current = repo.linkedFolder;
  if (updateFolder ||
      (current != null && current.path == folderPath)) {
    await repo.setLinkedFolder(
      LinkedFolder(path: folderPath, lastScanAt: now),
    );
  }
  return fresh.length;
}

/// Rescans the linked folder, if any. [missing] is true when the linked
/// path no longer exists (for example an unmounted SD card).
Future<({int added, bool missing})> syncLinkedFolder(
  DocumentRepository repo,
) async {
  final folder = repo.linkedFolder;
  if (folder == null) return (added: 0, missing: false);
  if (!Directory(folder.path).existsSync()) {
    return (added: 0, missing: true);
  }
  try {
    final added = await scanFolderIntoRepository(
      repo,
      folder.path,
      updateFolder: true,
    );
    return (added: added, missing: false);
  } catch (_) {
    return (added: 0, missing: false);
  }
}
