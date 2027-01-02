import 'dart:math';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/generated/app_localizations.dart';
import '../native/best_rust_bridge.dart';
import 'ocr_client.dart';

AppLocalizations? _maybeL10n(BuildContext context) =>
    Localizations.of<AppLocalizations>(context, AppLocalizations);

/// Semantic typography role inferred from a bubble's geometry and text.
enum _BubbleRole { dialogue, narration, sfx }

/// Renders typesetting-grade translated Arabic overlays over manga pages.
/// Uses 3-role Arabic typography (`BestFontFamily.heading` for dialogue,
/// `BestFontFamily.reading` for narration boxes, bold `BestFonts.text` with
/// crisp stroke outline for SFX), zero letter-spacing, adaptive mask padding
/// so stray source glyphs never peek through, and clean flat surfaces.
class BubbleOverlayWidget extends StatelessWidget {
  const BubbleOverlayWidget({
    super.key,
    required this.bubbles,
    required this.imageWidth,
    required this.imageHeight,
    required this.displayWidth,
    required this.displayHeight,
    this.visible = true,
    this.forceHide = false,
    this.opacity = 1.0,
    this.textScale = 1.0,
    this.seriesId,
    this.dbPath,
  });

  final List<Bubble> bubbles;
  final int imageWidth;
  final int imageHeight;
  final double displayWidth;
  final double displayHeight;
  final bool visible;

  /// Temporarily hides all translated bubbles (e.g. Hold-for-Original).
  final bool forceHide;

  /// Overall bubble opacity and text-size multiplier from reader preferences.
  /// Defaults keep the original full-opacity, 1.0× overlay for other callers.
  final double opacity;
  final double textScale;

  /// Optional context store identifiers for saving double-tap translation
  /// corrections straight into Rust `neuralContextUpsert`.
  final String? seriesId;
  final String? dbPath;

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

  /// Suppresses child bubble boxes whose area is >= 55% covered by a larger
  /// sibling box so nested OCR detections never stack two gray boxes inside
  /// the same speech bubble.
  static List<Bubble> deduplicateBubbles(List<Bubble> raw) {
    if (raw.length <= 1) return raw;
    double boxArea(BoundingBox b) => max(0.0, b.width) * max(0.0, b.height);
    double intersectionArea(BoundingBox a, BoundingBox b) {
      final left = max(a.left, b.left);
      final top = max(a.top, b.top);
      final right = min(a.left + a.width, b.left + b.width);
      final bottom = min(a.top + a.height, b.top + b.height);
      if (right <= left || bottom <= top) return 0.0;
      return (right - left) * (bottom - top);
    }

    final indices = List<int>.generate(raw.length, (i) => i)
      ..sort((a, b) {
        final areaCmp = boxArea(raw[b].box).compareTo(boxArea(raw[a].box));
        if (areaCmp != 0) return areaCmp;
        return raw[b].text.trim().length.compareTo(raw[a].text.trim().length);
      });

    final kept = <int>[];
    for (final i in indices) {
      final cArea = boxArea(raw[i].box);
      if (cArea <= 0) continue;
      var covered = false;
      for (final k in kept) {
        final inter = intersectionArea(raw[i].box, raw[k].box);
        if (inter / cArea >= 0.55) {
          covered = true;
          break;
        }
      }
      if (!covered) kept.add(i);
    }
    kept.sort();
    return [
      for (final i in kept)
        if (!(raw[i].text.trim().length == 1 &&
            RegExp(r"^[A-Za-z0-9.,;:!?\-_~`'\x22]$").hasMatch(raw[i].text.trim())))
          raw[i],
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (bubbles.isEmpty || imageWidth <= 0 || imageHeight <= 0) {
      return const SizedBox.shrink();
    }

    final deduped = deduplicateBubbles(bubbles);
    final scaleX = displayWidth / imageWidth;
    final scaleY = displayHeight / imageHeight;
    final effectiveOpacity = opacity.clamp(0.0, 1.0).toDouble();
    final effectiveTextScale = textScale.clamp(0.7, 1.5).toDouble();
    final shown = visible && !forceHide;
    const padX = 3.5;
    const padY = 3.0;

    return AnimatedOpacity(
      duration: Duration(milliseconds: forceHide ? 90 : 140),
      curve: Curves.easeOutCubic,
      opacity: shown ? effectiveOpacity : 0.0,
      child: IgnorePointer(
        ignoring: !shown,
        child: Stack(
          children: [
            for (final bubble in deduped)
              () {
                final rawLeft = bubble.box.left * scaleX - padX;
                final rawTop = bubble.box.top * scaleY - padY;
                final left = rawLeft
                    .clamp(0.0, max(0.0, displayWidth - 24.0))
                    .toDouble();
                final top = rawTop
                    .clamp(0.0, max(0.0, displayHeight - 18.0))
                    .toDouble();
                final width = max(
                  24.0,
                  (bubble.box.width * scaleX + padX * 2)
                      .clamp(24.0, max(24.0, displayWidth - left))
                      .toDouble(),
                );
                final height = max(
                  18.0,
                  (bubble.box.height * scaleY + padY * 2)
                      .clamp(18.0, max(18.0, displayHeight - top))
                      .toDouble(),
                );
                return Positioned(
                  left: left,
                  top: top,
                  width: width,
                  height: height,
                  child: _BubbleCard(
                    bubble: bubble,
                    boxWidth: width,
                    boxHeight: height,
                    bgColor: _parseHex(bubble.bgColorHex, Colors.white),
                    gradientEndColor: bubble.bgGradientEndHex != null
                        ? _parseHex(bubble.bgGradientEndHex, Colors.white)
                        : null,
                    textColor: _parseHex(bubble.textColorHex, Colors.black),
                    textScale: effectiveTextScale,
                    seriesId: seriesId,
                    dbPath: dbPath,
                  ),
                );
              }(),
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
    this.seriesId,
    this.dbPath,
  });

  final Bubble bubble;
  final double boxWidth;
  final double boxHeight;
  final Color bgColor;
  final Color? gradientEndColor;
  final Color textColor;
  final double textScale;
  final String? seriesId;
  final String? dbPath;

  @override
  State<_BubbleCard> createState() => _BubbleCardState();
}

class _BubbleCardState extends State<_BubbleCard> {
  final bool _peekOriginal = false;
  String? _editedText;

  String get _displayText => _editedText ?? widget.bubble.text;

  _BubbleRole _inferRole(String text, double aspect) {
    final trimmed = text.trim();
    final isSolidWhiteBalloon = widget.bgColor.computeLuminance() >= 0.85;
    final shortShout =
        !isSolidWhiteBalloon &&
        trimmed.length <= 10 &&
        (trimmed.contains('!') || trimmed.contains('؟'));
    if (shortShout && widget.boxHeight < 64) {
      return _BubbleRole.sfx;
    }
    if (aspect > 2.6 || aspect < 0.52) {
      return _BubbleRole.narration;
    }
    return _BubbleRole.dialogue;
  }

  Future<void> _showQuickEditDialog(BuildContext context) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final l10n = _maybeL10n(context);
    final rawSource = widget.bubble.rawEnglishText?.trim() ?? '';
    final sourceTerm = rawSource.isNotEmpty
        ? rawSource
        : widget.bubble.text.trim();
    final controller = TextEditingController(text: _displayText);
    final saved = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'تعديل ترجمة الفقاعة' : 'Edit bubble translation'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rawSource.isNotEmpty) ...[
              Text(
                rawSource,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                  color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
            ],
            TextField(
              key: const ValueKey('bubble-quick-edit-input'),
              controller: controller,
              autofocus: true,
              maxLines: 3,
              textDirection: TextDirection.rtl,
              decoration: InputDecoration(
                hintText: isAr
                    ? 'أدخل الترجمة الصحيحة...'
                    : 'Corrected translation',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          if (l10n != null && sourceTerm.isNotEmpty)
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(null);
                _showWordLookup(context, sourceTerm);
              },
              child: Text(l10n.readerWordTitle),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(null),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            key: const ValueKey('bubble-quick-edit-save'),
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: Text(isAr ? 'حفظ' : 'Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (saved == null || saved.isEmpty || !mounted) return;
    BestHaptics.confirm();
    setState(() => _editedText = saved);
    final dbPath = widget.dbPath;
    final seriesId = widget.seriesId;
    if (dbPath != null &&
        dbPath.trim().isNotEmpty &&
        seriesId != null &&
        seriesId.trim().isNotEmpty &&
        sourceTerm.isNotEmpty) {
      BestRustBridge.instance.neuralContextUpsert(
        dbPath: dbPath,
        seriesId: seriesId,
        sourceTerm: sourceTerm,
        targetTerm: saved,
        category: 'translation_edit',
        nowSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      );
    }
  }

  Future<void> _showWordLookup(BuildContext context, String text) async {
    final l10n = _maybeL10n(context);
    if (l10n == null || text.trim().isEmpty) return;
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
      builder: (_) => _WordLookupSheet(word: text.trim(), l10n: l10n),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = _displayText;
    final area = widget.boxWidth * widget.boxHeight;
    final charCount = max(1, text.length);
    final approxFontSize = (sqrt(area / (charCount * 1.45)) * widget.textScale)
        .clamp(9.0, 22.0);
    final aspect = widget.boxWidth / max(1.0, widget.boxHeight);
    final role = _inferRole(text, aspect);
    final isNarration = role == _BubbleRole.narration;
    final isSfx = role == _BubbleRole.sfx;
    final radius = isNarration
        ? 4.0
        : isSfx
        ? 8.0
        : min(widget.boxWidth, widget.boxHeight) * 0.28;
    final clampedRadius = radius.clamp(4.0, 22.0);
    final fontFamily = switch (role) {
      _BubbleRole.dialogue => BestFontFamily.heading,
      _BubbleRole.narration => BestFontFamily.reading,
      _BubbleRole.sfx => BestFonts.text,
    };
    final outlineColor = widget.textColor.computeLuminance() > 0.5
        ? Colors.black.withValues(alpha: 0.85)
        : Colors.white.withValues(alpha: 0.92);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: () => _showQuickEditDialog(context),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 120),
        opacity: _peekOriginal ? 0.08 : 1.0,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: isSfx
                ? widget.bgColor.withValues(alpha: 0.85)
                : widget.gradientEndColor == null
                ? widget.bgColor
                : null,
            gradient: !isSfx && widget.gradientEndColor != null
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [widget.bgColor, widget.gradientEndColor!],
                  )
                : null,
            borderRadius: BorderRadius.circular(clampedRadius),
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: max(20.0, widget.boxWidth - 12.0),
                ),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: isSfx
                      ? Stack(
                          alignment: Alignment.center,
                          children: [
                            Text(
                              text,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: fontFamily,
                                fontSize: approxFontSize * 1.08,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0,
                                height: 1.25,
                                foreground: Paint()
                                  ..style = PaintingStyle.stroke
                                  ..strokeWidth = 3.0
                                  ..strokeJoin = StrokeJoin.round
                                  ..color = outlineColor,
                              ),
                            ),
                            Text(
                              text,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: fontFamily,
                                color: widget.textColor,
                                fontSize: approxFontSize * 1.08,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0,
                                height: 1.25,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          text,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: fontFamily,
                            color: widget.textColor,
                            fontSize: approxFontSize,
                            fontWeight: isNarration
                                ? FontWeight.w600
                                : FontWeight.w700,
                            letterSpacing: 0,
                            height: isNarration ? 1.42 : 1.35,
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
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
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
