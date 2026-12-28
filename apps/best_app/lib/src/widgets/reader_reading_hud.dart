import 'dart:async';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';

/// A brief reading HUD for the continuous strip.
///
/// In vertical mode the chrome is hidden while reading, so the only way to
/// learn where you are used to be to open the menu and cover the page. This
/// reports the chapter and position for a moment after the page changes, then
/// leaves the artwork alone. It never takes a tap or a screen-reader stop:
/// the same information is available in the controls when the reader asks.
///
/// Ported in spirit from Yokai's `YokaiReaderHud`, rebuilt with Best's tokens.
class ReaderReadingHud extends StatefulWidget {
  const ReaderReadingHud({
    super.key,
    required this.chapterTitle,
    required this.pageLabel,
    required this.visible,
    this.progress,
    this.linger = const Duration(milliseconds: 2400),
    this.textScale = 1.0,
  });

  final String chapterTitle;
  final String pageLabel;

  /// Optional 0..1 position within the chapter, drawn as a hairline under the
  /// label so the reader can feel progress without opening the controls.
  final double? progress;

  /// The caller owns the mode and chrome rules. False while the controls are
  /// open or in paged mode, where a second page counter would be noise.
  final bool visible;

  /// How long the HUD stays after a page change. Kept short enough that it is
  /// gone before the next panel is read.
  final Duration linger;

  /// Reader-selected text size multiplier for the HUD label.
  final double textScale;

  @override
  State<ReaderReadingHud> createState() => _ReaderReadingHudState();
}

class _ReaderReadingHudState extends State<ReaderReadingHud> {
  Timer? _hideTimer;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    if (widget.visible) _reveal();
  }

  @override
  void didUpdateWidget(ReaderReadingHud oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.visible) {
      _hideTimer?.cancel();
      if (_shown) setState(() => _shown = false);
      return;
    }
    final changed =
        oldWidget.visible != widget.visible ||
        oldWidget.chapterTitle != widget.chapterTitle ||
        oldWidget.pageLabel != widget.pageLabel;
    if (changed) _reveal();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _reveal() {
    _hideTimer?.cancel();
    if (!_shown) setState(() => _shown = true);
    _hideTimer = Timer(widget.linger, () {
      if (mounted) setState(() => _shown = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hudSurface = theme.brightness == Brightness.dark
        ? theme.colorScheme.surfaceContainerHigh.withValues(alpha: 0.84)
        : const Color(0xD60B0E14);
    final duration = BestMotionPolicy.of(
      context,
      _shown ? BestMotion.fast : BestMotion.slow,
    );
    final progress = widget.progress?.clamp(0.0, 1.0).toDouble();
    final scale = widget.textScale.clamp(0.85, 1.4).toDouble();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              BestSpace.md,
              0,
              BestSpace.md,
              14,
            ),
            child: AnimatedOpacity(
              key: const ValueKey('reader-reading-hud'),
              opacity: _shown ? 1 : 0,
              duration: duration,
              curve: BestMotion.curve,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: hudSurface,
                    borderRadius: BorderRadius.circular(BestRadius.pill),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                      width: 0.6,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: BestSpace.md,
                      vertical: 5,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: widget.chapterTitle,
                                style: TextStyle(
                                  color: Colors.white.withValues(
                                    alpha: BestAlpha.supporting,
                                  ),
                                  fontSize: 11 * scale,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0,
                                ),
                              ),
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    start: BestSpace.sm,
                                  ),
                                  child: Text(
                                    widget.pageLabel,
                                    maxLines: 1,
                                    textDirection: TextDirection.ltr,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontFamily: BestFontFamily.mono,
                                      fontSize: 11 * scale,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0,
                                      fontFeatures: BestType.tabularFigures,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          key: const ValueKey('reader-hud-label'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (progress != null) ...[
                          const SizedBox(height: 4),
                          SizedBox(
                            width: (96 * scale).clamp(96.0, 136.0),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(
                                BestRadius.pill,
                              ),
                              child: LinearProgressIndicator(
                                key: const ValueKey('reader-hud-progress'),
                                value: progress,
                                minHeight: 2.5,
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.18,
                                ),
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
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
