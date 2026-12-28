import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// Persisted reader-only navigation, layout, resume and chapter preferences
/// under the `reader_nav_lab_*` namespace plus pure progress helpers.
abstract final class ReaderNavLabStore {
  static const String panelDetectKey = 'reader_nav_lab_panel_detect_v1';
  static const String panelGapKey = 'reader_nav_lab_panel_gap_v1';
  static const String panelTapKey = 'reader_nav_lab_panel_tap_v1';
  static const String directionKey = 'reader_nav_lab_direction_v1';
  static const String webtoonWidthKey = 'reader_nav_lab_webtoon_width_v1';
  static const String doublePageKey = 'reader_nav_lab_double_page_v1';
  static const String coverAloneKey = 'reader_nav_lab_cover_alone_v1';
  static const String endOfChapterKey = 'reader_nav_lab_end_chapter_v1';
  static const String tapZonesKey = 'reader_nav_lab_tap_zones_v1';
  static const String edgeTurnKey = 'reader_nav_lab_edge_turn_v1';
  static const String swipeTurnKey = 'reader_nav_lab_swipe_turn_v1';
  static const String resumeModeKey = 'reader_nav_lab_resume_mode_v1';
  static const String resumeCardKey = 'reader_nav_lab_resume_card_v1';
  static const String rememberWorkKey = 'reader_nav_lab_remember_work_v1';
  static const String saveBackgroundKey = 'reader_nav_lab_save_background_v1';
  static const String thresholdKey = 'reader_nav_lab_threshold_v1';
  static const String autoNextChapterKey = 'reader_nav_lab_auto_next_v1';
  static const String prefetchNextKey = 'reader_nav_lab_prefetch_next_v1';
  static const String sourceFallbackKey = 'reader_nav_lab_source_fallback_v1';
  static const String chapterSortKey = 'reader_nav_lab_chapter_sort_v1';
  static const String skipFillersKey = 'reader_nav_lab_skip_fillers_v1';
  static const String keepHistoryKey = 'reader_nav_lab_keep_history_v1';
  static const String jumpDepthKey = 'reader_nav_lab_jump_depth_v1';
  static const String confirmBigJumpKey = 'reader_nav_lab_confirm_big_jump_v1';
  static const String chapterProgressKey = 'reader_nav_lab_chapter_progress_v1';
  static const String quickReturnKey = 'reader_nav_lab_quick_return_v1';
  static const String restoreClampKey = 'reader_nav_lab_restore_clamp_v1';
  static const String rotationPreserveKey =
      'reader_nav_lab_rotation_preserve_v1';

  static const List<String> allKeys = <String>[
    panelDetectKey,
    panelGapKey,
    panelTapKey,
    directionKey,
    webtoonWidthKey,
    doublePageKey,
    coverAloneKey,
    endOfChapterKey,
    tapZonesKey,
    edgeTurnKey,
    swipeTurnKey,
    resumeModeKey,
    resumeCardKey,
    rememberWorkKey,
    saveBackgroundKey,
    thresholdKey,
    autoNextChapterKey,
    prefetchNextKey,
    sourceFallbackKey,
    chapterSortKey,
    skipFillersKey,
    keepHistoryKey,
    jumpDepthKey,
    confirmBigJumpKey,
    chapterProgressKey,
    quickReturnKey,
    restoreClampKey,
    rotationPreserveKey,
  ];

  static const String panelAuto = 'auto';
  static const String panelManual = 'manual';
  static const String panelOff = 'off';
  static const List<String> panelDetectOptions = <String>[
    panelAuto,
    panelManual,
    panelOff,
  ];

  static const List<int> gapOptions = <int>[0, 4, 8, 12];

  static const String panelTapOff = 'off';
  static const String panelTapNext = 'next';
  static const String panelTapZoom = 'zoom';
  static const List<String> panelTapOptions = <String>[
    panelTapOff,
    panelTapNext,
    panelTapZoom,
  ];

  static const String dirRtl = 'rtl';
  static const String dirLtr = 'ltr';
  static const String dirVertical = 'vertical';
  static const List<String> directionOptions = <String>[
    dirRtl,
    dirLtr,
    dirVertical,
  ];

  static const String widthFull = 'full';
  static const String widthNarrow = 'narrow';
  static const String widthMedium = 'medium';
  static const List<String> webtoonWidthOptions = <String>[
    widthFull,
    widthNarrow,
    widthMedium,
  ];

  static const String doubleAuto = 'auto';
  static const String doubleAlways = 'always';
  static const String doubleNever = 'never';
  static const List<String> doublePageOptions = <String>[
    doubleAuto,
    doubleAlways,
    doubleNever,
  ];

  static const String endStop = 'stop';
  static const String endNext = 'next';
  static const String endPrompt = 'prompt';
  static const List<String> endOfChapterOptions = <String>[
    endStop,
    endNext,
    endPrompt,
  ];

  static const String zoneNarrow = 'narrow';
  static const String zoneMedium = 'medium';
  static const String zoneWide = 'wide';
  static const String zoneOff = 'off';
  static const List<String> tapZoneOptions = <String>[
    zoneNarrow,
    zoneMedium,
    zoneWide,
    zoneOff,
  ];

  static const String resumeAlways = 'always';
  static const String resumeLastPage = 'lastPage';
  static const String resumeLastChapter = 'lastChapter';
  static const String resumeAsk = 'ask';
  static const List<String> resumeModeOptions = <String>[
    resumeAlways,
    resumeLastPage,
    resumeLastChapter,
    resumeAsk,
  ];

  static const List<int> thresholdOptions = <int>[80, 90, 95, 100];

  static const String sortNumber = 'number';
  static const String sortTitle = 'title';
  static const String sortDate = 'date';
  static const List<String> chapterSortOptions = <String>[
    sortNumber,
    sortTitle,
    sortDate,
  ];

  static const int historyForever = 0;
  static const List<int> keepHistoryOptions = <int>[7, 30, 90, 0];
  static const List<int> jumpDepthOptions = <int>[5, 10, 20];
  static const List<int> quickReturnOptions = <int>[1, 3, 5];

  static const String defaultPanelDetect = panelAuto;
  static const int defaultGap = 8;
  static const String defaultPanelTap = panelTapOff;
  static const String defaultDirection = dirRtl;
  static const String defaultWidth = widthFull;
  static const String defaultDoublePage = doubleAuto;
  static const bool defaultCoverAlone = true;
  static const String defaultEndOfChapter = endStop;
  static const String defaultTapZones = zoneMedium;
  static const bool defaultEdgeTurn = true;
  static const bool defaultSwipeTurn = true;
  static const String defaultResumeMode = resumeLastPage;
  static const bool defaultResumeCard = true;
  static const bool defaultRememberWork = true;
  static const bool defaultSaveBackground = true;
  static const int defaultThreshold = 90;
  static const bool defaultAutoNextChapter = false;
  static const bool defaultPrefetchNext = true;
  static const bool defaultSourceFallback = true;
  static const String defaultChapterSort = sortNumber;
  static const bool defaultSkipFillers = false;
  static const int defaultKeepHistory = 30;
  static const int defaultJumpDepth = 10;
  static const bool defaultConfirmBigJump = true;
  static const bool defaultChapterProgress = true;
  static const int defaultQuickReturn = 3;
  static const bool defaultRestoreClamp = true;
  static const bool defaultRotationPreserve = true;

  static String _readChoice(
    SharedPreferences? prefs,
    String key,
    List<String> options,
    String fallback,
  ) {
    final raw = prefs?.getString(key);
    if (raw == null || !options.contains(raw)) return fallback;
    return raw;
  }

  static int _readIntChoice(
    SharedPreferences? prefs,
    String key,
    List<int> options,
    int fallback,
  ) {
    final raw = prefs?.getInt(key);
    if (raw == null || !options.contains(raw)) return fallback;
    return raw;
  }

  static String panelDetect(SharedPreferences? prefs) =>
      _readChoice(prefs, panelDetectKey, panelDetectOptions, defaultPanelDetect);

  static int panelGap(SharedPreferences? prefs) =>
      _readIntChoice(prefs, panelGapKey, gapOptions, defaultGap);

  static String panelTap(SharedPreferences? prefs) =>
      _readChoice(prefs, panelTapKey, panelTapOptions, defaultPanelTap);

  static String direction(SharedPreferences? prefs) =>
      _readChoice(prefs, directionKey, directionOptions, defaultDirection);

  static String webtoonWidth(SharedPreferences? prefs) =>
      _readChoice(prefs, webtoonWidthKey, webtoonWidthOptions, defaultWidth);

  static String doublePage(SharedPreferences? prefs) =>
      _readChoice(prefs, doublePageKey, doublePageOptions, defaultDoublePage);

  static bool coverAlone(SharedPreferences? prefs) =>
      prefs?.getBool(coverAloneKey) ?? defaultCoverAlone;

  static String endOfChapter(SharedPreferences? prefs) => _readChoice(
    prefs,
    endOfChapterKey,
    endOfChapterOptions,
    defaultEndOfChapter,
  );

  static String tapZones(SharedPreferences? prefs) =>
      _readChoice(prefs, tapZonesKey, tapZoneOptions, defaultTapZones);

  static bool edgeTurn(SharedPreferences? prefs) =>
      prefs?.getBool(edgeTurnKey) ?? defaultEdgeTurn;

  static bool swipeTurn(SharedPreferences? prefs) =>
      prefs?.getBool(swipeTurnKey) ?? defaultSwipeTurn;

  static String resumeMode(SharedPreferences? prefs) =>
      _readChoice(prefs, resumeModeKey, resumeModeOptions, defaultResumeMode);

  static bool resumeCard(SharedPreferences? prefs) =>
      prefs?.getBool(resumeCardKey) ?? defaultResumeCard;

  static bool rememberWork(SharedPreferences? prefs) =>
      prefs?.getBool(rememberWorkKey) ?? defaultRememberWork;

  static bool saveBackground(SharedPreferences? prefs) =>
      prefs?.getBool(saveBackgroundKey) ?? defaultSaveBackground;

  static int markThreshold(SharedPreferences? prefs) =>
      _readIntChoice(prefs, thresholdKey, thresholdOptions, defaultThreshold);

  static bool autoNextChapter(SharedPreferences? prefs) =>
      prefs?.getBool(autoNextChapterKey) ?? defaultAutoNextChapter;

  static bool prefetchNext(SharedPreferences? prefs) =>
      prefs?.getBool(prefetchNextKey) ?? defaultPrefetchNext;

  static bool sourceFallback(SharedPreferences? prefs) =>
      prefs?.getBool(sourceFallbackKey) ?? defaultSourceFallback;

  static String chapterSort(SharedPreferences? prefs) =>
      _readChoice(prefs, chapterSortKey, chapterSortOptions, defaultChapterSort);

  static bool skipFillers(SharedPreferences? prefs) =>
      prefs?.getBool(skipFillersKey) ?? defaultSkipFillers;

  static int keepHistoryDays(SharedPreferences? prefs) =>
      _readIntChoice(prefs, keepHistoryKey, keepHistoryOptions, defaultKeepHistory);

  static int jumpDepthSetting(SharedPreferences? prefs) =>
      _readIntChoice(prefs, jumpDepthKey, jumpDepthOptions, defaultJumpDepth);

  static bool confirmBigJump(SharedPreferences? prefs) =>
      prefs?.getBool(confirmBigJumpKey) ?? defaultConfirmBigJump;

  static bool chapterProgress(SharedPreferences? prefs) =>
      prefs?.getBool(chapterProgressKey) ?? defaultChapterProgress;

  static int quickReturnCount(SharedPreferences? prefs) =>
      _readIntChoice(prefs, quickReturnKey, quickReturnOptions, defaultQuickReturn);

  static bool pageRestoreClamp(SharedPreferences? prefs) =>
      prefs?.getBool(restoreClampKey) ?? defaultRestoreClamp;

  static bool rotationPreserve(SharedPreferences? prefs) =>
      prefs?.getBool(rotationPreserveKey) ?? defaultRotationPreserve;

  static Future<void> _setChoice(
    SharedPreferences? prefs,
    String key,
    String value,
    List<String> options,
    String fallback,
  ) async {
    if (prefs == null) return;
    await prefs.setString(key, options.contains(value) ? value : fallback);
  }

  static Future<void> _setIntChoice(
    SharedPreferences? prefs,
    String key,
    int value,
    List<int> options,
    int fallback,
  ) async {
    if (prefs == null) return;
    await prefs.setInt(key, options.contains(value) ? value : fallback);
  }

  static Future<void> _setBool(
    SharedPreferences? prefs,
    String key,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(key, value);
  }

  static Future<void> setPanelDetect(SharedPreferences? prefs, String value) =>
      _setChoice(prefs, panelDetectKey, value, panelDetectOptions, defaultPanelDetect);

  static Future<void> setPanelGap(SharedPreferences? prefs, int value) =>
      _setIntChoice(prefs, panelGapKey, value, gapOptions, defaultGap);

  static Future<void> setPanelTap(SharedPreferences? prefs, String value) =>
      _setChoice(prefs, panelTapKey, value, panelTapOptions, defaultPanelTap);

  static Future<void> setDirection(SharedPreferences? prefs, String value) =>
      _setChoice(prefs, directionKey, value, directionOptions, defaultDirection);

  static Future<void> setWebtoonWidth(SharedPreferences? prefs, String value) =>
      _setChoice(prefs, webtoonWidthKey, value, webtoonWidthOptions, defaultWidth);

  static Future<void> setDoublePage(SharedPreferences? prefs, String value) =>
      _setChoice(prefs, doublePageKey, value, doublePageOptions, defaultDoublePage);

  static Future<void> setCoverAlone(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, coverAloneKey, value);

  static Future<void> setEndOfChapter(SharedPreferences? prefs, String value) =>
      _setChoice(prefs, endOfChapterKey, value, endOfChapterOptions, defaultEndOfChapter);

  static Future<void> setTapZones(SharedPreferences? prefs, String value) =>
      _setChoice(prefs, tapZonesKey, value, tapZoneOptions, defaultTapZones);

  static Future<void> setEdgeTurn(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, edgeTurnKey, value);

  static Future<void> setSwipeTurn(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, swipeTurnKey, value);

  static Future<void> setResumeMode(SharedPreferences? prefs, String value) =>
      _setChoice(prefs, resumeModeKey, value, resumeModeOptions, defaultResumeMode);

  static Future<void> setResumeCard(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, resumeCardKey, value);

  static Future<void> setRememberWork(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, rememberWorkKey, value);

  static Future<void> setSaveBackground(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, saveBackgroundKey, value);

  static Future<void> setMarkThreshold(SharedPreferences? prefs, int value) =>
      _setIntChoice(prefs, thresholdKey, value, thresholdOptions, defaultThreshold);

  static Future<void> setAutoNextChapter(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, autoNextChapterKey, value);

  static Future<void> setPrefetchNext(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, prefetchNextKey, value);

  static Future<void> setSourceFallback(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, sourceFallbackKey, value);

  static Future<void> setChapterSort(SharedPreferences? prefs, String value) =>
      _setChoice(prefs, chapterSortKey, value, chapterSortOptions, defaultChapterSort);

  static Future<void> setSkipFillers(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, skipFillersKey, value);

  static Future<void> setKeepHistoryDays(SharedPreferences? prefs, int value) =>
      _setIntChoice(prefs, keepHistoryKey, value, keepHistoryOptions, defaultKeepHistory);

  static Future<void> setJumpDepth(SharedPreferences? prefs, int value) =>
      _setIntChoice(prefs, jumpDepthKey, value, jumpDepthOptions, defaultJumpDepth);

  static Future<void> setConfirmBigJump(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, confirmBigJumpKey, value);

  static Future<void> setChapterProgress(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, chapterProgressKey, value);

  static Future<void> setQuickReturnCount(SharedPreferences? prefs, int value) =>
      _setIntChoice(prefs, quickReturnKey, value, quickReturnOptions, defaultQuickReturn);

  static Future<void> setPageRestoreClamp(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, restoreClampKey, value);

  static Future<void> setRotationPreserve(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, rotationPreserveKey, value);

  /// Removes only `reader_nav_lab_*` keys; other namespaces stay untouched.
  static Future<void> resetAll(SharedPreferences? prefs) async {
    if (prefs == null) return;
    for (final key in allKeys) {
      await prefs.remove(key);
    }
  }

  /// 1-based [page] position in [total] pages as a `0..100` percentage.
  /// A non-positive [total] counts as fully read.
  static double pagePercent(int page, int total) {
    if (total <= 0) return 100;
    final percent = (page.clamp(0, total) / total) * 100;
    return percent.clamp(0, 100).toDouble();
  }

  /// Whether [page] of [total] reaches [threshold] percent.
  static bool isMarkedRead(int page, int total, int threshold) {
    if (total <= 0) return true;
    return pagePercent(page, total) >= threshold.clamp(0, 100);
  }

  /// Clamps a 1-based page number into `1..total` (or 1 when empty).
  static int clampPage(int page, int total) {
    if (total <= 0) return 1;
    return page.clamp(1, total);
  }

  /// Number of jump-history entries to keep, capped by [available].
  static int historyDepth(SharedPreferences? prefs, int available) {
    final depth = jumpDepthSetting(prefs);
    if (available <= 0) return 0;
    return available < depth ? available : depth;
  }

  static String onOff(AppLocalizations l10n, bool value) =>
      value ? l10n.readerNavLabOn : l10n.readerNavLabOff;

  static String directionLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        dirLtr => l10n.readerNavLabDirLtr,
        dirVertical => l10n.readerNavLabDirVertical,
        _ => l10n.readerNavLabDirRtl,
      };

  static String gapLabel(AppLocalizations l10n, int value) =>
      switch (value) {
        0 => l10n.readerNavLabGapNone,
        4 => l10n.readerNavLabGapSmall,
        12 => l10n.readerNavLabGapLarge,
        _ => l10n.readerNavLabGapMedium,
      };

  static String panelDetectLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        panelManual => l10n.readerNavLabPanelManual,
        panelOff => l10n.readerNavLabPanelOff,
        _ => l10n.readerNavLabPanelAuto,
      };

  static String panelTapLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        panelTapNext => l10n.readerNavLabPanelTapNext,
        panelTapZoom => l10n.readerNavLabPanelTapZoom,
        _ => l10n.readerNavLabPanelTapOff,
      };

  static String widthLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        widthNarrow => l10n.readerNavLabWidthNarrow,
        widthMedium => l10n.readerNavLabWidthMedium,
        _ => l10n.readerNavLabWidthFull,
      };

  static String doublePageLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        doubleAlways => l10n.readerNavLabDoubleAlways,
        doubleNever => l10n.readerNavLabDoubleNever,
        _ => l10n.readerNavLabDoubleAuto,
      };

  static String endOfChapterLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        endNext => l10n.readerNavLabEndNext,
        endPrompt => l10n.readerNavLabEndLastPrompt,
        _ => l10n.readerNavLabEndStop,
      };

  static String tapZonesLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        zoneNarrow => l10n.readerNavLabZoneNarrow,
        zoneWide => l10n.readerNavLabZoneWide,
        zoneOff => l10n.readerNavLabZoneOff,
        _ => l10n.readerNavLabZoneMedium,
      };

  static String resumeModeLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        resumeAlways => l10n.readerNavLabResumeAlways,
        resumeLastChapter => l10n.readerNavLabResumeLastChapter,
        resumeAsk => l10n.readerNavLabResumeAsk,
        _ => l10n.readerNavLabResumeLastPage,
      };

  static String thresholdLabel(int value) =>
      '${thresholdOptions.contains(value) ? value : defaultThreshold}%';

  static String chapterSortLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        sortTitle => l10n.readerNavLabSortTitle,
        sortDate => l10n.readerNavLabSortDate,
        _ => l10n.readerNavLabSortNumber,
      };

  static String keepHistoryLabel(AppLocalizations l10n, int value) =>
      switch (value) {
        7 => l10n.readerNavLabDays7,
        90 => l10n.readerNavLabDays90,
        0 => l10n.readerNavLabForever,
        _ => l10n.readerNavLabDays30,
      };

  static String jumpDepthLabel(AppLocalizations l10n, int value) {
    final steps = jumpDepthOptions.contains(value) ? value : defaultJumpDepth;
    return '$steps ${l10n.readerNavLabSteps}';
  }

  static String quickReturnLabel(AppLocalizations l10n, int value) {
    final slots = quickReturnOptions.contains(value) ? value : defaultQuickReturn;
    return '$slots ${l10n.readerNavLabSlots}';
  }

  /// Clipboard-friendly plain-text summary of every navigation preference.
  static String exportSummary(SharedPreferences? prefs, AppLocalizations l10n) {
    String onOffValue(bool value) => onOff(l10n, value);
    return [
      l10n.readerNavLabTitle,
      '${l10n.readerNavLabPanelDetect}: '
          '${panelDetectLabel(l10n, panelDetect(prefs))}',
      '${l10n.readerNavLabPanelGap}: ${gapLabel(l10n, panelGap(prefs))}',
      '${l10n.readerNavLabPanelTap}: ${panelTapLabel(l10n, panelTap(prefs))}',
      '${l10n.readerNavLabDirection}: '
          '${directionLabel(l10n, direction(prefs))}',
      '${l10n.readerNavLabWebtoonWidth}: '
          '${widthLabel(l10n, webtoonWidth(prefs))}',
      '${l10n.readerNavLabDoublePage}: '
          '${doublePageLabel(l10n, doublePage(prefs))}',
      '${l10n.readerNavLabCoverAlone}: ${onOffValue(coverAlone(prefs))}',
      '${l10n.readerNavLabEndChapter}: '
          '${endOfChapterLabel(l10n, endOfChapter(prefs))}',
      '${l10n.readerNavLabTapZones}: ${tapZonesLabel(l10n, tapZones(prefs))}',
      '${l10n.readerNavLabEdgeTurn}: ${onOffValue(edgeTurn(prefs))}',
      '${l10n.readerNavLabSwipeTurn}: ${onOffValue(swipeTurn(prefs))}',
      '${l10n.readerNavLabResumeMode}: '
          '${resumeModeLabel(l10n, resumeMode(prefs))}',
      '${l10n.readerNavLabResumeCard}: ${onOffValue(resumeCard(prefs))}',
      '${l10n.readerNavLabRememberWork}: ${onOffValue(rememberWork(prefs))}',
      '${l10n.readerNavLabSaveBackground}: '
          '${onOffValue(saveBackground(prefs))}',
      '${l10n.readerNavLabMarkThreshold}: '
          '${thresholdLabel(markThreshold(prefs))}',
      '${l10n.readerNavLabAutoNext}: ${onOffValue(autoNextChapter(prefs))}',
      '${l10n.readerNavLabPrefetch}: ${onOffValue(prefetchNext(prefs))}',
      '${l10n.readerNavLabSourceFallback}: '
          '${onOffValue(sourceFallback(prefs))}',
      '${l10n.readerNavLabChapterSort}: '
          '${chapterSortLabel(l10n, chapterSort(prefs))}',
      '${l10n.readerNavLabSkipFillers}: ${onOffValue(skipFillers(prefs))}',
      '${l10n.readerNavLabKeepHistory}: '
          '${keepHistoryLabel(l10n, keepHistoryDays(prefs))}',
      '${l10n.readerNavLabJumpDepth}: '
          '${jumpDepthLabel(l10n, jumpDepthSetting(prefs))}',
      '${l10n.readerNavLabConfirmBigJump}: '
          '${onOffValue(confirmBigJump(prefs))}',
      '${l10n.readerNavLabChapterProgress}: '
          '${onOffValue(chapterProgress(prefs))}',
      '${l10n.readerNavLabQuickReturn}: '
          '${quickReturnLabel(l10n, quickReturnCount(prefs))}',
      '${l10n.readerNavLabPageClamp}: ${onOffValue(pageRestoreClamp(prefs))}',
      '${l10n.readerNavLabRotationPreserve}: '
          '${onOffValue(rotationPreserve(prefs))}',
    ].join('\n');
  }
}

/// Miniature mock spread that follows the selected direction, panel gap,
/// page mode and webtoon column width.
class ReaderNavLabPreview extends StatelessWidget {
  const ReaderNavLabPreview({
    super.key,
    required this.direction,
    required this.panelGap,
    required this.doublePage,
    required this.webtoonWidth,
    required this.coverAlone,
  });

  final String direction;
  final int panelGap;
  final String doublePage;
  final String webtoonWidth;
  final bool coverAlone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final gap = panelGap.clamp(0, 12).toDouble();

    return Container(
      key: const ValueKey('reader-nav-preview'),
      height: 132,
      width: double.infinity,
      padding: const EdgeInsets.all(BestSpace.sm),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(BestRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.readerNavLabPreview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: BestSpace.xs),
              Flexible(
                child: Text(
                  ReaderNavLabStore.gapLabel(l10n, panelGap),
                  key: const ValueKey('reader-nav-preview-gap'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: BestSpace.xs),
          Expanded(child: _body(l10n, theme, gap)),
        ],
      ),
    );
  }

  Widget _body(AppLocalizations l10n, ThemeData theme, double gap) {
    final factor = switch (webtoonWidth) {
      ReaderNavLabStore.widthNarrow => 0.62,
      ReaderNavLabStore.widthMedium => 0.82,
      _ => 1.0,
    };
    final Widget content;
    if (coverAlone) {
      content = _page(
        l10n.readerNavLabCoverAlone,
        theme,
        key: const ValueKey('reader-nav-preview-cover'),
      );
    } else if (direction == ReaderNavLabStore.dirVertical) {
      content = Column(
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) SizedBox(height: gap / 2),
            Expanded(
              child: _page(
                '${l10n.readerNavLabPanel} ${i + 1}',
                theme,
                key: ValueKey('reader-nav-preview-panel-$i'),
              ),
            ),
          ],
        ],
      );
    } else if (doublePage == ReaderNavLabStore.doubleNever) {
      content = _page(
        l10n.readerNavLabPreviewPage,
        theme,
        key: const ValueKey('reader-nav-preview-page'),
      );
    } else {
      final first = _page(
        l10n.readerNavLabPreviewLeft,
        theme,
        key: const ValueKey('reader-nav-preview-page-a'),
      );
      final second = _page(
        l10n.readerNavLabPreviewRight,
        theme,
        key: const ValueKey('reader-nav-preview-page-b'),
      );
      final rtl = direction != ReaderNavLabStore.dirLtr;
      content = Row(
        children: [
          Expanded(child: rtl ? second : first),
          SizedBox(width: gap),
          Expanded(child: rtl ? first : second),
        ],
      );
    }
    return Align(
      alignment: Alignment.center,
      child: FractionallySizedBox(widthFactor: factor, child: content),
    );
  }

  Widget _page(String label, ThemeData theme, {required Key key}) {
    return Container(
      key: key,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(BestRadius.sm),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// Reader-only navigation lab: panels, direction, resume, progress and chapters.
class ReaderNavLabSheet extends ConsumerStatefulWidget {
  const ReaderNavLabSheet({
    super.key,
    required this.media,
    this.onChanged,
  });

  final Media media;
  final VoidCallback? onChanged;

  @override
  ConsumerState<ReaderNavLabSheet> createState() => _ReaderNavLabSheetState();
}

class _ReaderNavLabSheetState extends ConsumerState<ReaderNavLabSheet> {
  SharedPreferences? get _prefs => ref.read(preferencesProvider);

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    widget.onChanged?.call();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _setChoice(String field, String value) async {
    final prefs = _prefs;
    switch (field) {
      case 'panelDetect':
        await ReaderNavLabStore.setPanelDetect(prefs, value);
        break;
      case 'panelTap':
        await ReaderNavLabStore.setPanelTap(prefs, value);
        break;
      case 'direction':
        await ReaderNavLabStore.setDirection(prefs, value);
        break;
      case 'width':
        await ReaderNavLabStore.setWebtoonWidth(prefs, value);
        break;
      case 'doublePage':
        await ReaderNavLabStore.setDoublePage(prefs, value);
        break;
      case 'endChapter':
        await ReaderNavLabStore.setEndOfChapter(prefs, value);
        break;
      case 'zones':
        await ReaderNavLabStore.setTapZones(prefs, value);
        break;
      case 'resume':
        await ReaderNavLabStore.setResumeMode(prefs, value);
        break;
      case 'sort':
        await ReaderNavLabStore.setChapterSort(prefs, value);
        break;
      default:
        return;
    }
    _refresh();
  }

  Future<void> _setNumber(String field, int value) async {
    final prefs = _prefs;
    switch (field) {
      case 'gap':
        await ReaderNavLabStore.setPanelGap(prefs, value);
        break;
      case 'threshold':
        await ReaderNavLabStore.setMarkThreshold(prefs, value);
        break;
      case 'history':
        await ReaderNavLabStore.setKeepHistoryDays(prefs, value);
        break;
      case 'jumpDepth':
        await ReaderNavLabStore.setJumpDepth(prefs, value);
        break;
      case 'quickReturn':
        await ReaderNavLabStore.setQuickReturnCount(prefs, value);
        break;
      default:
        return;
    }
    _refresh();
  }

  Future<void> _setToggle(String field, bool value) async {
    final prefs = _prefs;
    switch (field) {
      case 'coverAlone':
        await ReaderNavLabStore.setCoverAlone(prefs, value);
        break;
      case 'edgeTurn':
        await ReaderNavLabStore.setEdgeTurn(prefs, value);
        break;
      case 'swipeTurn':
        await ReaderNavLabStore.setSwipeTurn(prefs, value);
        break;
      case 'resumeCard':
        await ReaderNavLabStore.setResumeCard(prefs, value);
        break;
      case 'rememberWork':
        await ReaderNavLabStore.setRememberWork(prefs, value);
        break;
      case 'saveBackground':
        await ReaderNavLabStore.setSaveBackground(prefs, value);
        break;
      case 'autoNext':
        await ReaderNavLabStore.setAutoNextChapter(prefs, value);
        break;
      case 'prefetch':
        await ReaderNavLabStore.setPrefetchNext(prefs, value);
        break;
      case 'fallback':
        await ReaderNavLabStore.setSourceFallback(prefs, value);
        break;
      case 'skipFillers':
        await ReaderNavLabStore.setSkipFillers(prefs, value);
        break;
      case 'confirmJump':
        await ReaderNavLabStore.setConfirmBigJump(prefs, value);
        break;
      case 'chapterProgress':
        await ReaderNavLabStore.setChapterProgress(prefs, value);
        break;
      case 'restoreClamp':
        await ReaderNavLabStore.setPageRestoreClamp(prefs, value);
        break;
      case 'rotationPreserve':
        await ReaderNavLabStore.setRotationPreserve(prefs, value);
        break;
      default:
        return;
    }
    _refresh();
  }

  Future<void> _copySummary() async {
    final l10n = AppLocalizations.of(context);
    final text = ReaderNavLabStore.exportSummary(_prefs, l10n);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _snack(l10n.readerNavLabCopied);
  }

  Future<void> _resetAll() async {
    await ReaderNavLabStore.resetAll(_prefs);
    _refresh();
    if (!mounted) return;
    _snack(AppLocalizations.of(context).readerNavLabResetDone);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = ref.watch(preferencesProvider);
    final height = (MediaQuery.sizeOf(context).height * 0.86)
        .clamp(280.0, 780.0)
        .toDouble();

    String keyOf(int value) => value == 0 ? 'forever' : '$value';

    final panelDetect = ReaderNavLabStore.panelDetect(prefs);
    final gap = ReaderNavLabStore.panelGap(prefs);
    final panelTap = ReaderNavLabStore.panelTap(prefs);
    final direction = ReaderNavLabStore.direction(prefs);
    final width = ReaderNavLabStore.webtoonWidth(prefs);
    final doublePage = ReaderNavLabStore.doublePage(prefs);
    final coverAlone = ReaderNavLabStore.coverAlone(prefs);
    final endChapter = ReaderNavLabStore.endOfChapter(prefs);
    final zones = ReaderNavLabStore.tapZones(prefs);
    final edgeTurn = ReaderNavLabStore.edgeTurn(prefs);
    final swipeTurn = ReaderNavLabStore.swipeTurn(prefs);
    final resume = ReaderNavLabStore.resumeMode(prefs);
    final resumeCard = ReaderNavLabStore.resumeCard(prefs);
    final rememberWork = ReaderNavLabStore.rememberWork(prefs);
    final saveBackground = ReaderNavLabStore.saveBackground(prefs);
    final threshold = ReaderNavLabStore.markThreshold(prefs);
    final autoNext = ReaderNavLabStore.autoNextChapter(prefs);
    final prefetch = ReaderNavLabStore.prefetchNext(prefs);
    final fallback = ReaderNavLabStore.sourceFallback(prefs);
    final sort = ReaderNavLabStore.chapterSort(prefs);
    final skipFillers = ReaderNavLabStore.skipFillers(prefs);
    final keepHistory = ReaderNavLabStore.keepHistoryDays(prefs);
    final jumpDepth = ReaderNavLabStore.jumpDepthSetting(prefs);
    final confirmJump = ReaderNavLabStore.confirmBigJump(prefs);
    final chapterProgress = ReaderNavLabStore.chapterProgress(prefs);
    final quickReturn = ReaderNavLabStore.quickReturnCount(prefs);
    final restoreClamp = ReaderNavLabStore.pageRestoreClamp(prefs);
    final rotationPreserve = ReaderNavLabStore.rotationPreserve(prefs);

    final panelSection = <Widget>[
      _section(theme, l10n.readerNavLabPanels),
      _subLabel(theme, l10n.readerNavLabPanelDetect),
      _wrap([
        for (final option in ReaderNavLabStore.panelDetectOptions)
          _choice(
            key: ValueKey('reader-nav-panel-detect-$option'),
            label: ReaderNavLabStore.panelDetectLabel(l10n, option),
            selected: panelDetect == option,
            onSelected: () => unawaited(_setChoice('panelDetect', option)),
          ),
      ]),
      _subLabel(theme, l10n.readerNavLabPanelGap),
      _wrap([
        for (final option in ReaderNavLabStore.gapOptions)
          _choice(
            key: ValueKey('reader-nav-panel-gap-$option'),
            label: ReaderNavLabStore.gapLabel(l10n, option),
            selected: gap == option,
            onSelected: () => unawaited(_setNumber('gap', option)),
          ),
      ]),
      _subLabel(theme, l10n.readerNavLabPanelTap),
      _wrap([
        for (final option in ReaderNavLabStore.panelTapOptions)
          _choice(
            key: ValueKey('reader-nav-panel-tap-$option'),
            label: ReaderNavLabStore.panelTapLabel(l10n, option),
            selected: panelTap == option,
            onSelected: () => unawaited(_setChoice('panelTap', option)),
          ),
      ]),
      _subLabel(theme, l10n.readerNavLabWebtoonWidth),
      _wrap([
        for (final option in ReaderNavLabStore.webtoonWidthOptions)
          _choice(
            key: ValueKey('reader-nav-width-$option'),
            label: ReaderNavLabStore.widthLabel(l10n, option),
            selected: width == option,
            onSelected: () => unawaited(_setChoice('width', option)),
          ),
      ]),
      _subLabel(theme, l10n.readerNavLabDoublePage),
      _wrap([
        for (final option in ReaderNavLabStore.doublePageOptions)
          _choice(
            key: ValueKey('reader-nav-double-$option'),
            label: ReaderNavLabStore.doublePageLabel(l10n, option),
            selected: doublePage == option,
            onSelected: () => unawaited(_setChoice('doublePage', option)),
          ),
      ]),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-cover-alone'),
        title: l10n.readerNavLabCoverAlone,
        value: coverAlone,
        onChanged: (value) => unawaited(_setToggle('coverAlone', value)),
      ),
    ];

    final navSection = <Widget>[
      _section(theme, l10n.readerNavLabNavigation),
      _subLabel(theme, l10n.readerNavLabDirection),
      _wrap([
        for (final option in ReaderNavLabStore.directionOptions)
          _choice(
            key: ValueKey('reader-nav-direction-$option'),
            label: ReaderNavLabStore.directionLabel(l10n, option),
            selected: direction == option,
            onSelected: () => unawaited(_setChoice('direction', option)),
          ),
      ]),
      _subLabel(theme, l10n.readerNavLabTapZones),
      _wrap([
        for (final option in ReaderNavLabStore.tapZoneOptions)
          _choice(
            key: ValueKey('reader-nav-zones-$option'),
            label: ReaderNavLabStore.tapZonesLabel(l10n, option),
            selected: zones == option,
            onSelected: () => unawaited(_setChoice('zones', option)),
          ),
      ]),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-edge-turn'),
        title: l10n.readerNavLabEdgeTurn,
        value: edgeTurn,
        onChanged: (value) => unawaited(_setToggle('edgeTurn', value)),
      ),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-swipe-turn'),
        title: l10n.readerNavLabSwipeTurn,
        value: swipeTurn,
        onChanged: (value) => unawaited(_setToggle('swipeTurn', value)),
      ),
      _subLabel(theme, l10n.readerNavLabEndChapter),
      _wrap([
        for (final option in ReaderNavLabStore.endOfChapterOptions)
          _choice(
            key: ValueKey('reader-nav-end-$option'),
            label: ReaderNavLabStore.endOfChapterLabel(l10n, option),
            selected: endChapter == option,
            onSelected: () => unawaited(_setChoice('endChapter', option)),
          ),
      ]),
    ];

    final resumeSection = <Widget>[
      _section(theme, l10n.readerNavLabResume),
      _subLabel(theme, l10n.readerNavLabResumeMode),
      _wrap([
        for (final option in ReaderNavLabStore.resumeModeOptions)
          _choice(
            key: ValueKey('reader-nav-resume-$option'),
            label: ReaderNavLabStore.resumeModeLabel(l10n, option),
            selected: resume == option,
            onSelected: () => unawaited(_setChoice('resume', option)),
          ),
      ]),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-resume-card'),
        title: l10n.readerNavLabResumeCard,
        value: resumeCard,
        onChanged: (value) => unawaited(_setToggle('resumeCard', value)),
      ),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-remember-work'),
        title: l10n.readerNavLabRememberWork,
        value: rememberWork,
        onChanged: (value) => unawaited(_setToggle('rememberWork', value)),
      ),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-save-background'),
        title: l10n.readerNavLabSaveBackground,
        value: saveBackground,
        onChanged: (value) => unawaited(_setToggle('saveBackground', value)),
      ),
      _subLabel(theme, l10n.readerNavLabMarkThreshold),
      _wrap([
        for (final option in ReaderNavLabStore.thresholdOptions)
          _choice(
            key: ValueKey('reader-nav-threshold-$option'),
            label: ReaderNavLabStore.thresholdLabel(option),
            selected: threshold == option,
            onSelected: () => unawaited(_setNumber('threshold', option)),
          ),
      ]),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-chapter-progress'),
        title: l10n.readerNavLabChapterProgress,
        value: chapterProgress,
        onChanged: (value) =>
            unawaited(_setToggle('chapterProgress', value)),
      ),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-restore-clamp'),
        title: l10n.readerNavLabPageClamp,
        value: restoreClamp,
        onChanged: (value) => unawaited(_setToggle('restoreClamp', value)),
      ),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-rotation-preserve'),
        title: l10n.readerNavLabRotationPreserve,
        value: rotationPreserve,
        onChanged: (value) =>
            unawaited(_setToggle('rotationPreserve', value)),
      ),
    ];

    final chapterSection = <Widget>[
      _section(theme, l10n.readerNavLabChapters),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-auto-next'),
        title: l10n.readerNavLabAutoNext,
        value: autoNext,
        onChanged: (value) => unawaited(_setToggle('autoNext', value)),
      ),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-prefetch'),
        title: l10n.readerNavLabPrefetch,
        value: prefetch,
        onChanged: (value) => unawaited(_setToggle('prefetch', value)),
      ),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-fallback'),
        title: l10n.readerNavLabSourceFallback,
        value: fallback,
        onChanged: (value) => unawaited(_setToggle('fallback', value)),
      ),
      _subLabel(theme, l10n.readerNavLabChapterSort),
      _wrap([
        for (final option in ReaderNavLabStore.chapterSortOptions)
          _choice(
            key: ValueKey('reader-nav-sort-$option'),
            label: ReaderNavLabStore.chapterSortLabel(l10n, option),
            selected: sort == option,
            onSelected: () => unawaited(_setChoice('sort', option)),
          ),
      ]),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-skip-fillers'),
        title: l10n.readerNavLabSkipFillers,
        value: skipFillers,
        onChanged: (value) => unawaited(_setToggle('skipFillers', value)),
      ),
    ];

    final limitsSection = <Widget>[
      _section(theme, l10n.readerNavLabLimits),
      _subLabel(theme, l10n.readerNavLabKeepHistory),
      _wrap([
        for (final option in ReaderNavLabStore.keepHistoryOptions)
          _choice(
            key: ValueKey('reader-nav-history-${keyOf(option)}'),
            label: ReaderNavLabStore.keepHistoryLabel(l10n, option),
            selected: keepHistory == option,
            onSelected: () => unawaited(_setNumber('history', option)),
          ),
      ]),
      _subLabel(theme, l10n.readerNavLabJumpDepth),
      _wrap([
        for (final option in ReaderNavLabStore.jumpDepthOptions)
          _choice(
            key: ValueKey('reader-nav-jumpdepth-$option'),
            label: ReaderNavLabStore.jumpDepthLabel(l10n, option),
            selected: jumpDepth == option,
            onSelected: () => unawaited(_setNumber('jumpDepth', option)),
          ),
      ]),
      _switchTile(
        key: const ValueKey('reader-nav-toggle-confirm-jump'),
        title: l10n.readerNavLabConfirmBigJump,
        value: confirmJump,
        onChanged: (value) => unawaited(_setToggle('confirmJump', value)),
      ),
      _subLabel(theme, l10n.readerNavLabQuickReturn),
      _wrap([
        for (final option in ReaderNavLabStore.quickReturnOptions)
          _choice(
            key: ValueKey('reader-nav-quickreturn-$option'),
            label: ReaderNavLabStore.quickReturnLabel(l10n, option),
            selected: quickReturn == option,
            onSelected: () => unawaited(_setNumber('quickReturn', option)),
          ),
      ]),
    ];

    final actionsSection = <Widget>[
      _section(theme, l10n.readerNavLabActions),
      Wrap(
        spacing: BestSpace.sm,
        runSpacing: BestSpace.xs,
        children: [
          _actionButton(
            key: const ValueKey('reader-nav-copy'),
            icon: Icons.copy_rounded,
            label: l10n.readerNavLabCopy,
            onPressed: () => unawaited(_copySummary()),
          ),
          _actionButton(
            key: const ValueKey('reader-nav-reset'),
            icon: Icons.restart_alt_rounded,
            label: l10n.readerNavLabReset,
            onPressed: () => unawaited(_resetAll()),
          ),
        ],
      ),
    ];

    return SafeArea(
      key: const ValueKey('reader-nav-sheet'),
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                BestSpace.xl,
                BestSpace.sm,
                BestSpace.sm,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.readerNavLabTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.media.displayTitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('reader-nav-close'),
                    tooltip: l10n.readerNavLabClose,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  BestSpace.xl,
                  BestSpace.xs,
                  BestSpace.xl,
                  BestSpace.xl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(
                        top: BestSpace.sm,
                        bottom: BestSpace.sm,
                      ),
                      child: Text(
                        l10n.readerNavLabSubtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    ReaderNavLabPreview(
                      direction: direction,
                      panelGap: gap,
                      doublePage: doublePage,
                      webtoonWidth: width,
                      coverAlone: coverAlone,
                    ),
                    ...panelSection,
                    ...navSection,
                    ...resumeSection,
                    ...chapterSection,
                    ...limitsSection,
                    ...actionsSection,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _wrap(List<Widget> children) {
    return Wrap(
      spacing: BestSpace.xs,
      runSpacing: BestSpace.xs,
      children: children,
    );
  }

  Widget _section(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.lg, bottom: BestSpace.sm),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _subLabel(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.xs, bottom: BestSpace.xs),
      child: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _choice({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    return ChoiceChip(
      key: key,
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onSelected(),
    );
  }

  Widget _switchTile({
    required Key key,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile.adaptive(
      key: key,
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: onChanged,
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _actionButton({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: BestSpace.xs),
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}
