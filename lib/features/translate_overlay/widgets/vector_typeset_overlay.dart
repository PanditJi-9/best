import 'package:flutter/material.dart';

/// Pure typography helper enforcing Arabic/CJK no-hyphenation and 1.38x Arabic leading.
double recommendedLineHeight({required bool isRtlArabic}) {
  return isRtlArabic ? 1.38 : 1.22;
}

bool shouldHyphenateWord(
  String word, {
  required bool isRtlArabic,
  required bool isCjk,
}) {
  if (isRtlArabic || isCjk) {
    return false;
  }
  return word.length >= 6;
}

/// Hybrid vector-typeset overlay rendering crisp live HarfBuzz RTL/LTR typography
/// above erased-artwork micro-patches. Reflows instantaneously with zero re-OCR.
class VectorTypesetOverlay extends StatelessWidget {
  const VectorTypesetOverlay({
    super.key,
    required this.blocks,
    this.fontFamily = 'Cairo',
    this.fontScale = 1.0,
    this.invertForNight = false,
  });

  final List<OverlayTextBlock> blocks;
  final String fontFamily;
  final double fontScale;
  final bool invertForNight;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return Stack(
          children: blocks
              .map((OverlayTextBlock b) {
                final double left = b.xNorm * constraints.maxWidth;
                final double top = b.yNorm * constraints.maxHeight;
                final double width = b.wNorm * constraints.maxWidth;
                final double height = b.hNorm * constraints.maxHeight;
                final Color fg = invertForNight
                    ? const Color(0xFFF3EFE6)
                    : Colors.black;
                final Color bg = invertForNight
                    ? const Color(0xEE181A20)
                    : const Color(0xF5FFFFFF);

                return Positioned(
                  left: left,
                  top: top,
                  width: width,
                  height: height,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Directionality(
                      textDirection: b.isRtl
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: width - 8),
                          child: Text(
                            b.translatedText,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: fontFamily,
                              fontSize: 15 * fontScale,
                              fontWeight: FontWeight.w600,
                              color: fg,
                              height: recommendedLineHeight(
                                isRtlArabic: b.isRtl,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              })
              .toList(growable: false),
        );
      },
    );
  }
}

@immutable
class OverlayTextBlock {
  const OverlayTextBlock({
    required this.id,
    required this.xNorm,
    required this.yNorm,
    required this.wNorm,
    required this.hNorm,
    required this.sourceText,
    required this.translatedText,
    required this.isRtl,
  });

  final String id;
  final double xNorm;
  final double yNorm;
  final double wNorm;
  final double hNorm;
  final String sourceText;
  final String translatedText;
  final bool isRtl;
}
