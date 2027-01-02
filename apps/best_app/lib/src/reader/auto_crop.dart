import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Fractional crop insets around a page, each 0..1 of the page dimension.
class ReaderCropFractions {
  const ReaderCropFractions({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  const ReaderCropFractions.none()
    : left = 0,
      top = 0,
      right = 0,
      bottom = 0;

  final double left;
  final double top;
  final double right;
  final double bottom;

  bool get isEmpty =>
      left + top + right + bottom <= 0.0005 ||
      left + right >= 0.85 ||
      top + bottom >= 0.85;

  /// Clamps every inset to [limit] and rejects degenerate totals.
  ReaderCropFractions limited(double limit) {
    final l = left.clamp(0.0, limit).toDouble();
    final r = right.clamp(0.0, limit).toDouble();
    final t = top.clamp(0.0, limit).toDouble();
    final b = bottom.clamp(0.0, limit).toDouble();
    return ReaderCropFractions(left: l, top: t, right: r, bottom: b);
  }

  /// Even crop on every edge, for the manual margin control.
  factory ReaderCropFractions.uniform(double margin) => ReaderCropFractions(
    left: margin,
    top: margin,
    right: margin,
    bottom: margin,
  );
}

/// Crops fractional margins from a page without changing its layout box.
///
/// The child is scaled up around the computed focal point and clipped to its
/// original box, so cropping never reflows pages, drops bubbles out of sync or
/// reports overflow. Returns [child] unchanged when there is nothing to crop.
class ReaderCropFrame extends StatelessWidget {
  const ReaderCropFrame({
    super.key,
    required this.fractions,
    required this.child,
  });

  final ReaderCropFractions fractions;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final f = fractions;
    if (f.isEmpty) return child;
    final l = f.left.clamp(0.0, 0.3).toDouble();
    final r = f.right.clamp(0.0, 0.3).toDouble();
    final t = f.top.clamp(0.0, 0.3).toDouble();
    final b = f.bottom.clamp(0.0, 0.3).toDouble();
    if (l + r >= 0.8 || t + b >= 0.8) return child;
    final sx = 1 / (1 - l - r);
    final sy = 1 / (1 - t - b);
    final s = math.min(sx, sy);
    final ax = (l + r) > 0 ? (l - r) / (l + r) : 0.0;
    final ay = (t + b) > 0 ? (t - b) / (t + b) : 0.0;
    return ClipRect(
      child: Transform(
        alignment: Alignment(ax, ay),
        transform: Matrix4.diagonal3Values(s, s, 1),
        child: child,
      ),
    );
  }
}

/// Finds blank bands at the very top and bottom of a long webtoon strip.
///
/// Only the edge bands are measured, so a white gutter inside the artwork is
/// never touched. Returns `null` when nothing worth trimming is found.
Future<ReaderCropFractions?> detectVerticalBands(Uint8List bytes) async {
  final insets = await detectAutoCrop(bytes);
  if (insets == null) return null;
  if (insets.top + insets.bottom <= 0.004) return null;
  return ReaderCropFractions(
    left: 0,
    top: insets.top,
    right: 0,
    bottom: insets.bottom,
  );
}

/// Crops [normalized] (0..1 of the image box) out of [bytes] and encodes PNG.
///
/// Used by region translation so OCR only sees the area the reader selected.
Future<Uint8List?> cropImageRegion(
  Uint8List bytes,
  Rect normalized,
) async {
  if (bytes.isEmpty) return null;
  ui.Image? image;
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    image = frame.image;
    final width = image.width;
    final height = image.height;
    if (width <= 0 || height <= 0) return null;
    final left = (normalized.left.clamp(0.0, 1.0) * width).floor();
    final top = (normalized.top.clamp(0.0, 1.0) * height).floor();
    final right = (normalized.right.clamp(0.0, 1.0) * width).ceil();
    final bottom = (normalized.bottom.clamp(0.0, 1.0) * height).ceil();
    final cropWidth = right - left;
    final cropHeight = bottom - top;
    if (cropWidth < 8 || cropHeight < 8) return null;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final src = Rect.fromLTWH(
      left.toDouble(),
      top.toDouble(),
      cropWidth.toDouble(),
      cropHeight.toDouble(),
    );
    final dst = Rect.fromLTWH(
      0,
      0,
      cropWidth.toDouble(),
      cropHeight.toDouble(),
    );
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    final cropped = await picture.toImage(
      math.max(1, cropWidth),
      math.max(1, cropHeight),
    );
    try {
      final data = await cropped.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      cropped.dispose();
      picture.dispose();
    }
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
  }
}

/// Detects plain, near-uniform margins around a page image entirely in Dart.
///
/// The image is decoded once at a tiny width and scanned from each edge for
/// the first row/column that differs from the corner background colour. The
/// returned insets are fractions of the image size; `null` means no reliable
/// crop could be found (for example a full-bleed illustration).
Future<EdgeInsets?> detectAutoCrop(Uint8List bytes) async {
  if (bytes.isEmpty) return null;
  ui.Image? image;
  try {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 64);
    final frame = await codec.getNextFrame();
    image = frame.image;
    final width = image.width;
    final height = image.height;
    if (width < 8 || height < 8) return null;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    final pixels = data.buffer.asUint8List();
    if (pixels.length < width * height * 4) return null;

    int channel(int x, int y, int offset) =>
        pixels[(y * width + x) * 4 + offset];
    double luminance(int x, int y) {
      final r = channel(x, y, 0);
      final g = channel(x, y, 1);
      final b = channel(x, y, 2);
      final a = channel(x, y, 3);
      if (a < 24) return -1; // Transparent pixels read as empty margin.
      return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }

    // A corner average anchors what "margin" means for this scan: white paper,
    // a black gutter or a tinted border all work the same way.
    final corners = <double>[
      luminance(0, 0),
      luminance(width - 1, 0),
      luminance(0, height - 1),
      luminance(width - 1, height - 1),
    ].where((value) => value >= 0).toList();
    if (corners.isEmpty) return null;
    corners.sort();
    final base = corners[corners.length ~/ 2];

    bool isEdge(int x, int y) {
      final value = luminance(x, y);
      return value < 0 || (value - base).abs() <= 30;
    }

    bool uniformRow(int y) {
      var matches = 0;
      // Sample evenly across the row; detection is at 64px so sampling 32
      // points is both fast and immune to single-pixel noise.
      const samples = 32;
      for (var i = 0; i < samples; i++) {
        final x = (i * (width - 1) / (samples - 1)).round();
        if (isEdge(x, y)) matches++;
      }
      return matches >= samples - 1;
    }

    bool uniformColumn(int x) {
      var matches = 0;
      const samples = 32;
      for (var i = 0; i < samples; i++) {
        final y = (i * (height - 1) / (samples - 1)).round();
        if (isEdge(x, y)) matches++;
      }
      return matches >= samples - 1;
    }

    var top = 0;
    while (top < height && uniformRow(top)) {
      top++;
    }
    if (top >= height) return null; // Entirely blank; nothing to crop to.
    var bottom = height - 1;
    while (bottom > top && uniformRow(bottom)) {
      bottom--;
    }
    var left = 0;
    while (left < width && uniformColumn(left)) {
      left++;
    }
    if (left >= width) return null;
    var right = width - 1;
    while (right > left && uniformColumn(right)) {
      right--;
    }

    final l = (left / width).clamp(0.0, 0.25);
    final t = (top / height).clamp(0.0, 0.25);
    final r = ((width - 1 - right) / width).clamp(0.0, 0.25);
    final b = ((height - 1 - bottom) / height).clamp(0.0, 0.25);
    // Reject crops so small they are just noise, and requests that would trim
    // away more than half the page.
    if (l + r + t + b < 0.004) return null;
    if (l + r > 0.5 || t + b > 0.5) return null;
    return EdgeInsets.fromLTRB(l, t, r, b);
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
  }
}
