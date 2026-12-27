import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'document_models.dart';
import 'zip_document.dart';

/// Issue codes reported by [repairArchiveSync]; mapped to localized strings by
/// the repair report dialog.
abstract final class ArchiveIssue {
  static const String missingEnd = 'missingEnd';
  static const String badDirectory = 'badDirectory';
  static const String badEntry = 'badEntry';
  static const String badData = 'badData';
  static const String encrypted = 'encrypted';
  static const String unsupported = 'unsupported';
  static const String missingMimetype = 'missingMimetype';
  static const String missingContainer = 'missingContainer';
  static const String missingOpf = 'missingOpf';
  static const String rebuilt = 'rebuilt';
  static const String noEntries = 'noEntries';
  static const String truncated = 'truncated';
  static const String noImages = 'noImages';
  static const String writeFailed = 'writeFailed';
  static const String badName = 'badName';
}

class ArchiveRepairReport {
  const ArchiveRepairReport({
    required this.healthy,
    required this.repaired,
    required this.issues,
    required this.recoveredEntries,
    required this.skippedEntries,
    this.outputPath,
  });

  final bool healthy;
  final bool repaired;
  final List<String> issues;
  final int recoveredEntries;
  final int skippedEntries;
  final String? outputPath;
}

class _Recovered {
  _Recovered(this.name, this.bytes, {required this.index});

  final String name;
  final Uint8List bytes;
  final int index;
}

int _u16(Uint8List d, int o) => d[o] | (d[o + 1] << 8);
int _u32(Uint8List d, int o) =>
    d[o] | (d[o + 1] << 8) | (d[o + 2] << 16) | (d[o + 3] << 24);

bool _safeName(String name) {
  if (name.isEmpty || name.length > 1024) return false;
  if (name.startsWith('/') || name.contains('\\')) return false;
  if (name.contains('../') || name.contains('..') || name.contains('\u0000')) {
    return false;
  }
  return true;
}

String _normalizeName(String name) =>
    name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');

String _decodeName(Uint8List raw, int flags) {
  if ((flags & 0x800) != 0) return utf8.decode(raw, allowMalformed: true);
  try {
    return utf8.decode(raw);
  } on FormatException {
    return latin1.decode(raw);
  }
}

List<_Recovered> _readCentral(Uint8List bytes, Set<String> issues) {
  final result = <_Recovered>[];
  final length = bytes.length;
  if (length < 22) {
    issues.add(ArchiveIssue.missingEnd);
    return result;
  }
  final tailStart = length > 65557 ? length - 65557 : 0;
  var eocd = -1;
  for (var i = length - 22; i >= tailStart; i--) {
    if (_u32(bytes, i) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) {
    issues.add(ArchiveIssue.missingEnd);
    return result;
  }
  final total = _u16(bytes, eocd + 10);
  final cdSize = _u32(bytes, eocd + 12);
  final cdOffset = _u32(bytes, eocd + 16);
  if (total == 0xFFFF || cdSize == 0xFFFFFFFF || cdOffset == 0xFFFFFFFF) {
    issues.add(ArchiveIssue.unsupported);
    return result;
  }
  if (cdOffset + cdSize > length) {
    issues.add(ArchiveIssue.truncated);
  }
  final cdEnd = (cdOffset + cdSize).clamp(0, length).toInt();
  if (cdOffset >= cdEnd) {
    issues.add(ArchiveIssue.badDirectory);
    return result;
  }
  var offset = cdOffset;
  var order = 0;
  for (var i = 0; i < total; i++) {
    if (offset + 46 > cdEnd || _u32(bytes, offset) != 0x02014b50) {
      issues.add(ArchiveIssue.badDirectory);
      break;
    }
    final flags = _u16(bytes, offset + 8);
    final method = _u16(bytes, offset + 10);
    final crc = _u32(bytes, offset + 16);
    final compSize = _u32(bytes, offset + 20);
    final uncompSize = _u32(bytes, offset + 24);
    final nameLen = _u16(bytes, offset + 28);
    final extraLen = _u16(bytes, offset + 30);
    final commentLen = _u16(bytes, offset + 32);
    final localOffset = _u32(bytes, offset + 42);
    final nameEnd = offset + 46 + nameLen;
    if (nameLen <= 0 || nameEnd > cdEnd) {
      issues.add(ArchiveIssue.badDirectory);
      break;
    }
    final name = _normalizeName(
      _decodeName(Uint8List.sublistView(bytes, offset + 46, nameEnd), flags),
    );
    offset = nameEnd + extraLen + commentLen;
    if ((flags & 0x1) != 0) {
      issues.add(ArchiveIssue.encrypted);
      continue;
    }
    if (method != 0 && method != 8) {
      issues.add(ArchiveIssue.unsupported);
      continue;
    }
    if (!_safeName(name) || name.endsWith('/')) {
      if (!name.endsWith('/')) issues.add(ArchiveIssue.badName);
      continue;
    }
    if (localOffset + 30 > length || _u32(bytes, localOffset) != 0x04034b50) {
      issues.add(ArchiveIssue.badEntry);
      continue;
    }
    final lNameLen = _u16(bytes, localOffset + 26);
    final lExtraLen = _u16(bytes, localOffset + 28);
    final dataStart = localOffset + 30 + lNameLen + lExtraLen;
    if (dataStart + compSize > length || compSize > 128 * 1024 * 1024) {
      issues.add(ArchiveIssue.truncated);
      continue;
    }
    final Uint8List compressed =
        Uint8List.sublistView(bytes, dataStart, dataStart + compSize);
    Uint8List raw;
    try {
      if (method == 0 && compressed.length != uncompSize && uncompSize > 0) {
        issues.add(ArchiveIssue.badEntry);
        continue;
      }
      raw = method == 0
          ? Uint8List.fromList(compressed)
          : Uint8List.fromList(ZLibDecoder(raw: true).convert(compressed));
    } catch (_) {
      issues.add(ArchiveIssue.badData);
      continue;
    }
    if (raw.length > 128 * 1024 * 1024) {
      issues.add(ArchiveIssue.badData);
      continue;
    }
    if (crc != 0 && docCrc32(raw) != crc) {
      issues.add(ArchiveIssue.badEntry);
      continue;
    }
    result.add(_Recovered(name, raw, index: order++));
  }
  return result;
}

List<_Recovered> _scanLocalHeaders(Uint8List bytes, Set<String> issues) {
  final result = <_Recovered>[];
  final names = <String>{};
  final length = bytes.length;
  var i = 0;
  while (i + 30 <= length) {
    if (_u32(bytes, i) != 0x04034b50) {
      i++;
      continue;
    }
    final flags = _u16(bytes, i + 6);
    final method = _u16(bytes, i + 8);
    final crc = _u32(bytes, i + 14);
    final compSize = _u32(bytes, i + 18);
    final uncompSize = _u32(bytes, i + 22);
    final nameLen = _u16(bytes, i + 26);
    final extraLen = _u16(bytes, i + 28);
    if (nameLen <= 0 || nameLen > 1024 || extraLen > 8192) {
      i++;
      continue;
    }
    final dataStart = i + 30 + nameLen + extraLen;
    if (dataStart > length) {
      i++;
      continue;
    }
    final rawName = _decodeName(
      Uint8List.sublistView(bytes, i + 30, i + 30 + nameLen),
      flags,
    );
    final name = _normalizeName(rawName);
    if (!_safeName(name) || name.endsWith('/')) {
      i++;
      continue;
    }
    if ((flags & 0x1) != 0) {
      issues.add(ArchiveIssue.encrypted);
      i++;
      continue;
    }
    if (method != 0 && method != 8) {
      issues.add(ArchiveIssue.unsupported);
      i++;
      continue;
    }
    if (compSize == 0 && (flags & 0x8) != 0) {
      // Data-descriptor entry: compressed size is only in the lost central
      // directory. Try the region up to the next local header / end record.
      var end = dataStart;
      var found = false;
      for (var j = dataStart; j + 4 <= length; j++) {
        final sig = _u32(bytes, j);
        if (sig == 0x04034b50 ||
            sig == 0x02014b50 ||
            sig == 0x06054b50) {
          end = j;
          found = true;
          break;
        }
      }
      if (!found) end = length;
      if (end > dataStart && end - dataStart <= 128 * 1024 * 1024) {
        try {
          final slice =
              Uint8List.sublistView(bytes, dataStart, end);
          final raw = method == 0
              ? Uint8List.fromList(slice)
              : Uint8List.fromList(
                  ZLibDecoder(raw: true).convert(slice),
                );
          if (raw.isNotEmpty &&
              (crc == 0 || docCrc32(raw) == crc) &&
              (uncompSize == 0 || raw.length == uncompSize) &&
              names.add(name)) {
            result.add(_Recovered(name, raw, index: result.length));
            i = end;
            continue;
          }
        } catch (_) {}
      }
      i = dataStart;
      continue;
    }
    if (compSize > 128 * 1024 * 1024 || dataStart + compSize > length) {
      issues.add(ArchiveIssue.truncated);
      i = dataStart;
      continue;
    }
    final compressed =
        Uint8List.sublistView(bytes, dataStart, dataStart + compSize);
    try {
      final raw = method == 0
          ? Uint8List.fromList(compressed)
          : Uint8List.fromList(ZLibDecoder(raw: true).convert(compressed));
      if (raw.length > 128 * 1024 * 1024) {
        issues.add(ArchiveIssue.badData);
        i = dataStart + compSize;
        continue;
      }
      if (crc != 0 && docCrc32(raw) != crc) {
        issues.add(ArchiveIssue.badEntry);
        i = dataStart + compSize;
        continue;
      }
      if (names.add(name)) {
        result.add(_Recovered(name, raw, index: result.length));
      }
      i = dataStart + compSize;
    } catch (_) {
      issues.add(ArchiveIssue.badData);
      i = dataStart + compSize;
    }
  }
  return result;
}

String _xmlEscape(String input) => input
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String? _opfPathFromContainer(List<_Recovered> entries) {
  final container = entries
      .where((_Recovered e) => e.name.toLowerCase() == 'meta-inf/container.xml')
      .toList();
  if (container.isEmpty) return null;
  final text = utf8.decode(container.first.bytes, allowMalformed: true);
  final match = RegExp(
    "full-path\\s*=\\s*\"([^\"]+)\"|full-path\\s*=\\s*'([^']+)'",
  ).firstMatch(text);
  final raw = match?.group(1) ?? match?.group(2);
  if (raw == null || raw.trim().isEmpty) return null;
  return _normalizeName(raw.trim());
}

String _synthesizeOpf(String title, List<String> htmlNames, String opfDir) {
  String relative(String name) {
    if (opfDir.isEmpty) return name;
    final prefix = '$opfDir/';
    if (name.startsWith(prefix)) return name.substring(prefix.length);
    return name;
  }

  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln(
      '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" '
      'unique-identifier="bookid">',
    )
    ..writeln('<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">')
    ..writeln('<dc:identifier id="bookid">urn:best:recovered</dc:identifier>')
    ..writeln('<dc:title>${_xmlEscape(title)}</dc:title>')
    ..writeln('<dc:language>en</dc:language>')
    ..writeln(
      '<meta property="dcterms:modified">2000-01-01T00:00:00Z</meta>',
    )
    ..writeln('</metadata>')
    ..writeln('<manifest>');
  final ids = <String>[];
  var index = 0;
  for (final name in htmlNames) {
    final href = relative(name);
    if (href.toLowerCase().endsWith('.ncx')) continue;
    final id = 'doc${index++}';
    ids.add(id);
    final isFirst = ids.length == 1;
    buffer.writeln(
      '<item id="$id" href="${_xmlEscape(href)}" '
      'media-type="application/xhtml+xml"'
      '${isFirst ? ' properties="nav"' : ''}/>',
    );
  }
  buffer
    ..writeln('</manifest>')
    ..writeln('<spine>');
  for (final id in ids) {
    buffer.writeln('<itemref idref="$id"/>');
  }
  buffer
    ..writeln('</spine>')
    ..writeln('</package>');
  return buffer.toString();
}

String _synthesizeContainer(String opfPath) {
  return '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<container version="1.0" '
      'xmlns="urn:oasis:names:tc:opendocument:xmlns:container">\n'
      '  <rootfiles>\n'
      '    <rootfile full-path="${_xmlEscape(opfPath)}" '
      'media-type="application/oebps-package+xml"/>\n'
      '  </rootfiles>\n'
      '</container>\n';
}

String _uniqueOutputPath(String input) {
  final slash = input.lastIndexOf('/');
  final dir = slash >= 0 ? input.substring(0, slash + 1) : '';
  final base = slash >= 0 ? input.substring(slash + 1) : input;
  final dot = base.lastIndexOf('.');
  final stem = dot > 0 ? base.substring(0, dot) : base;
  final ext = dot > 0 ? base.substring(dot) : '';
  var candidate = '$dir$stem-repaired$ext';
  var counter = 2;
  while (File(candidate).existsSync()) {
    candidate = '$dir$stem-repaired-$counter$ext';
    counter++;
  }
  return candidate;
}

bool _isTextEntry(String name) {
  final lower = name.toLowerCase();
  return lower.endsWith('.xhtml') ||
      lower.endsWith('.html') ||
      lower.endsWith('.htm') ||
      lower.endsWith('.xml') ||
      lower.endsWith('.opf') ||
      lower.endsWith('.ncx') ||
      lower.endsWith('.css') ||
      lower.endsWith('.txt') ||
      lower.endsWith('.js') ||
      lower.endsWith('.svg');
}

/// Checks and, when needed and feasible, repairs a local EPUB/CBZ archive by
/// rebuilding a clean ZIP from readable entries and regenerating missing EPUB
/// `mimetype`, `META-INF/container.xml` and OPF package files. Never
/// overwrites the original; the repaired copy sits next to it.
ArchiveRepairReport repairArchiveSync({
  required String path,
  required LocalDocKind kind,
}) {
  final issues = <String>{};
  Uint8List bytes;
  try {
    bytes = File(path).readAsBytesSync();
  } catch (_) {
    return const ArchiveRepairReport(
      healthy: false,
      repaired: false,
      issues: <String>[ArchiveIssue.noEntries],
      recoveredEntries: 0,
      skippedEntries: 0,
    );
  }
  final recovered = _readCentral(bytes, issues);
  var skipped = 0;
  final centralNames = recovered.map((_Recovered e) => e.name).toSet();
  final needsScan = issues.contains(ArchiveIssue.missingEnd) ||
      issues.contains(ArchiveIssue.badDirectory) ||
      issues.contains(ArchiveIssue.truncated);
  if (needsScan) {
    final scanned = _scanLocalHeaders(bytes, issues);
    for (final entry in scanned) {
      if (centralNames.add(entry.name)) {
        recovered.add(entry);
      }
    }
    recovered.sort((_Recovered a, _Recovered b) => a.index.compareTo(b.index));
  }
  for (final issue in issues) {
    if (issue == ArchiveIssue.encrypted ||
        issue == ArchiveIssue.unsupported ||
        issue == ArchiveIssue.badEntry ||
        issue == ArchiveIssue.badData ||
        issue == ArchiveIssue.badName) {
      skipped++;
    }
  }
  if (recovered.isEmpty) {
    issues.add(ArchiveIssue.noEntries);
    return ArchiveRepairReport(
      healthy: false,
      repaired: false,
      issues: issues.toList(growable: false),
      recoveredEntries: 0,
      skippedEntries: skipped,
    );
  }

  final isEpub = kind == LocalDocKind.epub ||
      recovered.any((_Recovered e) =>
          e.name.toLowerCase() == 'mimetype' ||
          e.name.toLowerCase().endsWith('.opf'));
  final ordered = <_Recovered>[];
  if (isEpub) {
    final byName = <String, _Recovered>{
      for (final entry in recovered) entry.name.toLowerCase(): entry,
    };
    final htmlNames = recovered
        .map((_Recovered e) => e.name)
        .where((String n) {
          final lower = n.toLowerCase();
          return !lower.startsWith('meta-inf/') &&
              (lower.endsWith('.xhtml') ||
                  lower.endsWith('.html') ||
                  lower.endsWith('.htm'));
        })
        .toList()
      ..sort(naturalCompareStrings);
    if (htmlNames.isEmpty) {
      issues.add(ArchiveIssue.noEntries);
      return ArchiveRepairReport(
        healthy: false,
        repaired: false,
        issues: issues.toList(growable: false),
        recoveredEntries: recovered.length,
        skippedEntries: skipped,
      );
    }

    // mimetype must be the first, stored entry.
    const mimetypeContent = 'application/epub+zip';
    final existingMime = byName['mimetype'];
    if (existingMime == null ||
        utf8.decode(existingMime.bytes, allowMalformed: true).trim() !=
            mimetypeContent) {
      issues.add(ArchiveIssue.missingMimetype);
    }
    ordered.add(
      _Recovered(
        'mimetype',
        Uint8List.fromList(utf8.encode(mimetypeContent)),
        index: -3,
      ),
    );

    // OPF: keep a valid existing package, otherwise regenerate one that
    // references every recovered chapter file.
    final String? opfPath = _opfPathFromContainer(recovered);
    String? validOpf;
    final existingOpf = byName.entries
        .where((MapEntry<String, _Recovered> e) => e.key.endsWith('.opf'))
        .map((MapEntry<String, _Recovered> e) => e.value.name)
        .toList();
    final existingOpfPath = opfPath != null &&
            byName.containsKey(opfPath.toLowerCase())
        ? byName[opfPath.toLowerCase()]!.name
        : (existingOpf.isEmpty ? null : existingOpf.first);
    if (existingOpfPath != null) {
      final opf = byName[existingOpfPath.toLowerCase()]!;
      final text = utf8.decode(opf.bytes, allowMalformed: true);
      final hasSpine = RegExp(r'<spine\b', caseSensitive: false)
          .hasMatch(text);
      final hasItemref = RegExp(r'<itemref\b', caseSensitive: false)
          .hasMatch(text);
      if (hasSpine && hasItemref) {
        validOpf = existingOpfPath;
      } else {
        issues.add(ArchiveIssue.rebuilt);
      }
    } else {
      issues.add(ArchiveIssue.missingOpf);
    }
    final String opfName;
    if (validOpf == null) {
      final dir = htmlNames.first.contains('/')
          ? htmlNames.first.substring(0, htmlNames.first.lastIndexOf('/'))
          : '';
      opfName = dir.isEmpty ? 'content.opf' : '$dir/content.opf';
      final title =
          path.split('/').last.replaceFirst(RegExp(r'\.[^.]+$'), '');
      final opfBytes = Uint8List.fromList(
        utf8.encode(_synthesizeOpf(title, htmlNames, dir)),
      );
      ordered.add(_Recovered(opfName, opfBytes, index: -2));
      issues.add(ArchiveIssue.rebuilt);
    } else {
      opfName = validOpf;
      ordered.add(
        _Recovered(
          opfName,
          byName[opfName.toLowerCase()]!.bytes,
          index: -2,
        ),
      );
    }

    final existingContainer = byName['meta-inf/container.xml'];
    final containerText = existingContainer == null
        ? ''
        : utf8.decode(existingContainer.bytes, allowMalformed: true);
    final containerValid = existingContainer != null &&
        containerText.toLowerCase().contains(opfName.toLowerCase());
    if (!containerValid) {
      issues.add(ArchiveIssue.missingContainer);
    }
    final containerBytes = existingContainer != null && containerValid
        ? existingContainer.bytes
        : Uint8List.fromList(utf8.encode(_synthesizeContainer(opfName)));
    ordered.add(
      _Recovered('META-INF/container.xml', containerBytes, index: -1),
    );

    final seen = <String>{'mimetype', 'meta-inf/container.xml', opfName.toLowerCase()};
    for (final entry in recovered) {
      final lower = entry.name.toLowerCase();
      if (!seen.add(lower)) continue;
      ordered.add(entry);
    }
  } else {
    final images = recovered
        .where((_Recovered e) => isDocImageEntryName(e.name))
        .toList();
    if (images.isEmpty) {
      issues.add(ArchiveIssue.noImages);
    }
    ordered.addAll(recovered);
  }

  if (issues.isEmpty) {
    return ArchiveRepairReport(
      healthy: true,
      repaired: false,
      issues: const <String>[],
      recoveredEntries: recovered.length,
      skippedEntries: skipped,
    );
  }

  final outputPath = _uniqueOutputPath(path);
  try {
    final zipEntries = <ZipWriteEntry>[];
    for (final entry in ordered) {
      final lower = entry.name.toLowerCase();
      final deflate = lower != 'mimetype' &&
          !isDocImageEntryName(entry.name) &&
          _isTextEntry(lower);
      zipEntries.add(ZipWriteEntry(entry.name, entry.bytes, deflate: deflate));
    }
    final zipBytes = buildDocZip(zipEntries);
    File(outputPath).writeAsBytesSync(zipBytes, flush: true);
  } catch (_) {
    issues.add(ArchiveIssue.writeFailed);
    return ArchiveRepairReport(
      healthy: false,
      repaired: false,
      issues: issues.toList(growable: false),
      recoveredEntries: recovered.length,
      skippedEntries: skipped,
    );
  }
  return ArchiveRepairReport(
    healthy: false,
    repaired: true,
    issues: issues.toList(growable: false),
    recoveredEntries: recovered.length,
    skippedEntries: skipped,
    outputPath: outputPath,
  );
}
