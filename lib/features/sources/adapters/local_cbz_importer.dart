import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/services/engine_interfaces.dart';
import '../models/catalog_models.dart';

/// Real Android SAF CBZ/ZIP importer using `file_picker` + `package:archive`.
/// Rejects zip-slip entries, sorts Latin & Arabic-Indic page numbers naturally,
/// extracts cover thumbnail, and saves directly into SQLite `library_series`.
class LocalCbzImporter {
  const LocalCbzImporter._();

  static const Set<String> _imageExts = <String>{
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.gif',
    '.bmp',
  };

  static bool isSafeEntryPath(String rawPath) {
    final String normalized = rawPath.replaceAll('\\', '/');
    if (normalized.startsWith('/') || normalized.contains('..')) return false;
    return normalized.isNotEmpty;
  }

  static String _toWesternDigits(String input) {
    const String ar = '٠١٢٣٤٥٦٧٨٩';
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final int idx = ar.indexOf(input[i]);
      out.write(idx >= 0 ? '$idx' : input[i]);
    }
    return out.toString();
  }

  static int naturalCompare(String a, String b) {
    final RegExp token = RegExp(r'\d+|\D+');
    final List<String> ta = token
        .allMatches(_toWesternDigits(a).toLowerCase())
        .map((RegExpMatch m) => m.group(0)!)
        .toList();
    final List<String> tb = token
        .allMatches(_toWesternDigits(b).toLowerCase())
        .map((RegExpMatch m) => m.group(0)!)
        .toList();
    final int len = ta.length < tb.length ? ta.length : tb.length;
    for (int i = 0; i < len; i++) {
      final int? na = int.tryParse(ta[i]);
      final int? nb = int.tryParse(tb[i]);
      final int cmp = (na != null && nb != null)
          ? na.compareTo(nb)
          : ta[i].compareTo(tb[i]);
      if (cmp != 0) return cmp;
    }
    return ta.length.compareTo(tb.length);
  }

  static List<String> listSortedImageEntries(Uint8List bytes) {
    final Archive archive = ZipDecoder().decodeBytes(bytes);
    final List<String> names = <String>[];
    for (final ArchiveFile file in archive.files) {
      if (!file.isFile) continue;
      if (!isSafeEntryPath(file.name)) continue;
      if (file.name.startsWith('__MACOSX/')) continue;
      final String ext = p.extension(file.name).toLowerCase();
      if (_imageExts.contains(ext)) {
        names.add(file.name);
      }
    }
    names.sort(naturalCompare);
    return names;
  }

  static Future<Uint8List?> readArchiveEntryBytes(
    String archivePath,
    String entryName,
  ) async {
    final File f = File(archivePath);
    if (!await f.exists()) return null;
    final Uint8List raw = await f.readAsBytes();
    final Archive archive = ZipDecoder().decodeBytes(raw);
    for (final ArchiveFile file in archive.files) {
      if (file.isFile && file.name == entryName) {
        final List<int> content = file.content as List<int>;
        return Uint8List.fromList(content);
      }
    }
    return null;
  }

  static Future<List<ChapterPage>> pagesFromArchive(String archivePath) async {
    final Uint8List raw = await File(archivePath).readAsBytes();
    final List<String> entries = listSortedImageEntries(raw);
    return List<ChapterPage>.generate(
      entries.length,
      (int i) => ChapterPage(
        index: i,
        archivePath: archivePath,
        archiveEntryName: entries[i],
      ),
    );
  }

  static Future<MangaSeries?> pickAndImportCbz(
    LibraryRepository repository,
  ) async {
    final FilePickerResult? picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: <String>['cbz', 'zip'],
      withData: false,
    );
    final String? srcPath = picked?.files.single.path;
    if (srcPath == null) return null;

    final Directory docs = await getApplicationDocumentsDirectory();
    final Directory localDir = Directory(p.join(docs.path, 'local_cbz'));
    if (!await localDir.exists()) {
      await localDir.create(recursive: true);
    }
    final String safeName = p.basename(srcPath);
    final String destPath = p.join(
      localDir.path,
      '${DateTime.now().millisecondsSinceEpoch}_$safeName',
    );
    await File(srcPath).copy(destPath);

    final Uint8List bytes = await File(destPath).readAsBytes();
    final List<String> entries = listSortedImageEntries(bytes);
    if (entries.isEmpty) {
      await File(destPath).delete();
      throw Exception('No image pages found inside $safeName');
    }

    String? coverPath;
    final Uint8List? coverBytes = await readArchiveEntryBytes(
      destPath,
      entries.first,
    );
    if (coverBytes != null && coverBytes.isNotEmpty) {
      coverPath = '$destPath.cover.img';
      await File(coverPath).writeAsBytes(coverBytes, flush: true);
    }

    final String title = p.basenameWithoutExtension(safeName);
    final int now = DateTime.now().millisecondsSinceEpoch;
    final String id = 'local:$now';

    final LibrarySeriesRecord record = LibrarySeriesRecord(
      id: id,
      sourceId: 'local',
      remoteId: destPath,
      title: title,
      coverLocalPath: coverPath,
      addedAtMs: now,
      updatedAtMs: now,
      localArchivePath: destPath,
      status: 'local',
    );
    await repository.upsertSeries(record);

    return MangaSeries(
      id: id,
      sourceId: 'local',
      remoteId: destPath,
      title: title,
      coverLocalPath: coverPath,
      localArchivePath: destPath,
      status: 'local',
    );
  }
}
