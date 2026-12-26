import 'dart:math';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';

/// Renders organic, speech-bubble-grade translated Arabic overlays over manga pages.
/// Uses elliptical corners, subtle luminance-matched rims, generous Arabic leading,
/// and `FittedBox(scaleDown)` so dialogue never clips or overflows on small bubbles.
/// Tapping any bubble peeks at its original surface cleanly.
class BubbleOverlayWidget extends StatelessWidget {
  const BubbleOverlayWidget({
    super.key,
    required this.bubbles,
    required this.imageWidth,
    required this.imageHeight,
    required this.displayWidth,
    required this.displayHeight,
    this.visible = true,
    this.opacity = 1.0,
    this.textScale = 1.0,
  });

  final List<Bubble> bubbles;
  final int imageWidth;
  final int imageHeight;
  final double displayWidth;
  final double displayHeight;
  final bool visible;

  /// Overall bubble opacity and text-size multiplier from reader preferences.
  /// Defaults keep the original full-opacity, 1.0× overlay for other callers.
  final double opacity;
  final double textScale;

  Color _parseHex(String? hex, Color fallback) {
    if (hex == null || hex.isEmpty) return fallback;
    try {
      final clean = hex.replaceAll('#', '');
      if (clean.length == 6) {
        return Color(int.parse('FF$clean', radix: 16));
      } else if (clean.length == 8) {
        return Color(int.parse(clean, radix: 16));
      }
    } catch (_) {}
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    if (bubbles.isEmpty || imageWidth <= 0 || imageHeight <= 0) {
      return const SizedBox.shrink();
    }

    final scaleX = displayWidth / imageWidth;
    final scaleY = displayHeight / imageHeight;
    final effectiveOpacity = opacity.clamp(0.0, 1.0).toDouble();
    final effectiveTextScale = textScale.clamp(0.7, 1.5).toDouble();

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: visible ? effectiveOpacity : 0.0,
      child: IgnorePointer(
        ignoring: !visible,
        child: Stack(
          children: [
            for (final bubble in bubbles)
              Positioned(
                left: bubble.box.left * scaleX,
                top: bubble.box.top * scaleY,
                width: max(24.0, bubble.box.width * scaleX),
                height: max(18.0, bubble.box.height * scaleY),
                child: _BubbleCard(
                  bubble: bubble,
                  boxWidth: max(24.0, bubble.box.width * scaleX),
                  boxHeight: max(18.0, bubble.box.height * scaleY),
                  bgColor: _parseHex(bubble.bgColorHex, Colors.white),
                  gradientEndColor: bubble.bgGradientEndHex != null
                      ? _parseHex(bubble.bgGradientEndHex, Colors.white)
                      : null,
                  textColor: _parseHex(bubble.textColorHex, Colors.black),
                  textScale: effectiveTextScale,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BubbleCard extends StatefulWidget {
  const _BubbleCard({
    required this.bubble,
    required this.boxWidth,
    required this.boxHeight,
    required this.bgColor,
    this.gradientEndColor,
    required this.textColor,
    this.textScale = 1.0,
  });

  final Bubble bubble;
  final double boxWidth;
  final double boxHeight;
  final Color bgColor;
  final Color? gradientEndColor;
  final Color textColor;
  final double textScale;

  @override
  State<_BubbleCard> createState() => _BubbleCardState();
}

class _BubbleCardState extends State<_BubbleCard> {
  bool _peekOriginal = false;

  @override
  Widget build(BuildContext context) {
    final area = widget.boxWidth * widget.boxHeight;
    final charCount = max(1, widget.bubble.text.length);
    final approxFontSize = (sqrt(area / (charCount * 1.45)) * widget.textScale)
        .clamp(9.0, 22.0);
    final radius = max(8.0, min(widget.boxWidth, widget.boxHeight) * 0.34);
    final isDarkBubble = widget.bgColor.computeLuminance() < 0.45;
    final rimColor = isDarkBubble
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.black.withValues(alpha: 0.08);

    return GestureDetector(
      onTap: () => setState(() => _peekOriginal = !_peekOriginal),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 220),
        opacity: _peekOriginal ? 0.10 : 1.0,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: widget.gradientEndColor == null ? widget.bgColor : null,
            gradient: widget.gradientEndColor != null
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [widget.bgColor, widget.gradientEndColor!],
                  )
                : null,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: rimColor, width: 0.8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.14),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: max(20.0, widget.boxWidth - 14.0),
                ),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Text(
                    widget.bubble.text,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: BestFonts.text,
                      color: widget.textColor,
                      fontSize: approxFontSize,
                      fontWeight: FontWeight.w700,
                      height: 1.32,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
