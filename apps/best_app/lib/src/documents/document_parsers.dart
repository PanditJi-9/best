import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../native/best_rust_bridge.dart';
import 'document_models.dart';
import 'zip_document.dart';

const int _maxXmlBytes = 4 * 1024 * 1024;

String _decodeText(Uint8List bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return utf8.decode(bytes.sublist(3), allowMalformed: true);
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return utf8.decode(bytes, allowMalformed: true);
  }
}

String? _xmlAttr(String tag, String name) {
  final doubleQuoted = RegExp(
    '(?:^|\\s)$name\\s*=\\s*"([^"]*)"',
    caseSensitive: false,
  ).firstMatch(tag);
  if (doubleQuoted != null) return doubleQuoted.group(1);
  final singleQuoted = RegExp(
    "(?:^|\\s)$name\\s*=\\s*'([^']*)'",
    caseSensitive: false,
  ).firstMatch(tag);
  return singleQuoted?.group(1);
}

String _decodeEntities(String input) {
  var output = input.replaceAll('&nbsp;', ' ');
  output = output.replaceAllMapped(
    RegExp(r'&#x([0-9a-fA-F]+);'),
    (Match m) {
      final code = int.tryParse(m.group(1) ?? '', radix: 16);
      if (code == null || code <= 0 || code > 0x10FFFF) return '';
      return String.fromCharCode(code);
    },
  );
  output = output.replaceAllMapped(RegExp(r'&#(\d+);'), (Match m) {
    final code = int.tryParse(m.group(1) ?? '');
    if (code == null || code <= 0 || code > 0x10FFFF) return '';
    return String.fromCharCode(code);
  });
  return output
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');
}

String _stripTags(String html) {
  var text = html
      .replaceAll(RegExp(r'<script\b[^>]*>[\s\S]*?</script>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<style\b[^>]*>[\s\S]*?</style>', caseSensitive: false), ' ');
  text = text.replaceAll(
    RegExp(r'<br\s*/?>', caseSensitive: false),
    '\n\n',
  );
  text = text.replaceAll(
    RegExp(
      r'</(?:p|div|h[1-6]|li|tr|section|article|blockquote|pre)>',
      caseSensitive: false,
    ),
    '\n\n',
  );
  text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
  return _decodeEntities(text);
}

List<String> _htmlParagraphs(String html) {
  final stripped = _stripTags(html);
  final result = <String>[];
  for (final rawLine in stripped.split('\n')) {
    final line = rawLine
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\u0000'), '')
        .trim();
    if (line.isEmpty) continue;
    if (line.length > 2400) {
      var rest = line;
      while (rest.length > 2400) {
        var cut = rest.lastIndexOf(RegExp(r'[.!?؟。\s]'), 2400);
        if (cut < 1200) cut = 2400;
        result.add(rest.substring(0, cut).trim());
        rest = rest.substring(cut).trim();
      }
      if (rest.isNotEmpty) result.add(rest);
    } else {
      result.add(line);
    }
  }
  return result;
}

String _resolveHref(String baseDir, String href) {
  var value = href;
  try {
    value = Uri.decodeFull(href);
  } catch (_) {}
  final hash = value.indexOf('#');
  if (hash >= 0) value = value.substring(0, hash);
  value = value.replaceAll('\\', '/');
  final parts = <String>[];
  if (!value.startsWith('/') && baseDir.isNotEmpty) {
    for (final part in baseDir.split('/')) {
      if (part.isNotEmpty && part != '.') parts.add(part);
    }
  }
  for (final part in value.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else {
      parts.add(part);
    }
  }
  return parts.join('/');
}

String _dirOf(String path) {
  final index = path.lastIndexOf('/');
  if (index <= 0) return '';
  return path.substring(0, index);
}

class _EpubManifestItem {
  const _EpubManifestItem({
    required this.id,
    required this.href,
    required this.mediaType,
    required this.properties,
  });

  final String id;
  final String href;
  final String mediaType;
  final String properties;
}

class _EpubPackage {
  _EpubPackage({
    required this.opfPath,
    required this.title,
    required this.author,
    required this.language,
    required this.manifest,
    required this.spine,
    required this.coverHref,
  });

  final String opfPath;
  final String title;
  final String author;
  final String language;
  final List<_EpubManifestItem> manifest;
  final List<String> spine;
  final String? coverHref;
}

_EpubPackage? _parsePackage(DocZipReader reader) {
  String? opfPath;
  final container = reader.tryReadName('META-INF/container.xml');
  if (container != null && container.length <= _maxXmlBytes) {
    final text = _decodeText(container);
    final match = RegExp(
      "full-path\\s*=\\s*\"([^\"]+)\"|full-path\\s*=\\s*'([^']+)'",
    ).firstMatch(text);
    final raw = match?.group(1) ?? match?.group(2);
    if (raw != null && raw.trim().isNotEmpty) opfPath = raw.trim();
  }
  if (opfPath == null) {
    for (final entry in reader.entries) {
      if (entry.name.toLowerCase().endsWith('.opf')) {
        opfPath = entry.name.replaceAll('\\', '/');
        break;
      }
    }
  }
  if (opfPath == null) return null;
  final opfEntry = reader.findEntry(opfPath);
  if (opfEntry == null) return null;
  final opfBytes = reader.readEntrySync(opfEntry);
  if (opfBytes.length > _maxXmlBytes) return null;
  final opf = _decodeText(opfBytes);

  String readMeta(RegExp pattern) {
    final match = pattern.firstMatch(opf);
    if (match == null) return '';
    final raw = match.group(1) ?? '';
    return _decodeEntities(raw.replaceAll(RegExp(r'<[^>]+>'), '')).trim();
  }

  final title = readMeta(
    RegExp(
      r'<(?:dc:)?title\b[^>]*>([\s\S]*?)</(?:dc:)?title>',
      caseSensitive: false,
    ),
  );
  final author = readMeta(
    RegExp(
      r'<(?:dc:)?creator\b[^>]*>([\s\S]*?)</(?:dc:)?creator>',
      caseSensitive: false,
    ),
  );
  final language = readMeta(
    RegExp(
      r'<(?:dc:)?language\b[^>]*>([\s\S]*?)</(?:dc:)?language>',
      caseSensitive: false,
    ),
  );

  final manifest = <_EpubManifestItem>[];
  String? coverMetaId;
  for (final metaTag in RegExp(
    r'<meta\b[^>]*>',
    caseSensitive: false,
  ).allMatches(opf)) {
    final tag = metaTag.group(0) ?? '';
    if ((_xmlAttr(tag, 'name') ?? '').toLowerCase() == 'cover') {
      coverMetaId = _xmlAttr(tag, 'content');
    }
  }
  for (final itemTag in RegExp(
    r'<item\b[^>]*>',
    caseSensitive: false,
  ).allMatches(opf)) {
    final tag = itemTag.group(0) ?? '';
    final id = _xmlAttr(tag, 'id') ?? '';
    final href = _xmlAttr(tag, 'href') ?? '';
    if (href.isEmpty) continue;
    manifest.add(
      _EpubManifestItem(
        id: id,
        href: href,
        mediaType: (_xmlAttr(tag, 'media-type') ?? '').toLowerCase(),
        properties: (_xmlAttr(tag, 'properties') ?? '').toLowerCase(),
      ),
    );
  }
  final spine = <String>[];
  for (final refTag in RegExp(
    r'<itemref\b[^>]*>',
    caseSensitive: false,
  ).allMatches(opf)) {
    final idref = _xmlAttr(refTag.group(0) ?? '', 'idref');
    if (idref != null && idref.isNotEmpty) spine.add(idref);
  }

  final baseDir = _dirOf(opfPath.replaceAll('\\', '/'));
  String? coverHref;
  for (final item in manifest) {
    if (item.properties.split(' ').contains('cover-image')) {
      coverHref = _resolveHref(baseDir, item.href);
      break;
    }
  }
  if (coverHref == null && coverMetaId != null) {
    for (final item in manifest) {
      if (item.id == coverMetaId) {
        coverHref = _resolveHref(baseDir, item.href);
        break;
      }
    }
  }
  if (coverHref == null) {
    for (final item in manifest) {
      if (item.mediaType.startsWith('image/') &&
          (item.id.toLowerCase().contains('cover') ||
              item.href.toLowerCase().contains('cover'))) {
        coverHref = _resolveHref(baseDir, item.href);
        break;
      }
    }
  }
  if (coverHref == null) {
    for (final item in manifest) {
      if (item.mediaType.startsWith('image/')) {
        coverHref = _resolveHref(baseDir, item.href);
        break;
      }
    }
  }

  return _EpubPackage(
    opfPath: opfPath.replaceAll('\\', '/'),
    title: title,
    author: author,
    language: language,
    manifest: manifest,
    spine: spine,
    coverHref: coverHref,
  );
}

String _chapterTitleFromHtml(String html, List<String> paragraphs) {
  final heading = RegExp(
    r'<h([1-3])\b[^>]*>([\s\S]*?)</h\1>',
    caseSensitive: false,
  ).firstMatch(html);
  if (heading != null) {
    final title = _decodeEntities(
      (heading.group(2) ?? '').replaceAll(RegExp(r'<[^>]+>'), ' '),
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isNotEmpty && title.length <= 160) return title;
  }
  if (paragraphs.isNotEmpty && paragraphs.first.length <= 80) {
    // Keep chapter titles as headings only; body stays intact.
  }
  return '';
}

bool detectRtlText(String text, {String? language}) {
  final lang = (language ?? '').toLowerCase();
  if (lang.startsWith('ar') ||
      lang.startsWith('he') ||
      lang.startsWith('fa') ||
      lang.startsWith('ur')) {
    return true;
  }
  var rtl = 0;
  var latin = 0;
  final sample = text.length > 4000 ? text.substring(0, 4000) : text;
  for (final rune in sample.runes) {
    if ((rune >= 0x0590 && rune <= 0x08FF) ||
        (rune >= 0xFB1D && rune <= 0xFDFF) ||
        (rune >= 0xFE70 && rune <= 0xFEFF)) {
      rtl++;
    } else if ((rune >= 0x41 && rune <= 0x5A) ||
        (rune >= 0x61 && rune <= 0x7A)) {
      latin++;
    }
  }
  return rtl > 0 && rtl >= latin;
}

/// Pure-Dart EPUB 2/3 parser fallback (used when the native Rust parser is
/// unavailable, for repaired archives, and for local bookshelf metadata).
RustEpubVolume? parseEpubFileSync(String path, {String? fallbackTitle}) {
  DocZipReader? reader;
  try {
    reader = DocZipReader.openSync(path);
    final package = _parsePackage(reader);
    if (package == null) return null;
    final baseDir = _dirOf(package.opfPath);
    final itemsById = <String, _EpubManifestItem>{
      for (final item in package.manifest) item.id: item,
    };
    final orderedItems = <_EpubManifestItem>[];
    final seen = <String>{};
    for (final idref in package.spine) {
      final item = itemsById[idref];
      if (item == null) continue;
      final key = item.href.toLowerCase();
      if (!seen.add(key)) continue;
      final type = item.mediaType;
      final href = item.href.toLowerCase();
      if (type.contains('html') ||
          type.contains('xml') ||
          type.isEmpty ||
          href.endsWith('.xhtml') ||
          href.endsWith('.html') ||
          href.endsWith('.htm')) {
        orderedItems.add(item);
      }
    }
    if (orderedItems.isEmpty) {
      for (final item in package.manifest) {
        final href = item.href.toLowerCase();
        if (item.mediaType.contains('html') ||
            href.endsWith('.xhtml') ||
            href.endsWith('.html') ||
            href.endsWith('.htm')) {
          orderedItems.add(item);
        }
      }
    }
    final chapters = <RustEpubChapter>[];
    final sampleText = StringBuffer();
    for (var i = 0; i < orderedItems.length; i++) {
      final item = orderedItems[i];
      final fullPath = _resolveHref(baseDir, item.href);
      final entry = reader.findEntry(fullPath);
      if (entry == null) continue;
      Uint8List bytes;
      try {
        bytes = reader.readEntrySync(entry);
      } catch (_) {
        continue;
      }
      if (bytes.length > 8 * 1024 * 1024) continue;
      final html = _decodeText(bytes);
      final paragraphs = _htmlParagraphs(html);
      if (paragraphs.isEmpty) continue;
      final title = _chapterTitleFromHtml(html, paragraphs);
      chapters.add(
        RustEpubChapter(
          id: item.id.isEmpty ? 'chapter-$i' : item.id,
          title: title,
          paragraphs: paragraphs,
        ),
      );
      if (sampleText.length < 2000) {
        sampleText.write(paragraphs.take(3).join(' '));
      }
    }
    if (chapters.isEmpty) return null;
    final title = package.title.isNotEmpty
        ? package.title
        : (fallbackTitle?.trim().isNotEmpty == true
            ? fallbackTitle!.trim()
            : path.split('/').last);
    final isRtl = detectRtlText(
      sampleText.toString(),
      language: package.language,
    );
    return RustEpubVolume(
      title: title,
      author: package.author.isEmpty ? null : package.author,
      language: package.language.isNotEmpty
          ? package.language
          : (isRtl ? 'ar' : 'en'),
      isRtl: isRtl,
      chapters: chapters,
    );
  } catch (_) {
    return null;
  } finally {
    reader?.closeSync();
  }
}

/// Uses native Rust first, then the pure-Dart fallback.
/// Uses the pure-Dart EPUB parser directly (proper entity decoding,
/// single-quoted XML attributes, CSS stripping, bounded decompression).
RustEpubVolume? openEpubVolume(String path, {String? fallbackTitle}) {
  return parseEpubFileSync(path, fallbackTitle: fallbackTitle);
}

/// Runs EPUB parsing off the UI isolate so large books never freeze rendering.
Future<RustEpubVolume?> openEpubVolumeAsync(
  String path, {
  String? fallbackTitle,
}) {
  return Isolate.run(
    () => parseEpubFileSync(path, fallbackTitle: fallbackTitle),
  );
}

/// Reads EPUB/CBZ/TXT metadata off the UI isolate.
Future<({String title, String? author})> readLocalDocumentMetadataAsync(
  String path,
  LocalDocKind kind,
) {
  return Isolate.run(() => readLocalDocumentMetadataSync(path, kind));
}

/// Lightweight title/author metadata read for the local bookshelf.
({String title, String? author}) readEpubMetadataSync(String path) {
  final fallbackTitle = path.split('/').last;
  DocZipReader? reader;
  try {
    reader = DocZipReader.openSync(path);
    final package = _parsePackage(reader);
    if (package != null) {
      return (
        title: package.title.isNotEmpty ? package.title : fallbackTitle,
        author: package.author.isEmpty ? null : package.author,
      );
    }
  } catch (_) {
  } finally {
    reader?.closeSync();
  }
  return (title: fallbackTitle, author: null);
}

({String title, String? author}) readCbzMetadataSync(String path) {
  final fallbackTitle = path.split('/').last;
  DocZipReader? reader;
  try {
    reader = DocZipReader.openSync(path);
    final raw = reader.tryReadName('ComicInfo.xml') ??
        reader.tryReadName('comicinfo.xml');
    if (raw != null && raw.length < 512 * 1024) {
      final xml = _decodeText(raw);
      String tag(String name) {
        final match = RegExp(
          '<$name\\b[^>]*>([\\s\\S]*?)</$name>',
          caseSensitive: false,
        ).firstMatch(xml);
        if (match == null) return '';
        return _decodeEntities(match.group(1) ?? '')
            .replaceAll(RegExp(r'<[^>]+>'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
      }

      final series = tag('Series');
      final title = tag('Title');
      final number = tag('Number');
      final writer = tag('Writer');
      var resolved = series;
      if (resolved.isNotEmpty && title.isNotEmpty) {
        resolved = number.isEmpty ? '$series - $title' : '$series $number - $title';
      } else if (resolved.isEmpty) {
        resolved = title;
      }
      return (
        title: resolved.isNotEmpty ? resolved : fallbackTitle,
        author: writer.isNotEmpty ? writer : null,
      );
    }
  } catch (_) {
  } finally {
    reader?.closeSync();
  }
  return (title: fallbackTitle, author: null);
}

({String title, String? author}) readLocalDocumentMetadataSync(
  String path,
  LocalDocKind kind,
) {
  switch (kind) {
    case LocalDocKind.epub:
      return readEpubMetadataSync(path);
    case LocalDocKind.cbz:
      return readCbzMetadataSync(path);
    case LocalDocKind.txt:
      return (title: path.split('/').last, author: null);
  }
}

String _cleanFileName(String path) {
  final base = path.split('/').last;
  final dot = base.lastIndexOf('.');
  final stem = dot > 0 ? base.substring(0, dot) : base;
  return stem.trim().isEmpty ? base : stem.trim();
}

/// Extracts a cover image from an EPUB (`cover-image` / cover meta / first
/// image) or the first natural page of a CBZ. Returns null if unavailable.
Uint8List? extractCoverBytesSync(String path, LocalDocKind kind) {
  if (kind == LocalDocKind.txt) return null;
  DocZipReader? reader;
  try {
    reader = DocZipReader.openSync(path);
    if (kind == LocalDocKind.epub) {
      final package = _parsePackage(reader);
      if (package != null && package.coverHref != null) {
        final bytes = reader.tryReadName(package.coverHref!);
        if (bytes != null && bytes.isNotEmpty) return bytes;
      }
      final images = reader.entries
          .where((DocZipEntry e) => isDocImageEntryName(e.name))
          .toList()
        ..sort((DocZipEntry a, DocZipEntry b) =>
            naturalCompareStrings(a.name, b.name));
      for (final entry in images) {
        try {
          final bytes = reader.readEntrySync(entry);
          if (bytes.isNotEmpty) return bytes;
        } catch (_) {}
      }
      return null;
    }
    final pages = reader.entries
        .where((DocZipEntry e) => isDocImageEntryName(e.name))
        .toList()
      ..sort((DocZipEntry a, DocZipEntry b) =>
          naturalCompareStrings(a.name, b.name));
    if (pages.isEmpty) return null;
    return reader.readEntrySync(pages.first);
  } catch (_) {
    return null;
  } finally {
    reader?.closeSync();
  }
}

final Map<String, Uint8List?> _coverCache = <String, Uint8List?>{};

Uint8List? cachedCoverBytesSync(String path, LocalDocKind kind) {
  if (_coverCache.containsKey(path)) return _coverCache[path];
  final bytes = extractCoverBytesSync(path, kind);
  if (_coverCache.length >= 32) {
    _coverCache.remove(_coverCache.keys.first);
  }
  _coverCache[path] = bytes;
  return bytes;
}

// ---------------------------------------------------------------------------
// TXT support with automatic chapter splitting.
// ---------------------------------------------------------------------------

final List<RegExp> _txtHeadingPatterns = <RegExp>[
  RegExp(
    r'^\s*(?:chapter|ch\.?|part|book|prologue|epilogue|interlude|act)\b[^\n]{0,60}$',
    caseSensitive: false,
  ),
  RegExp(r'^\s*(?:الفصل|الباب|الجزء|مقدمة|خاتمة|فصل)\b[^\n]{0,60}$'),
  RegExp(r'^\s*#{1,3}\s+\S[^\n]{0,80}$'),
  RegExp(r'^\s*第[0-9一二三四五六七八九十百千零〇两]+[章节話话回卷部][^\n]{0,60}$'),
];

bool _isTxtHeading(String line) {
  final trimmed = line.trim();
  if (trimmed.isEmpty || trimmed.length > 90) return false;
  for (final pattern in _txtHeadingPatterns) {
    if (pattern.hasMatch(trimmed)) return true;
  }
  return false;
}

String _cleanHeading(String line) {
  return line
      .trim()
      .replaceFirst(RegExp(r'^#{1,6}\s*'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

List<String> _splitTxtParagraphs(String text) {
  final result = <String>[];
  final blocks = text.split(RegExp(r'\n\s*\n'));
  for (final block in blocks) {
    final joined = block
        .split('\n')
        .map((String l) => l.trim())
        .where((String l) => l.isNotEmpty)
        .join(' ')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();
    if (joined.isEmpty) continue;
    if (joined.length <= 2000) {
      result.add(joined);
      continue;
    }
    var rest = joined;
    while (rest.length > 2000) {
      var cut = rest.lastIndexOf(RegExp(r'[.!?؟。\s]'), 2000);
      if (cut < 800) cut = 2000;
      result.add(rest.substring(0, cut).trim());
      rest = rest.substring(cut).trim();
    }
    if (rest.isNotEmpty) result.add(rest);
  }
  return result;
}

/// Splits plain text into a [RustEpubVolume]: detected chapter headings first,
/// otherwise balanced length-based sections with localized fallback titles.
RustEpubVolume? txtVolumeFromText({
  required String title,
  required String content,
  String? language,
  String? fallbackTitleForEmpty,
}) {
  var text = content;
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (text.trim().isEmpty) return null;

  final lines = text.split('\n');
  final headings = <int>[];
  for (var i = 0; i < lines.length; i++) {
    if (_isTxtHeading(lines[i])) headings.add(i);
  }

  final chapters = <RustEpubChapter>[];
  if (headings.length >= 2) {
    final intro = lines.sublist(0, headings[0]).join('\n');
    final introParagraphs = _splitTxtParagraphs(intro);
    if (introParagraphs.isNotEmpty) {
      chapters.add(
        RustEpubChapter(id: 'txt-0', title: '', paragraphs: introParagraphs),
      );
    }
    for (var h = 0; h < headings.length; h++) {
      final start = headings[h];
      final end = h + 1 < headings.length ? headings[h + 1] : lines.length;
      final chapterTitle = _cleanHeading(lines[start]);
      final body = lines.sublist(start + 1, end).join('\n');
      final paragraphs = _splitTxtParagraphs(body);
      if (paragraphs.isEmpty) continue;
      chapters.add(
        RustEpubChapter(
          id: 'txt-${chapters.length}',
          title: chapterTitle,
          paragraphs: paragraphs,
        ),
      );
    }
  }
  if (chapters.isEmpty) {
    final paragraphs = _splitTxtParagraphs(text);
    if (paragraphs.isEmpty) return null;
    var current = <String>[];
    var chars = 0;
    var index = 0;
    void flush() {
      if (current.isEmpty) return;
      chapters.add(
        RustEpubChapter(
          id: 'txt-${index++}',
          title: '',
          paragraphs: List<String>.unmodifiable(current),
        ),
      );
      current = <String>[];
      chars = 0;
    }

    for (final paragraph in paragraphs) {
      current.add(paragraph);
      chars += paragraph.length;
      if (chars >= 3200 || current.length >= 28) flush();
    }
    flush();
  }
  if (chapters.isEmpty) return null;

  final sample = StringBuffer();
  for (final chapter in chapters.take(3)) {
    if (sample.length > 3000) break;
    sample.write(chapter.paragraphs.take(3).join(' '));
  }
  final isRtl = detectRtlText(sample.toString(), language: language);
  return RustEpubVolume(
    title: title.trim().isNotEmpty
        ? title.trim()
        : (fallbackTitleForEmpty ?? 'TXT'),
    author: null,
    language: language ?? (isRtl ? 'ar' : 'en'),
    isRtl: isRtl,
    chapters: chapters,
  );
}

RustEpubVolume? readTxtVolumeSync(String path, {String? fallbackTitle}) {
  try {
    final bytes = File(path).readAsBytesSync();
    final title = _cleanFileName(path);
    return txtVolumeFromText(
      title: title,
      content: _decodeText(bytes),
      fallbackTitleForEmpty: fallbackTitle ?? title,
    );
  } catch (_) {
    return null;
  }
}
