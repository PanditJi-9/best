import 'dart:io';
import 'dart:isolate';

import '../native/best_rust_bridge.dart';
import 'archive_repair.dart';
import 'document_models.dart';
import 'document_parsers.dart';

/// Small files parse within a frame or two; anything bigger is read on another
/// isolate so the interface keeps drawing.
const int _backgroundThreshold = 512 * 1024;

bool isLargeDocument(String path) {
  try {
    return File(path).lengthSync() > _backgroundThreshold;
  } catch (_) {
    return false;
  }
}

// These are top-level on purpose: a closure built inside a State would drag
// the widget into the isolate message and fail to send.

Future<RustEpubVolume?> readTxtVolume(
  String path, {
  String? fallbackTitle,
}) async {
  if (!isLargeDocument(path)) {
    return readTxtVolumeSync(path, fallbackTitle: fallbackTitle);
  }
  return Isolate.run(
    () => readTxtVolumeSync(path, fallbackTitle: fallbackTitle),
  );
}

Future<RustEpubVolume?> openEpubVolumeAsync(
  String path, {
  String? fallbackTitle,
}) async {
  if (!isLargeDocument(path)) {
    return parseEpubFileSync(path, fallbackTitle: fallbackTitle);
  }
  return Isolate.run(
    () => parseEpubFileSync(path, fallbackTitle: fallbackTitle),
  );
}

Future<({String title, String? author})> readLocalDocumentMetadataAsync(
  String path,
  LocalDocKind kind,
) async {
  if (!isLargeDocument(path)) {
    return readLocalDocumentMetadataSync(path, kind);
  }
  return Isolate.run(() => readLocalDocumentMetadataSync(path, kind));
}

Future<ArchiveRepairReport> repairArchive({
  required String path,
  required LocalDocKind kind,
}) async {
  if (!isLargeDocument(path)) {
    return repairArchiveSync(path: path, kind: kind);
  }
  return Isolate.run(() => repairArchiveSync(path: path, kind: kind));
}
