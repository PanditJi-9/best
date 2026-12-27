import 'dart:io';
import 'dart:typed_data';

import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'download_rules.dart';

/// Raised when a download set cannot become a CBZ archive. [empty] is a normal
/// outcome for a row whose pages were already removed.
class DownloadArchiveException implements Exception {
  const DownloadArchiveException(this.message, {this.empty = false});

  final String message;
  final bool empty;

  @override
  String toString() => message;
}

class DownloadArchiveResult {
  const DownloadArchiveResult({
    required this.path,
    required this.fileName,
    required this.bytes,
    required this.pages,
  });

  final String path;
  final String fileName;
  final int bytes;
  final int pages;
}

/// Packs finished chapters into a standard ZIP (CBZ) archive, one folder per
/// chapter and page images named with their real extension so comic readers
/// open the result without a conversion step.
///
/// The writer stores pages (method 0): pages are already compressed images, so
/// deflating them would cost CPU without saving meaningful space. Entries are
/// streamed one page at a time, which keeps memory flat on long chapters.
Future<DownloadArchiveResult> exportDownloadedChaptersToCbz({
  required List<DownloadTask> tasks,
  required String title,
  Directory? outputDirectory,
}) async {
  final finished = tasks
      .where((task) => task.isFinished && (task.directory?.isNotEmpty ?? false))
      .toList()
    ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
  final directory = outputDirectory ?? await _exportDirectory();
  await directory.create(recursive: true);
  final safeTitle = downloadSafeName(title, fallback: 'chapters');
  final file = File(p.join(directory.path, '$safeTitle.cbz'));
  final handle = await file.open(mode: FileMode.write);
  final entries = <_ArchiveEntry>[];
  final usedChapters = <String>{};
  var offset = 0;
  final now = DateTime.now();

  Future<void> write(List<int> bytes) async {
    if (bytes.isEmpty) return;
    await handle.writeFrom(bytes);
    offset += bytes.length;
  }

  try {
    final workFolder = downloadSafeName(title, fallback: 'work');
    for (final task in finished) {
      final chapterFolder =
          _uniqueFolder(downloadSafeName(task.unitTitle, fallback: 'chapter'), usedChapters);
      final total = task.total > 0 ? task.total : 10000;
      var pageNumber = 0;
      for (var index = 0; index < total; index++) {
        final page = File(p.join(task.directory!, downloadedPageName(index)));
        Uint8List bytes;
        try {
          if (!await page.exists()) break;
          if (await page.length() == 0) break;
          bytes = await page.readAsBytes();
        } on FileSystemException {
          break;
        }
        if (bytes.isEmpty) break;
        pageNumber++;
        final extension = _imageExtension(bytes);
        final name = '$workFolder/$chapterFolder/'
            '${pageNumber.toString().padLeft(4, '0')}$extension';
        final nameBytes = Uint8List.fromList(name.codeUnits.any((c) => c > 127)
            ? _utf8Encode(name)
            : name.codeUnits);
        if (bytes.length > 0xFFFFFFF0 || offset > 0xFFFFFFF0) {
          throw const DownloadArchiveException('archive: zip64 unsupported');
        }
        final crc = _crc32(bytes);
        await write(_localHeader(
          nameLength: nameBytes.length,
          crc: crc,
          size: bytes.length,
          time: now,
        ));
        await write(nameBytes);
        await write(bytes);
        entries.add(_ArchiveEntry(
          nameBytes: nameBytes,
          crc: crc,
          size: bytes.length,
          offset: offset - nameBytes.length - bytes.length - 30,
          time: now,
        ));
      }
    }
    if (entries.isEmpty) {
      throw const DownloadArchiveException('archive: no readable pages', empty: true);
    }
    if (entries.length > 0xFFFF) {
      throw const DownloadArchiveException('archive: zip64 unsupported');
    }
    final centralStart = offset;
    for (final entry in entries) {
      await write(_centralHeader(entry));
    }
    final centralSize = offset - centralStart;
    await write(_endRecord(
      entries: entries.length,
      centralSize: centralSize,
      centralOffset: centralStart,
    ));
    await handle.flush();
  } catch (_) {
    try {
      await handle.close();
    } catch (_) {
      // Closing a failed handle must not mask the archive error.
    }
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // A partial archive is deleted on a best-effort basis only.
    }
    rethrow;
  }
  await handle.close();
  final size = await file.length();
  return DownloadArchiveResult(
    path: file.path,
    fileName: p.basename(file.path),
    bytes: size,
    pages: entries.length,
  );
}

Future<Directory> _exportDirectory() async {
  try {
    final documents = await getApplicationDocumentsDirectory();
    return Directory(p.join(documents.path, 'exports'));
  } catch (_) {
    try {
      final temp = await getTemporaryDirectory();
      return Directory(p.join(temp.path, 'exports'));
    } catch (_) {
      return Directory(p.join(Directory.systemTemp.path, 'best-exports'));
    }
  }
}

String _uniqueFolder(String base, Set<String> used) {
  if (used.add(base)) return base;
  var suffix = 2;
  while (!used.add('$base-$suffix')) {
    suffix++;
  }
  return '$base-$suffix';
}

List<int> _utf8Encode(String value) {
  final bytes = <int>[];
  for (final rune in value.runes) {
    if (rune < 0x80) {
      bytes.add(rune);
    } else if (rune < 0x800) {
      bytes.add(0xC0 | (rune >> 6));
      bytes.add(0x80 | (rune & 0x3F));
    } else if (rune < 0x10000) {
      bytes.add(0xE0 | (rune >> 12));
      bytes.add(0x80 | ((rune >> 6) & 0x3F));
      bytes.add(0x80 | (rune & 0x3F));
    } else {
      bytes.add(0xF0 | (rune >> 18));
      bytes.add(0x80 | ((rune >> 12) & 0x3F));
      bytes.add(0x80 | ((rune >> 6) & 0x3F));
      bytes.add(0x80 | (rune & 0x3F));
    }
  }
  return bytes;
}

String _imageExtension(List<int> bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return '.jpg';
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return '.png';
  }
  if (bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46) {
    return '.gif';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return '.webp';
  }
  return '.jpg';
}

int _dosTime(DateTime time) =>
    ((time.hour & 0x1F) << 11) |
    ((time.minute & 0x3F) << 5) |
    ((time.second ~/ 2) & 0x1F);

int _dosDate(DateTime time) {
  final year = time.year < 1980 ? 1980 : (time.year > 2107 ? 2107 : time.year);
  return ((year - 1980) << 9) | ((time.month & 0x0F) << 5) | (time.day & 0x1F);
}

Uint8List _localHeader({
  required int nameLength,
  required int crc,
  required int size,
  required DateTime time,
}) {
  final data = ByteData(30);
  data.setUint32(0, 0x04034b50, Endian.little);
  data.setUint16(4, 20, Endian.little);
  data.setUint16(6, 0x0800, Endian.little);
  data.setUint16(8, 0, Endian.little);
  data.setUint16(10, _dosTime(time), Endian.little);
  data.setUint16(12, _dosDate(time), Endian.little);
  data.setUint32(14, crc, Endian.little);
  data.setUint32(18, size, Endian.little);
  data.setUint32(22, size, Endian.little);
  data.setUint16(26, nameLength, Endian.little);
  data.setUint16(28, 0, Endian.little);
  return data.buffer.asUint8List();
}

Uint8List _centralHeader(_ArchiveEntry entry) {
  final nameLength = entry.nameBytes.length;
  final data = ByteData(46 + nameLength);
  data.setUint32(0, 0x02014b50, Endian.little);
  data.setUint16(4, 20, Endian.little);
  data.setUint16(6, 20, Endian.little);
  data.setUint16(8, 0x0800, Endian.little);
  data.setUint16(10, 0, Endian.little);
  data.setUint16(12, _dosTime(entry.time), Endian.little);
  data.setUint16(14, _dosDate(entry.time), Endian.little);
  data.setUint32(16, entry.crc, Endian.little);
  data.setUint32(20, entry.size, Endian.little);
  data.setUint32(24, entry.size, Endian.little);
  data.setUint16(28, nameLength, Endian.little);
  data.setUint16(30, 0, Endian.little);
  data.setUint16(32, 0, Endian.little);
  data.setUint16(34, 0, Endian.little);
  data.setUint16(36, 0, Endian.little);
  data.setUint32(38, 0, Endian.little);
  data.setUint32(42, entry.offset, Endian.little);
  final out = data.buffer.asUint8List();
  out.setRange(46, 46 + nameLength, entry.nameBytes);
  return out;
}

Uint8List _endRecord({
  required int entries,
  required int centralSize,
  required int centralOffset,
}) {
  final data = ByteData(22);
  data.setUint32(0, 0x06054b50, Endian.little);
  data.setUint16(4, 0, Endian.little);
  data.setUint16(6, 0, Endian.little);
  data.setUint16(8, entries, Endian.little);
  data.setUint16(10, entries, Endian.little);
  data.setUint32(12, centralSize, Endian.little);
  data.setUint32(16, centralOffset, Endian.little);
  data.setUint16(20, 0, Endian.little);
  return data.buffer.asUint8List();
}

class _ArchiveEntry {
  const _ArchiveEntry({
    required this.nameBytes,
    required this.crc,
    required this.size,
    required this.offset,
    required this.time,
  });

  final Uint8List nameBytes;
  final int crc;
  final int size;
  final int offset;
  final DateTime time;
}

final List<int> _crcTable = List<int>.generate(256, (value) {
  var crc = value;
  for (var bit = 0; bit < 8; bit++) {
    crc = (crc & 1) != 0 ? 0xEDB88320 ^ (crc >> 1) : crc >> 1;
  }
  return crc;
});

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
