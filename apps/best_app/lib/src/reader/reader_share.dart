import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

const Color _cardBackground = Color(0xFF0B0D12);
const Color _cardSurface = Color(0xFF151922);
const Color _cardAccent = Color(0xFFF6B26B);

bool _isArabic(String text) =>
    RegExp(r'[\u0600-\u06FF]').hasMatch(text);

TextPainter _painter(
  String text, {
  required TextStyle style,
  required double maxWidth,
  int maxLines = 4,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: _isArabic(text) ? TextDirection.rtl : TextDirection.ltr,
    textAlign: _isArabic(text) ? TextAlign.right : TextAlign.left,
    maxLines: maxLines,
    ellipsis: '…',
  )..layout(maxWidth: maxWidth);
  return painter;
}

/// Draws a shareable card: work title, chapter/page line, the captured page
/// image and an optional note excerpt. Returns the encoded PNG bytes.
Future<Uint8List> buildReaderSharePng({
  required String workTitle,
  required String chapterTitle,
  required String pageLabel,
  String? excerpt,
  ui.Image? pageImage,
}) async {
  const width = 1080.0;
  const padding = 44.0;
  const contentWidth = width - padding * 2;
  const titleStyle = TextStyle(
    color: Colors.white,
    fontSize: 42,
    fontWeight: FontWeight.w800,
    height: 1.2,
  );
  const subtitleStyle = TextStyle(
    color: Color(0xFFB8C0CF),
    fontSize: 28,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );
  const pageStyle = TextStyle(
    color: _cardAccent,
    fontSize: 26,
    fontWeight: FontWeight.w700,
    height: 1.3,
  );
  const excerptStyle = TextStyle(
    color: Colors.white,
    fontSize: 30,
    fontWeight: FontWeight.w500,
    height: 1.45,
  );

  final title = _painter(
    workTitle,
    style: titleStyle,
    maxWidth: contentWidth,
    maxLines: 2,
  );
  final subtitle = _painter(
    '$chapterTitle · $pageLabel',
    style: subtitleStyle,
    maxWidth: contentWidth,
    maxLines: 2,
  );
  final excerptPainter = excerpt == null || excerpt.trim().isEmpty
      ? null
      : _painter(
          excerpt.trim(),
          style: excerptStyle,
          maxWidth: contentWidth - 40,
          maxLines: 8,
        );

  var pageWidth = 0.0;
  var pageHeight = 0.0;
  if (pageImage != null && pageImage.width > 0 && pageImage.height > 0) {
    final scale = contentWidth / pageImage.width;
    pageWidth = contentWidth;
    // Keep the whole page readable without turning a webtoon strip into a
    // multi-screen poster: very tall scans are fitted inside a portrait box.
    pageHeight = pageImage.height * scale;
    const maxBodyHeight = 1480.0;
    if (pageHeight > maxBodyHeight) {
      pageHeight = maxBodyHeight;
      pageWidth = pageImage.width * (maxBodyHeight / pageImage.height);
    }
  }

  final headerHeight = padding + title.height + 10 + subtitle.height + padding;
  final excerptBlock = excerptPainter == null
      ? 0.0
      : padding * 0.5 + excerptPainter.height + padding * 0.5;
  final bodyGap = pageHeight > 0 ? 24.0 : 0.0;
  final totalHeight =
      headerHeight + bodyGap + pageHeight + excerptBlock + padding;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final bounds = Rect.fromLTWH(0, 0, width, totalHeight);
  canvas.drawRect(bounds, Paint()..color = _cardBackground);
  // Subtle top accent bar in the app's aurora family.
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, width, 8),
    Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF6C5CE7), Color(0xFF00C2A8), Color(0xFFF6B26B)],
      ).createShader(const Rect.fromLTWH(0, 0, width, 8)),
  );

  var y = padding;
  title.paint(canvas, Offset(padding, y));
  y += title.height + 10;
  subtitle.paint(canvas, Offset(padding, y));
  y += subtitle.height + padding;

  if (pageImage != null && pageHeight > 0) {
    y += bodyGap;
    final dst = Rect.fromLTWH(
      (width - pageWidth) / 2,
      y,
      pageWidth,
      pageHeight,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        dst.inflate(4),
        const Radius.circular(18),
      ),
      Paint()..color = _cardSurface,
    );
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(dst, const Radius.circular(14)));
    canvas.drawImageRect(
      pageImage,
      Rect.fromLTWH(
        0,
        0,
        pageImage.width.toDouble(),
        pageImage.height.toDouble(),
      ),
      dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
    y += pageHeight;
  }

  if (excerptPainter != null) {
    final cardRect = Rect.fromLTWH(
      padding,
      y + padding * 0.5,
      contentWidth,
      excerptPainter.height + padding,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(cardRect, const Radius.circular(22)),
      Paint()..color = _cardSurface,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(padding, cardRect.top, 6, cardRect.height),
        const Radius.circular(4),
      ),
      Paint()..color = _cardAccent,
    );
    excerptPainter.paint(
      canvas,
      Offset(padding + 26, cardRect.top + padding * 0.5),
    );
  }

  final picture = recorder.endRecording();
  final image = await picture.toImage(width.round(), totalHeight.ceil());
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) {
      throw StateError('Could not encode share image');
    }
    return data.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}

/// Writes the card to the cache directory and opens the system share sheet.
Future<ui.Image?> decodeShareBytes(Uint8List? bytes) async {
  if (bytes == null || bytes.isEmpty) return null;
  try {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1400);
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    return null;
  }
}

Future<void> shareReaderCard({
  required String workTitle,
  required String chapterTitle,
  required String pageLabel,
  String? excerpt,
  ui.Image? pageImage,
  Uint8List? pageBytes,
  Rect? origin,
}) async {
  ui.Image? decoded;
  var image = pageImage;
  if (image == null && pageBytes != null && pageBytes.isNotEmpty) {
    decoded = await decodeShareBytes(pageBytes);
    image = decoded;
  }
  try {
    final bytes = await buildReaderSharePng(
      workTitle: workTitle,
      chapterTitle: chapterTitle,
      pageLabel: pageLabel,
      excerpt: excerpt,
      pageImage: image,
    );
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/best_reader_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        title: workTitle,
        subject: '$workTitle · $pageLabel',
        text: excerpt == null || excerpt.trim().isEmpty
            ? '$workTitle · $chapterTitle · $pageLabel'
            : excerpt.trim(),
        sharePositionOrigin: origin,
      ),
    );
  } finally {
    decoded?.dispose();
  }
}
