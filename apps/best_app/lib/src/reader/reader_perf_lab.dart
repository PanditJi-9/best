import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// Reader-only performance, cache, offline repair and diagnostics preferences
/// stored under the `reader_perf_lab_*` namespace, plus pure helpers.
abstract final class ReaderPerfLabStore {
  static const String frameBudgetKey = 'reader_perf_lab_frame_budget_v1';
  static const String slowThresholdKey = 'reader_perf_lab_slow_threshold_v1';
  static const String warmupAheadKey = 'reader_perf_lab_warmup_ahead_v1';
  static const String warmupBehindKey = 'reader_perf_lab_warmup_behind_v1';
  static const String pageCacheMbKey = 'reader_perf_lab_page_cache_mb_v1';
  static const String preloadWifiOnlyKey =
      'reader_perf_lab_preload_wifi_only_v1';
  static const String dataSaverKey = 'reader_perf_lab_data_saver_v1';
  static const String offlinePolicyKey = 'reader_perf_lab_offline_policy_v1';
  static const String retryAttemptsKey = 'reader_perf_lab_retry_attempts_v1';
  static const String backoffBaseKey = 'reader_perf_lab_backoff_base_v1';
  static const String offlineRepairKey = 'reader_perf_lab_offline_repair_v1';
  static const String stripIdentifiersKey =
      'reader_perf_lab_strip_identifiers_v1';
  static const String redactTitlesKey = 'reader_perf_lab_redact_titles_v1';
  static const String keepLogKey = 'reader_perf_lab_keep_log_v1';
  static const String logRingSizeKey = 'reader_perf_lab_log_size_v1';
  static const String autoTrimKey = 'reader_perf_lab_auto_trim_v1';
  static const String lowMemoryGuardKey = 'reader_perf_lab_low_memory_v1';
  static const String prefetchOcrKey = 'reader_perf_lab_prefetch_ocr_v1';
  static const String prefetchTranslationKey =
      'reader_perf_lab_prefetch_translation_v1';
  static const String imageFormatKey = 'reader_perf_lab_image_format_v1';
  static const String thumbnailQualityKey =
      'reader_perf_lab_thumbnail_quality_v1';
  static const String parallelDownloadsKey =
      'reader_perf_lab_parallel_downloads_v1';
  static const String decodeWidthKey = 'reader_perf_lab_decode_width_v1';
  static const String queueLimitKey = 'reader_perf_lab_queue_limit_v1';
  static const String frameOverlayKey = 'reader_perf_lab_frame_overlay_v1';
  static const String logSlowFramesKey = 'reader_perf_lab_log_slow_v1';
  static const String dropStaleRequestsKey =
      'reader_perf_lab_drop_stale_v1';
  static const String compressCacheKey = 'reader_perf_lab_compress_cache_v1';
  static const String clearCacheOnExitKey =
      'reader_perf_lab_clear_on_exit_v1';
  static const String retryOnOfflineKey =
      'reader_perf_lab_retry_on_offline_v1';
  static const String telemetryKey = 'reader_perf_lab_telemetry_v1';
  static const String verboseDiagnosticsKey =
      'reader_perf_lab_verbose_diag_v1';
  static const String stripQueryKey = 'reader_perf_lab_strip_query_v1';
  static const String lazyThumbnailsKey = 'reader_perf_lab_lazy_thumbs_v1';

  static const List<String> allKeys = [
    frameBudgetKey,
    slowThresholdKey,
    warmupAheadKey,
    warmupBehindKey,
    pageCacheMbKey,
    preloadWifiOnlyKey,
    dataSaverKey,
    offlinePolicyKey,
    retryAttemptsKey,
    backoffBaseKey,
    offlineRepairKey,
    stripIdentifiersKey,
    redactTitlesKey,
    keepLogKey,
    logRingSizeKey,
    autoTrimKey,
    lowMemoryGuardKey,
    prefetchOcrKey,
    prefetchTranslationKey,
    imageFormatKey,
    thumbnailQualityKey,
    parallelDownloadsKey,
    decodeWidthKey,
    queueLimitKey,
    frameOverlayKey,
    logSlowFramesKey,
    dropStaleRequestsKey,
    compressCacheKey,
    clearCacheOnExitKey,
    retryOnOfflineKey,
    telemetryKey,
    verboseDiagnosticsKey,
    stripQueryKey,
    lazyThumbnailsKey,
  ];

  static const List<int> frameBudgetOptions = [16, 33, 50];
  static const List<int> slowThresholdOptions = [40, 80, 120, 200];
  static const List<int> pageCacheMbOptions = [32, 64, 128, 256];
  static const List<int> backoffBaseOptions = [250, 500, 1000, 2000];
  static const List<int> logRingSizeOptions = [10, 25, 50];
  static const List<int> parallelOptions = [1, 2, 3, 4];
  static const List<int> decodeWidthOptions = [720, 1080, 1440, 2160];
  static const List<int> queueLimitOptions = [10, 25, 50];

  static const int minWarmupAhead = 0;
  static const int maxWarmupAhead = 3;
  static const int minWarmupBehind = 0;
  static const int maxWarmupBehind = 2;
  static const int minRetryAttempts = 1;
  static const int maxRetryAttempts = 4;

  static const String policyLru = 'lru';
  static const String policyQuality = 'quality';
  static const String policyStream = 'stream';
  static const List<String> offlinePolicies = [
    policyLru,
    policyQuality,
    policyStream,
  ];

  static const String formatAuto = 'auto';
  static const String formatWebp = 'webp';
  static const String formatJpeg = 'jpeg';
  static const List<String> imageFormats = [formatAuto, formatWebp, formatJpeg];

  static const String thumbLow = 'low';
  static const String thumbBalanced = 'balanced';
  static const String thumbHigh = 'high';
  static const List<String> thumbnailQualities = [
    thumbLow,
    thumbBalanced,
    thumbHigh,
  ];

  static const int defaultFrameBudgetMs = 16;
  static const int defaultSlowThresholdMs = 80;
  static const int defaultWarmupAhead = 1;
  static const int defaultWarmupBehind = 1;
  static const int defaultPageCacheMb = 64;
  static const bool defaultPreloadWifiOnly = true;
  static const bool defaultDataSaver = false;
  static const String defaultOfflinePolicy = policyLru;
  static const int defaultRetryAttempts = 2;
  static const int defaultBackoffBaseMs = 500;
  static const bool defaultOfflineRepair = true;
  static const bool defaultStripIdentifiers = false;
  static const bool defaultRedactTitles = true;
  static const bool defaultKeepLog = false;
  static const int defaultLogRingSize = 25;
  static const bool defaultAutoTrim = true;
  static const bool defaultLowMemoryGuard = true;
  static const bool defaultPrefetchOcr = false;
  static const bool defaultPrefetchTranslation = false;
  static const String defaultImageFormat = formatAuto;
  static const String defaultThumbnailQuality = thumbBalanced;
  static const int defaultParallelDownloads = 2;
  static const int defaultDecodeWidth = 1440;
  static const int defaultQueueLimit = 25;
  static const bool defaultFrameOverlay = false;
  static const bool defaultLogSlowFrames = true;
  static const bool defaultDropStaleRequests = true;
  static const bool defaultCompressCache = false;
  static const bool defaultClearCacheOnExit = false;
  static const bool defaultRetryOnOffline = true;
  static const bool defaultTelemetry = false;
  static const bool defaultVerboseDiagnostics = false;
  static const bool defaultStripQuery = true;
  static const bool defaultLazyThumbnails = true;

  static const String verdictOk = 'ok';
  static const String verdictWarn = 'warn';
  static const String verdictSlow = 'slow';

  static int _readChoice(
    SharedPreferences? prefs,
    String key,
    List<int> options,
    int fallback,
  ) {
    final raw = prefs?.getInt(key);
    if (raw == null || !options.contains(raw)) return fallback;
    return raw;
  }

  static int _readClampedInt(
    SharedPreferences? prefs,
    String key,
    int min,
    int max,
    int fallback,
  ) {
    final raw = prefs?.getInt(key);
    if (raw == null) return fallback;
    return clamp(raw, min, max);
  }

  static String _readString(
    SharedPreferences? prefs,
    String key,
    List<String> options,
    String fallback,
  ) {
    final raw = prefs?.getString(key);
    if (raw == null || !options.contains(raw)) return fallback;
    return raw;
  }

  static String clampPolicy(String value) =>
      offlinePolicies.contains(value) ? value : defaultOfflinePolicy;

  static String clampImageFormat(String value) =>
      imageFormats.contains(value) ? value : defaultImageFormat;

  static String clampThumbnailQuality(String value) =>
      thumbnailQualities.contains(value) ? value : defaultThumbnailQuality;

  static int clamp(int value, int min, int max) {
    if (max < min) return min;
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }

  static int frameBudgetMs(SharedPreferences? prefs) => _readChoice(
    prefs,
    frameBudgetKey,
    frameBudgetOptions,
    defaultFrameBudgetMs,
  );

  static int slowThresholdMs(SharedPreferences? prefs) => _readChoice(
    prefs,
    slowThresholdKey,
    slowThresholdOptions,
    defaultSlowThresholdMs,
  );

  static int warmupAhead(SharedPreferences? prefs) => _readClampedInt(
    prefs,
    warmupAheadKey,
    minWarmupAhead,
    maxWarmupAhead,
    defaultWarmupAhead,
  );

  static int warmupBehind(SharedPreferences? prefs) => _readClampedInt(
    prefs,
    warmupBehindKey,
    minWarmupBehind,
    maxWarmupBehind,
    defaultWarmupBehind,
  );

  static int pageCacheMb(SharedPreferences? prefs) => _readChoice(
    prefs,
    pageCacheMbKey,
    pageCacheMbOptions,
    defaultPageCacheMb,
  );

  static bool preloadWifiOnly(SharedPreferences? prefs) =>
      prefs?.getBool(preloadWifiOnlyKey) ?? defaultPreloadWifiOnly;

  static bool dataSaver(SharedPreferences? prefs) =>
      prefs?.getBool(dataSaverKey) ?? defaultDataSaver;

  static String offlinePolicy(SharedPreferences? prefs) => _readString(
    prefs,
    offlinePolicyKey,
    offlinePolicies,
    defaultOfflinePolicy,
  );

  static int retryAttempts(SharedPreferences? prefs) => _readClampedInt(
    prefs,
    retryAttemptsKey,
    minRetryAttempts,
    maxRetryAttempts,
    defaultRetryAttempts,
  );

  static int backoffBaseMs(SharedPreferences? prefs) => _readChoice(
    prefs,
    backoffBaseKey,
    backoffBaseOptions,
    defaultBackoffBaseMs,
  );

  static bool offlineRepair(SharedPreferences? prefs) =>
      prefs?.getBool(offlineRepairKey) ?? defaultOfflineRepair;

  static bool stripIdentifiers(SharedPreferences? prefs) =>
      prefs?.getBool(stripIdentifiersKey) ?? defaultStripIdentifiers;

  static bool redactTitles(SharedPreferences? prefs) =>
      prefs?.getBool(redactTitlesKey) ?? defaultRedactTitles;

  static bool keepBenchmarkLog(SharedPreferences? prefs) =>
      prefs?.getBool(keepLogKey) ?? defaultKeepLog;

  static int logRingSize(SharedPreferences? prefs) => _readChoice(
    prefs,
    logRingSizeKey,
    logRingSizeOptions,
    defaultLogRingSize,
  );

  static bool autoTrimCache(SharedPreferences? prefs) =>
      prefs?.getBool(autoTrimKey) ?? defaultAutoTrim;

  static bool lowMemoryGuard(SharedPreferences? prefs) =>
      prefs?.getBool(lowMemoryGuardKey) ?? defaultLowMemoryGuard;

  static bool prefetchOcr(SharedPreferences? prefs) =>
      prefs?.getBool(prefetchOcrKey) ?? defaultPrefetchOcr;

  static bool prefetchTranslation(SharedPreferences? prefs) =>
      prefs?.getBool(prefetchTranslationKey) ?? defaultPrefetchTranslation;

  static String imageFormat(SharedPreferences? prefs) => _readString(
    prefs,
    imageFormatKey,
    imageFormats,
    defaultImageFormat,
  );

  static String thumbnailQuality(SharedPreferences? prefs) => _readString(
    prefs,
    thumbnailQualityKey,
    thumbnailQualities,
    defaultThumbnailQuality,
  );

  static int parallelDownloads(SharedPreferences? prefs) => _readChoice(
    prefs,
    parallelDownloadsKey,
    parallelOptions,
    defaultParallelDownloads,
  );

  static int decodeWidth(SharedPreferences? prefs) => _readChoice(
    prefs,
    decodeWidthKey,
    decodeWidthOptions,
    defaultDecodeWidth,
  );

  static int offlineQueueLimit(SharedPreferences? prefs) => _readChoice(
    prefs,
    queueLimitKey,
    queueLimitOptions,
    defaultQueueLimit,
  );

  static bool showFrameOverlay(SharedPreferences? prefs) =>
      prefs?.getBool(frameOverlayKey) ?? defaultFrameOverlay;

  static bool logSlowFrames(SharedPreferences? prefs) =>
      prefs?.getBool(logSlowFramesKey) ?? defaultLogSlowFrames;

  static bool dropStaleRequests(SharedPreferences? prefs) =>
      prefs?.getBool(dropStaleRequestsKey) ?? defaultDropStaleRequests;

  static bool compressCache(SharedPreferences? prefs) =>
      prefs?.getBool(compressCacheKey) ?? defaultCompressCache;

  static bool clearCacheOnExit(SharedPreferences? prefs) =>
      prefs?.getBool(clearCacheOnExitKey) ?? defaultClearCacheOnExit;

  static bool retryOnOffline(SharedPreferences? prefs) =>
      prefs?.getBool(retryOnOfflineKey) ?? defaultRetryOnOffline;

  static bool telemetry(SharedPreferences? prefs) =>
      prefs?.getBool(telemetryKey) ?? defaultTelemetry;

  static bool verboseDiagnostics(SharedPreferences? prefs) =>
      prefs?.getBool(verboseDiagnosticsKey) ?? defaultVerboseDiagnostics;

  static bool stripQueryStrings(SharedPreferences? prefs) =>
      prefs?.getBool(stripQueryKey) ?? defaultStripQuery;

  static bool lazyThumbnails(SharedPreferences? prefs) =>
      prefs?.getBool(lazyThumbnailsKey) ?? defaultLazyThumbnails;

  static Future<void> setFrameBudgetMs(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !frameBudgetOptions.contains(value)) return;
    await prefs.setInt(frameBudgetKey, value);
  }

  static Future<void> setSlowThresholdMs(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !slowThresholdOptions.contains(value)) return;
    await prefs.setInt(slowThresholdKey, value);
  }

  static Future<void> setWarmupAhead(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null) return;
    await prefs.setInt(
      warmupAheadKey,
      clamp(value, minWarmupAhead, maxWarmupAhead),
    );
  }

  static Future<void> setWarmupBehind(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null) return;
    await prefs.setInt(
      warmupBehindKey,
      clamp(value, minWarmupBehind, maxWarmupBehind),
    );
  }

  static Future<void> setPageCacheMb(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !pageCacheMbOptions.contains(value)) return;
    await prefs.setInt(pageCacheMbKey, value);
  }

  static Future<void> setPreloadWifiOnly(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(preloadWifiOnlyKey, value);
  }

  static Future<void> setDataSaver(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(dataSaverKey, value);
  }

  static Future<void> setOfflinePolicy(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(offlinePolicyKey, clampPolicy(value));
  }

  static Future<void> setRetryAttempts(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null) return;
    await prefs.setInt(
      retryAttemptsKey,
      clamp(value, minRetryAttempts, maxRetryAttempts),
    );
  }

  static Future<void> setBackoffBaseMs(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !backoffBaseOptions.contains(value)) return;
    await prefs.setInt(backoffBaseKey, value);
  }

  static Future<void> setOfflineRepair(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(offlineRepairKey, value);
  }

  static Future<void> setStripIdentifiers(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(stripIdentifiersKey, value);
  }

  static Future<void> setRedactTitles(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(redactTitlesKey, value);
  }

  static Future<void> setKeepBenchmarkLog(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(keepLogKey, value);
  }

  static Future<void> setLogRingSize(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !logRingSizeOptions.contains(value)) return;
    await prefs.setInt(logRingSizeKey, value);
  }

  static Future<void> setAutoTrimCache(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(autoTrimKey, value);
  }

  static Future<void> setLowMemoryGuard(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(lowMemoryGuardKey, value);
  }

  static Future<void> setPrefetchOcr(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(prefetchOcrKey, value);
  }

  static Future<void> setPrefetchTranslation(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(prefetchTranslationKey, value);
  }

  static Future<void> setImageFormat(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(imageFormatKey, clampImageFormat(value));
  }

  static Future<void> setThumbnailQuality(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(thumbnailQualityKey, clampThumbnailQuality(value));
  }

  static Future<void> setParallelDownloads(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !parallelOptions.contains(value)) return;
    await prefs.setInt(parallelDownloadsKey, value);
  }

  static Future<void> setDecodeWidth(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !decodeWidthOptions.contains(value)) return;
    await prefs.setInt(decodeWidthKey, value);
  }

  static Future<void> setOfflineQueueLimit(
    SharedPreferences? prefs,
    int value,
  ) async {
    if (prefs == null || !queueLimitOptions.contains(value)) return;
    await prefs.setInt(queueLimitKey, value);
  }

  static Future<void> setShowFrameOverlay(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(frameOverlayKey, value);
  }

  static Future<void> setLogSlowFrames(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(logSlowFramesKey, value);
  }

  static Future<void> setDropStaleRequests(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(dropStaleRequestsKey, value);
  }

  static Future<void> setCompressCache(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(compressCacheKey, value);
  }

  static Future<void> setClearCacheOnExit(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(clearCacheOnExitKey, value);
  }

  static Future<void> setRetryOnOffline(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(retryOnOfflineKey, value);
  }

  static Future<void> setTelemetry(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(telemetryKey, value);
  }

  static Future<void> setVerboseDiagnostics(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(verboseDiagnosticsKey, value);
  }

  static Future<void> setStripQueryStrings(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(stripQueryKey, value);
  }

  static Future<void> setLazyThumbnails(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(lazyThumbnailsKey, value);
  }

  static Future<void> clear(SharedPreferences? prefs) async {
    if (prefs == null) return;
    for (final key in allKeys) {
      await prefs.remove(key);
    }
  }

  static Future<void> resetAll(SharedPreferences? prefs) => clear(prefs);

  /// Classifies an elapsed frame time against the current budget.
  static String budgetVerdict(
    int elapsedMs, {
    int budgetMs = defaultFrameBudgetMs,
    int slowThresholdMs = defaultSlowThresholdMs,
  }) {
    final safeBudget = clamp(budgetMs, 1, 1000);
    final safeThreshold = clamp(
      slowThresholdMs,
      safeBudget,
      safeBudget + 1000,
    );
    if (elapsedMs <= safeBudget) return verdictOk;
    if (elapsedMs <= safeThreshold) return verdictWarn;
    return verdictSlow;
  }

  /// Formats [bytes] as a compact `B` / `KB` / `MB` / `GB` label.
  static String formatBytes(int bytes) {
    final safe = bytes < 0 ? 0 : bytes;
    if (safe < 1024) return '$safe B';
    final double kb = safe / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final double mb = kb / 1024;
    if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
    final double gb = mb / 1024;
    return '${gb.toStringAsFixed(1)} GB';
  }

  /// Exponential backoff for a 1-based [attempt], capped at 30 seconds.
  static int backoffMs(int attempt, {int baseMs = defaultBackoffBaseMs}) {
    final safeBase = clamp(baseMs, 1, 30000);
    final safeAttempt = clamp(attempt, 1, 8);
    var delay = safeBase;
    for (var i = 1; i < safeAttempt; i++) {
      delay *= 2;
      if (delay >= 30000) return 30000;
    }
    return clamp(delay, 1, 30000);
  }

  static int cacheBudgetBytes(SharedPreferences? prefs) =>
      pageCacheMb(prefs) * 1024 * 1024;

  static String budgetLabel(AppLocalizations l10n, int value) =>
      switch (value) {
        33 => l10n.readerPerfLabBudget33,
        50 => l10n.readerPerfLabBudget50,
        _ => l10n.readerPerfLabBudget16,
      };

  static String policyLabel(AppLocalizations l10n, String value) =>
      switch (clampPolicy(value)) {
        policyQuality => l10n.readerPerfLabPolicyQuality,
        policyStream => l10n.readerPerfLabPolicyStream,
        _ => l10n.readerPerfLabPolicyLru,
      };

  static String imageFormatLabel(AppLocalizations l10n, String value) =>
      switch (clampImageFormat(value)) {
        formatWebp => l10n.readerPerfLabImageWebp,
        formatJpeg => l10n.readerPerfLabImageJpeg,
        _ => l10n.readerPerfLabImageAuto,
      };

  static String thumbnailLabel(AppLocalizations l10n, String value) =>
      switch (clampThumbnailQuality(value)) {
        thumbLow => l10n.readerPerfLabThumbLow,
        thumbHigh => l10n.readerPerfLabThumbHigh,
        _ => l10n.readerPerfLabThumbBalanced,
      };

  static String verdictLabel(AppLocalizations l10n, String verdict) =>
      switch (verdict) {
        verdictWarn => l10n.readerPerfLabVerdictWarn,
        verdictSlow => l10n.readerPerfLabVerdictSlow,
        _ => l10n.readerPerfLabVerdictOk,
      };

  static String exportSummary(SharedPreferences? prefs, AppLocalizations l10n) {
    String onOff(bool value) =>
        value ? l10n.readerPerfLabOn : l10n.readerPerfLabOff;
    String pages(int value) => value <= 0
        ? l10n.readerPerfLabOff
        : '$value ${l10n.readerPerfLabUnitPages}';
    final retry = retryAttempts(prefs);
    final base = backoffBaseMs(prefs);
    return [
      l10n.readerPerfLabTitle,
      '${l10n.readerPerfLabFrameBudget}: '
          '${frameBudgetMs(prefs)} ${l10n.readerPerfLabMs}',
      '${l10n.readerPerfLabSlowThreshold}: '
          '${slowThresholdMs(prefs)} ${l10n.readerPerfLabMs}',
      '${l10n.readerPerfLabWarmupAhead}: ${pages(warmupAhead(prefs))}',
      '${l10n.readerPerfLabWarmupBehind}: ${pages(warmupBehind(prefs))}',
      '${l10n.readerPerfLabPageCache}: '
          '${pageCacheMb(prefs)} ${l10n.readerPerfLabMb} '
          '(${formatBytes(cacheBudgetBytes(prefs))})',
      '${l10n.readerPerfLabWifiOnly}: ${onOff(preloadWifiOnly(prefs))}',
      '${l10n.readerPerfLabDataSaver}: ${onOff(dataSaver(prefs))}',
      '${l10n.readerPerfLabOfflinePolicy}: '
          '${policyLabel(l10n, offlinePolicy(prefs))}',
      '${l10n.readerPerfLabRetryAttempts}: '
          '$retry ${l10n.readerPerfLabUnitTries}',
      '${l10n.readerPerfLabBackoffBase}: '
          '$base ${l10n.readerPerfLabMs} '
          '(+${backoffMs(1, baseMs: base)} ${l10n.readerPerfLabMs})',
      '${l10n.readerPerfLabOfflineRepair}: ${onOff(offlineRepair(prefs))}',
      '${l10n.readerPerfLabStripIdentifiers}: '
          '${onOff(stripIdentifiers(prefs))}',
      '${l10n.readerPerfLabRedactTitles}: ${onOff(redactTitles(prefs))}',
      '${l10n.readerPerfLabKeepLog}: ${onOff(keepBenchmarkLog(prefs))}',
      '${l10n.readerPerfLabLogSize}: '
          '${logRingSize(prefs)} ${l10n.readerPerfLabUnitItems}',
      '${l10n.readerPerfLabAutoTrim}: ${onOff(autoTrimCache(prefs))}',
      '${l10n.readerPerfLabLowMemory}: ${onOff(lowMemoryGuard(prefs))}',
      '${l10n.readerPerfLabPrefetchOcr}: ${onOff(prefetchOcr(prefs))}',
      '${l10n.readerPerfLabPrefetchTranslation}: '
          '${onOff(prefetchTranslation(prefs))}',
      '${l10n.readerPerfLabImageFormat}: '
          '${imageFormatLabel(l10n, imageFormat(prefs))}',
      '${l10n.readerPerfLabThumbnailQuality}: '
          '${thumbnailLabel(l10n, thumbnailQuality(prefs))}',
      '${l10n.readerPerfLabParallel}: '
          '${parallelDownloads(prefs)} ${l10n.readerPerfLabUnitStreams}',
      '${l10n.readerPerfLabDecodeWidth}: '
          '${decodeWidth(prefs)} ${l10n.readerPerfLabPx}',
      '${l10n.readerPerfLabQueueLimit}: '
          '${offlineQueueLimit(prefs)} ${l10n.readerPerfLabUnitItems}',
      '${l10n.readerPerfLabFrameOverlay}: ${onOff(showFrameOverlay(prefs))}',
      '${l10n.readerPerfLabLogSlow}: ${onOff(logSlowFrames(prefs))}',
      '${l10n.readerPerfLabDropStale}: ${onOff(dropStaleRequests(prefs))}',
      '${l10n.readerPerfLabCompressCache}: ${onOff(compressCache(prefs))}',
      '${l10n.readerPerfLabClearOnExit}: ${onOff(clearCacheOnExit(prefs))}',
      '${l10n.readerPerfLabRetryOffline}: ${onOff(retryOnOffline(prefs))}',
      '${l10n.readerPerfLabTelemetry}: ${onOff(telemetry(prefs))}',
      '${l10n.readerPerfLabVerboseDiag}: '
          '${onOff(verboseDiagnostics(prefs))}',
      '${l10n.readerPerfLabStripQuery}: ${onOff(stripQueryStrings(prefs))}',
      '${l10n.readerPerfLabLazyThumbs}: ${onOff(lazyThumbnails(prefs))}',
    ].join('\n');
  }
}

/// Compact mock page bar showing the active frame budget and cache budget.
class ReaderPerfLabPreview extends StatelessWidget {
  const ReaderPerfLabPreview({
    super.key,
    required this.budgetMs,
    this.slowThresholdMs = ReaderPerfLabStore.defaultSlowThresholdMs,
    this.cacheMb = ReaderPerfLabStore.defaultPageCacheMb,
    this.warmupAhead = ReaderPerfLabStore.defaultWarmupAhead,
  });

  final int budgetMs;
  final int slowThresholdMs;
  final int cacheMb;
  final int warmupAhead;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final verdict = ReaderPerfLabStore.budgetVerdict(
      budgetMs,
      budgetMs: budgetMs,
      slowThresholdMs: slowThresholdMs,
    );
    final verdictColor = switch (verdict) {
      ReaderPerfLabStore.verdictSlow => theme.colorScheme.error,
      ReaderPerfLabStore.verdictWarn => theme.colorScheme.tertiary,
      _ => theme.colorScheme.primary,
    };
    final smallStyle = theme.textTheme.labelSmall?.copyWith(
      fontSize: 10,
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Container(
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
                  '${l10n.readerPerfLabFrameBudget}: '
                  '$budgetMs ${l10n.readerPerfLabMs}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: BestSpace.xs),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: verdictColor.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(BestRadius.pill),
                ),
                child: Text(
                  ReaderPerfLabStore.verdictLabel(l10n, verdict),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: verdictColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: BestSpace.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(BestRadius.sm),
            child: SizedBox(
              height: 40,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Expanded(
                      flex: i == 0 ? 3 : 2,
                      child: Container(
                        alignment: Alignment.center,
                        color: i == 0
                            ? theme.colorScheme.primary.withValues(alpha: 0.28)
                            : theme.colorScheme.surfaceContainerLowest,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            i == 0
                                ? l10n.readerPerfLabPreviewPage
                                : '${i + 1}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: smallStyle,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: BestSpace.xs),
          Wrap(
            spacing: BestSpace.sm,
            runSpacing: BestSpace.xxs,
            children: [
              Text(
                '${l10n.readerPerfLabPageCache}: '
                '$cacheMb ${l10n.readerPerfLabMb}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: smallStyle,
              ),
              Text(
                '${l10n.readerPerfLabWarmupAhead}: '
                '${warmupAhead <= 0 ? l10n.readerPerfLabOff : '$warmupAhead ${l10n.readerPerfLabUnitPages}'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: smallStyle,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Reader-screen performance lab sheet: frame budget, warmup, page cache,
/// offline repair, retry policy, privacy and image-loading controls.
class ReaderPerfLabSheet extends ConsumerStatefulWidget {
  const ReaderPerfLabSheet({super.key, required this.media, this.onChanged});

  final Media media;
  final VoidCallback? onChanged;

  @override
  ConsumerState<ReaderPerfLabSheet> createState() => _ReaderPerfLabSheetState();
}

class _ReaderPerfLabSheetState extends ConsumerState<ReaderPerfLabSheet> {
  SharedPreferences? _prefs;

  @override
  void initState() {
    super.initState();
    _prefs = ref.read(preferencesProvider);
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

  void _setInt(
    Future<void> Function(SharedPreferences? prefs, int value) setter,
    int value,
  ) {
    unawaited(setter(_prefs, value));
    _refresh();
  }

  void _setBool(
    Future<void> Function(SharedPreferences? prefs, bool value) setter,
    bool value,
  ) {
    unawaited(setter(_prefs, value));
    _refresh();
  }

  void _setString(
    Future<void> Function(SharedPreferences? prefs, String value) setter,
    String value,
  ) {
    unawaited(setter(_prefs, value));
    _refresh();
  }

  Future<void> _copySummary() async {
    final l10n = AppLocalizations.of(context);
    final text = ReaderPerfLabStore.exportSummary(_prefs, l10n);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _snack(l10n.readerPerfLabCopied);
  }

  Future<void> _resetAll() async {
    final l10n = AppLocalizations.of(context);
    await ReaderPerfLabStore.resetAll(_prefs);
    _refresh();
    if (!mounted) return;
    _snack(l10n.readerPerfLabResetDone);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = _prefs;
    final height = (MediaQuery.sizeOf(context).height * 0.86)
        .clamp(320.0, 780.0)
        .toDouble();

    final budgetMs = ReaderPerfLabStore.frameBudgetMs(prefs);
    final slowMs = ReaderPerfLabStore.slowThresholdMs(prefs);
    final ahead = ReaderPerfLabStore.warmupAhead(prefs);
    final behind = ReaderPerfLabStore.warmupBehind(prefs);
    final cacheMb = ReaderPerfLabStore.pageCacheMb(prefs);
    final wifiOnly = ReaderPerfLabStore.preloadWifiOnly(prefs);
    final saver = ReaderPerfLabStore.dataSaver(prefs);
    final policy = ReaderPerfLabStore.offlinePolicy(prefs);
    final retries = ReaderPerfLabStore.retryAttempts(prefs);
    final backoff = ReaderPerfLabStore.backoffBaseMs(prefs);
    final repair = ReaderPerfLabStore.offlineRepair(prefs);
    final stripIds = ReaderPerfLabStore.stripIdentifiers(prefs);
    final redact = ReaderPerfLabStore.redactTitles(prefs);
    final keepLog = ReaderPerfLabStore.keepBenchmarkLog(prefs);
    final logSize = ReaderPerfLabStore.logRingSize(prefs);
    final autoTrim = ReaderPerfLabStore.autoTrimCache(prefs);
    final lowMem = ReaderPerfLabStore.lowMemoryGuard(prefs);
    final ocr = ReaderPerfLabStore.prefetchOcr(prefs);
    final translate = ReaderPerfLabStore.prefetchTranslation(prefs);
    final format = ReaderPerfLabStore.imageFormat(prefs);
    final thumb = ReaderPerfLabStore.thumbnailQuality(prefs);
    final parallel = ReaderPerfLabStore.parallelDownloads(prefs);
    final decodeWidth = ReaderPerfLabStore.decodeWidth(prefs);
    final queueLimit = ReaderPerfLabStore.offlineQueueLimit(prefs);
    final overlay = ReaderPerfLabStore.showFrameOverlay(prefs);
    final logSlow = ReaderPerfLabStore.logSlowFrames(prefs);
    final dropStale = ReaderPerfLabStore.dropStaleRequests(prefs);
    final compress = ReaderPerfLabStore.compressCache(prefs);
    final clearOnExit = ReaderPerfLabStore.clearCacheOnExit(prefs);
    final retryOffline = ReaderPerfLabStore.retryOnOffline(prefs);
    final shareDiag = ReaderPerfLabStore.telemetry(prefs);
    final verbose = ReaderPerfLabStore.verboseDiagnostics(prefs);
    final stripQuery = ReaderPerfLabStore.stripQueryStrings(prefs);
    final lazyThumbs = ReaderPerfLabStore.lazyThumbnails(prefs);

    String pagesLabel(int value) => value <= 0
        ? l10n.readerPerfLabOff
        : '$value ${l10n.readerPerfLabUnitPages}';

    return SafeArea(
      key: const ValueKey('reader-perf-sheet'),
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
                          l10n.readerPerfLabTitle,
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
                    key: const ValueKey('reader-perf-close'),
                    tooltip: l10n.readerPerfLabClose,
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
                        l10n.readerPerfLabSubtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    _section(theme, l10n.readerPerfLabSectionPreview),
                    ReaderPerfLabPreview(
                      key: const ValueKey('reader-perf-preview'),
                      budgetMs: budgetMs,
                      slowThresholdMs: slowMs,
                      cacheMb: cacheMb,
                      warmupAhead: ahead,
                    ),
                    _section(theme, l10n.readerPerfLabFrameBudget),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderPerfLabStore.frameBudgetOptions)
                          _choice(
                            key: ValueKey('reader-perf-budget-$option'),
                            label: ReaderPerfLabStore.budgetLabel(
                              l10n,
                              option,
                            ),
                            selected: budgetMs == option,
                            onSelected: () => _setInt(
                              ReaderPerfLabStore.setFrameBudgetMs,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerPerfLabSlowThreshold),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderPerfLabStore.slowThresholdOptions)
                          _choice(
                            key: ValueKey('reader-perf-slow-$option'),
                            label:
                                '$option ${l10n.readerPerfLabMs}',
                            selected: slowMs == option,
                            onSelected: () => _setInt(
                              ReaderPerfLabStore.setSlowThresholdMs,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _section(theme, l10n.readerPerfLabSectionPrefetch),
                    _subLabel(theme, l10n.readerPerfLabWarmupAhead),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (var option =
                            ReaderPerfLabStore.minWarmupAhead;
                            option <= ReaderPerfLabStore.maxWarmupAhead;
                            option++)
                          _choice(
                            key: ValueKey('reader-perf-ahead-$option'),
                            label: pagesLabel(option),
                            selected: ahead == option,
                            onSelected: () => _setInt(
                              ReaderPerfLabStore.setWarmupAhead,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerPerfLabWarmupBehind),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (var option =
                            ReaderPerfLabStore.minWarmupBehind;
                            option <= ReaderPerfLabStore.maxWarmupBehind;
                            option++)
                          _choice(
                            key: ValueKey('reader-perf-behind-$option'),
                            label: pagesLabel(option),
                            selected: behind == option,
                            onSelected: () => _setInt(
                              ReaderPerfLabStore.setWarmupBehind,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-wifi'),
                      title: l10n.readerPerfLabWifiOnly,
                      value: wifiOnly,
                      onChanged: (value) =>
                          _setBool(ReaderPerfLabStore.setPreloadWifiOnly, value),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-saver'),
                      title: l10n.readerPerfLabDataSaver,
                      value: saver,
                      onChanged: (value) =>
                          _setBool(ReaderPerfLabStore.setDataSaver, value),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-ocr'),
                      title: l10n.readerPerfLabPrefetchOcr,
                      value: ocr,
                      onChanged: (value) =>
                          _setBool(ReaderPerfLabStore.setPrefetchOcr, value),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-translate'),
                      title: l10n.readerPerfLabPrefetchTranslation,
                      value: translate,
                      onChanged: (value) => _setBool(
                        ReaderPerfLabStore.setPrefetchTranslation,
                        value,
                      ),
                    ),
                    _section(theme, l10n.readerPerfLabSectionCache),
                    _subLabel(theme, l10n.readerPerfLabPageCache),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderPerfLabStore.pageCacheMbOptions)
                          _choice(
                            key: ValueKey('reader-perf-cache-$option'),
                            label: '$option ${l10n.readerPerfLabMb}',
                            selected: cacheMb == option,
                            onSelected: () => _setInt(
                              ReaderPerfLabStore.setPageCacheMb,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerPerfLabOfflinePolicy),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderPerfLabStore.offlinePolicies)
                          _choice(
                            key: ValueKey('reader-perf-policy-$option'),
                            label: ReaderPerfLabStore.policyLabel(
                              l10n,
                              option,
                            ),
                            selected: policy == option,
                            onSelected: () => _setString(
                              ReaderPerfLabStore.setOfflinePolicy,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-trim'),
                      title: l10n.readerPerfLabAutoTrim,
                      value: autoTrim,
                      onChanged: (value) =>
                          _setBool(ReaderPerfLabStore.setAutoTrimCache, value),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-low-mem'),
                      title: l10n.readerPerfLabLowMemory,
                      value: lowMem,
                      onChanged: (value) => _setBool(
                        ReaderPerfLabStore.setLowMemoryGuard,
                        value,
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-compress'),
                      title: l10n.readerPerfLabCompressCache,
                      value: compress,
                      onChanged: (value) =>
                          _setBool(ReaderPerfLabStore.setCompressCache, value),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-clear-exit'),
                      title: l10n.readerPerfLabClearOnExit,
                      value: clearOnExit,
                      onChanged: (value) => _setBool(
                        ReaderPerfLabStore.setClearCacheOnExit,
                        value,
                      ),
                    ),
                    _section(theme, l10n.readerPerfLabSectionOffline),
                    _subLabel(theme, l10n.readerPerfLabRetryAttempts),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (var option =
                            ReaderPerfLabStore.minRetryAttempts;
                            option <= ReaderPerfLabStore.maxRetryAttempts;
                            option++)
                          _choice(
                            key: ValueKey('reader-perf-retry-$option'),
                            label: '$option ${l10n.readerPerfLabUnitTries}',
                            selected: retries == option,
                            onSelected: () => _setInt(
                              ReaderPerfLabStore.setRetryAttempts,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerPerfLabBackoffBase),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderPerfLabStore.backoffBaseOptions)
                          _choice(
                            key: ValueKey('reader-perf-backoff-$option'),
                            label: '$option ${l10n.readerPerfLabMs}',
                            selected: backoff == option,
                            onSelected: () => _setInt(
                              ReaderPerfLabStore.setBackoffBaseMs,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerPerfLabQueueLimit),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderPerfLabStore.queueLimitOptions)
                          _choice(
                            key: ValueKey('reader-perf-queue-$option'),
                            label: '$option ${l10n.readerPerfLabUnitItems}',
                            selected: queueLimit == option,
                            onSelected: () => _setInt(
                              ReaderPerfLabStore.setOfflineQueueLimit,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerPerfLabParallel),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderPerfLabStore.parallelOptions)
                          _choice(
                            key: ValueKey('reader-perf-parallel-$option'),
                            label:
                                '$option ${l10n.readerPerfLabUnitStreams}',
                            selected: parallel == option,
                            onSelected: () => _setInt(
                              ReaderPerfLabStore.setParallelDownloads,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-repair'),
                      title: l10n.readerPerfLabOfflineRepair,
                      value: repair,
                      onChanged: (value) =>
                          _setBool(ReaderPerfLabStore.setOfflineRepair, value),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-retry-offline'),
                      title: l10n.readerPerfLabRetryOffline,
                      value: retryOffline,
                      onChanged: (value) =>
                          _setBool(ReaderPerfLabStore.setRetryOnOffline, value),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-drop-stale'),
                      title: l10n.readerPerfLabDropStale,
                      value: dropStale,
                      onChanged: (value) => _setBool(
                        ReaderPerfLabStore.setDropStaleRequests,
                        value,
                      ),
                    ),
                    _section(theme, l10n.readerPerfLabSectionPrivacy),
                    _switchTile(
                      key: const ValueKey('reader-perf-strip-ids'),
                      title: l10n.readerPerfLabStripIdentifiers,
                      value: stripIds,
                      onChanged: (value) => _setBool(
                        ReaderPerfLabStore.setStripIdentifiers,
                        value,
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-strip-query'),
                      title: l10n.readerPerfLabStripQuery,
                      value: stripQuery,
                      onChanged: (value) => _setBool(
                        ReaderPerfLabStore.setStripQueryStrings,
                        value,
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-redact'),
                      title: l10n.readerPerfLabRedactTitles,
                      value: redact,
                      onChanged: (value) => _setBool(
                        ReaderPerfLabStore.setRedactTitles,
                        value,
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-telemetry'),
                      title: l10n.readerPerfLabTelemetry,
                      value: shareDiag,
                      onChanged: (value) =>
                          _setBool(ReaderPerfLabStore.setTelemetry, value),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-keep-log'),
                      title: l10n.readerPerfLabKeepLog,
                      value: keepLog,
                      onChanged: (value) => _setBool(
                        ReaderPerfLabStore.setKeepBenchmarkLog,
                        value,
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-log-slow'),
                      title: l10n.readerPerfLabLogSlow,
                      value: logSlow,
                      onChanged: (value) => _setBool(
                        ReaderPerfLabStore.setLogSlowFrames,
                        value,
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-verbose'),
                      title: l10n.readerPerfLabVerboseDiag,
                      value: verbose,
                      onChanged: (value) => _setBool(
                        ReaderPerfLabStore.setVerboseDiagnostics,
                        value,
                      ),
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-overlay'),
                      title: l10n.readerPerfLabFrameOverlay,
                      value: overlay,
                      onChanged: (value) => _setBool(
                        ReaderPerfLabStore.setShowFrameOverlay,
                        value,
                      ),
                    ),
                    _subLabel(theme, l10n.readerPerfLabLogSize),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderPerfLabStore.logRingSizeOptions)
                          _choice(
                            key: ValueKey('reader-perf-log-$option'),
                            label: '$option ${l10n.readerPerfLabUnitItems}',
                            selected: logSize == option,
                            onSelected: () => _setInt(
                              ReaderPerfLabStore.setLogRingSize,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _section(theme, l10n.readerPerfLabSectionMedia),
                    _subLabel(theme, l10n.readerPerfLabImageFormat),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderPerfLabStore.imageFormats)
                          _choice(
                            key: ValueKey('reader-perf-format-$option'),
                            label: ReaderPerfLabStore.imageFormatLabel(
                              l10n,
                              option,
                            ),
                            selected: format == option,
                            onSelected: () => _setString(
                              ReaderPerfLabStore.setImageFormat,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerPerfLabThumbnailQuality),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderPerfLabStore.thumbnailQualities)
                          _choice(
                            key: ValueKey('reader-perf-thumb-$option'),
                            label: ReaderPerfLabStore.thumbnailLabel(
                              l10n,
                              option,
                            ),
                            selected: thumb == option,
                            onSelected: () => _setString(
                              ReaderPerfLabStore.setThumbnailQuality,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _subLabel(theme, l10n.readerPerfLabDecodeWidth),
                    Wrap(
                      spacing: BestSpace.xs,
                      runSpacing: BestSpace.xs,
                      children: [
                        for (final option
                            in ReaderPerfLabStore.decodeWidthOptions)
                          _choice(
                            key: ValueKey('reader-perf-decode-$option'),
                            label: '$option ${l10n.readerPerfLabPx}',
                            selected: decodeWidth == option,
                            onSelected: () => _setInt(
                              ReaderPerfLabStore.setDecodeWidth,
                              option,
                            ),
                          ),
                      ],
                    ),
                    _switchTile(
                      key: const ValueKey('reader-perf-lazy-thumb'),
                      title: l10n.readerPerfLabLazyThumbs,
                      value: lazyThumbs,
                      onChanged: (value) => _setBool(
                        ReaderPerfLabStore.setLazyThumbnails,
                        value,
                      ),
                    ),
                    _section(theme, l10n.readerPerfLabSectionActions),
                    Wrap(
                      spacing: BestSpace.sm,
                      runSpacing: BestSpace.xs,
                      children: [
                        _actionButton(
                          key: const ValueKey('reader-perf-copy'),
                          icon: Icons.copy_rounded,
                          label: l10n.readerPerfLabCopy,
                          onPressed: () => unawaited(_copySummary()),
                        ),
                        _actionButton(
                          key: const ValueKey('reader-perf-reset'),
                          icon: Icons.restart_alt_rounded,
                          label: l10n.readerPerfLabReset,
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
}
