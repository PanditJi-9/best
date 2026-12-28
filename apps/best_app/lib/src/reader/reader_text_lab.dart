import 'dart:async';
import 'dart:convert';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// Persisted reader-only OCR detection, translation and context settings under
/// the `reader_text_lab_*` namespace plus pure glossary/list helpers.
abstract final class ReaderTextLabStore {
  static const String ocrLangKey = 'reader_text_lab_ocr_lang_v1';
  static const String scriptKey = 'reader_text_lab_script_v1';
  static const String confidenceKey = 'reader_text_lab_confidence_v1';
  static const String denoiseKey = 'reader_text_lab_denoise_v1';
  static const String contrastKey = 'reader_text_lab_contrast_v1';
  static const String deskewKey = 'reader_text_lab_deskew_v1';
  static const String regionPaddingKey = 'reader_text_lab_region_padding_v1';
  static const String detectPanelsKey = 'reader_text_lab_detect_panels_v1';
  static const String mergeLinesKey = 'reader_text_lab_merge_lines_v1';
  static const String verticalTextKey = 'reader_text_lab_vertical_text_v1';
  static const String autoOcrKey = 'reader_text_lab_auto_ocr_v1';
  static const String prefetchKey = 'reader_text_lab_prefetch_v1';
  static const String cacheDaysKey = 'reader_text_lab_cache_days_v1';
  static const String retryLimitKey = 'reader_text_lab_retry_limit_v1';
  static const String maskSensitiveKey = 'reader_text_lab_mask_sensitive_v1';
  static const String confidenceOverlayKey =
      'reader_text_lab_confidence_overlay_v1';
  static const String targetLangKey = 'reader_text_lab_target_lang_v1';
  static const String toneKey = 'reader_text_lab_tone_v1';
  static const String contextPagesKey = 'reader_text_lab_context_pages_v1';
  static const String preserveNamesKey = 'reader_text_lab_preserve_names_v1';
  static const String honorificsKey = 'reader_text_lab_honorifics_v1';
  static const String glossaryEnabledKey =
      'reader_text_lab_glossary_enabled_v1';
  static const String glossaryKey = 'reader_text_lab_glossary_v1';
  static const String skipListKey = 'reader_text_lab_skip_list_v1';
  static const String autoTranslateKey =
      'reader_text_lab_auto_translate_v1';
  static const String translateVisibleKey =
      'reader_text_lab_translate_visible_v1';
  static const String cacheTranslationsKey =
      'reader_text_lab_cache_translations_v1';
  static const String bilingualKey = 'reader_text_lab_bilingual_v1';
  static const String fontFitKey = 'reader_text_lab_font_fit_v1';
  static const String smartBreaksKey = 'reader_text_lab_smart_breaks_v1';

  static const List<String> allKeys = <String>[
    ocrLangKey,
    scriptKey,
    confidenceKey,
    denoiseKey,
    contrastKey,
    deskewKey,
    regionPaddingKey,
    detectPanelsKey,
    mergeLinesKey,
    verticalTextKey,
    autoOcrKey,
    prefetchKey,
    cacheDaysKey,
    retryLimitKey,
    maskSensitiveKey,
    confidenceOverlayKey,
    targetLangKey,
    toneKey,
    contextPagesKey,
    preserveNamesKey,
    honorificsKey,
    glossaryEnabledKey,
    glossaryKey,
    skipListKey,
    autoTranslateKey,
    translateVisibleKey,
    cacheTranslationsKey,
    bilingualKey,
    fontFitKey,
    smartBreaksKey,
  ];

  static const String ocrAuto = 'auto';
  static const String ocrJa = 'ja';
  static const String ocrEn = 'en';
  static const String ocrZh = 'zh';
  static const String ocrKo = 'ko';
  static const String ocrAr = 'ar';
  static const String ocrEs = 'es';
  static const String ocrFr = 'fr';
  static const List<String> ocrLanguages = <String>[
    ocrAuto,
    ocrJa,
    ocrEn,
    ocrZh,
    ocrKo,
    ocrAr,
    ocrEs,
    ocrFr,
  ];

  static const String scriptAuto = 'auto';
  static const String scriptRtl = 'rtl';
  static const String scriptCjk = 'cjk';
  static const String scriptLatin = 'latin';
  static const List<String> scripts = <String>[
    scriptAuto,
    scriptRtl,
    scriptCjk,
    scriptLatin,
  ];

  static const String confLow = 'low';
  static const String confMedium = 'medium';
  static const String confHigh = 'high';
  static const List<String> confidenceOptions = <String>[
    confLow,
    confMedium,
    confHigh,
  ];

  static const List<int> cacheDayOptions = <int>[1, 7, 30, 90];

  static const int paddingMin = 0;
  static const int paddingMax = 24;
  static const int retryMin = 1;
  static const int retryMax = 3;
  static const int contextMin = 0;
  static const int contextMax = 4;

  static const String targetAr = 'ar';
  static const String targetEn = 'en';
  static const String targetJa = 'ja';
  static const List<String> targetLanguages = <String>[
    targetAr,
    targetEn,
    targetJa,
  ];

  static const String toneLiteral = 'literal';
  static const String toneNatural = 'natural';
  static const String toneFormal = 'formal';
  static const String toneCasual = 'casual';
  static const List<String> tones = <String>[
    toneLiteral,
    toneNatural,
    toneFormal,
    toneCasual,
  ];

  static const String bilingualTranslated = 'translated';
  static const String bilingualBoth = 'both';
  static const String bilingualOff = 'off';
  static const List<String> bilingualModes = <String>[
    bilingualTranslated,
    bilingualBoth,
    bilingualOff,
  ];

  static const String defaultOcrLang = ocrAuto;
  static const String defaultScript = scriptAuto;
  static const String defaultConfidence = confMedium;
  static const bool defaultDenoise = true;
  static const bool defaultContrast = false;
  static const bool defaultDeskew = false;
  static const int defaultPadding = 8;
  static const bool defaultDetectPanels = true;
  static const bool defaultMergeLines = true;
  static const bool defaultVerticalText = false;
  static const bool defaultAutoOcr = true;
  static const bool defaultPrefetch = true;
  static const int defaultCacheDays = 7;
  static const int defaultRetryLimit = 2;
  static const bool defaultMaskSensitive = true;
  static const bool defaultConfidenceOverlay = false;
  static const String defaultTargetLang = targetEn;
  static const String defaultTone = toneNatural;
  static const int defaultContextPages = 1;
  static const bool defaultPreserveNames = true;
  static const bool defaultHonorifics = true;
  static const bool defaultGlossaryEnabled = true;
  static const bool defaultAutoTranslate = true;
  static const bool defaultTranslateVisible = false;
  static const bool defaultCacheTranslations = true;
  static const String defaultBilingual = bilingualBoth;
  static const bool defaultFontFit = true;
  static const bool defaultSmartBreaks = true;

  static const int maxGlossaryEntries = 50;
  static const int maxSkipEntries = 80;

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

  static String clampOcrLanguage(String value) =>
      ocrLanguages.contains(value) ? value : defaultOcrLang;

  static String clampScript(String value) =>
      scripts.contains(value) ? value : defaultScript;

  static String clampConfidence(String value) =>
      confidenceOptions.contains(value) ? value : defaultConfidence;

  static String clampTargetLanguage(String value) =>
      targetLanguages.contains(value) ? value : defaultTargetLang;

  static String clampTone(String value) =>
      tones.contains(value) ? value : defaultTone;

  static String clampBilingual(String value) =>
      bilingualModes.contains(value) ? value : defaultBilingual;

  static int clampPadding(int value) =>
      value.clamp(paddingMin, paddingMax).toInt();

  static int clampContextPages(int value) =>
      value.clamp(contextMin, contextMax).toInt();

  static int clampRetryLimit(int value) =>
      value.clamp(retryMin, retryMax).toInt();

  static String ocrLanguage(SharedPreferences? prefs) =>
      _readChoice(prefs, ocrLangKey, ocrLanguages, defaultOcrLang);

  static String script(SharedPreferences? prefs) =>
      _readChoice(prefs, scriptKey, scripts, defaultScript);

  static String confidenceThreshold(SharedPreferences? prefs) =>
      _readChoice(prefs, confidenceKey, confidenceOptions, defaultConfidence);

  static bool denoise(SharedPreferences? prefs) =>
      prefs?.getBool(denoiseKey) ?? defaultDenoise;

  static bool contrast(SharedPreferences? prefs) =>
      prefs?.getBool(contrastKey) ?? defaultContrast;

  static bool deskew(SharedPreferences? prefs) =>
      prefs?.getBool(deskewKey) ?? defaultDeskew;

  static int regionPadding(SharedPreferences? prefs) =>
      clampPadding(prefs?.getInt(regionPaddingKey) ?? defaultPadding);

  static bool detectPanels(SharedPreferences? prefs) =>
      prefs?.getBool(detectPanelsKey) ?? defaultDetectPanels;

  static bool mergeLines(SharedPreferences? prefs) =>
      prefs?.getBool(mergeLinesKey) ?? defaultMergeLines;

  static bool verticalText(SharedPreferences? prefs) =>
      prefs?.getBool(verticalTextKey) ?? defaultVerticalText;

  static bool autoOcrOnOpen(SharedPreferences? prefs) =>
      prefs?.getBool(autoOcrKey) ?? defaultAutoOcr;

  static bool prefetchNextPage(SharedPreferences? prefs) =>
      prefs?.getBool(prefetchKey) ?? defaultPrefetch;

  /// Selected cache window in days, validated against [cacheDayOptions].
  static int translationCacheDays(SharedPreferences? prefs) =>
      _readIntChoice(prefs, cacheDaysKey, cacheDayOptions, defaultCacheDays);

  static int retryLimit(SharedPreferences? prefs) =>
      clampRetryLimit(prefs?.getInt(retryLimitKey) ?? defaultRetryLimit);

  static bool maskSensitiveRegions(SharedPreferences? prefs) =>
      prefs?.getBool(maskSensitiveKey) ?? defaultMaskSensitive;

  static bool showConfidenceOverlay(SharedPreferences? prefs) =>
      prefs?.getBool(confidenceOverlayKey) ?? defaultConfidenceOverlay;

  static String targetLanguage(SharedPreferences? prefs) =>
      _readChoice(prefs, targetLangKey, targetLanguages, defaultTargetLang);

  static String tone(SharedPreferences? prefs) =>
      _readChoice(prefs, toneKey, tones, defaultTone);

  static int contextPages(SharedPreferences? prefs) =>
      clampContextPages(prefs?.getInt(contextPagesKey) ?? defaultContextPages);

  static bool preserveNames(SharedPreferences? prefs) =>
      prefs?.getBool(preserveNamesKey) ?? defaultPreserveNames;

  static bool keepHonorifics(SharedPreferences? prefs) =>
      prefs?.getBool(honorificsKey) ?? defaultHonorifics;

  static bool glossaryEnabled(SharedPreferences? prefs) =>
      prefs?.getBool(glossaryEnabledKey) ?? defaultGlossaryEnabled;

  static bool autoTranslateAfterOcr(SharedPreferences? prefs) =>
      prefs?.getBool(autoTranslateKey) ?? defaultAutoTranslate;

  static bool translateOnlyVisible(SharedPreferences? prefs) =>
      prefs?.getBool(translateVisibleKey) ?? defaultTranslateVisible;

  static bool cacheTranslations(SharedPreferences? prefs) =>
      prefs?.getBool(cacheTranslationsKey) ?? defaultCacheTranslations;

  static String bilingualMode(SharedPreferences? prefs) =>
      _readChoice(prefs, bilingualKey, bilingualModes, defaultBilingual);

  static bool fontFit(SharedPreferences? prefs) =>
      prefs?.getBool(fontFitKey) ?? defaultFontFit;

  static bool smartLineBreaks(SharedPreferences? prefs) =>
      prefs?.getBool(smartBreaksKey) ?? defaultSmartBreaks;

  static Future<void> setOcrLanguage(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(ocrLangKey, clampOcrLanguage(value));
  }

  static Future<void> setScript(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(scriptKey, clampScript(value));
  }

  static Future<void> setConfidenceThreshold(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(confidenceKey, clampConfidence(value));
  }

  static Future<void> setDenoise(SharedPreferences? prefs, bool value) async {
    if (prefs == null) return;
    await prefs.setBool(denoiseKey, value);
  }

  static Future<void> setContrast(SharedPreferences? prefs, bool value) async {
    if (prefs == null) return;
    await prefs.setBool(contrastKey, value);
  }

  static Future<void> setDeskew(SharedPreferences? prefs, bool value) async {
    if (prefs == null) return;
    await prefs.setBool(deskewKey, value);
  }

  static Future<void> setRegionPadding(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null) return;
    await prefs.setInt(regionPaddingKey, clampPadding(value));
  }

  static Future<void> setDetectPanels(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(detectPanelsKey, value);
  }

  static Future<void> setMergeLines(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(mergeLinesKey, value);
  }

  static Future<void> setVerticalText(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(verticalTextKey, value);
  }

  static Future<void> setAutoOcrOnOpen(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(autoOcrKey, value);
  }

  static Future<void> setPrefetchNextPage(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(prefetchKey, value);
  }

  static Future<void> setCacheDays(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !cacheDayOptions.contains(value)) return;
    await prefs.setInt(cacheDaysKey, value);
  }

  static Future<void> setRetryLimit(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null) return;
    await prefs.setInt(retryLimitKey, clampRetryLimit(value));
  }

  static Future<void> setMaskSensitiveRegions(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(maskSensitiveKey, value);
  }

  static Future<void> setShowConfidenceOverlay(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(confidenceOverlayKey, value);
  }

  static Future<void> setTargetLanguage(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(targetLangKey, clampTargetLanguage(value));
  }

  static Future<void> setTone(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(toneKey, clampTone(value));
  }

  static Future<void> setContextPages(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null) return;
    await prefs.setInt(contextPagesKey, clampContextPages(value));
  }

  static Future<void> setPreserveNames(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(preserveNamesKey, value);
  }

  static Future<void> setKeepHonorifics(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(honorificsKey, value);
  }

  static Future<void> setGlossaryEnabled(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(glossaryEnabledKey, value);
  }

  static Future<void> setAutoTranslateAfterOcr(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(autoTranslateKey, value);
  }

  static Future<void> setTranslateOnlyVisible(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(translateVisibleKey, value);
  }

  static Future<void> setCacheTranslations(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(cacheTranslationsKey, value);
  }

  static Future<void> setBilingualMode(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(bilingualKey, clampBilingual(value));
  }

  static Future<void> setFontFit(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(fontFitKey, value);
  }

  static Future<void> setSmartLineBreaks(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(smartBreaksKey, value);
  }

  static Object? _decode(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  /// Trims, dedupes by case-insensitive term and caps the glossary at
  /// [maxGlossaryEntries] entries. Empty terms or translations are dropped.
  static List<Map<String, String>> sanitizeGlossary(
    Iterable<Map<String, String>> entries,
  ) {
    final result = <Map<String, String>>[];
    final seen = <String>{};
    for (final entry in entries) {
      final term = (entry['term'] ?? '').trim();
      final translation = (entry['translation'] ?? '').trim();
      if (term.isEmpty || translation.isEmpty) continue;
      final folded = term.toLowerCase();
      if (!seen.add(folded)) continue;
      result.add(<String, String>{'term': term, 'translation': translation});
      if (result.length >= maxGlossaryEntries) break;
    }
    return result;
  }

  static List<Map<String, String>> parseGlossaryText(String input) {
    final result = <Map<String, String>>[];
    for (final line in const LineSplitter().convert(input)) {
      final trimmed = line.trim();
      final index = trimmed.indexOf('=');
      if (index <= 0) continue;
      final term = trimmed.substring(0, index).trim();
      final translation = trimmed.substring(index + 1).trim();
      if (term.isEmpty || translation.isEmpty) continue;
      result.add(<String, String>{'term': term, 'translation': translation});
    }
    return result;
  }

  static String formatGlossaryText(List<Map<String, String>> entries) {
    return entries
        .map((entry) {
          final term = entry['term'] ?? '';
          final translation = entry['translation'] ?? '';
          return '$term = $translation';
        })
        .join('\n');
  }

  /// Bounded glossary stored as JSON; malformed or wrong-typed data is ignored.
  static List<Map<String, String>> glossaryEntries(SharedPreferences? prefs) {
    final raw = prefs?.getString(glossaryKey);
    if (raw == null || raw.isEmpty) return const <Map<String, String>>[];
    final decoded = _decode(raw);
    if (decoded is! List) return const <Map<String, String>>[];
    final entries = <Map<String, String>>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final term = item['term'];
      final translation = item['translation'];
      if (term is! String || translation is! String) continue;
      entries.add(<String, String>{'term': term, 'translation': translation});
    }
    return sanitizeGlossary(entries);
  }

  /// Persists the sanitized glossary as bounded JSON.
  static Future<void> saveGlossary(
    SharedPreferences? prefs,
    Iterable<Map<String, String>> entries,
  ) async {
    if (prefs == null) return;
    final clean = sanitizeGlossary(entries);
    await prefs.setString(glossaryKey, jsonEncode(clean));
  }

  static List<String> sanitizeSkipList(Iterable<String> input) {
    final result = <String>[];
    final seen = <String>{};
    for (final item in input) {
      final trimmed = item.trim();
      if (trimmed.isEmpty) continue;
      final folded = trimmed.toLowerCase();
      if (!seen.add(folded)) continue;
      result.add(trimmed);
      if (result.length >= maxSkipEntries) break;
    }
    return result;
  }

  static List<String> parseSkipText(String input) =>
      sanitizeSkipList(input.split(RegExp(r'[\n,]')));

  static String formatSkipText(List<String> entries) => entries.join(', ');

  /// Bounded do-not-translate list stored as JSON; invalid JSON is ignored.
  static List<String> doNotTranslateEntries(SharedPreferences? prefs) {
    final raw = prefs?.getString(skipListKey);
    if (raw == null || raw.isEmpty) return const <String>[];
    final decoded = _decode(raw);
    if (decoded is! List) return const <String>[];
    final entries = <String>[];
    for (final item in decoded) {
      if (item is! String) continue;
      entries.add(item);
    }
    return sanitizeSkipList(entries);
  }

  static Future<void> saveSkipList(
    SharedPreferences? prefs,
    Iterable<String> entries,
  ) async {
    if (prefs == null) return;
    await prefs.setString(skipListKey, jsonEncode(sanitizeSkipList(entries)));
  }

  static Future<void> resetAll(SharedPreferences? prefs) async {
    if (prefs == null) return;
    for (final key in allKeys) {
      await prefs.remove(key);
    }
  }

  static String onOff(AppLocalizations l10n, bool value) =>
      value ? l10n.readerTextLabOn : l10n.readerTextLabOff;

  static String ocrLanguageLabel(AppLocalizations l10n, String value) =>
      switch (clampOcrLanguage(value)) {
        ocrJa => l10n.readerTextLabLangJa,
        ocrEn => l10n.readerTextLabLangEn,
        ocrZh => l10n.readerTextLabLangZh,
        ocrKo => l10n.readerTextLabLangKo,
        ocrAr => l10n.readerTextLabLangAr,
        ocrEs => l10n.readerTextLabLangEs,
        ocrFr => l10n.readerTextLabLangFr,
        _ => l10n.readerTextLabLangAuto,
      };

  static String scriptLabel(AppLocalizations l10n, String value) =>
      switch (clampScript(value)) {
        scriptRtl => l10n.readerTextLabScriptRtl,
        scriptCjk => l10n.readerTextLabScriptCjk,
        scriptLatin => l10n.readerTextLabScriptLatin,
        _ => l10n.readerTextLabScriptAuto,
      };

  static String confidenceLabel(AppLocalizations l10n, String value) =>
      switch (clampConfidence(value)) {
        confLow => l10n.readerTextLabConfLow,
        confHigh => l10n.readerTextLabConfHigh,
        _ => l10n.readerTextLabConfMedium,
      };

  static String targetLanguageLabel(AppLocalizations l10n, String value) =>
      switch (clampTargetLanguage(value)) {
        targetAr => l10n.readerTextLabTargetAr,
        targetJa => l10n.readerTextLabTargetJa,
        _ => l10n.readerTextLabTargetEn,
      };

  static String toneLabel(AppLocalizations l10n, String value) =>
      switch (clampTone(value)) {
        toneLiteral => l10n.readerTextLabToneLiteral,
        toneFormal => l10n.readerTextLabToneFormal,
        toneCasual => l10n.readerTextLabToneCasual,
        _ => l10n.readerTextLabToneNatural,
      };

  static String bilingualLabel(AppLocalizations l10n, String value) =>
      switch (clampBilingual(value)) {
        bilingualTranslated => l10n.readerTextLabBilingualTranslated,
        bilingualOff => l10n.readerTextLabBilingualOff,
        _ => l10n.readerTextLabBilingualBoth,
      };

  /// Clipboard-friendly plain-text summary of every text-lab choice.
  static String exportSummary(SharedPreferences? prefs, AppLocalizations l10n) {
    final glossary = glossaryEntries(prefs);
    final skip = doNotTranslateEntries(prefs);
    return [
      l10n.readerTextLabTitle,
      '${l10n.readerTextLabOcrLanguage}: '
          '${ocrLanguageLabel(l10n, ocrLanguage(prefs))}',
      '${l10n.readerTextLabScript}: ${scriptLabel(l10n, script(prefs))}',
      '${l10n.readerTextLabConfidence}: '
          '${confidenceLabel(l10n, confidenceThreshold(prefs))}',
      '${l10n.readerTextLabDenoise}: ${onOff(l10n, denoise(prefs))}',
      '${l10n.readerTextLabContrast}: ${onOff(l10n, contrast(prefs))}',
      '${l10n.readerTextLabDeskew}: ${onOff(l10n, deskew(prefs))}',
      '${l10n.readerTextLabPadding}: ${regionPadding(prefs)}',
      '${l10n.readerTextLabDetectPanels}: ${onOff(l10n, detectPanels(prefs))}',
      '${l10n.readerTextLabMergeLines}: ${onOff(l10n, mergeLines(prefs))}',
      '${l10n.readerTextLabVerticalText}: ${onOff(l10n, verticalText(prefs))}',
      '${l10n.readerTextLabAutoOcr}: ${onOff(l10n, autoOcrOnOpen(prefs))}',
      '${l10n.readerTextLabPrefetch}: '
          '${onOff(l10n, prefetchNextPage(prefs))}',
      '${l10n.readerTextLabCacheDays}: ${translationCacheDays(prefs)}',
      '${l10n.readerTextLabRetryLimit}: ${retryLimit(prefs)}',
      '${l10n.readerTextLabMaskSensitive}: '
          '${onOff(l10n, maskSensitiveRegions(prefs))}',
      '${l10n.readerTextLabConfidenceOverlay}: '
          '${onOff(l10n, showConfidenceOverlay(prefs))}',
      '${l10n.readerTextLabTargetLanguage}: '
          '${targetLanguageLabel(l10n, targetLanguage(prefs))}',
      '${l10n.readerTextLabTone}: ${toneLabel(l10n, tone(prefs))}',
      '${l10n.readerTextLabContextPages}: ${contextPages(prefs)}',
      '${l10n.readerTextLabPreserveNames}: '
          '${onOff(l10n, preserveNames(prefs))}',
      '${l10n.readerTextLabKeepHonorifics}: '
          '${onOff(l10n, keepHonorifics(prefs))}',
      '${l10n.readerTextLabGlossaryEnabled}: '
          '${onOff(l10n, glossaryEnabled(prefs))}',
      '${l10n.readerTextLabGlossaryCount}: ${glossary.length}',
      '${l10n.readerTextLabSkipLabel}: '
          '${skip.isEmpty ? l10n.readerTextLabOff : skip.join(', ')}',
      '${l10n.readerTextLabAutoTranslate}: '
          '${onOff(l10n, autoTranslateAfterOcr(prefs))}',
      '${l10n.readerTextLabTranslateVisible}: '
          '${onOff(l10n, translateOnlyVisible(prefs))}',
      '${l10n.readerTextLabCacheTranslations}: '
          '${onOff(l10n, cacheTranslations(prefs))}',
      '${l10n.readerTextLabBilingual}: '
          '${bilingualLabel(l10n, bilingualMode(prefs))}',
      '${l10n.readerTextLabFontFit}: ${onOff(l10n, fontFit(prefs))}',
      '${l10n.readerTextLabSmartBreaks}: '
          '${onOff(l10n, smartLineBreaks(prefs))}',
    ].join('\n');
  }
}

/// Mock OCR/translation bubble rendered in the chosen target language and tone.
class ReaderTextLabPreview extends StatelessWidget {
  const ReaderTextLabPreview({
    super.key,
    required this.targetLang,
    required this.tone,
    this.bilingual = ReaderTextLabStore.bilingualBoth,
    this.showConfidence = false,
  });

  final String targetLang;
  final String tone;
  final String bilingual;
  final bool showConfidence;

  static const Map<String, Map<String, String>> _samples =
      <String, Map<String, String>>{
        'ar': <String, String>{
          'literal': 'فتح الباب ببطء.',
          'natural': 'انفتح الباب بهدوء.',
          'formal': 'جرى فتح الباب على نحو بطيء.',
          'casual': 'الباب فتح على مهله.',
        },
        'en': <String, String>{
          'literal': 'The door opened slowly.',
          'natural': 'The door creaked open.',
          'formal': 'The door was opened at a slow pace.',
          'casual': 'The door swung open, slow and easy.',
        },
        'ja': <String, String>{
          'literal': 'ドアはゆっくり開いた。',
          'natural': 'ドアが静かに開いた。',
          'formal': '扉はゆっくりと開かれました。',
          'casual': 'ドアがのろのろ開いた。',
        },
      };

  static String _sampleFor(String lang, String toneValue) {
    final table = _samples[ReaderTextLabStore.clampTargetLanguage(lang)];
    final key = ReaderTextLabStore.clampTone(toneValue);
    return table?[key] ?? 'The door opened slowly.';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final translated = _sampleFor(targetLang, tone);
    final rtl = ReaderTextLabStore.clampTargetLanguage(targetLang) ==
        ReaderTextLabStore.targetAr;
    final mode = ReaderTextLabStore.clampBilingual(bilingual);
    final showSource = mode != ReaderTextLabStore.bilingualTranslated;
    final showTranslated = mode != ReaderTextLabStore.bilingualOff;

    Widget pill(String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(BestRadius.pill),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(BestSpace.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(BestRadius.md),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: BestSpace.xs,
            runSpacing: BestSpace.xs,
            children: [
              pill(
                ReaderTextLabStore.targetLanguageLabel(l10n, targetLang),
              ),
              pill(ReaderTextLabStore.toneLabel(l10n, tone)),
              if (showConfidence) pill(l10n.readerTextLabPreviewConfidenceSample),
            ],
          ),
          if (showSource) ...[
            const SizedBox(height: BestSpace.sm),
            Text(
              '${l10n.readerTextLabPreviewSource}: '
              '${l10n.readerTextLabPreviewSourceText}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: BestSpace.sm),
          if (showTranslated)
            Align(
              alignment: rtl
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              child: Directionality(
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(BestRadius.lg),
                  ),
                  child: Text(
                    translated,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            )
          else
            Text(
              l10n.readerTextLabPreviewTranslationOff,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}

/// Reader-only OCR detection, translation and context lab sheet.
class ReaderTextLabSheet extends ConsumerStatefulWidget {
  const ReaderTextLabSheet({super.key, required this.media, this.onChanged});

  final Media media;
  final VoidCallback? onChanged;

  @override
  ConsumerState<ReaderTextLabSheet> createState() => _ReaderTextLabSheetState();
}

class _ReaderTextLabSheetState extends ConsumerState<ReaderTextLabSheet> {
  late final TextEditingController _glossaryController;
  late final TextEditingController _skipController;

  SharedPreferences? get _prefs => ref.read(preferencesProvider);

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(preferencesProvider);
    _glossaryController = TextEditingController(
      text: ReaderTextLabStore.formatGlossaryText(
        ReaderTextLabStore.glossaryEntries(prefs),
      ),
    );
    _skipController = TextEditingController(
      text: ReaderTextLabStore.formatSkipText(
        ReaderTextLabStore.doNotTranslateEntries(prefs),
      ),
    );
  }

  @override
  void dispose() {
    _glossaryController.dispose();
    _skipController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    widget.onChanged?.call();
  }

  void _update(Future<void> Function(SharedPreferences? prefs) op) {
    unawaited(op(_prefs));
    _refresh();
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

  void _applyGlossary() {
    final l10n = AppLocalizations.of(context);
    final entries = ReaderTextLabStore.sanitizeGlossary(
      ReaderTextLabStore.parseGlossaryText(_glossaryController.text),
    );
    unawaited(ReaderTextLabStore.saveGlossary(_prefs, entries));
    _glossaryController.text = ReaderTextLabStore.formatGlossaryText(entries);
    _refresh();
    _snack(l10n.readerTextLabGlossaryApplied);
  }

  void _onSkipChanged(String value) {
    final entries = ReaderTextLabStore.parseSkipText(value);
    unawaited(ReaderTextLabStore.saveSkipList(_prefs, entries));
    _refresh();
  }

  Future<void> _copySummary() async {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.read(preferencesProvider);
    await Clipboard.setData(
      ClipboardData(text: ReaderTextLabStore.exportSummary(prefs, l10n)),
    );
    if (!mounted) return;
    _snack(l10n.readerTextLabCopied);
  }

  Future<void> _resetAll() async {
    final l10n = AppLocalizations.of(context);
    await ReaderTextLabStore.resetAll(ref.read(preferencesProvider));
    if (!mounted) return;
    _glossaryController.text = '';
    _skipController.text = '';
    _refresh();
    _snack(l10n.readerTextLabResetDone);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = ref.watch(preferencesProvider);
    final height = (MediaQuery.sizeOf(context).height * 0.86)
        .clamp(320.0, 780.0)
        .toDouble();

    final ocrLang = ReaderTextLabStore.ocrLanguage(prefs);
    final script = ReaderTextLabStore.script(prefs);
    final confidence = ReaderTextLabStore.confidenceThreshold(prefs);
    final denoise = ReaderTextLabStore.denoise(prefs);
    final contrast = ReaderTextLabStore.contrast(prefs);
    final deskew = ReaderTextLabStore.deskew(prefs);
    final padding = ReaderTextLabStore.regionPadding(prefs);
    final panels = ReaderTextLabStore.detectPanels(prefs);
    final merge = ReaderTextLabStore.mergeLines(prefs);
    final vertical = ReaderTextLabStore.verticalText(prefs);
    final autoOcr = ReaderTextLabStore.autoOcrOnOpen(prefs);
    final prefetch = ReaderTextLabStore.prefetchNextPage(prefs);
    final cacheDays = ReaderTextLabStore.translationCacheDays(prefs);
    final retry = ReaderTextLabStore.retryLimit(prefs);
    final maskSensitive = ReaderTextLabStore.maskSensitiveRegions(prefs);
    final overlay = ReaderTextLabStore.showConfidenceOverlay(prefs);
    final target = ReaderTextLabStore.targetLanguage(prefs);
    final tone = ReaderTextLabStore.tone(prefs);
    final contextPages = ReaderTextLabStore.contextPages(prefs);
    final preserveNames = ReaderTextLabStore.preserveNames(prefs);
    final honorifics = ReaderTextLabStore.keepHonorifics(prefs);
    final glossaryOn = ReaderTextLabStore.glossaryEnabled(prefs);
    final autoTranslate = ReaderTextLabStore.autoTranslateAfterOcr(prefs);
    final translateVisible = ReaderTextLabStore.translateOnlyVisible(prefs);
    final cacheTranslations = ReaderTextLabStore.cacheTranslations(prefs);
    final bilingual = ReaderTextLabStore.bilingualMode(prefs);
    final fontFit = ReaderTextLabStore.fontFit(prefs);
    final smartBreaks = ReaderTextLabStore.smartLineBreaks(prefs);
    final glossaryCount =
        ReaderTextLabStore.glossaryEntries(prefs).length;

    return SafeArea(
      key: const ValueKey('reader-text-sheet'),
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
                          l10n.readerTextLabTitle,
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
                    key: const ValueKey('reader-text-close'),
                    tooltip: l10n.readerTextLabClose,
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
                        l10n.readerTextLabSubtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    _section(theme, l10n.readerTextLabPreview),
                    ReaderTextLabPreview(
                      key: const ValueKey('reader-text-preview'),
                      targetLang: target,
                      tone: tone,
                      bilingual: bilingual,
                      showConfidence: overlay,
                    ),
                    _section(theme, l10n.readerTextLabOcrSection),
                    _subLabel(theme, l10n.readerTextLabOcrLanguage),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderTextLabStore.ocrLanguages)
                          _choice(
                            key: ValueKey('reader-text-ocr-lang-$option'),
                            label: ReaderTextLabStore.ocrLanguageLabel(
                              l10n,
                              option,
                            ),
                            selected: ocrLang == option,
                            onSelected: () => _update(
                              (p) => ReaderTextLabStore.setOcrLanguage(
                                p,
                                option,
                              ),
                            ),
                          ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerTextLabScript),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option in ReaderTextLabStore.scripts)
                          _choice(
                            key: ValueKey('reader-text-script-$option'),
                            label: ReaderTextLabStore.scriptLabel(l10n, option),
                            selected: script == option,
                            onSelected: () => _update(
                              (p) => ReaderTextLabStore.setScript(p, option),
                            ),
                          ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerTextLabConfidence),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderTextLabStore.confidenceOptions)
                          _choice(
                            key: ValueKey('reader-text-confidence-$option'),
                            label: ReaderTextLabStore.confidenceLabel(
                              l10n,
                              option,
                            ),
                            selected: confidence == option,
                            onSelected: () => _update(
                              (p) =>
                                  ReaderTextLabStore.setConfidenceThreshold(
                                    p,
                                    option,
                                  ),
                            ),
                          ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerTextLabPreprocess),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-denoise'),
                      title: l10n.readerTextLabDenoise,
                      value: denoise,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setDenoise(p, value),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-contrast'),
                      title: l10n.readerTextLabContrast,
                      value: contrast,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setContrast(p, value),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-deskew'),
                      title: l10n.readerTextLabDeskew,
                      value: deskew,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setDeskew(p, value),
                      ),
                    ),
                    _valueLabel(
                      theme,
                      '${l10n.readerTextLabPadding}: $padding',
                    ),
                    _stepper(
                      decKey: const ValueKey('reader-text-padding-dec'),
                      incKey: const ValueKey('reader-text-padding-inc'),
                      onDec: () => _update(
                        (p) => ReaderTextLabStore.setRegionPadding(
                          p,
                          padding - 1,
                        ),
                      ),
                      onInc: () => _update(
                        (p) => ReaderTextLabStore.setRegionPadding(
                          p,
                          padding + 1,
                        ),
                      ),
                    ),
                    _subLabel(theme, l10n.readerTextLabDetectSection),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-panels'),
                      title: l10n.readerTextLabDetectPanels,
                      value: panels,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setDetectPanels(p, value),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-merge-lines'),
                      title: l10n.readerTextLabMergeLines,
                      value: merge,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setMergeLines(p, value),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-vertical'),
                      title: l10n.readerTextLabVerticalText,
                      value: vertical,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setVerticalText(p, value),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-auto-ocr'),
                      title: l10n.readerTextLabAutoOcr,
                      value: autoOcr,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setAutoOcrOnOpen(p, value),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-prefetch'),
                      title: l10n.readerTextLabPrefetch,
                      value: prefetch,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setPrefetchNextPage(p, value),
                      ),
                    ),
                    _subLabel(theme, l10n.readerTextLabCacheDays),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderTextLabStore.cacheDayOptions)
                          _choice(
                            key: ValueKey('reader-text-cache-days-$option'),
                            label: '$option ${l10n.readerTextLabDays}',
                            selected: cacheDays == option,
                            onSelected: () => _update(
                              (p) =>
                                  ReaderTextLabStore.setCacheDays(p, option),
                            ),
                          ),
                      ],
                    ),
                    _valueLabel(
                      theme,
                      '${l10n.readerTextLabRetryLimit}: $retry',
                    ),
                    _stepper(
                      decKey: const ValueKey('reader-text-retry-dec'),
                      incKey: const ValueKey('reader-text-retry-inc'),
                      onDec: () => _update(
                        (p) => ReaderTextLabStore.setRetryLimit(p, retry - 1),
                      ),
                      onInc: () => _update(
                        (p) => ReaderTextLabStore.setRetryLimit(p, retry + 1),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-mask-sensitive'),
                      title: l10n.readerTextLabMaskSensitive,
                      value: maskSensitive,
                      onChanged: (value) => _update(
                        (p) =>
                            ReaderTextLabStore.setMaskSensitiveRegions(p, value),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey(
                        'reader-text-toggle-confidence-overlay',
                      ),
                      title: l10n.readerTextLabConfidenceOverlay,
                      value: overlay,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setShowConfidenceOverlay(
                          p,
                          value,
                        ),
                      ),
                    ),
                    _section(theme, l10n.readerTextLabTranslationSection),
                    _subLabel(theme, l10n.readerTextLabTargetLanguage),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderTextLabStore.targetLanguages)
                          _choice(
                            key: ValueKey('reader-text-target-$option'),
                            label: ReaderTextLabStore.targetLanguageLabel(
                              l10n,
                              option,
                            ),
                            selected: target == option,
                            onSelected: () => _update(
                              (p) => ReaderTextLabStore.setTargetLanguage(
                                p,
                                option,
                              ),
                            ),
                          ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerTextLabTone),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option in ReaderTextLabStore.tones)
                          _choice(
                            key: ValueKey('reader-text-tone-$option'),
                            label: ReaderTextLabStore.toneLabel(l10n, option),
                            selected: tone == option,
                            onSelected: () => _update(
                              (p) => ReaderTextLabStore.setTone(p, option),
                            ),
                          ),
                      ],
                    ),
                    _valueLabel(
                      theme,
                      '${l10n.readerTextLabContextPages}: $contextPages',
                    ),
                    _stepper(
                      decKey: const ValueKey('reader-text-context-dec'),
                      incKey: const ValueKey('reader-text-context-inc'),
                      onDec: () => _update(
                        (p) => ReaderTextLabStore.setContextPages(
                          p,
                          contextPages - 1,
                        ),
                      ),
                      onInc: () => _update(
                        (p) => ReaderTextLabStore.setContextPages(
                          p,
                          contextPages + 1,
                        ),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-preserve-names'),
                      title: l10n.readerTextLabPreserveNames,
                      value: preserveNames,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setPreserveNames(p, value),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-honorifics'),
                      title: l10n.readerTextLabKeepHonorifics,
                      value: honorifics,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setKeepHonorifics(p, value),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-glossary'),
                      title: l10n.readerTextLabGlossaryEnabled,
                      value: glossaryOn,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setGlossaryEnabled(p, value),
                      ),
                    ),
                    _subLabel(theme, l10n.readerTextLabGlossaryField),
                    TextField(
                      key: const ValueKey('reader-text-glossary-field'),
                      controller: _glossaryController,
                      minLines: 2,
                      maxLines: 4,
                      textInputAction: TextInputAction.newline,
                      decoration: InputDecoration(
                        hintText: l10n.readerTextLabGlossaryHint,
                        isDense: true,
                        contentPadding: const EdgeInsets.all(BestSpace.sm),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: BestSpace.xs),
                    Wrap(
                      spacing: BestSpace.sm,
                      runSpacing: BestSpace.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _actionButton(
                          key: const ValueKey('reader-text-glossary-apply'),
                          icon: Icons.check_rounded,
                          label: l10n.readerTextLabGlossaryApply,
                          onPressed: _applyGlossary,
                        ),
                        Text(
                          '${l10n.readerTextLabGlossaryCount}: $glossaryCount',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerTextLabSkipLabel),
                    TextField(
                      key: const ValueKey('reader-text-skip-field'),
                      controller: _skipController,
                      minLines: 1,
                      maxLines: 3,
                      onChanged: _onSkipChanged,
                      decoration: InputDecoration(
                        hintText: l10n.readerTextLabSkipHint,
                        isDense: true,
                        contentPadding: const EdgeInsets.all(BestSpace.sm),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    _subLabel(theme, l10n.readerTextLabBehaviorSection),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-auto-translate'),
                      title: l10n.readerTextLabAutoTranslate,
                      value: autoTranslate,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setAutoTranslateAfterOcr(
                          p,
                          value,
                        ),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey(
                        'reader-text-toggle-translate-visible',
                      ),
                      title: l10n.readerTextLabTranslateVisible,
                      value: translateVisible,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setTranslateOnlyVisible(
                          p,
                          value,
                        ),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey(
                        'reader-text-toggle-cache-translations',
                      ),
                      title: l10n.readerTextLabCacheTranslations,
                      value: cacheTranslations,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setCacheTranslations(
                          p,
                          value,
                        ),
                      ),
                    ),
                    _subLabel(theme, l10n.readerTextLabBilingual),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderTextLabStore.bilingualModes)
                          _choice(
                            key: ValueKey('reader-text-bilingual-$option'),
                            label: ReaderTextLabStore.bilingualLabel(
                              l10n,
                              option,
                            ),
                            selected: bilingual == option,
                            onSelected: () => _update(
                              (p) =>
                                  ReaderTextLabStore.setBilingualMode(p, option),
                            ),
                          ),
                      ],
                    ),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-font-fit'),
                      title: l10n.readerTextLabFontFit,
                      value: fontFit,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setFontFit(p, value),
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-text-toggle-smart-breaks'),
                      title: l10n.readerTextLabSmartBreaks,
                      value: smartBreaks,
                      onChanged: (value) => _update(
                        (p) => ReaderTextLabStore.setSmartLineBreaks(p, value),
                      ),
                    ),
                    _section(theme, l10n.readerTextLabActions),
                    Wrap(
                      spacing: BestSpace.sm,
                      runSpacing: BestSpace.xs,
                      children: [
                        _actionButton(
                          key: const ValueKey('reader-text-copy'),
                          icon: Icons.copy_rounded,
                          label: l10n.readerTextLabCopy,
                          onPressed: () => unawaited(_copySummary()),
                        ),
                        _actionButton(
                          key: const ValueKey('reader-text-reset'),
                          icon: Icons.restart_alt_rounded,
                          label: l10n.readerTextLabReset,
                          onPressed: () => unawaited(_resetAll()),
                        ),
                      ],
                    ),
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

  Widget _stepper({
    required Key decKey,
    required Key incKey,
    required VoidCallback onDec,
    required VoidCallback onInc,
  }) {
    return Wrap(
      spacing: BestSpace.xs,
      runSpacing: BestSpace.xs,
      children: [
        _stepButton(key: decKey, icon: Icons.remove_rounded, onPressed: onDec),
        _stepButton(key: incKey, icon: Icons.add_rounded, onPressed: onInc),
      ],
    );
  }

  Widget _stepButton({
    required Key key,
    required IconData icon,
    required VoidCallback onPressed,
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

  Widget _choice({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: ChoiceChip(
          key: key,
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
