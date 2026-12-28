import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// Persisted reader-only cleanup, dictionary and Anki settings stored under the
/// `reader_cleanup_lab_*` namespace plus pure normalization/export helpers.
abstract final class ReaderCleanupLabStore {
  static const String prefix = 'reader_cleanup_lab_';

  static const String maskExpansionKey =
      'reader_cleanup_lab_mask_expansion_v1';
  static const String featherKey = 'reader_cleanup_lab_feather_v1';
  static const String inpaintQualityKey =
      'reader_cleanup_lab_inpaint_quality_v1';
  static const String protectSensitiveKey =
      'reader_cleanup_lab_protect_sensitive_v1';
  static const String previewBeforeApplyKey =
      'reader_cleanup_lab_preview_before_apply_v1';
  static const String autoApplyOcrKey =
      'reader_cleanup_lab_auto_apply_ocr_v1';
  static const String skipCoverKey = 'reader_cleanup_lab_skip_cover_v1';
  static const String minBubbleAreaKey =
      'reader_cleanup_lab_min_bubble_area_v1';
  static const String lineMergeKey = 'reader_cleanup_lab_line_merge_v1';
  static const String memoryCapKey = 'reader_cleanup_lab_memory_cap_v1';
  static const String maxRetriesKey = 'reader_cleanup_lab_max_retries_v1';
  static const String cacheCleanedKey =
      'reader_cleanup_lab_cache_cleaned_v1';
  static const String eraseSfxKey = 'reader_cleanup_lab_erase_sfx_v1';
  static const String keepPanelsKey =
      'reader_cleanup_lab_keep_panels_v1';
  static const String fillStyleKey = 'reader_cleanup_lab_fill_style_v1';

  static const String lookupLangKey = 'reader_cleanup_lab_lookup_lang_v1';
  static const String tapToExtractKey =
      'reader_cleanup_lab_tap_to_extract_v1';
  static const String longPressCopyKey =
      'reader_cleanup_lab_long_press_copy_v1';
  static const String popupStyleKey =
      'reader_cleanup_lab_popup_style_v1';
  static const String includeReadingsKey =
      'reader_cleanup_lab_include_readings_v1';
  static const String stripPunctuationKey =
      'reader_cleanup_lab_strip_punctuation_v1';
  static const String lowercaseTermsKey =
      'reader_cleanup_lab_lowercase_terms_v1';
  static const String maxTermLengthKey =
      'reader_cleanup_lab_max_term_length_v1';
  static const String recentLimitKey =
      'reader_cleanup_lab_recent_limit_v1';

  static const String ankiEnabledKey =
      'reader_cleanup_lab_anki_enabled_v1';
  static const String deckNameKey = 'reader_cleanup_lab_deck_name_v1';
  static const String tagsKey = 'reader_cleanup_lab_tags_v1';
  static const String noteTypeKey = 'reader_cleanup_lab_note_type_v1';
  static const String duplicatePolicyKey =
      'reader_cleanup_lab_duplicate_policy_v1';
  static const String exportFormatKey =
      'reader_cleanup_lab_export_format_v1';
  static const String includeContextKey =
      'reader_cleanup_lab_include_context_v1';
  static const String includeSourceKey =
      'reader_cleanup_lab_include_source_v1';

  static const List<String> allKeys = <String>[
    maskExpansionKey,
    featherKey,
    inpaintQualityKey,
    protectSensitiveKey,
    previewBeforeApplyKey,
    autoApplyOcrKey,
    skipCoverKey,
    minBubbleAreaKey,
    lineMergeKey,
    memoryCapKey,
    maxRetriesKey,
    cacheCleanedKey,
    eraseSfxKey,
    keepPanelsKey,
    fillStyleKey,
    lookupLangKey,
    tapToExtractKey,
    longPressCopyKey,
    popupStyleKey,
    includeReadingsKey,
    stripPunctuationKey,
    lowercaseTermsKey,
    maxTermLengthKey,
    recentLimitKey,
    ankiEnabledKey,
    deckNameKey,
    tagsKey,
    noteTypeKey,
    duplicatePolicyKey,
    exportFormatKey,
    includeContextKey,
    includeSourceKey,
  ];

  static const String featherOff = 'off';
  static const String featherLow = 'low';
  static const String featherMedium = 'medium';
  static const String featherHigh = 'high';
  static const List<String> featherOptions = <String>[
    featherOff,
    featherLow,
    featherMedium,
    featherHigh,
  ];

  static const String qualityFast = 'fast';
  static const String qualityBalanced = 'balanced';
  static const String qualityBest = 'quality';
  static const List<String> qualityOptions = <String>[
    qualityFast,
    qualityBalanced,
    qualityBest,
  ];

  static const String levelLow = 'low';
  static const String levelMedium = 'medium';
  static const String levelHigh = 'high';
  static const List<String> levelOptions = <String>[
    levelLow,
    levelMedium,
    levelHigh,
  ];

  static const List<int> memoryCapOptions = <int>[128, 256, 384];

  static const String fillAuto = 'auto';
  static const String fillPaper = 'paper';
  static const String fillInk = 'ink';
  static const List<String> fillOptions = <String>[
    fillAuto,
    fillPaper,
    fillInk,
  ];

  static const String langAuto = 'auto';
  static const String langJa = 'ja';
  static const String langEn = 'en';
  static const String langAr = 'ar';
  static const List<String> langOptions = <String>[
    langAuto,
    langJa,
    langEn,
    langAr,
  ];

  static const String popupCompact = 'compact';
  static const String popupDetailed = 'detailed';
  static const List<String> popupOptions = <String>[
    popupCompact,
    popupDetailed,
  ];

  static const List<int> maxTermLengthOptions = <int>[12, 20, 32];
  static const List<int> recentLimitOptions = <int>[5, 10, 20];

  static const String noteBasic = 'basic';
  static const String noteBasicReading = 'basicReading';
  static const String noteCloze = 'cloze';
  static const List<String> noteTypeOptions = <String>[
    noteBasic,
    noteBasicReading,
    noteCloze,
  ];

  static const String dupSkip = 'skip';
  static const String dupUpdate = 'update';
  static const String dupAllow = 'allow';
  static const List<String> duplicateOptions = <String>[
    dupSkip,
    dupUpdate,
    dupAllow,
  ];

  static const String formatTsv = 'tsv';
  static const String formatCsv = 'csv';
  static const String formatJson = 'json';
  static const List<String> exportFormatOptions = <String>[
    formatTsv,
    formatCsv,
    formatJson,
  ];

  static const int defaultMaskExpansion = 4;
  static const String defaultFeather = featherMedium;
  static const String defaultInpaintQuality = qualityBalanced;
  static const bool defaultProtectSensitive = true;
  static const bool defaultPreviewBeforeApply = true;
  static const bool defaultAutoApplyOcr = false;
  static const bool defaultSkipCover = true;
  static const String defaultMinBubbleArea = levelMedium;
  static const String defaultLineMerge = levelMedium;
  static const int defaultMemoryCapMb = 256;
  static const int defaultMaxRetries = 1;
  static const bool defaultCacheCleaned = true;
  static const bool defaultEraseSfx = true;
  static const bool defaultKeepPanels = false;
  static const String defaultFillStyle = fillAuto;
  static const String defaultLookupLang = langAuto;
  static const bool defaultTapToExtract = true;
  static const bool defaultLongPressCopy = true;
  static const String defaultPopupStyle = popupCompact;
  static const bool defaultIncludeReadings = true;
  static const bool defaultStripPunctuation = true;
  static const bool defaultLowercaseTerms = false;
  static const int defaultMaxTermLength = 20;
  static const int defaultRecentLimit = 10;
  static const bool defaultAnkiEnabled = false;
  static const String defaultDeckName = 'Manga';
  static const String defaultTags = '';
  static const String defaultNoteType = noteBasic;
  static const String defaultDuplicatePolicy = dupSkip;
  static const String defaultExportFormat = formatTsv;
  static const bool defaultIncludeContext = true;
  static const bool defaultIncludeSource = true;

  static const int maxAnkiTagCount = 20;
  static const int maxDeckLength = 60;
  static const int maxTagsLength = 200;

  /// Clamps [value] between [min] and [max] without relying on `num.clamp`.
  static int clampInt(int value, int min, int max) {
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }

  static int _readInt(
    SharedPreferences? prefs,
    String key,
    int fallback,
    int min,
    int max,
  ) {
    final raw = prefs?.getInt(key);
    if (raw == null) return fallback;
    return clampInt(raw, min, max);
  }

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

  static int maskExpansion(SharedPreferences? prefs) => _readInt(
    prefs,
    maskExpansionKey,
    defaultMaskExpansion,
    0,
    20,
  );

  static String feather(SharedPreferences? prefs) => _readChoice(
    prefs,
    featherKey,
    featherOptions,
    defaultFeather,
  );

  static String inpaintQuality(SharedPreferences? prefs) => _readChoice(
    prefs,
    inpaintQualityKey,
    qualityOptions,
    defaultInpaintQuality,
  );

  static bool protectSensitive(SharedPreferences? prefs) =>
      prefs?.getBool(protectSensitiveKey) ?? defaultProtectSensitive;

  static bool previewBeforeApply(SharedPreferences? prefs) =>
      prefs?.getBool(previewBeforeApplyKey) ?? defaultPreviewBeforeApply;

  static bool autoApplyOnOcr(SharedPreferences? prefs) =>
      prefs?.getBool(autoApplyOcrKey) ?? defaultAutoApplyOcr;

  static bool skipCoverPage(SharedPreferences? prefs) =>
      prefs?.getBool(skipCoverKey) ?? defaultSkipCover;

  static String minBubbleArea(SharedPreferences? prefs) => _readChoice(
    prefs,
    minBubbleAreaKey,
    levelOptions,
    defaultMinBubbleArea,
  );

  static String lineMergeStrength(SharedPreferences? prefs) => _readChoice(
    prefs,
    lineMergeKey,
    levelOptions,
    defaultLineMerge,
  );

  static int memoryCapMb(SharedPreferences? prefs) {
    final raw = prefs?.getInt(memoryCapKey);
    if (raw == null || !memoryCapOptions.contains(raw)) {
      return defaultMemoryCapMb;
    }
    return raw;
  }

  static int maxRetries(SharedPreferences? prefs) => _readInt(
    prefs,
    maxRetriesKey,
    defaultMaxRetries,
    0,
    3,
  );

  static bool cacheCleanedPages(SharedPreferences? prefs) =>
      prefs?.getBool(cacheCleanedKey) ?? defaultCacheCleaned;

  static bool eraseSfx(SharedPreferences? prefs) =>
      prefs?.getBool(eraseSfxKey) ?? defaultEraseSfx;

  static bool keepPanelBackgrounds(SharedPreferences? prefs) =>
      prefs?.getBool(keepPanelsKey) ?? defaultKeepPanels;

  static String fillStyle(SharedPreferences? prefs) => _readChoice(
    prefs,
    fillStyleKey,
    fillOptions,
    defaultFillStyle,
  );

  static String lookupLanguage(SharedPreferences? prefs) => _readChoice(
    prefs,
    lookupLangKey,
    langOptions,
    defaultLookupLang,
  );

  static bool tapToExtract(SharedPreferences? prefs) =>
      prefs?.getBool(tapToExtractKey) ?? defaultTapToExtract;

  static bool longPressCopy(SharedPreferences? prefs) =>
      prefs?.getBool(longPressCopyKey) ?? defaultLongPressCopy;

  static String popupStyle(SharedPreferences? prefs) => _readChoice(
    prefs,
    popupStyleKey,
    popupOptions,
    defaultPopupStyle,
  );

  static bool includeReadings(SharedPreferences? prefs) =>
      prefs?.getBool(includeReadingsKey) ?? defaultIncludeReadings;

  static bool stripPunctuation(SharedPreferences? prefs) =>
      prefs?.getBool(stripPunctuationKey) ?? defaultStripPunctuation;

  static bool lowercaseTerms(SharedPreferences? prefs) =>
      prefs?.getBool(lowercaseTermsKey) ?? defaultLowercaseTerms;

  static int maxTermLength(SharedPreferences? prefs) {
    final raw = prefs?.getInt(maxTermLengthKey);
    if (raw == null || !maxTermLengthOptions.contains(raw)) {
      return defaultMaxTermLength;
    }
    return raw;
  }

  static int recentLimit(SharedPreferences? prefs) {
    final raw = prefs?.getInt(recentLimitKey);
    if (raw == null || !recentLimitOptions.contains(raw)) {
      return defaultRecentLimit;
    }
    return raw;
  }

  static bool ankiEnabled(SharedPreferences? prefs) =>
      prefs?.getBool(ankiEnabledKey) ?? defaultAnkiEnabled;

  static String deckName(SharedPreferences? prefs) {
    final raw = prefs?.getString(deckNameKey);
    if (raw == null) return defaultDeckName;
    return raw.length > maxDeckLength ? raw.substring(0, maxDeckLength) : raw;
  }

  static String tags(SharedPreferences? prefs) {
    final raw = prefs?.getString(tagsKey);
    if (raw == null) return defaultTags;
    return raw.length > maxTagsLength ? raw.substring(0, maxTagsLength) : raw;
  }

  static String noteType(SharedPreferences? prefs) => _readChoice(
    prefs,
    noteTypeKey,
    noteTypeOptions,
    defaultNoteType,
  );

  static String duplicatePolicy(SharedPreferences? prefs) => _readChoice(
    prefs,
    duplicatePolicyKey,
    duplicateOptions,
    defaultDuplicatePolicy,
  );

  static String exportFormat(SharedPreferences? prefs) => _readChoice(
    prefs,
    exportFormatKey,
    exportFormatOptions,
    defaultExportFormat,
  );

  static bool includeContextSentence(SharedPreferences? prefs) =>
      prefs?.getBool(includeContextKey) ?? defaultIncludeContext;

  static bool includeSourceTitle(SharedPreferences? prefs) =>
      prefs?.getBool(includeSourceKey) ?? defaultIncludeSource;

  static Future<void> _setInt(
    SharedPreferences? prefs,
    String key,
    int value,
    int min,
    int max,
  ) async {
    if (prefs == null) return;
    await prefs.setInt(key, clampInt(value, min, max));
  }

  static Future<void> _setString(
    SharedPreferences? prefs,
    String key,
    String value,
    List<String> options,
    String fallback,
  ) async {
    if (prefs == null) return;
    await prefs.setString(key, options.contains(value) ? value : fallback);
  }

  static Future<void> _setBool(
    SharedPreferences? prefs,
    String key,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(key, value);
  }

  static Future<void> setMaskExpansion(SharedPreferences? prefs, int value) =>
      _setInt(prefs, maskExpansionKey, value, 0, 20);

  static Future<void> setFeather(SharedPreferences? prefs, String value) =>
      _setString(prefs, featherKey, value, featherOptions, defaultFeather);

  static Future<void> setInpaintQuality(
    SharedPreferences? prefs,
    String value,
  ) => _setString(
    prefs,
    inpaintQualityKey,
    value,
    qualityOptions,
    defaultInpaintQuality,
  );

  static Future<void> setProtectSensitive(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, protectSensitiveKey, value);

  static Future<void> setPreviewBeforeApply(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, previewBeforeApplyKey, value);

  static Future<void> setAutoApplyOnOcr(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, autoApplyOcrKey, value);

  static Future<void> setSkipCoverPage(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, skipCoverKey, value);

  static Future<void> setMinBubbleArea(
    SharedPreferences? prefs,
    String value,
  ) => _setString(
    prefs,
    minBubbleAreaKey,
    value,
    levelOptions,
    defaultMinBubbleArea,
  );

  static Future<void> setLineMergeStrength(
    SharedPreferences? prefs,
    String value,
  ) => _setString(prefs, lineMergeKey, value, levelOptions, defaultLineMerge);

  static Future<void> setMemoryCapMb(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null) return;
    final next = memoryCapOptions.contains(value)
        ? value
        : defaultMemoryCapMb;
    await prefs.setInt(memoryCapKey, next);
  }

  static Future<void> setMaxRetries(SharedPreferences? prefs, int value) =>
      _setInt(prefs, maxRetriesKey, value, 0, 3);

  static Future<void> setCacheCleanedPages(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, cacheCleanedKey, value);

  static Future<void> setEraseSfx(SharedPreferences? prefs, bool value) =>
      _setBool(prefs, eraseSfxKey, value);

  static Future<void> setKeepPanelBackgrounds(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, keepPanelsKey, value);

  static Future<void> setFillStyle(SharedPreferences? prefs, String value) =>
      _setString(prefs, fillStyleKey, value, fillOptions, defaultFillStyle);

  static Future<void> setLookupLanguage(
    SharedPreferences? prefs,
    String value,
  ) => _setString(prefs, lookupLangKey, value, langOptions, defaultLookupLang);

  static Future<void> setTapToExtract(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, tapToExtractKey, value);

  static Future<void> setLongPressCopy(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, longPressCopyKey, value);

  static Future<void> setPopupStyle(
    SharedPreferences? prefs,
    String value,
  ) => _setString(prefs, popupStyleKey, value, popupOptions, defaultPopupStyle);

  static Future<void> setIncludeReadings(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, includeReadingsKey, value);

  static Future<void> setStripPunctuation(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, stripPunctuationKey, value);

  static Future<void> setLowercaseTerms(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, lowercaseTermsKey, value);

  static Future<void> setMaxTermLength(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null) return;
    final next = maxTermLengthOptions.contains(value)
        ? value
        : defaultMaxTermLength;
    await prefs.setInt(maxTermLengthKey, next);
  }

  static Future<void> setRecentLimit(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null) return;
    final next = recentLimitOptions.contains(value) ? value : defaultRecentLimit;
    await prefs.setInt(recentLimitKey, next);
  }

  static Future<void> setAnkiEnabled(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, ankiEnabledKey, value);

  static Future<void> setDeckName(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    final trimmed = value.trim();
    final next = trimmed.length > maxDeckLength
        ? trimmed.substring(0, maxDeckLength)
        : trimmed;
    await prefs.setString(deckNameKey, next);
  }

  static Future<void> setTags(SharedPreferences? prefs, String value) async {
    if (prefs == null) return;
    final trimmed = value.trim();
    final next = trimmed.length > maxTagsLength
        ? trimmed.substring(0, maxTagsLength)
        : trimmed;
    await prefs.setString(tagsKey, next);
  }

  static Future<void> setNoteType(
    SharedPreferences? prefs,
    String value,
  ) => _setString(prefs, noteTypeKey, value, noteTypeOptions, defaultNoteType);

  static Future<void> setDuplicatePolicy(
    SharedPreferences? prefs,
    String value,
  ) => _setString(
    prefs,
    duplicatePolicyKey,
    value,
    duplicateOptions,
    defaultDuplicatePolicy,
  );

  static Future<void> setExportFormat(
    SharedPreferences? prefs,
    String value,
  ) => _setString(
    prefs,
    exportFormatKey,
    value,
    exportFormatOptions,
    defaultExportFormat,
  );

  static Future<void> setIncludeContextSentence(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, includeContextKey, value);

  static Future<void> setIncludeSourceTitle(
    SharedPreferences? prefs,
    bool value,
  ) => _setBool(prefs, includeSourceKey, value);

  /// Removes only `reader_cleanup_lab_*` keys, leaving other labs untouched.
  static Future<void> clear(SharedPreferences? prefs) async {
    if (prefs == null) return;
    for (final key in allKeys) {
      await prefs.remove(key);
    }
  }

  static Future<void> resetAll(SharedPreferences? prefs) async {
    if (prefs == null) return;
    await clear(prefs);
    await prefs.setInt(maskExpansionKey, defaultMaskExpansion);
    await prefs.setString(featherKey, defaultFeather);
    await prefs.setString(inpaintQualityKey, defaultInpaintQuality);
    await prefs.setBool(protectSensitiveKey, defaultProtectSensitive);
    await prefs.setBool(previewBeforeApplyKey, defaultPreviewBeforeApply);
    await prefs.setBool(autoApplyOcrKey, defaultAutoApplyOcr);
    await prefs.setBool(skipCoverKey, defaultSkipCover);
    await prefs.setString(minBubbleAreaKey, defaultMinBubbleArea);
    await prefs.setString(lineMergeKey, defaultLineMerge);
    await prefs.setInt(memoryCapKey, defaultMemoryCapMb);
    await prefs.setInt(maxRetriesKey, defaultMaxRetries);
    await prefs.setBool(cacheCleanedKey, defaultCacheCleaned);
    await prefs.setBool(eraseSfxKey, defaultEraseSfx);
    await prefs.setBool(keepPanelsKey, defaultKeepPanels);
    await prefs.setString(fillStyleKey, defaultFillStyle);
    await prefs.setString(lookupLangKey, defaultLookupLang);
    await prefs.setBool(tapToExtractKey, defaultTapToExtract);
    await prefs.setBool(longPressCopyKey, defaultLongPressCopy);
    await prefs.setString(popupStyleKey, defaultPopupStyle);
    await prefs.setBool(includeReadingsKey, defaultIncludeReadings);
    await prefs.setBool(stripPunctuationKey, defaultStripPunctuation);
    await prefs.setBool(lowercaseTermsKey, defaultLowercaseTerms);
    await prefs.setInt(maxTermLengthKey, defaultMaxTermLength);
    await prefs.setInt(recentLimitKey, defaultRecentLimit);
    await prefs.setBool(ankiEnabledKey, defaultAnkiEnabled);
    await prefs.setString(deckNameKey, defaultDeckName);
    await prefs.setString(tagsKey, defaultTags);
    await prefs.setString(noteTypeKey, defaultNoteType);
    await prefs.setString(duplicatePolicyKey, defaultDuplicatePolicy);
    await prefs.setString(exportFormatKey, defaultExportFormat);
    await prefs.setBool(includeContextKey, defaultIncludeContext);
    await prefs.setBool(includeSourceKey, defaultIncludeSource);
  }

  /// Trims [raw], optionally strips punctuation (keeping letters, digits,
  /// combining marks and whitespace) and lowercases the result.
  static String normalizeTerm(
    String raw, {
    bool stripPunctuation = true,
    bool lowercase = false,
  }) {
    var text = raw.trim();
    if (stripPunctuation) {
      text = text
          .replaceAll(RegExp(r'[^\p{L}\p{N}\p{M}\s]', unicode: true), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    }
    if (lowercase) text = text.toLowerCase();
    return text;
  }

  /// Splits raw tags on `,`, `;`, `#` or newlines, trims, drops empties,
  /// deduplicates case-insensitively and caps at [maxAnkiTagCount] tags.
  static List<String> ankiTags(String raw) {
    final seen = <String>{};
    final result = <String>[];
    for (final part in raw.split(RegExp(r'[,;#\n]'))) {
      final tag = part.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (tag.isEmpty) continue;
      if (!seen.add(tag.toLowerCase())) continue;
      result.add(tag);
      if (result.length >= maxAnkiTagCount) break;
    }
    return result;
  }

  static String onOff(AppLocalizations l10n, bool value) =>
      value ? l10n.readerCleanupLabOn : l10n.readerCleanupLabOff;

  static String featherLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        featherOff => l10n.readerCleanupLabFeatherOff,
        featherLow => l10n.readerCleanupLabFeatherLow,
        featherHigh => l10n.readerCleanupLabFeatherHigh,
        _ => l10n.readerCleanupLabFeatherMedium,
      };

  static String qualityLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        qualityFast => l10n.readerCleanupLabQualityFast,
        qualityBest => l10n.readerCleanupLabQualityBest,
        _ => l10n.readerCleanupLabQualityBalanced,
      };

  static String levelLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        levelLow => l10n.readerCleanupLabLow,
        levelHigh => l10n.readerCleanupLabHigh,
        _ => l10n.readerCleanupLabMedium,
      };

  static String fillLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        fillPaper => l10n.readerCleanupLabFillPaper,
        fillInk => l10n.readerCleanupLabFillInk,
        _ => l10n.readerCleanupLabFillAuto,
      };

  static String langLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        langJa => l10n.readerCleanupLabLangJa,
        langEn => l10n.readerCleanupLabLangEn,
        langAr => l10n.readerCleanupLabLangAr,
        _ => l10n.readerCleanupLabLangAuto,
      };

  static String popupLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        popupDetailed => l10n.readerCleanupLabPopupDetailed,
        _ => l10n.readerCleanupLabPopupCompact,
      };

  static String noteTypeLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        noteBasicReading => l10n.readerCleanupLabNoteBasicReading,
        noteCloze => l10n.readerCleanupLabNoteCloze,
        _ => l10n.readerCleanupLabNoteBasic,
      };

  static String duplicateLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        dupUpdate => l10n.readerCleanupLabDupUpdate,
        dupAllow => l10n.readerCleanupLabDupAllow,
        _ => l10n.readerCleanupLabDupSkip,
      };

  static String formatLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        formatCsv => l10n.readerCleanupLabFormatCsv,
        formatJson => l10n.readerCleanupLabFormatJson,
        _ => l10n.readerCleanupLabFormatTsv,
      };

  /// Clipboard-friendly plain-text summary of every cleanup/dictionary choice.
  static String exportSummary(SharedPreferences? prefs, AppLocalizations l10n) {
    final deck = deckName(prefs);
    final joinedTags = ankiTags(tags(prefs)).join(', ');
    return [
      l10n.readerCleanupLabTitle,
      '${l10n.readerCleanupLabMaskExpansion}: ${maskExpansion(prefs)} px',
      '${l10n.readerCleanupLabFeather}: '
          '${featherLabel(l10n, feather(prefs))}',
      '${l10n.readerCleanupLabInpaintQuality}: '
          '${qualityLabel(l10n, inpaintQuality(prefs))}',
      '${l10n.readerCleanupLabProtectSensitive}: '
          '${onOff(l10n, protectSensitive(prefs))}',
      '${l10n.readerCleanupLabPreviewBeforeApply}: '
          '${onOff(l10n, previewBeforeApply(prefs))}',
      '${l10n.readerCleanupLabAutoApplyOcr}: '
          '${onOff(l10n, autoApplyOnOcr(prefs))}',
      '${l10n.readerCleanupLabSkipCover}: '
          '${onOff(l10n, skipCoverPage(prefs))}',
      '${l10n.readerCleanupLabMinBubbleArea}: '
          '${levelLabel(l10n, minBubbleArea(prefs))}',
      '${l10n.readerCleanupLabLineMerge}: '
          '${levelLabel(l10n, lineMergeStrength(prefs))}',
      '${l10n.readerCleanupLabMemoryCap}: ${memoryCapMb(prefs)} MB',
      '${l10n.readerCleanupLabMaxRetries}: ${maxRetries(prefs)}',
      '${l10n.readerCleanupLabCacheCleaned}: '
          '${onOff(l10n, cacheCleanedPages(prefs))}',
      '${l10n.readerCleanupLabEraseSfx}: ${onOff(l10n, eraseSfx(prefs))}',
      '${l10n.readerCleanupLabKeepPanels}: '
          '${onOff(l10n, keepPanelBackgrounds(prefs))}',
      '${l10n.readerCleanupLabFillStyle}: '
          '${fillLabel(l10n, fillStyle(prefs))}',
      '${l10n.readerCleanupLabLookupLanguage}: '
          '${langLabel(l10n, lookupLanguage(prefs))}',
      '${l10n.readerCleanupLabTapToExtract}: '
          '${onOff(l10n, tapToExtract(prefs))}',
      '${l10n.readerCleanupLabLongPressCopy}: '
          '${onOff(l10n, longPressCopy(prefs))}',
      '${l10n.readerCleanupLabPopupStyle}: '
          '${popupLabel(l10n, popupStyle(prefs))}',
      '${l10n.readerCleanupLabIncludeReadings}: '
          '${onOff(l10n, includeReadings(prefs))}',
      '${l10n.readerCleanupLabStripPunctuation}: '
          '${onOff(l10n, stripPunctuation(prefs))}',
      '${l10n.readerCleanupLabLowercaseTerms}: '
          '${onOff(l10n, lowercaseTerms(prefs))}',
      '${l10n.readerCleanupLabMaxTermLength}: ${maxTermLength(prefs)}',
      '${l10n.readerCleanupLabRecentLimit}: ${recentLimit(prefs)}',
      '${l10n.readerCleanupLabAnkiEnabled}: '
          '${onOff(l10n, ankiEnabled(prefs))}',
      '${l10n.readerCleanupLabDeckName}: '
          '${deck.isEmpty ? l10n.readerCleanupLabOff : deck}',
      '${l10n.readerCleanupLabTags}: '
          '${joinedTags.isEmpty ? l10n.readerCleanupLabOff : joinedTags}',
      '${l10n.readerCleanupLabNoteType}: '
          '${noteTypeLabel(l10n, noteType(prefs))}',
      '${l10n.readerCleanupLabDuplicatePolicy}: '
          '${duplicateLabel(l10n, duplicatePolicy(prefs))}',
      '${l10n.readerCleanupLabExportFormat}: '
          '${formatLabel(l10n, exportFormat(prefs))}',
      '${l10n.readerCleanupLabIncludeContext}: '
          '${onOff(l10n, includeContextSentence(prefs))}',
      '${l10n.readerCleanupLabIncludeSource}: '
          '${onOff(l10n, includeSourceTitle(prefs))}',
    ].join('\n');
  }
}

/// Small mock page previewing a cleaned text bubble and caption.
class ReaderCleanupLabPreview extends StatelessWidget {
  const ReaderCleanupLabPreview({
    super.key,
    required this.media,
    this.fillStyle = ReaderCleanupLabStore.fillAuto,
  });

  final Media media;
  final String fillStyle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bool paper = fillStyle == ReaderCleanupLabStore.fillPaper;
    final bool ink = fillStyle == ReaderCleanupLabStore.fillInk;
    final Color bubbleColor = paper
        ? const Color(0xFFFFF8EC)
        : ink
        ? const Color(0xFF141821)
        : scheme.surfaceContainerLowest;
    final Color textColor = paper
        ? const Color(0xFF1A1714)
        : ink
        ? const Color(0xFFF7F3EA)
        : scheme.onSurface;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(BestSpace.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(BestRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.readerCleanupLabPreviewCaption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: BestSpace.sm),
          Container(
            key: const ValueKey('reader-cleanup-preview-bubble'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: BestSpace.md,
              vertical: BestSpace.sm,
            ),
            decoration: BoxDecoration(
              color: bubbleColor,
              borderRadius: BorderRadius.circular(BestRadius.lg),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.readerCleanupLabPreviewBubble,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: textColor.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(height: BestSpace.xxs),
                Text(
                  media.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: textColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Reader-only cleanup, bubble fitting, dictionary and Anki lab sheet.
class ReaderCleanupLabSheet extends ConsumerStatefulWidget {
  const ReaderCleanupLabSheet({
    super.key,
    required this.media,
    this.onChanged,
  });

  final Media media;
  final VoidCallback? onChanged;

  @override
  ConsumerState<ReaderCleanupLabSheet> createState() =>
      _ReaderCleanupLabSheetState();
}

class _ReaderCleanupLabSheetState
    extends ConsumerState<ReaderCleanupLabSheet> {
  late final TextEditingController _deckController;
  late final TextEditingController _tagsController;

  SharedPreferences? get _prefs => ref.read(preferencesProvider);

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(preferencesProvider);
    _deckController = TextEditingController(
      text: ReaderCleanupLabStore.deckName(prefs),
    );
    _tagsController = TextEditingController(
      text: ReaderCleanupLabStore.tags(prefs),
    );
  }

  @override
  void dispose() {
    _deckController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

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

  Future<void> _mutate(
    Future<void> Function(SharedPreferences? prefs) operation,
  ) async {
    await operation(ref.read(preferencesProvider));
    _refresh();
  }

  Future<void> _stepMask(int delta) async {
    final prefs = _prefs;
    final next = ReaderCleanupLabStore.clampInt(
      ReaderCleanupLabStore.maskExpansion(prefs) + delta,
      0,
      20,
    );
    await _mutate((p) => ReaderCleanupLabStore.setMaskExpansion(p, next));
  }

  Future<void> _stepRetries(int delta) async {
    final prefs = _prefs;
    final next = ReaderCleanupLabStore.clampInt(
      ReaderCleanupLabStore.maxRetries(prefs) + delta,
      0,
      3,
    );
    await _mutate((p) => ReaderCleanupLabStore.setMaxRetries(p, next));
  }

  Future<void> _apply() async {
    final l10n = AppLocalizations.of(context);
    final deck = _deckController.text;
    final tagText = _tagsController.text;
    await _mutate((prefs) async {
      await ReaderCleanupLabStore.setDeckName(prefs, deck);
      await ReaderCleanupLabStore.setTags(prefs, tagText);
    });
    if (!mounted) return;
    _snack(l10n.readerCleanupLabSaved);
  }

  Future<void> _copySummary() async {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.read(preferencesProvider);
    await Clipboard.setData(
      ClipboardData(text: ReaderCleanupLabStore.exportSummary(prefs, l10n)),
    );
    if (!mounted) return;
    _snack(l10n.readerCleanupLabCopied);
  }

  Future<void> _resetAll() async {
    final l10n = AppLocalizations.of(context);
    await _mutate((p) => ReaderCleanupLabStore.resetAll(p));
    final prefs = _prefs;
    _deckController.text = ReaderCleanupLabStore.deckName(prefs);
    _tagsController.text = ReaderCleanupLabStore.tags(prefs);
    if (!mounted) return;
    _snack(l10n.readerCleanupLabResetDone);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = ref.watch(preferencesProvider);
    final height = (MediaQuery.sizeOf(context).height * 0.86)
        .clamp(320.0, 780.0)
        .toDouble();

    final mask = ReaderCleanupLabStore.maskExpansion(prefs);
    final feather = ReaderCleanupLabStore.feather(prefs);
    final quality = ReaderCleanupLabStore.inpaintQuality(prefs);
    final fill = ReaderCleanupLabStore.fillStyle(prefs);
    final area = ReaderCleanupLabStore.minBubbleArea(prefs);
    final merge = ReaderCleanupLabStore.lineMergeStrength(prefs);
    final memory = ReaderCleanupLabStore.memoryCapMb(prefs);
    final retries = ReaderCleanupLabStore.maxRetries(prefs);

    final lang = ReaderCleanupLabStore.lookupLanguage(prefs);
    final popup = ReaderCleanupLabStore.popupStyle(prefs);
    final maxLen = ReaderCleanupLabStore.maxTermLength(prefs);
    final recent = ReaderCleanupLabStore.recentLimit(prefs);

    final note = ReaderCleanupLabStore.noteType(prefs);
    final dup = ReaderCleanupLabStore.duplicatePolicy(prefs);
    final format = ReaderCleanupLabStore.exportFormat(prefs);

    final previewSection = <Widget>[
      _section(theme, l10n.readerCleanupLabPreview),
      ReaderCleanupLabPreview(
        key: const ValueKey('reader-cleanup-preview'),
        media: widget.media,
        fillStyle: fill,
      ),
    ];

    final removalSection = <Widget>[
      _section(theme, l10n.readerCleanupLabSectionRemoval),
      _valueLabel(
        theme,
        '${l10n.readerCleanupLabMaskExpansion} · $mask px',
      ),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _stepButton(
            key: const ValueKey('reader-cleanup-mask-dec'),
            icon: Icons.remove_rounded,
            onPressed: mask <= 0
                ? null
                : () => unawaited(_stepMask(-1)),
          ),
          _stepButton(
            key: const ValueKey('reader-cleanup-mask-inc'),
            icon: Icons.add_rounded,
            onPressed: mask >= 20
                ? null
                : () => unawaited(_stepMask(1)),
          ),
        ],
      ),
      _subLabel(theme, l10n.readerCleanupLabFeather),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.featherOptions)
            _choice(
              key: ValueKey('reader-cleanup-feather-$option'),
              label: ReaderCleanupLabStore.featherLabel(l10n, option),
              selected: feather == option,
              onSelected: () => unawaited(
                _mutate((p) => ReaderCleanupLabStore.setFeather(p, option)),
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerCleanupLabInpaintQuality),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.qualityOptions)
            _choice(
              key: ValueKey('reader-cleanup-quality-$option'),
              label: ReaderCleanupLabStore.qualityLabel(l10n, option),
              selected: quality == option,
              onSelected: () => unawaited(
                _mutate(
                  (p) => ReaderCleanupLabStore.setInpaintQuality(p, option),
                ),
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerCleanupLabFillStyle),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.fillOptions)
            _choice(
              key: ValueKey('reader-cleanup-fill-$option'),
              label: ReaderCleanupLabStore.fillLabel(l10n, option),
              selected: fill == option,
              onSelected: () => unawaited(
                _mutate(
                  (p) => ReaderCleanupLabStore.setFillStyle(p, option),
                ),
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerCleanupLabMinBubbleArea),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.levelOptions)
            _choice(
              key: ValueKey('reader-cleanup-area-$option'),
              label: ReaderCleanupLabStore.levelLabel(l10n, option),
              selected: area == option,
              onSelected: () => unawaited(
                _mutate(
                  (p) => ReaderCleanupLabStore.setMinBubbleArea(p, option),
                ),
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerCleanupLabLineMerge),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.levelOptions)
            _choice(
              key: ValueKey('reader-cleanup-merge-$option'),
              label: ReaderCleanupLabStore.levelLabel(l10n, option),
              selected: merge == option,
              onSelected: () => unawaited(
                _mutate(
                  (p) => ReaderCleanupLabStore.setLineMergeStrength(p, option),
                ),
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerCleanupLabMemoryCap),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.memoryCapOptions)
            _choice(
              key: ValueKey('reader-cleanup-memory-$option'),
              label: '$option MB',
              selected: memory == option,
              onSelected: () => unawaited(
                _mutate(
                  (p) => ReaderCleanupLabStore.setMemoryCapMb(p, option),
                ),
              ),
            ),
        ],
      ),
      _valueLabel(
        theme,
        '${l10n.readerCleanupLabMaxRetries} · $retries',
      ),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _stepButton(
            key: const ValueKey('reader-cleanup-retries-dec'),
            icon: Icons.remove_rounded,
            onPressed: retries <= 0
                ? null
                : () => unawaited(_stepRetries(-1)),
          ),
          _stepButton(
            key: const ValueKey('reader-cleanup-retries-inc'),
            icon: Icons.add_rounded,
            onPressed: retries >= 3
                ? null
                : () => unawaited(_stepRetries(1)),
          ),
        ],
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-protect'),
        title: l10n.readerCleanupLabProtectSensitive,
        value: ReaderCleanupLabStore.protectSensitive(prefs),
        onChanged: (value) => unawaited(
          _mutate((p) => ReaderCleanupLabStore.setProtectSensitive(p, value)),
        ),
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-preview'),
        title: l10n.readerCleanupLabPreviewBeforeApply,
        value: ReaderCleanupLabStore.previewBeforeApply(prefs),
        onChanged: (value) => unawaited(
          _mutate((p) => ReaderCleanupLabStore.setPreviewBeforeApply(p, value)),
        ),
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-auto-ocr'),
        title: l10n.readerCleanupLabAutoApplyOcr,
        value: ReaderCleanupLabStore.autoApplyOnOcr(prefs),
        onChanged: (value) => unawaited(
          _mutate((p) => ReaderCleanupLabStore.setAutoApplyOnOcr(p, value)),
        ),
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-skip-cover'),
        title: l10n.readerCleanupLabSkipCover,
        value: ReaderCleanupLabStore.skipCoverPage(prefs),
        onChanged: (value) => unawaited(
          _mutate((p) => ReaderCleanupLabStore.setSkipCoverPage(p, value)),
        ),
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-cache'),
        title: l10n.readerCleanupLabCacheCleaned,
        value: ReaderCleanupLabStore.cacheCleanedPages(prefs),
        onChanged: (value) => unawaited(
          _mutate(
            (p) => ReaderCleanupLabStore.setCacheCleanedPages(p, value),
          ),
        ),
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-sfx'),
        title: l10n.readerCleanupLabEraseSfx,
        value: ReaderCleanupLabStore.eraseSfx(prefs),
        onChanged: (value) => unawaited(
          _mutate((p) => ReaderCleanupLabStore.setEraseSfx(p, value)),
        ),
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-panels'),
        title: l10n.readerCleanupLabKeepPanels,
        value: ReaderCleanupLabStore.keepPanelBackgrounds(prefs),
        onChanged: (value) => unawaited(
          _mutate(
            (p) => ReaderCleanupLabStore.setKeepPanelBackgrounds(p, value),
          ),
        ),
      ),
    ];

    final dictionarySection = <Widget>[
      _section(theme, l10n.readerCleanupLabSectionDictionary),
      _subLabel(theme, l10n.readerCleanupLabLookupLanguage),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.langOptions)
            _choice(
              key: ValueKey('reader-cleanup-lang-$option'),
              label: ReaderCleanupLabStore.langLabel(l10n, option),
              selected: lang == option,
              onSelected: () => unawaited(
                _mutate(
                  (p) => ReaderCleanupLabStore.setLookupLanguage(p, option),
                ),
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerCleanupLabPopupStyle),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.popupOptions)
            _choice(
              key: ValueKey('reader-cleanup-popup-$option'),
              label: ReaderCleanupLabStore.popupLabel(l10n, option),
              selected: popup == option,
              onSelected: () => unawaited(
                _mutate(
                  (p) => ReaderCleanupLabStore.setPopupStyle(p, option),
                ),
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerCleanupLabMaxTermLength),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.maxTermLengthOptions)
            _choice(
              key: ValueKey('reader-cleanup-maxlen-$option'),
              label: '$option',
              selected: maxLen == option,
              onSelected: () => unawaited(
                _mutate(
                  (p) => ReaderCleanupLabStore.setMaxTermLength(p, option),
                ),
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerCleanupLabRecentLimit),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.recentLimitOptions)
            _choice(
              key: ValueKey('reader-cleanup-recent-$option'),
              label: '$option',
              selected: recent == option,
              onSelected: () => unawaited(
                _mutate((p) => ReaderCleanupLabStore.setRecentLimit(p, option)),
              ),
            ),
        ],
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-extract'),
        title: l10n.readerCleanupLabTapToExtract,
        value: ReaderCleanupLabStore.tapToExtract(prefs),
        onChanged: (value) => unawaited(
          _mutate((p) => ReaderCleanupLabStore.setTapToExtract(p, value)),
        ),
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-longcopy'),
        title: l10n.readerCleanupLabLongPressCopy,
        value: ReaderCleanupLabStore.longPressCopy(prefs),
        onChanged: (value) => unawaited(
          _mutate((p) => ReaderCleanupLabStore.setLongPressCopy(p, value)),
        ),
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-readings'),
        title: l10n.readerCleanupLabIncludeReadings,
        value: ReaderCleanupLabStore.includeReadings(prefs),
        onChanged: (value) => unawaited(
          _mutate((p) => ReaderCleanupLabStore.setIncludeReadings(p, value)),
        ),
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-punct'),
        title: l10n.readerCleanupLabStripPunctuation,
        value: ReaderCleanupLabStore.stripPunctuation(prefs),
        onChanged: (value) => unawaited(
          _mutate(
            (p) => ReaderCleanupLabStore.setStripPunctuation(p, value),
          ),
        ),
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-lower'),
        title: l10n.readerCleanupLabLowercaseTerms,
        value: ReaderCleanupLabStore.lowercaseTerms(prefs),
        onChanged: (value) => unawaited(
          _mutate((p) => ReaderCleanupLabStore.setLowercaseTerms(p, value)),
        ),
      ),
    ];

    final ankiSection = <Widget>[
      _section(theme, l10n.readerCleanupLabSectionAnki),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-anki'),
        title: l10n.readerCleanupLabAnkiEnabled,
        value: ReaderCleanupLabStore.ankiEnabled(prefs),
        onChanged: (value) => unawaited(
          _mutate((p) => ReaderCleanupLabStore.setAnkiEnabled(p, value)),
        ),
      ),
      _subLabel(theme, l10n.readerCleanupLabDeckName),
      TextField(
        key: const ValueKey('reader-cleanup-field-deck'),
        controller: _deckController,
        textInputAction: TextInputAction.next,
        maxLength: ReaderCleanupLabStore.maxDeckLength,
        decoration: InputDecoration(
          labelText: l10n.readerCleanupLabDeckName,
          counterText: '',
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
      const SizedBox(height: BestSpace.sm),
      _subLabel(theme, l10n.readerCleanupLabTags),
      TextField(
        key: const ValueKey('reader-cleanup-field-tags'),
        controller: _tagsController,
        textInputAction: TextInputAction.done,
        maxLength: ReaderCleanupLabStore.maxTagsLength,
        decoration: InputDecoration(
          labelText: l10n.readerCleanupLabTags,
          counterText: '',
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
      _subLabel(theme, l10n.readerCleanupLabNoteType),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.noteTypeOptions)
            _choice(
              key: ValueKey('reader-cleanup-notetype-$option'),
              label: ReaderCleanupLabStore.noteTypeLabel(l10n, option),
              selected: note == option,
              onSelected: () => unawaited(
                _mutate((p) => ReaderCleanupLabStore.setNoteType(p, option)),
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerCleanupLabDuplicatePolicy),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.duplicateOptions)
            _choice(
              key: ValueKey('reader-cleanup-dup-$option'),
              label: ReaderCleanupLabStore.duplicateLabel(l10n, option),
              selected: dup == option,
              onSelected: () => unawaited(
                _mutate(
                  (p) => ReaderCleanupLabStore.setDuplicatePolicy(p, option),
                ),
              ),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerCleanupLabExportFormat),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderCleanupLabStore.exportFormatOptions)
            _choice(
              key: ValueKey('reader-cleanup-format-$option'),
              label: ReaderCleanupLabStore.formatLabel(l10n, option),
              selected: format == option,
              onSelected: () => unawaited(
                _mutate(
                  (p) => ReaderCleanupLabStore.setExportFormat(p, option),
                ),
              ),
            ),
        ],
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-context'),
        title: l10n.readerCleanupLabIncludeContext,
        value: ReaderCleanupLabStore.includeContextSentence(prefs),
        onChanged: (value) => unawaited(
          _mutate(
            (p) => ReaderCleanupLabStore.setIncludeContextSentence(p, value),
          ),
        ),
      ),
      _switchTile(
        key: const ValueKey('reader-cleanup-toggle-source'),
        title: l10n.readerCleanupLabIncludeSource,
        value: ReaderCleanupLabStore.includeSourceTitle(prefs),
        onChanged: (value) => unawaited(
          _mutate(
            (p) => ReaderCleanupLabStore.setIncludeSourceTitle(p, value),
          ),
        ),
      ),
    ];

    final actionsSection = <Widget>[
      _section(theme, l10n.readerCleanupLabSectionActions),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-cleanup-apply'),
          icon: Icons.check_rounded,
          label: l10n.readerCleanupLabApply,
          onPressed: () => unawaited(_apply()),
        ),
        _actionButton(
          key: const ValueKey('reader-cleanup-copy'),
          icon: Icons.copy_rounded,
          label: l10n.readerCleanupLabCopy,
          onPressed: () => unawaited(_copySummary()),
        ),
        _actionButton(
          key: const ValueKey('reader-cleanup-reset'),
          icon: Icons.restart_alt_rounded,
          label: l10n.readerCleanupLabReset,
          onPressed: () => unawaited(_resetAll()),
        ),
      ]),
    ];

    return SafeArea(
      key: const ValueKey('reader-cleanup-sheet'),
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
                          l10n.readerCleanupLabTitle,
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
                    key: const ValueKey('reader-cleanup-close'),
                    tooltip: l10n.readerCleanupLabClose,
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
                        bottom: BestSpace.xs,
                      ),
                      child: Text(
                        l10n.readerCleanupLabSubtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    ...previewSection,
                    ...removalSection,
                    ...dictionarySection,
                    ...ankiSection,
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

  Widget _valueLabel(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.sm, bottom: BestSpace.xs),
      child: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _stepButton({
    required Key key,
    required IconData icon,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      child: Icon(icon, size: 20),
    );
  }

  Widget _actionButton({
    Key? key,
    IconData? icon,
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
          if (icon != null) ...[
            Icon(icon, size: 16),
            const SizedBox(width: BestSpace.xs),
          ],
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Widget _buttonGrid(List<Widget> buttons) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = BestSpace.sm;
        final width = ((constraints.maxWidth - gap) / 2).clamp(120.0, 360.0);
        return Wrap(
          spacing: gap,
          runSpacing: BestSpace.xs,
          children: [
            for (final button in buttons) SizedBox(width: width, child: button),
          ],
        );
      },
    );
  }

  Widget _choice({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    return ConstrainedBox(
      key: key,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: ChoiceChip(
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => onSelected(),
        ),
      ),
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
}
