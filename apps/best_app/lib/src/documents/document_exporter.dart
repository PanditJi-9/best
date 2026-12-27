import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';

import 'document_models.dart';
import 'zip_document.dart';

/// One chapter passed to the PDF / image exporter.
class ExportChapter {
  const ExportChapter({required this.title, required this.paragraphs});

  final String title;
  final List<String> paragraphs;
}

class ExportResult {
  const ExportResult({
    required this.path,
    required this.pages,
    this.truncated = false,
  });

  final String path;
  final int pages;
  final bool truncated;
}

String _escapeHtml(String input) => input
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _safeFileStem(String title, {String fallback = 'document'}) {
  final cleaned = title
      .replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(' ', '_');
  final cut = cleaned.length > 48 ? cleaned.substring(0, 48) : cleaned;
  return cut.isEmpty ? fallback : cut;
}

Future<Directory> _exportsDirectory() async {
  Directory base;
  try {
    base = await getApplicationDocumentsDirectory();
  } catch (_) {
    base = Directory.systemTemp;
  }
  final dir = Directory('${base.path}/best_exports');
  await dir.create(recursive: true);
  return dir;
}

Future<File> writeExportedTextFile({
  required String title,
  required String extension,
  required String content,
  String kind = 'export',
}) async {
  final dir = await _exportsDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final path =
      '${dir.path}/${_safeFileStem(title)}_${kind}_$stamp.$extension';
  final file = File(path);
  await file.writeAsString(content, flush: true);
  return file;
}

// ---------------------------------------------------------------------------
// Highlights / notes export (Markdown, HTML, JSON)
// ---------------------------------------------------------------------------

Map<String, dynamic> _noteJson(
  DocumentNote note,
  String bookTitle,
  String? author,
  String positionLabel,
) =>
    <String, dynamic>{
      'book': bookTitle,
      'author': author,
      'chapter': note.chapterTitle,
      'position': note.position,
      'positionLabel': positionLabel,
      'paragraph': note.paragraphIndex,
      'pageFraction': note.fraction,
      'quote': note.quote,
      'note': note.text,
      'color': '#${(note.color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
      'updatedAt':
          note.updatedAt > 0 ? note.updatedAt : note.createdAt,
    };

String buildNotesJson({
  required String bookTitle,
  String? author,
  required List<DocumentNote> notes,
  required String Function(DocumentNote) positionLabel,
}) {
  final payload = <String, dynamic>{
    'format': 'best-highlights',
    'book': bookTitle,
    'author': author,
    'exportedAt': DateTime.now().millisecondsSinceEpoch,
    'notes': <Map<String, dynamic>>[
      for (final note in notes)
        _noteJson(note, bookTitle, author, positionLabel(note)),
    ],
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

String buildNotesMarkdown({
  required String bookTitle,
  String? author,
  required List<DocumentNote> notes,
  required String Function(DocumentNote) positionLabel,
}) {
  final buffer = StringBuffer()..writeln('# $bookTitle');
  if (author != null && author.trim().isNotEmpty) {
    buffer.writeln();
    buffer.writeln('*${author.trim()}*');
  }
  buffer.writeln();
  buffer.writeln('## Highlights & notes');
  for (final note in notes) {
    buffer.writeln();
    final label = positionLabel(note);
    final chapter =
        note.chapterTitle.trim().isEmpty ? '' : ' — ${note.chapterTitle.trim()}';
    buffer.writeln('### $label$chapter');
    if (note.quote.trim().isNotEmpty) {
      buffer.writeln();
      for (final line in note.quote.trim().split('\n')) {
        buffer.writeln('> ${line.trim()}');
      }
    }
    if (note.text.trim().isNotEmpty) {
      buffer.writeln();
      buffer.writeln(note.text.trim());
    }
  }
  buffer.writeln();
  return buffer.toString();
}

String buildNotesHtml({
  required String bookTitle,
  String? author,
  required List<DocumentNote> notes,
  required String Function(DocumentNote) positionLabel,
  bool rtl = false,
}) {
  final buffer = StringBuffer()
    ..writeln('<!DOCTYPE html>')
    ..writeln(
      '<html lang="${rtl ? 'ar' : 'en'}" dir="${rtl ? 'rtl' : 'ltr'}">',
    )
    ..writeln('<head>')
    ..writeln('<meta charset="utf-8">')
    ..writeln(
      '<meta name="viewport" content="width=device-width, initial-scale=1">',
    )
    ..writeln('<title>${_escapeHtml(bookTitle)}</title>')
    ..writeln('<style>')
    ..writeln(
      'body{font-family:Georgia,"Noto Naskh Arabic",serif;max-width:760px;'
      'margin:32px auto;padding:0 20px;line-height:1.75;color:#1d1914;'
      'background:#fdf9f2}'
      'h1{font-size:1.8rem;margin-bottom:.2em}'
      '.by{color:#6b5f52;margin-top:0}'
      '.note{border-inline-start:4px solid #F25B4C;padding:10px 16px;'
      'margin:20px 0;background:#fff;border-radius:8px}'
      '.meta{font-size:.82rem;color:#8a7b6c;margin-bottom:6px}'
      'blockquote{margin:8px 0;padding-inline-start:12px;'
      'border-inline-start:2px solid #e2d7c4;color:#4a4036}'
      '.text{font-weight:600;margin-top:6px}'
      '</style>')
    ..writeln('</head>')
    ..writeln('<body>')
    ..writeln('<h1>${_escapeHtml(bookTitle)}</h1>');
  if (author != null && author.trim().isNotEmpty) {
    buffer.writeln('<p class="by">${_escapeHtml(author.trim())}</p>');
  }
  for (final note in notes) {
    buffer.writeln('<div class="note" '
        'style="border-inline-start-color:'
        '#${(note.color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}">');
    final chapter = note.chapterTitle.trim();
    final meta = chapter.isEmpty
        ? positionLabel(note)
        : '${positionLabel(note)} — $chapter';
    buffer.writeln('<div class="meta">${_escapeHtml(meta)}</div>');
    if (note.quote.trim().isNotEmpty) {
      buffer.writeln(
        '<blockquote>${_escapeHtml(note.quote.trim())}</blockquote>',
      );
    }
    if (note.text.trim().isNotEmpty) {
      buffer
        ..writeln('<div class="text">${_escapeHtml(note.text.trim())}</div>');
    }
    buffer.writeln('</div>');
  }
  buffer
    ..writeln('</body>')
    ..writeln('</html>');
  return buffer.toString();
}

// ---------------------------------------------------------------------------
// Text pagination + rasterisation (used for PDF and PNG image export)
// ---------------------------------------------------------------------------

const double _pageWidth = 900;
const double _pageHeight = 1272;
const double _pageMargin = 76;
const double _contentWidth = _pageWidth - _pageMargin * 2;
const double _contentHeight = _pageHeight - _pageMargin * 2;
const double _blockGap = 16;
const int _maxExportPages = 100;

class _ExportBlock {
  const _ExportBlock(this.text, this.kind);

  final String text;
  final int kind; // 0 title, 1 heading, 2 body, 3 toc line
}

class _TextPage {
  final List<_ExportBlock> blocks = <_ExportBlock>[];
}

ui.Paragraph _buildParagraph(_ExportBlock block, bool rtl) {
  final double fontSize = switch (block.kind) {
    0 => 40,
    1 => 30,
    2 => 22,
    _ => 19,
  };
  final double height = switch (block.kind) {
    0 => 1.25,
    1 => 1.35,
    2 => 1.75,
    _ => 1.5,
  };
  final ui.FontWeight weight =
      block.kind == 0 || block.kind == 1
          ? ui.FontWeight.w700
          : ui.FontWeight.w400;
  final style = ui.ParagraphStyle(
    textDirection: rtl ? ui.TextDirection.rtl : ui.TextDirection.ltr,
    textAlign: ui.TextAlign.start,
    fontSize: fontSize,
    height: height,
    fontWeight: weight,
  );
  final builder = ui.ParagraphBuilder(style)
    ..pushStyle(
      ui.TextStyle(
        color: const ui.Color(0xFF15120F),
        fontSize: fontSize,
        height: height,
        fontWeight: weight,
      ),
    )
    ..addText(block.text);
  return builder.build();
}

double _measureBlock(_ExportBlock block, bool rtl, {double? width}) {
  final paragraph = _buildParagraph(block, rtl);
  paragraph.layout(ui.ParagraphConstraints(width: width ?? _contentWidth));
  final height = paragraph.height;
  paragraph.dispose();
  return height;
}

({String head, String tail}) _splitTextToFit(
  String text,
  double available,
  bool rtl,
) {
  if (available <= 60) return (head: '', tail: text);
  var low = 1;
  var high = text.length;
  var best = 0;
  while (low <= high) {
    final mid = (low + high) ~/ 2;
    final candidate = text.substring(0, mid);
    final fits = _measureBlock(_ExportBlock(candidate, 2), rtl) <= available;
    if (fits) {
      best = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  if (best <= 0) return (head: '', tail: text);
  var cut = best;
  if (best < text.length) {
    final lastSpace = text.lastIndexOf(RegExp(r'\s'), best);
    if (lastSpace > best ~/ 2) cut = lastSpace;
  }
  var head = text.substring(0, cut).trimRight();
  var tail = text.substring(cut).trimLeft();
  if (head.isEmpty) {
    head = text.substring(0, best);
    tail = text.substring(best);
  }
  return (head: head, tail: tail);
}

List<_TextPage> _flowBlocks(
  List<_ExportBlock> blocks,
  bool rtl, {
  int maxPages = _maxExportPages,
}) {
  final pages = <_TextPage>[];
  var page = _TextPage();
  var used = 0.0;
  void nextPage() {
    if (page.blocks.isNotEmpty) pages.add(page);
    page = _TextPage();
    used = 0;
  }

  for (final block in blocks) {
    if (pages.length >= maxPages) break;
    final height = _measureBlock(block, rtl);
    if (used > 0 && used + height > _contentHeight) nextPage();
    if (used + height > _contentHeight) {
      // A single oversized TOC line: still place it on its own page.
      page.blocks.add(block);
      used += height + _blockGap;
      continue;
    }
    page.blocks.add(block);
    used += height + (block.kind == 2 ? _blockGap : _blockGap * 0.85);
  }
  if (page.blocks.isNotEmpty) pages.add(page);
  if (pages.isEmpty) pages.add(_TextPage()..blocks.add(const _ExportBlock(' ', 2)));
  return pages;
}

class _ChapterLayout {
  const _ChapterLayout({
    required this.pages,
    required this.chapterStarts,
    required this.truncated,
  });

  final List<_TextPage> pages;
  final List<int> chapterStarts;
  final bool truncated;
}

_ChapterLayout _layoutChapters({
  required List<ExportChapter> chapters,
  required List<String> chapterTitles,
  required bool rtl,
  required int maxPages,
}) {
  final pages = <_TextPage>[];
  final starts = <int>[];
  var truncated = false;
  for (var c = 0; c < chapters.length; c++) {
    if (pages.length >= maxPages) {
      truncated = true;
      break;
    }
    final chapter = chapters[c];
    final title = chapterTitles[c].trim().isEmpty
        ? '—'
        : chapterTitles[c].trim();
    starts.add(pages.length);
    var page = _TextPage();
    var used = 0.0;
    void flush() {
      if (page.blocks.isNotEmpty) pages.add(page);
      page = _TextPage();
      used = 0;
    }

    final heading = _ExportBlock(title, 1);
    final headingHeight = _measureBlock(heading, rtl);
    page.blocks.add(heading);
    used += headingHeight + _blockGap * 1.3;

    var hitLimit = false;
    for (final paragraph in chapter.paragraphs) {
      var text = paragraph.trim();
      if (text.isEmpty) continue;
      while (text.isNotEmpty) {
        if (pages.length >= maxPages) {
          truncated = true;
          hitLimit = true;
          break;
        }
        final available = _contentHeight - used;
        final candidate = _ExportBlock(text, 2);
        final height = _measureBlock(candidate, rtl);
        if (height <= available) {
          page.blocks.add(candidate);
          used += height + _blockGap;
          text = '';
        } else {
          final split = _splitTextToFit(text, available - _blockGap, rtl);
          if (split.head.isEmpty) {
            flush();
            continue;
          }
          page.blocks.add(_ExportBlock(split.head, 2));
          text = split.tail;
          flush();
        }
      }
      if (hitLimit) break;
    }
    flush();
    if (hitLimit) break;
  }
  return _ChapterLayout(
    pages: pages,
    chapterStarts: starts,
    truncated: truncated,
  );
}

List<_TextPage> _layoutToc({
  required String tocTitle,
  required List<String> labels,
  required List<int> chapterStarts,
  required bool rtl,
}) {
  var tocCount = 1;
  var result = const <_TextPage>[];
  for (var iteration = 0; iteration < 4; iteration++) {
    final blocks = <_ExportBlock>[
      _ExportBlock(tocTitle.trim().isEmpty ? 'Contents' : tocTitle.trim(), 0),
    ];
    for (var i = 0; i < labels.length && i < chapterStarts.length; i++) {
      final pageNumber = tocCount + chapterStarts[i] + 1;
      final label = labels[i].trim().isEmpty
          ? 'Chapter ${i + 1}'
          : labels[i].trim();
      blocks.add(_ExportBlock('$label   ·   $pageNumber', 3));
    }
    final pages = _flowBlocks(blocks, rtl, maxPages: 6);
    result = pages;
    if (pages.length == tocCount) break;
    tocCount = pages.length;
  }
  return result;
}

Future<ui.Image> _rasterizePage(_TextPage page, bool rtl) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(
    recorder,
    const ui.Rect.fromLTWH(0, 0, _pageWidth, _pageHeight),
  );
  canvas.drawRect(
    const ui.Rect.fromLTWH(0, 0, _pageWidth, _pageHeight),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  canvas.drawRect(
    const ui.Rect.fromLTWH(0, 0, _pageWidth, 10),
    ui.Paint()..color = const ui.Color(0xFFF25B4C),
  );
  var y = _pageMargin;
  for (final block in page.blocks) {
    final paragraph = _buildParagraph(block, rtl);
    paragraph.layout(ui.ParagraphConstraints(width: _contentWidth));
    canvas.drawParagraph(paragraph, ui.Offset(_pageMargin, y));
    y += paragraph.height +
        (block.kind == 2 ? _blockGap : _blockGap * 0.85);
    paragraph.dispose();
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(_pageWidth.toInt(), _pageHeight.toInt());
  picture.dispose();
  return image;
}

// ---------------------------------------------------------------------------
// Minimal PDF writer embedding page images (no external package).
// ---------------------------------------------------------------------------

class _PdfPage {
  const _PdfPage({
    required this.width,
    required this.height,
    required this.data,
    required this.filter,
  });

  final int width;
  final int height;
  final Uint8List data;
  final String filter;
}

String _pdfHexText(String input) {
  final buffer = StringBuffer('<FEFF');
  for (final unit in input.codeUnits) {
    buffer.write(unit.toRadixString(16).padLeft(4, '0').toUpperCase());
  }
  buffer.write('>');
  return buffer.toString();
}

Uint8List _buildPdf({required List<_PdfPage> pages, required String title}) {
  final out = BytesBuilder(copy: false);
  var length = 0;
  void writeAscii(String text) {
    final bytes = latin1.encode(text);
    out.add(bytes);
    length += bytes.length;
  }

  void writeBytes(List<int> bytes) {
    out.add(bytes);
    length += bytes.length;
  }

  final offsets = <int>[0];
  void beginObject(int number) {
    if (number != offsets.length) {
      throw StateError('pdf object order');
    }
    offsets.add(length);
    writeAscii('$number 0 obj\n');
  }

  void endObject() => writeAscii('endobj\n');

  writeAscii('%PDF-1.4\n');
  writeBytes(const <int>[0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);

  beginObject(1);
  writeAscii('<< /Type /Catalog /Pages 2 0 R >>\n');
  endObject();

  beginObject(2);
  final kids = StringBuffer();
  for (var i = 0; i < pages.length; i++) {
    kids.write('${4 + i * 3} 0 R ');
  }
  writeAscii('<< /Type /Pages /Count ${pages.length} /Kids [$kids] >>\n');
  endObject();

  beginObject(3);
  writeAscii(
    '<< /Producer (Best) /Title ${_pdfHexText(title)} >>\n',
  );
  endObject();

  for (var i = 0; i < pages.length; i++) {
    final page = pages[i];
    final pageObj = 4 + i * 3;
    final imageObj = pageObj + 1;
    final contentObj = pageObj + 2;
    final content =
        'q ${page.width} 0 0 ${page.height} 0 0 cm /Im0 Do Q\n';

    beginObject(pageObj);
    writeAscii(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${page.width} '
      '${page.height}] /Resources << /XObject << /Im0 $imageObj 0 R >> >> '
      '/Contents $contentObj 0 R >>\n',
    );
    endObject();

    beginObject(imageObj);
    writeAscii(
      '<< /Type /XObject /Subtype /Image /Width ${page.width} /Height '
      '${page.height} /ColorSpace /DeviceRGB /BitsPerComponent 8 '
      '/Filter ${page.filter} /Length ${page.data.length} >>\nstream\n',
    );
    writeBytes(page.data);
    writeAscii('\nendstream\n');
    endObject();

    beginObject(contentObj);
    final contentBytes = latin1.encode(content);
    writeAscii('<< /Length ${contentBytes.length} >>\nstream\n');
    writeBytes(contentBytes);
    writeAscii('endstream\n');
    endObject();
  }

  final count = offsets.length - 1;
  final xrefOffset = length;
  writeAscii('xref\n0 ${count + 1}\n');
  writeAscii('0000000000 65535 f \n');
  for (var i = 1; i <= count; i++) {
    writeAscii('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
  }
  writeAscii(
    'trailer\n<< /Size ${count + 1} /Root 1 0 R /Info 3 0 R >>\n'
    'startxref\n$xrefOffset\n%%EOF\n',
  );
  return out.toBytes();
}

Future<_PdfPage> _imageToPdfPage(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (data == null) throw StateError('render failed');
  final rgba = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  final rgb = Uint8List(image.width * image.height * 3);
  var j = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    rgb[j++] = rgba[i];
    rgb[j++] = rgba[i + 1];
    rgb[j++] = rgba[i + 2];
  }
  final zipped = ZLibEncoder(level: 6).convert(rgb);
  return _PdfPage(
    width: image.width,
    height: image.height,
    data: Uint8List.fromList(zipped),
    filter: '/FlateDecode',
  );
}

/// Returns `(width, height)` for a baseline 3-component JPEG, or null when the
/// image needs to be decoded/re-encoded.
(int, int)? _jpegRgbDimensions(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
  var i = 2;
  while (i + 9 < bytes.length) {
    if (bytes[i] != 0xFF) {
      i++;
      continue;
    }
    final marker = bytes[i + 1];
    if (marker == 0xFF) {
      i++;
      continue;
    }
    if (marker == 0xD8 || marker == 0x01 ||
        (marker >= 0xD0 && marker <= 0xD7)) {
      i += 2;
      continue;
    }
    if (marker == 0xD9 || marker == 0xDA) break;
    final segLen = (bytes[i + 2] << 8) | bytes[i + 3];
    if (segLen < 2) break;
    final isSof = marker >= 0xC0 &&
        marker <= 0xCF &&
        marker != 0xC4 &&
        marker != 0xC8 &&
        marker != 0xCC;
    if (isSof) {
      if (segLen < 8) return null;
      final height = (bytes[i + 5] << 8) | bytes[i + 6];
      final width = (bytes[i + 7] << 8) | bytes[i + 8];
      final components = bytes[i + 9];
      if (width > 0 && height > 0 && components == 3) {
        return (width, height);
      }
      return null;
    }
    i += 2 + segLen;
  }
  return null;
}

Future<_PdfPage?> _decodeToPdfPage(Uint8List bytes) async {
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    image = frame.image;
    return await _imageToPdfPage(image);
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}

Future<File> _writeBytesFile(String name, Uint8List bytes) async {
  final dir = await _exportsDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  final file = File('${dir.path}/${stem}_$stamp$ext');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

String _imageEntryExtension(Uint8List bytes, String name) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'jpg';
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'png';
  }
  if (bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46) {
    return 'gif';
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
    return 'webp';
  }
  final dot = name.lastIndexOf('.');
  if (dot > 0 && dot < name.length - 1) {
    return name.substring(dot + 1).toLowerCase();
  }
  return 'img';
}

/// Exports a chapter or the whole text book as an image-based PDF (with a
/// simple contents index) or as a ZIP of page PNG images.
Future<ExportResult> exportTextChapters({
  required String title,
  String? author,
  required List<ExportChapter> chapters,
  required bool rtl,
  required bool asPdf,
  required String tocTitle,
  required String Function(int index) chapterLabel,
}) async {
  if (chapters.isEmpty) throw ArgumentError('no chapters');
  final labels = <String>[
    for (var i = 0; i < chapters.length; i++) chapterLabel(i),
  ];
  final content = _layoutChapters(
    chapters: chapters,
    chapterTitles: labels,
    rtl: rtl,
    maxPages: _maxExportPages,
  );
  final toc = _layoutToc(
    tocTitle: tocTitle,
    labels: labels,
    chapterStarts: content.chapterStarts,
    rtl: rtl,
  );
  final pages = <_TextPage>[...toc, ...content.pages];
  final stem = _safeFileStem(title);
  if (asPdf) {
    final pdfPages = <_PdfPage>[];
    for (final page in pages) {
      final image = await _rasterizePage(page, rtl);
      try {
        pdfPages.add(await _imageToPdfPage(image));
      } finally {
        image.dispose();
      }
    }
    final bytes = _buildPdf(pages: pdfPages, title: title);
    final file = await _writeBytesFile('${stem}_export.pdf', bytes);
    return ExportResult(
      path: file.path,
      pages: pages.length,
      truncated: content.truncated,
    );
  }
  final entries = <ZipWriteEntry>[];
  for (var i = 0; i < pages.length; i++) {
    final image = await _rasterizePage(pages[i], rtl);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('render failed');
      final bytes =
          png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
      entries.add(
        ZipWriteEntry(
          'page-${(i + 1).toString().padLeft(3, '0')}.png',
          bytes,
        ),
      );
    } finally {
      image.dispose();
    }
  }
  final zipBytes = buildDocZip(entries);
  final file = await _writeBytesFile('${stem}_images.zip', zipBytes);
  return ExportResult(
    path: file.path,
    pages: entries.length,
    truncated: content.truncated,
  );
}

/// Exports all pages of a local CBZ archive as an image PDF (JPEG entries are
/// embedded directly, other formats are decoded to RGB) or as a ZIP of images.
Future<ExportResult> exportCbzArchive({
  required String archivePath,
  required String title,
  required bool asPdf,
}) async {
  const int maxPages = 150;
  DocZipReader? reader;
  try {
    reader = DocZipReader.openSync(archivePath);
    final pages = reader.entries
        .where((DocZipEntry e) => isDocImageEntryName(e.name))
        .toList()
      ..sort((DocZipEntry a, DocZipEntry b) =>
          naturalCompareStrings(a.name, b.name));
    if (pages.isEmpty) throw const FormatException('zip: no page images');
    final truncated = pages.length > maxPages;
    final limited = pages.take(maxPages).toList();
    final stem = _safeFileStem(title);
    if (asPdf) {
      final pdfPages = <_PdfPage>[];
      for (final entry in limited) {
        Uint8List bytes;
        try {
          bytes = reader.readEntrySync(entry);
        } catch (_) {
          continue;
        }
        final jpeg = _jpegRgbDimensions(bytes);
        if (jpeg != null) {
          pdfPages.add(
            _PdfPage(
              width: jpeg.$1,
              height: jpeg.$2,
              data: bytes,
              filter: '/DCTDecode',
            ),
          );
        } else {
          final decoded = await _decodeToPdfPage(bytes);
          if (decoded != null) pdfPages.add(decoded);
        }
      }
      if (pdfPages.isEmpty) {
        throw const FormatException('zip: no decodable pages');
      }
      final pdf = _buildPdf(pages: pdfPages, title: title);
      final file = await _writeBytesFile('${stem}_export.pdf', pdf);
      return ExportResult(
        path: file.path,
        pages: pdfPages.length,
        truncated: truncated,
      );
    }
    final entries = <ZipWriteEntry>[];
    for (var i = 0; i < limited.length; i++) {
      Uint8List bytes;
      try {
        bytes = reader.readEntrySync(limited[i]);
      } catch (_) {
        continue;
      }
      if (bytes.isEmpty) continue;
      final ext = _imageEntryExtension(bytes, limited[i].name);
      entries.add(
        ZipWriteEntry(
          'page-${(entries.length + 1).toString().padLeft(3, '0')}.$ext',
          bytes,
        ),
      );
    }
    if (entries.isEmpty) {
      throw const FormatException('zip: no decodable pages');
    }
    final zip = buildDocZip(entries);
    final file = await _writeBytesFile('${stem}_images.zip', zip);
    return ExportResult(
      path: file.path,
      pages: entries.length,
      truncated: truncated,
    );
  } finally {
    reader?.closeSync();
  }
}

Future<File> writeLibraryBackupFile(String json) async {
  final dir = await _exportsDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final file = File('${dir.path}/best-library-backup-$stamp.json');
  await file.writeAsString(json, flush: true);
  return file;
}
