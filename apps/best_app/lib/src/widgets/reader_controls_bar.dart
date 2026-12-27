import 'dart:async';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/generated/app_localizations.dart';

/// A single-line progress overlay, not a panel that takes space from the scan.
/// The 48 dp hit area stays generous while the visible track is only 2 dp.
///
/// The rule reads as one object: the page label, how far through the chapter
/// the reader is, then the scrubber. Auto-scroll lives here because it is a
/// property of moving through the strip — but it is an [InkResponse], not a
/// second action button crowding the next-chapter step.
class ReaderControlsBar extends StatefulWidget {
  const ReaderControlsBar({
    super.key,
    required this.chapterId,
    required this.pageIndex,
    required this.pageCount,
    required this.pageLabel,
    required this.rightToLeft,
    required this.finished,
    required this.partialEnd,
    required this.onSeek,
    required this.onScrubStart,
    required this.onScrubEnd,
    this.nextChapterTitle,
    this.onNextChapter,
    this.autoScrollAvailable = false,
    this.autoScrolling = false,
    this.onToggleAutoScroll,
    this.verticalProgress,
    this.autoScrollSpeedLabel,
    this.onCycleAutoScrollSpeed,
    this.onToggleDirection,
  }) : assert(pageCount > 0);

  final String chapterId;
  final int pageIndex;
  final int pageCount;
  final String Function(int) pageLabel;
  final bool rightToLeft;
  final bool finished;
  final bool partialEnd;
  final String? nextChapterTitle;
  final ValueChanged<int> onSeek;
  final VoidCallback onScrubStart;
  final VoidCallback onScrubEnd;
  final VoidCallback? onNextChapter;
  final bool autoScrollAvailable;
  final bool autoScrolling;
  final VoidCallback? onToggleAutoScroll;

  /// Live share of the strip above the reading line. Null in paged modes, where
  /// the page index already is the progress.
  final ValueListenable<double>? verticalProgress;
  final String? autoScrollSpeedLabel;
  final VoidCallback? onCycleAutoScrollSpeed;

  /// Flips the reading direction between LTR and RTL. Null in vertical mode,
  /// where direction does not order pages, so the button stays out of the row.
  final VoidCallback? onToggleDirection;

  @override
  State<ReaderControlsBar> createState() => _ReaderControlsBarState();
}

class _ReaderControlsBarState extends State<ReaderControlsBar> {
  double? _scrubValue;

  int _pageFor(double value) =>
      (value.round() - 1).clamp(0, widget.pageCount - 1).toInt();

  @override
  void didUpdateWidget(ReaderControlsBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapterId != widget.chapterId ||
        oldWidget.pageCount != widget.pageCount) {
      final wasScrubbing = _scrubValue != null;
      _scrubValue = null;
      if (wasScrubbing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onScrubEnd();
        });
      }
    }
  }

  void _startScrub(double value) {
    widget.onScrubStart();
    setState(() => _scrubValue = value);
  }

  void _previewScrub(double value) {
    if (_scrubValue == null) {
      // Accessibility and keyboard adjustments can arrive without a pointer
      // drag. Those are deliberate single-page seeks, not a preview.
      widget.onSeek(_pageFor(value));
      return;
    }
    setState(() => _scrubValue = value);
  }

  void _endScrub(double value) {
    final target = _pageFor(value);
    setState(() => _scrubValue = null);
    if (target != widget.pageIndex) {
      widget.onSeek(target);
      unawaited(HapticFeedback.selectionClick());
    }
    widget.onScrubEnd();
  }

  Widget _percentText(int percent) => Text(
    '$percent%',
    key: const ValueKey('reader-progress-percent'),
    textAlign: TextAlign.center,
    style: const TextStyle(
      fontFamily: BestFontFamily.mono,
      color: Color(0xA6FFFFFF),
      fontSize: 9.5,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      fontFeatures: BestType.tabularFigures,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = scheme.primary;
    final barSurface = theme.brightness == Brightness.dark
        ? scheme.surfaceContainerHigh.withValues(alpha: 0.94)
        : const Color(0xEB0B0E14);
    final value = (_scrubValue ?? (widget.pageIndex + 1).toDouble())
        .clamp(1.0, widget.pageCount.toDouble())
        .toDouble();
    final preview = _pageFor(value);
    final label = widget.pageLabel(preview);
    final percent = ((preview + 1) / widget.pageCount * 100).round();
    final progressFraction = widget.pageCount > 1
        ? ((value - 1.0) / (widget.pageCount - 1.0)).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final alignedFraction = widget.rightToLeft
        ? 1.0 - progressFraction
        : progressFraction;
    final showAutoScroll =
        widget.autoScrollAvailable && widget.onToggleAutoScroll != null;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: BestSpace.sm),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomCenter,
          children: [
            if (_scrubValue != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: BestLayout.minTouch + 8,
                child: IgnorePointer(
                  child: Align(
                    alignment: Alignment(
                      (alignedFraction * 2.0 - 1.0).clamp(-0.92, 0.92),
                      0,
                    ),
                    child: DecoratedBox(
                      key: const ValueKey('reader-scrub-preview-pill'),
                      decoration: BoxDecoration(
                        color: barSurface,
                        borderRadius: BorderRadius.circular(BestRadius.pill),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.2),
                          width: 0.85,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x55000000),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              label,
                              style: TextStyle(
                                color: accent,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0,
                                fontFeatures: BestType.tabularFigures,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$percent%',
                              style: const TextStyle(
                                fontFamily: BestFontFamily.mono,
                                color: Colors.white70,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0,
                                fontFeatures: BestType.tabularFigures,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: barSurface,
                borderRadius: BorderRadius.circular(BestRadius.pill),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: 0.85,
                ),
              ),
              child: SizedBox(
                key: const ValueKey('reader-progress-strip'),
                height: BestLayout.minTouch,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: BestSpace.sm),
                  child: Row(
                    children: [
                      Tooltip(
                        message: widget.finished
                            ? l10n.readerFinished
                            : widget.partialEnd
                            ? l10n.readerPartialOffline
                            : label,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 132),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(
                                BestRadius.pill,
                              ),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.10),
                                width: 0.8,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (widget.finished || widget.partialEnd) ...[
                                    Icon(
                                      widget.finished
                                          ? Icons.check_rounded
                                          : Icons.info_outline_rounded,
                                      size: 13,
                                      color: widget.finished
                                          ? scheme.secondary
                                          : Colors.white70,
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  Flexible(
                                    child: Text(
                                      label,
                                      key: const ValueKey(
                                        'reader-progress-label',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: _scrubValue == null
                                            ? Colors.white
                                            : accent,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0,
                                        fontFeatures: BestType.tabularFigures,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      SizedBox(
                        width: 34,
                        child:
                            widget.verticalProgress == null ||
                                _scrubValue != null
                            ? _percentText(percent)
                            : ValueListenableBuilder<double>(
                                valueListenable: widget.verticalProgress!,
                                builder: (context, progress, _) =>
                                    _percentText((progress * 100).round()),
                              ),
                      ),
                      Expanded(
                        child: Directionality(
                          textDirection: widget.rightToLeft
                              ? TextDirection.rtl
                              : TextDirection.ltr,
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              trackShape: const RoundedRectSliderTrackShape(),
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                                elevation: 0,
                                pressedElevation: 0,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 16,
                              ),
                              activeTrackColor: accent,
                              inactiveTrackColor: Colors.white.withValues(
                                alpha: 0.22,
                              ),
                              thumbColor: Colors.white,
                              overlayColor: accent.withValues(alpha: 0.18),
                              activeTickMarkColor: Colors.transparent,
                              inactiveTickMarkColor: Colors.transparent,
                              showValueIndicator: ShowValueIndicator.never,
                            ),
                            child: Slider(
                              key: const ValueKey('reader-progress-slider'),
                              value: value,
                              min: 1,
                              max: widget.pageCount.toDouble(),
                              divisions: widget.pageCount > 1
                                  ? widget.pageCount - 1
                                  : null,
                              semanticFormatterCallback: (value) =>
                                  widget.pageLabel(_pageFor(value)),
                              onChangeStart: _startScrub,
                              onChangeEnd: _endScrub,
                              onChanged: widget.pageCount > 1
                                  ? _previewScrub
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      if (widget.onToggleDirection != null) ...[
                        const SizedBox(width: 2),
                        Builder(
                          builder: (BuildContext context) {
                            final directionLabel =
                                '${l10n.readerDirection} · ${widget.rightToLeft ? l10n.readerDirectionRtl : l10n.readerDirectionLtr}';
                            return Semantics(
                              button: true,
                              label: directionLabel,
                              child: Tooltip(
                                message: directionLabel,
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkResponse(
                                    key: const ValueKey(
                                      'reader-direction-toggle',
                                    ),
                                    onTap: widget.onToggleDirection,
                                    radius: 18,
                                    containedInkWell: true,
                                    child: SizedBox(
                                      width: 34,
                                      height: BestLayout.minTouch,
                                      child: const Icon(
                                        Icons.swap_horiz_rounded,
                                        size: 19,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                      if (showAutoScroll)
                        _AutoScrollAction(
                          active: widget.autoScrolling,
                          onTap: widget.onToggleAutoScroll!,
                          speedLabel: widget.autoScrollSpeedLabel,
                          onLongPress: widget.onCycleAutoScrollSpeed,
                        ),
                      if (widget.finished && widget.onNextChapter != null)
                        IconButton(
                          key: const ValueKey('reader-next-chapter'),
                          tooltip: widget.nextChapterTitle == null
                              ? l10n.readerNextChapter
                              : '${l10n.readerNextChapter} · ${widget.nextChapterTitle}',
                          onPressed: widget.onNextChapter,
                          style: IconButton.styleFrom(
                            foregroundColor: Colors.white,
                            backgroundColor: accent.withValues(alpha: 0.28),
                            minimumSize: const Size(38, 38),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: Icon(
                            widget.rightToLeft
                                ? Icons.chevron_left_rounded
                                : Icons.chevron_right_rounded,
                            size: 21,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AutoScrollAction extends StatelessWidget {
  const _AutoScrollAction({
    required this.active,
    required this.onTap,
    this.speedLabel,
    this.onLongPress,
  });

  final bool active;
  final VoidCallback onTap;
  final String? speedLabel;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final action = active ? l10n.readerAutoScrollPause : l10n.readerAutoScroll;
    // Screen readers cannot see the speed badge, so it is part of the name.
    final label = speedLabel == null ? action : '$action ($speedLabel)';
    // With a badge the row is wider than the icon, so a circle would sit off
    // centre. A pill keeps the highlight around both.
    final shape = speedLabel == null
        ? const CircleBorder()
        : const StadiumBorder();
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 2),
      child: Semantics(
        button: true,
        toggled: active,
        label: label,
        child: Tooltip(
          message: label,
          child: Material(
            color: active ? accent.withValues(alpha: 0.22) : Colors.transparent,
            shape: shape,
            child: InkResponse(
              key: const ValueKey('reader-auto-scroll'),
              onTap: onTap,
              onLongPress: onLongPress,
              radius: 18,
              containedInkWell: true,
              customBorder: shape,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 32,
                    height: 32,
                    child: Icon(
                      active
                          ? Icons.pause_rounded
                          : Icons.slow_motion_video_rounded,
                      size: 18,
                      color: active
                          ? accent
                          : Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                  if (speedLabel != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 4),
                      child: Text(
                        speedLabel!,
                        key: const ValueKey('reader-auto-scroll-speed'),
                        style: TextStyle(
                          fontFamily: BestFontFamily.mono,
                          color: accent,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0,
                          fontFeatures: BestType.tabularFigures,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
