import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:best_domain/best_domain.dart';

import '../ocr/ocr_client.dart';
import 'auto_crop.dart';

/// Recognizes and translates only the selected rectangle of a page image.
///
/// A dedicated cache-less [OcrClient] is used on purpose: a region result must
/// never replace the cached translation for the whole page.
Future<List<Bubble>> translateRegion({
  required Uint8List pageBytes,
  required Rect normalized,
  String? seriesOrigin,
}) async {
  final cropped = await cropImageRegion(pageBytes, normalized);
  if (cropped == null || cropped.isEmpty) {
    throw StateError('Could not crop the selected region');
  }
  final client = OcrClient();
  final result = await client.processAndTranslatePage(
    unitId: '__reader_region__',
    pageIndex: 0,
    imageBytes: cropped,
    seriesOrigin: seriesOrigin,
  );
  if (result.imageWidth <= 0 || result.imageHeight <= 0) {
    throw StateError('No dialogue was recognized in the selected region');
  }
  return result.bubbles;
}
