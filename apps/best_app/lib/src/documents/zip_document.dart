import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Entry in a local ZIP archive's central directory.
class DocZipEntry {
  const DocZipEntry({
    required this.name,
    required this.method,
    required this.flags,
    required this.crc32,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.localHeaderOffset,
  });

  final String name;
  final int method;
  final int flags;
  final int crc32;
  final int compressedSize;
  final int uncompressedSize;
  final int localHeaderOffset;
}

/// Entry to write into a fresh ZIP archive.
class ZipWriteEntry {
  const ZipWriteEntry(this.name, this.data, {this.deflate = false});

  final String name;
  final Uint8List data;
  final bool deflate;
}

const Set<String> kDocImageExtensions = <String>{
  '.jpg',
  '.jpeg',
  '.jfif',
  '.png',
  '.webp',
  '.gif',
};

bool isDocImageEntryName(String rawName) {
  final name = rawName.replaceAll('\\', '/');
  if (name.isEmpty || name.endsWith('/')) return false;
  if (name.startsWith('__MACOSX/') || name.contains('/__MACOSX/')) {
    return false;
  }
  final base = name.split('/').last;
  if (base.isEmpty || base.startsWith('._')) return false;
  final lower = base.toLowerCase();
  return kDocImageExtensions.any((String ext) => lower.endsWith(ext));
}

int _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39 ? 1 : 0;

/// Natural ordering (`page 2` before `page 10`).
int naturalCompareStrings(String a, String b) {
  var i = 0;
  var j = 0;
  while (i < a.length && j < b.length) {
    final ca = a.codeUnitAt(i);
    final cb = b.codeUnitAt(j);
    if (_isDigit(ca) == 1 && _isDigit(cb) == 1) {
      final startA = i;
      final startB = j;
      while (i < a.length && _isDigit(a.codeUnitAt(i)) == 1) {
        i++;
      }
      while (j < b.length && _isDigit(b.codeUnitAt(j)) == 1) {
        j++;
      }
      final numA =
          a.substring(startA, i).replaceFirst(RegExp(r'^0+(?=\d)'), '');
      final numB =
          b.substring(startB, j).replaceFirst(RegExp(r'^0+(?=\d)'), '');
      if (numA.length != numB.length) return numA.length.compareTo(numB.length);
      final digitCmp = numA.compareTo(numB);
      if (digitCmp != 0) return digitCmp;
      continue;
    }
    final lowerA = String.fromCharCode(ca).toLowerCase();
    final lowerB = String.fromCharCode(cb).toLowerCase();
    final cmp = lowerA.compareTo(lowerB);
    if (cmp != 0) return cmp;
    i++;
    j++;
  }
  return (a.length - i).compareTo(b.length - j);
}

int _u16(Uint8List data, int offset) =>
    data[offset] | (data[offset + 1] << 8);

int _u32(Uint8List data, int offset) =>
    data[offset] |
    (data[offset + 1] << 8) |
    (data[offset + 2] << 16) |
    (data[offset + 3] << 24);

/// Minimal synchronous pure-Dart ZIP reader used for covers, the fallback
/// EPUB parser, TXT/archive inspection and repair. Stored (0) and deflate (8)
/// are supported with size guards; ZIP64 and encrypted entries are rejected.
class DocZipReader {
  DocZipReader._(this._file, this.entries);

  static const int maxEntryBytes = 128 * 1024 * 1024;
  static const int maxEntries = 20000;

  final RandomAccessFile _file;
  final List<DocZipEntry> entries;
  bool _closed = false;

  static DocZipReader openSync(String path) {
    final file = File(path).openSync(mode: FileMode.read);
    try {
      final length = file.lengthSync();
      if (length < 22) {
        throw const FormatException('zip: file too small');
      }
      final tailLength = length < 22 + 65535 ? length : 22 + 65535;
      file.setPositionSync(length - tailLength);
      final tail = file.readSync(tailLength);
      var eocd = -1;
      for (var i = tail.length - 22; i >= 0; i--) {
        if (_u32(tail, i) == 0x06054b50) {
          eocd = i;
          break;
        }
      }
      if (eocd < 0) {
        throw const FormatException('zip: end record missing');
      }
      final totalEntries = _u16(tail, eocd + 10);
      final directorySize = _u32(tail, eocd + 12);
      final directoryOffset = _u32(tail, eocd + 16);
      if (totalEntries == 0xFFFF ||
          directorySize == 0xFFFFFFFF ||
          directoryOffset == 0xFFFFFFFF) {
        throw const FormatException('zip: zip64 unsupported');
      }
      if (totalEntries > maxEntries ||
          directoryOffset + directorySize > length) {
        throw const FormatException('zip: central directory out of range');
      }
      file.setPositionSync(directoryOffset);
      final directory = file.readSync(directorySize);
      final parsed = <DocZipEntry>[];
      var offset = 0;
      for (var i = 0; i < totalEntries; i++) {
        if (offset + 46 > directory.length ||
            _u32(directory, offset) != 0x02014b50) {
          throw const FormatException('zip: bad central directory');
        }
        final flags = _u16(directory, offset + 8);
        final method = _u16(directory, offset + 10);
        final crc = _u32(directory, offset + 16);
        final compressed = _u32(directory, offset + 20);
        final uncompressed = _u32(directory, offset + 24);
        final nameLength = _u16(directory, offset + 28);
        final extraLength = _u16(directory, offset + 30);
        final commentLength = _u16(directory, offset + 32);
        final localOffset = _u32(directory, offset + 42);
        if (compressed == 0xFFFFFFFF ||
            uncompressed == 0xFFFFFFFF ||
            localOffset == 0xFFFFFFFF) {
          throw const FormatException('zip: zip64 unsupported');
        }
        final nameEnd = offset + 46 + nameLength;
        if (nameLength <= 0 || nameEnd > directory.length) {
          throw const FormatException('zip: bad entry name');
        }
        final name = _decodeName(
          Uint8List.sublistView(directory, offset + 46, nameEnd),
          flags,
        );
        parsed.add(
          DocZipEntry(
            name: name,
            method: method,
            flags: flags,
            crc32: crc,
            compressedSize: compressed,
            uncompressedSize: uncompressed,
            localHeaderOffset: localOffset,
          ),
        );
        offset = nameEnd + extraLength + commentLength;
      }
      return DocZipReader._(file, parsed);
    } catch (_) {
      file.closeSync();
      rethrow;
    }
  }

  DocZipEntry? findEntry(String name) {
    final normalized = name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
    for (final entry in entries) {
      if (entry.name.replaceAll('\\', '/') == normalized) return entry;
    }
    final lower = normalized.toLowerCase();
    for (final entry in entries) {
      if (entry.name.replaceAll('\\', '/').toLowerCase() == lower) {
        return entry;
      }
    }
    return null;
  }

  Uint8List? tryReadName(String name) {
    final entry = findEntry(name);
    if (entry == null) return null;
    try {
      return readEntrySync(entry);
    } catch (_) {
      return null;
    }
  }

  Uint8List readEntrySync(DocZipEntry entry) {
    if (_closed) {
      throw const FileSystemException('archive closed');
    }
    if ((entry.flags & 0x1) != 0) {
      throw const FormatException('zip: encrypted entry');
    }
    if (entry.uncompressedSize > maxEntryBytes) {
      throw const FormatException('zip: entry too large');
    }
    _file.setPositionSync(entry.localHeaderOffset);
    final header = _file.readSync(30);
    if (header.length < 30 || _u32(header, 0) != 0x04034b50) {
      throw const FormatException('zip: bad local header');
    }
    final nameLength = _u16(header, 26);
    final extraLength = _u16(header, 28);
    final dataStart =
        entry.localHeaderOffset + 30 + nameLength + extraLength;
    _file.setPositionSync(dataStart);
    final compressed = _file.readSync(entry.compressedSize);
    if (compressed.length != entry.compressedSize) {
      throw const FormatException('zip: truncated entry');
    }
    final Uint8List bytes = switch (entry.method) {
      0 => compressed,
      8 => Uint8List.fromList(ZLibDecoder(raw: true).convert(compressed)),
      _ => throw FormatException('zip: unsupported compression ${entry.method}'),
    };
    if (bytes.length > maxEntryBytes) {
      throw const FormatException('zip: entry too large');
    }
    return bytes;
  }

  void closeSync() {
    if (_closed) return;
    _closed = true;
    _file.closeSync();
  }

  static String _decodeName(Uint8List raw, int flags) {
    if ((flags & 0x800) != 0) {
      return utf8.decode(raw, allowMalformed: true);
    }
    try {
      return utf8.decode(raw);
    } on FormatException {
      return latin1.decode(raw);
    }
  }
}

final List<int> _crcTable = List<int>.generate(256, (int n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c & 0xFFFFFFFF;
});

int docCrc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

int _dosTime(DateTime time) =>
    ((time.hour & 0x1F) << 11) |
    ((time.minute & 0x3F) << 5) |
    ((time.second ~/ 2) & 0x1F);

int _dosDate(DateTime time) =>
    (((time.year - 1980) & 0x7F) << 9) |
    ((time.month & 0x0F) << 5) |
    (time.day & 0x1F);

/// Builds a valid ZIP archive from [entries] with UTF-8 names and CRC32.
Uint8List buildDocZip(List<ZipWriteEntry> entries, {DateTime? modified}) {
  final time = modified ?? DateTime.now();
  final dosTime = _dosTime(time);
  final dosDate = _dosDate(time);
  final out = BytesBuilder(copy: false);
  final central = BytesBuilder(copy: false);
  var offset = 0;
  for (final entry in entries) {
    final nameBytes = Uint8List.fromList(utf8.encode(entry.name));
    final raw = entry.data;
    final useDeflate = entry.deflate && raw.isNotEmpty;
    final Uint8List payload = useDeflate
        ? Uint8List.fromList(ZLibEncoder(raw: true).convert(raw))
        : raw;
    final method = useDeflate ? 8 : 0;
    final crc = docCrc32(raw);
    final local = ByteData(30);
    local.setUint32(0, 0x04034b50, Endian.little);
    local.setUint16(4, 20, Endian.little);
    local.setUint16(6, 0x800, Endian.little);
    local.setUint16(8, method, Endian.little);
    local.setUint16(10, dosTime, Endian.little);
    local.setUint16(12, dosDate, Endian.little);
    local.setUint32(14, crc, Endian.little);
    local.setUint32(18, payload.length, Endian.little);
    local.setUint32(22, raw.length, Endian.little);
    local.setUint16(26, nameBytes.length, Endian.little);
    local.setUint16(28, 0, Endian.little);
    out.add(local.buffer.asUint8List());
    out.add(nameBytes);
    out.add(payload);

    final cd = ByteData(46);
    cd.setUint32(0, 0x02014b50, Endian.little);
    cd.setUint16(4, 20, Endian.little);
    cd.setUint16(6, 20, Endian.little);
    cd.setUint16(8, 0x800, Endian.little);
    cd.setUint16(10, method, Endian.little);
    cd.setUint16(12, dosTime, Endian.little);
    cd.setUint16(14, dosDate, Endian.little);
    cd.setUint32(16, crc, Endian.little);
    cd.setUint32(20, payload.length, Endian.little);
    cd.setUint32(24, raw.length, Endian.little);
    cd.setUint16(28, nameBytes.length, Endian.little);
    cd.setUint16(30, 0, Endian.little);
    cd.setUint16(32, 0, Endian.little);
    cd.setUint16(34, 0, Endian.little);
    cd.setUint16(36, 0, Endian.little);
    cd.setUint32(38, 0, Endian.little);
    cd.setUint32(42, offset, Endian.little);
    central.add(cd.buffer.asUint8List());
    central.add(nameBytes);
    offset += 30 + nameBytes.length + payload.length;
  }
  final cdBytes = central.toBytes();
  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054b50, Endian.little);
  eocd.setUint16(4, 0, Endian.little);
  eocd.setUint16(6, 0, Endian.little);
  eocd.setUint16(8, entries.length, Endian.little);
  eocd.setUint16(10, entries.length, Endian.little);
  eocd.setUint32(12, cdBytes.length, Endian.little);
  eocd.setUint32(16, offset, Endian.little);
  eocd.setUint16(20, 0, Endian.little);
  out.add(cdBytes);
  out.add(eocd.buffer.asUint8List());
  return out.toBytes();
}
