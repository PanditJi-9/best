import 'package:flutter/foundation.dart';

/// Six explicit reading modes plus non-disruptive Adaptive probing.
enum ReadingMode {
  adaptive,
  pagedRtl,
  pagedLtr,
  pagedTtb,
  continuousTtb,
  continuousLtr,
  continuousRtl,
}

/// Three curated tap-zone presets (zero settings wall bloat).
enum TapZonePreset { standard, lShaped, edge }

enum TapZoneAction { previous, next, toggleHud }

/// Pure mapping from normalized tap coordinates to navigation action.
TapZoneAction resolveTapZone({
  required double dxNorm,
  required double dyNorm,
  required TapZonePreset preset,
  required bool isRtl,
}) {
  final TapZoneAction leftAction = isRtl
      ? TapZoneAction.next
      : TapZoneAction.previous;
  final TapZoneAction rightAction = isRtl
      ? TapZoneAction.previous
      : TapZoneAction.next;

  return switch (preset) {
    TapZonePreset.standard =>
      dxNorm < 0.30
          ? leftAction
          : (dxNorm > 0.70 ? rightAction : TapZoneAction.toggleHud),
    TapZonePreset.edge =>
      dxNorm < 0.22
          ? leftAction
          : (dxNorm > 0.78 ? rightAction : TapZoneAction.toggleHud),
    TapZonePreset.lShaped =>
      (dxNorm < 0.30 || dyNorm > 0.72)
          ? (dxNorm < 0.30 && dyNorm < 0.72 ? leftAction : rightAction)
          : (dyNorm < 0.28 && dxNorm > 0.70
                ? rightAction
                : TapZoneAction.toggleHud),
  };
}

@immutable
class ReaderSettings {
  const ReaderSettings({
    this.mode = ReadingMode.adaptive,
    this.tapZonePreset = TapZonePreset.standard,
    this.coverAloneShift = true,
    this.eInkMode = false,
    this.keepScreenOn = false,
    this.liveTranslationEnabled = true,
    this.guidedMode = false,
    this.overlayFontFamily = 'Cairo',
    this.overlayFontScale = 1.0,
    this.preloadAhead = 3,
    this.preloadBehind = 1,
  });

  final ReadingMode mode;
  final TapZonePreset tapZonePreset;
  final bool coverAloneShift;
  final bool eInkMode;
  final bool keepScreenOn;
  final bool liveTranslationEnabled;
  final bool guidedMode;
  final String overlayFontFamily;
  final double overlayFontScale;
  final int preloadAhead;
  final int preloadBehind;

  ReaderSettings copyWith({
    ReadingMode? mode,
    TapZonePreset? tapZonePreset,
    bool? coverAloneShift,
    bool? eInkMode,
    bool? keepScreenOn,
    bool? liveTranslationEnabled,
    bool? guidedMode,
    String? overlayFontFamily,
    double? overlayFontScale,
  }) {
    return ReaderSettings(
      mode: mode ?? this.mode,
      tapZonePreset: tapZonePreset ?? this.tapZonePreset,
      coverAloneShift: coverAloneShift ?? this.coverAloneShift,
      eInkMode: eInkMode ?? this.eInkMode,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      liveTranslationEnabled:
          liveTranslationEnabled ?? this.liveTranslationEnabled,
      guidedMode: guidedMode ?? this.guidedMode,
      overlayFontFamily: overlayFontFamily ?? this.overlayFontFamily,
      overlayFontScale: overlayFontScale ?? this.overlayFontScale,
      preloadAhead: preloadAhead,
      preloadBehind: preloadBehind,
    );
  }
}

@immutable
class ReaderPageItem {
  const ReaderPageItem({
    required this.index,
    required this.label,
    required this.width,
    required this.height,
    this.localPath,
  });

  final int index;
  final String label;
  final int width;
  final int height;
  final String? localPath;

  bool get isLandscapeSpread => width > height;
  double get aspectHeightOverWidth => height / (width <= 0 ? 1 : width);
}

/// Computes double-page spread pairing honoring `coverAloneShift` and wide landscape pages.
List<List<ReaderPageItem>> buildSpreadPairs(
  List<ReaderPageItem> pages, {
  required bool coverAloneShift,
}) {
  if (pages.isEmpty) {
    return const <List<ReaderPageItem>>[];
  }
  final List<List<ReaderPageItem>> spreads = <List<ReaderPageItem>>[];
  int i = 0;

  if (coverAloneShift && !pages.first.isLandscapeSpread) {
    spreads.add(<ReaderPageItem>[pages.first]);
    i = 1;
  }

  while (i < pages.length) {
    final ReaderPageItem current = pages[i];
    if (current.isLandscapeSpread || i + 1 >= pages.length) {
      spreads.add(<ReaderPageItem>[current]);
      i += 1;
    } else if (pages[i + 1].isLandscapeSpread) {
      spreads.add(<ReaderPageItem>[current]);
      i += 1;
    } else {
      spreads.add(<ReaderPageItem>[current, pages[i + 1]]);
      i += 2;
    }
  }
  return spreads;
}
