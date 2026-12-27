import 'dart:math';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/generated/app_localizations.dart';
import 'ocr_client.dart';

AppLocalizations? _maybeL10n(BuildContext context) =>
    Localizations.of<AppLocalizations>(context, AppLocalizations);

/// Renders organic, speech-bubble-grade translated Arabic overlays over manga pages.
/// Uses elliptical corners, subtle luminance-matched rims, generous Arabic leading,
/// and `FittedBox(scaleDown)` so dialogue never clips or overflows on small bubbles.
/// Tapping any bubble peeks at its original surface cleanly; tapping a word
/// opens a small meaning/copy lookup for that word.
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
  final List<TapGestureRecognizer> _wordRecognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _wordRecognizers) {
      recognizer.dispose();
    }
    _wordRecognizers.clear();
  }

  Future<void> _showWordLookup(BuildContext context, String word) async {
    final l10n = _maybeL10n(context);
    if (l10n == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(BestRadius.sheet),
        ),
      ),
      builder: (_) => _WordLookupSheet(word: word, l10n: l10n),
    );
  }

  InlineSpan _wordSpans(BuildContext context) {
    _disposeRecognizers();
    final text = widget.bubble.text;
    final matches = RegExp(r'\S+').allMatches(text);
    if (matches.isEmpty) return TextSpan(text: text);
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final word = match.group(0)!;
      final recognizer = TapGestureRecognizer()
        ..onTap = () => _showWordLookup(context, word);
      _wordRecognizers.add(recognizer);
      spans.add(TextSpan(text: word, recognizer: recognizer));
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return TextSpan(children: spans);
  }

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
                  child: Text.rich(
                    _wordSpans(context),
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

/// Small word card opened from a tapped bubble word: shows the word, its
/// machine meaning when available, and a one-tap copy action.
class _WordLookupSheet extends StatefulWidget {
  const _WordLookupSheet({required this.word, required this.l10n});

  final String word;
  final AppLocalizations l10n;

  @override
  State<_WordLookupSheet> createState() => _WordLookupSheetState();
}

class _WordLookupSheetState extends State<_WordLookupSheet> {
  late final Future<String> _translation;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _translation = OcrClient().translateText(widget.word);
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.word));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    final theme = Theme.of(context);
    final rtl = RegExp(r'[\u0600-\u06FF]').hasMatch(widget.word);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          BestSpace.xl,
          BestSpace.lg,
          BestSpace.xl,
          BestSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.readerWordTitle,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFamily: BestFontFamily.heading,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(
                    context,
                  ).closeButtonTooltip,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: BestSpace.sm),
            Text(
              widget.word,
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                fontFamily: rtl ? BestFonts.text : BestFontFamily.heading,
              ),
            ),
            const SizedBox(height: BestSpace.md),
            Text(
              l10n.readerWordTranslation,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: BestSpace.xs),
            FutureBuilder<String>(
              future: _translation,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                }
                final translation = (snapshot.data ?? '').trim();
                if (translation.isEmpty || translation == widget.word) {
                  return Text(
                    l10n.readerWordNoTranslation,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  );
                }
                return Text(
                  translation,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                );
              },
            ),
            const SizedBox(height: BestSpace.lg),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _copy,
                icon: Icon(
                  _copied ? Icons.check_rounded : Icons.copy_rounded,
                  size: 18,
                ),
                label: Text(
                  _copied ? l10n.readerWordCopied : l10n.readerWordCopy,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
