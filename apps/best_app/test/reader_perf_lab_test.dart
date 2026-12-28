import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_perf_lab.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SharedPreferences> _mockPrefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

Media _media() => Media(
  ref: const SourceRef('test', 'reader-perf-fixture'),
  title: 'Perf manga',
  kind: MediaKind.manga,
  inLibrary: true,
);

void main() {
  group('ReaderPerfLabStore pure helpers', () {
    test('clamp bounds values and handles inverted range', () {
      expect(ReaderPerfLabStore.clamp(5, 0, 3), 3);
      expect(ReaderPerfLabStore.clamp(-2, 0, 3), 0);
      expect(ReaderPerfLabStore.clamp(2, 0, 3), 2);
      expect(ReaderPerfLabStore.clamp(2, 5, 1), 5);
    });

    test('budgetVerdict classifies against budget and threshold', () {
      expect(ReaderPerfLabStore.budgetVerdict(0), 'ok');
      expect(ReaderPerfLabStore.budgetVerdict(16), 'ok');
      expect(ReaderPerfLabStore.budgetVerdict(17), 'warn');
      expect(ReaderPerfLabStore.budgetVerdict(80), 'warn');
      expect(ReaderPerfLabStore.budgetVerdict(81), 'slow');
      expect(
        ReaderPerfLabStore.budgetVerdict(
          33,
          budgetMs: 33,
          slowThresholdMs: 120,
        ),
        'ok',
      );
      expect(
        ReaderPerfLabStore.budgetVerdict(
          34,
          budgetMs: 33,
          slowThresholdMs: 120,
        ),
        'warn',
      );
      expect(
        ReaderPerfLabStore.budgetVerdict(
          121,
          budgetMs: 33,
          slowThresholdMs: 120,
        ),
        'slow',
      );
    });

    test('formatBytes handles negative, bytes, KB, MB and GB', () {
      expect(ReaderPerfLabStore.formatBytes(-10), '0 B');
      expect(ReaderPerfLabStore.formatBytes(0), '0 B');
      expect(ReaderPerfLabStore.formatBytes(512), '512 B');
      expect(ReaderPerfLabStore.formatBytes(1024), '1.0 KB');
      expect(ReaderPerfLabStore.formatBytes(1536), '1.5 KB');
      expect(ReaderPerfLabStore.formatBytes(64 * 1024 * 1024), '64.0 MB');
      expect(ReaderPerfLabStore.formatBytes(2 * 1024 * 1024 * 1024), '2.0 GB');
    });

    test('backoffMs grows exponentially and caps out', () {
      expect(ReaderPerfLabStore.backoffMs(0), 500);
      expect(ReaderPerfLabStore.backoffMs(1), 500);
      expect(ReaderPerfLabStore.backoffMs(2), 1000);
      expect(ReaderPerfLabStore.backoffMs(3), 2000);
      expect(ReaderPerfLabStore.backoffMs(4), 4000);
      expect(
        ReaderPerfLabStore.backoffMs(3, baseMs: 250),
        1000,
      );
      expect(ReaderPerfLabStore.backoffMs(20), 30000);
      expect(ReaderPerfLabStore.backoffMs(2, baseMs: 25000), 30000);
    });
  });

  group('ReaderPerfLabStore persistence', () {
    test('defaults, setters, validation, clear and reset', () async {
      final store = await _mockPrefs(<String, Object>{});
      expect(ReaderPerfLabStore.frameBudgetMs(store), 16);
      expect(ReaderPerfLabStore.slowThresholdMs(store), 80);
      expect(ReaderPerfLabStore.warmupAhead(store), 1);
      expect(ReaderPerfLabStore.warmupBehind(store), 1);
      expect(ReaderPerfLabStore.pageCacheMb(store), 64);
      expect(ReaderPerfLabStore.preloadWifiOnly(store), isTrue);
      expect(ReaderPerfLabStore.dataSaver(store), isFalse);
      expect(ReaderPerfLabStore.offlinePolicy(store), 'lru');
      expect(ReaderPerfLabStore.retryAttempts(store), 2);
      expect(ReaderPerfLabStore.backoffBaseMs(store), 500);
      expect(ReaderPerfLabStore.offlineRepair(store), isTrue);
      expect(ReaderPerfLabStore.stripIdentifiers(store), isFalse);
      expect(ReaderPerfLabStore.redactTitles(store), isTrue);
      expect(ReaderPerfLabStore.keepBenchmarkLog(store), isFalse);
      expect(ReaderPerfLabStore.logRingSize(store), 25);
      expect(ReaderPerfLabStore.autoTrimCache(store), isTrue);
      expect(ReaderPerfLabStore.lowMemoryGuard(store), isTrue);
      expect(ReaderPerfLabStore.prefetchOcr(store), isFalse);
      expect(ReaderPerfLabStore.prefetchTranslation(store), isFalse);
      expect(ReaderPerfLabStore.imageFormat(store), 'auto');
      expect(ReaderPerfLabStore.thumbnailQuality(store), 'balanced');
      expect(ReaderPerfLabStore.parallelDownloads(store), 2);
      expect(ReaderPerfLabStore.decodeWidth(store), 1440);
      expect(ReaderPerfLabStore.offlineQueueLimit(store), 25);
      expect(ReaderPerfLabStore.showFrameOverlay(store), isFalse);
      expect(ReaderPerfLabStore.logSlowFrames(store), isTrue);
      expect(ReaderPerfLabStore.dropStaleRequests(store), isTrue);
      expect(ReaderPerfLabStore.compressCache(store), isFalse);
      expect(ReaderPerfLabStore.clearCacheOnExit(store), isFalse);
      expect(ReaderPerfLabStore.retryOnOffline(store), isTrue);
      expect(ReaderPerfLabStore.telemetry(store), isFalse);
      expect(ReaderPerfLabStore.verboseDiagnostics(store), isFalse);
      expect(ReaderPerfLabStore.stripQueryStrings(store), isTrue);
      expect(ReaderPerfLabStore.lazyThumbnails(store), isTrue);
      expect(
        ReaderPerfLabStore.cacheBudgetBytes(store),
        64 * 1024 * 1024,
      );

      await ReaderPerfLabStore.setFrameBudgetMs(store, 33);
      await ReaderPerfLabStore.setFrameBudgetMs(store, 17);
      await ReaderPerfLabStore.setSlowThresholdMs(store, 120);
      await ReaderPerfLabStore.setWarmupAhead(store, 9);
      await ReaderPerfLabStore.setWarmupBehind(store, -4);
      await ReaderPerfLabStore.setPageCacheMb(store, 256);
      await ReaderPerfLabStore.setPageCacheMb(store, 99);
      await ReaderPerfLabStore.setPreloadWifiOnly(store, false);
      await ReaderPerfLabStore.setDataSaver(store, true);
      await ReaderPerfLabStore.setOfflinePolicy(store, 'bogus');
      await ReaderPerfLabStore.setRetryAttempts(store, 9);
      await ReaderPerfLabStore.setBackoffBaseMs(store, 1000);
      await ReaderPerfLabStore.setBackoffBaseMs(store, 123);
      await ReaderPerfLabStore.setOfflineRepair(store, false);
      await ReaderPerfLabStore.setStripIdentifiers(store, true);
      await ReaderPerfLabStore.setRedactTitles(store, false);
      await ReaderPerfLabStore.setKeepBenchmarkLog(store, true);
      await ReaderPerfLabStore.setLogRingSize(store, 50);
      await ReaderPerfLabStore.setAutoTrimCache(store, false);
      await ReaderPerfLabStore.setLowMemoryGuard(store, false);
      await ReaderPerfLabStore.setPrefetchOcr(store, true);
      await ReaderPerfLabStore.setPrefetchTranslation(store, true);
      await ReaderPerfLabStore.setImageFormat(store, 'bogus');
      await ReaderPerfLabStore.setThumbnailQuality(store, 'ultra');
      await ReaderPerfLabStore.setParallelDownloads(store, 4);
      await ReaderPerfLabStore.setDecodeWidth(store, 2160);
      await ReaderPerfLabStore.setOfflineQueueLimit(store, 10);
      await ReaderPerfLabStore.setShowFrameOverlay(store, true);
      await ReaderPerfLabStore.setLogSlowFrames(store, false);
      await ReaderPerfLabStore.setDropStaleRequests(store, false);
      await ReaderPerfLabStore.setCompressCache(store, true);
      await ReaderPerfLabStore.setClearCacheOnExit(store, true);
      await ReaderPerfLabStore.setRetryOnOffline(store, false);
      await ReaderPerfLabStore.setTelemetry(store, true);
      await ReaderPerfLabStore.setVerboseDiagnostics(store, true);
      await ReaderPerfLabStore.setStripQueryStrings(store, false);
      await ReaderPerfLabStore.setLazyThumbnails(store, false);

      expect(ReaderPerfLabStore.frameBudgetMs(store), 33);
      expect(ReaderPerfLabStore.slowThresholdMs(store), 120);
      expect(ReaderPerfLabStore.warmupAhead(store), 3);
      expect(ReaderPerfLabStore.warmupBehind(store), 0);
      expect(ReaderPerfLabStore.pageCacheMb(store), 256);
      expect(ReaderPerfLabStore.preloadWifiOnly(store), isFalse);
      expect(ReaderPerfLabStore.dataSaver(store), isTrue);
      expect(ReaderPerfLabStore.offlinePolicy(store), 'lru');
      expect(ReaderPerfLabStore.retryAttempts(store), 4);
      expect(ReaderPerfLabStore.backoffBaseMs(store), 1000);
      expect(ReaderPerfLabStore.offlineRepair(store), isFalse);
      expect(ReaderPerfLabStore.stripIdentifiers(store), isTrue);
      expect(ReaderPerfLabStore.redactTitles(store), isFalse);
      expect(ReaderPerfLabStore.keepBenchmarkLog(store), isTrue);
      expect(ReaderPerfLabStore.logRingSize(store), 50);
      expect(ReaderPerfLabStore.autoTrimCache(store), isFalse);
      expect(ReaderPerfLabStore.lowMemoryGuard(store), isFalse);
      expect(ReaderPerfLabStore.prefetchOcr(store), isTrue);
      expect(ReaderPerfLabStore.prefetchTranslation(store), isTrue);
      expect(ReaderPerfLabStore.imageFormat(store), 'auto');
      expect(ReaderPerfLabStore.thumbnailQuality(store), 'balanced');
      expect(ReaderPerfLabStore.parallelDownloads(store), 4);
      expect(ReaderPerfLabStore.decodeWidth(store), 2160);
      expect(ReaderPerfLabStore.offlineQueueLimit(store), 10);
      expect(ReaderPerfLabStore.showFrameOverlay(store), isTrue);
      expect(ReaderPerfLabStore.logSlowFrames(store), isFalse);
      expect(ReaderPerfLabStore.dropStaleRequests(store), isFalse);
      expect(ReaderPerfLabStore.compressCache(store), isTrue);
      expect(ReaderPerfLabStore.clearCacheOnExit(store), isTrue);
      expect(ReaderPerfLabStore.retryOnOffline(store), isFalse);
      expect(ReaderPerfLabStore.telemetry(store), isTrue);
      expect(ReaderPerfLabStore.verboseDiagnostics(store), isTrue);
      expect(ReaderPerfLabStore.stripQueryStrings(store), isFalse);
      expect(ReaderPerfLabStore.lazyThumbnails(store), isFalse);
      expect(
        ReaderPerfLabStore.cacheBudgetBytes(store),
        256 * 1024 * 1024,
      );

      await ReaderPerfLabStore.setOfflinePolicy(store, 'quality');
      await ReaderPerfLabStore.setImageFormat(store, 'webp');
      await ReaderPerfLabStore.setThumbnailQuality(store, 'high');
      expect(ReaderPerfLabStore.offlinePolicy(store), 'quality');
      expect(ReaderPerfLabStore.imageFormat(store), 'webp');
      expect(ReaderPerfLabStore.thumbnailQuality(store), 'high');
      expect(store.getString(ReaderPerfLabStore.offlinePolicyKey), 'quality');

      await ReaderPerfLabStore.clear(store);
      expect(ReaderPerfLabStore.frameBudgetMs(store), 16);
      expect(ReaderPerfLabStore.offlinePolicy(store), 'lru');
      expect(ReaderPerfLabStore.imageFormat(store), 'auto');
      expect(store.getString(ReaderPerfLabStore.offlinePolicyKey), isNull);
      expect(store.getInt(ReaderPerfLabStore.frameBudgetKey), isNull);
    });

    test('resetAll clears only own keys and keeps foreign keys', () async {
      final store = await _mockPrefs(<String, Object>{
        'unrelated_key': 'keep-me',
        'reader_timer_lab_goal_v1': 45,
      });
      await ReaderPerfLabStore.setFrameBudgetMs(store, 50);
      await ReaderPerfLabStore.setPageCacheMb(store, 128);
      await ReaderPerfLabStore.setTelemetry(store, true);
      expect(store.getInt(ReaderPerfLabStore.frameBudgetKey), 50);
      expect(store.getInt(ReaderPerfLabStore.pageCacheMbKey), 128);
      expect(store.getBool(ReaderPerfLabStore.telemetryKey), isTrue);
      await ReaderPerfLabStore.resetAll(store);
      for (final key in ReaderPerfLabStore.allKeys) {
        expect(store.get(key), isNull, reason: key);
      }
      expect(store.getString('unrelated_key'), 'keep-me');
      expect(store.getInt('reader_timer_lab_goal_v1'), 45);
      expect(ReaderPerfLabStore.frameBudgetMs(store), 16);
      expect(ReaderPerfLabStore.pageCacheMb(store), 64);
      expect(ReaderPerfLabStore.telemetry(store), isFalse);
      expect(ReaderPerfLabStore.allKeys.every((k) => k.startsWith('reader_perf_lab_')), isTrue);
    });
  });

  testWidgets('sheet renders at 320x640 and persists chips, toggles, copy and reset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = await _mockPrefs(<String, Object>{
      'foreign_key': 'keep',
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    var changed = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: bestTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReaderPerfLabSheet(
              media: _media(),
              onChanged: () => changed++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-perf-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-perf-preview')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-perf-close')), findsOneWidget);
    expect(tester.takeException(), isNull);

    Future<void> tapKey(String key) async {
      final finder = find.byKey(ValueKey(key));
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tapKey('reader-perf-budget-33');
    expect(store.getInt(ReaderPerfLabStore.frameBudgetKey), 33);
    await tapKey('reader-perf-slow-120');
    expect(store.getInt(ReaderPerfLabStore.slowThresholdKey), 120);
    await tapKey('reader-perf-ahead-3');
    expect(store.getInt(ReaderPerfLabStore.warmupAheadKey), 3);
    await tapKey('reader-perf-behind-0');
    expect(store.getInt(ReaderPerfLabStore.warmupBehindKey), 0);
    await tapKey('reader-perf-cache-128');
    expect(store.getInt(ReaderPerfLabStore.pageCacheMbKey), 128);
    await tapKey('reader-perf-policy-quality');
    expect(store.getString(ReaderPerfLabStore.offlinePolicyKey), 'quality');
    await tapKey('reader-perf-retry-4');
    expect(store.getInt(ReaderPerfLabStore.retryAttemptsKey), 4);
    await tapKey('reader-perf-backoff-1000');
    expect(store.getInt(ReaderPerfLabStore.backoffBaseKey), 1000);
    await tapKey('reader-perf-log-50');
    expect(store.getInt(ReaderPerfLabStore.logRingSizeKey), 50);
    await tapKey('reader-perf-format-webp');
    expect(store.getString(ReaderPerfLabStore.imageFormatKey), 'webp');
    await tapKey('reader-perf-thumb-high');
    expect(
      store.getString(ReaderPerfLabStore.thumbnailQualityKey),
      'high',
    );
    await tapKey('reader-perf-parallel-4');
    expect(store.getInt(ReaderPerfLabStore.parallelDownloadsKey), 4);
    await tapKey('reader-perf-decode-2160');
    expect(store.getInt(ReaderPerfLabStore.decodeWidthKey), 2160);
    await tapKey('reader-perf-queue-10');
    expect(store.getInt(ReaderPerfLabStore.queueLimitKey), 10);

    await tapKey('reader-perf-wifi');
    expect(store.getBool(ReaderPerfLabStore.preloadWifiOnlyKey), isFalse);
    await tapKey('reader-perf-saver');
    expect(store.getBool(ReaderPerfLabStore.dataSaverKey), isTrue);
    await tapKey('reader-perf-ocr');
    expect(store.getBool(ReaderPerfLabStore.prefetchOcrKey), isTrue);
    await tapKey('reader-perf-translate');
    expect(store.getBool(ReaderPerfLabStore.prefetchTranslationKey), isTrue);
    await tapKey('reader-perf-repair');
    expect(store.getBool(ReaderPerfLabStore.offlineRepairKey), isFalse);
    await tapKey('reader-perf-retry-offline');
    expect(store.getBool(ReaderPerfLabStore.retryOnOfflineKey), isFalse);
    await tapKey('reader-perf-drop-stale');
    expect(store.getBool(ReaderPerfLabStore.dropStaleRequestsKey), isFalse);
    await tapKey('reader-perf-strip-ids');
    expect(store.getBool(ReaderPerfLabStore.stripIdentifiersKey), isTrue);
    await tapKey('reader-perf-strip-query');
    expect(store.getBool(ReaderPerfLabStore.stripQueryKey), isFalse);
    await tapKey('reader-perf-redact');
    expect(store.getBool(ReaderPerfLabStore.redactTitlesKey), isFalse);
    await tapKey('reader-perf-telemetry');
    expect(store.getBool(ReaderPerfLabStore.telemetryKey), isTrue);
    await tapKey('reader-perf-keep-log');
    expect(store.getBool(ReaderPerfLabStore.keepLogKey), isTrue);
    await tapKey('reader-perf-log-slow');
    expect(store.getBool(ReaderPerfLabStore.logSlowFramesKey), isFalse);
    await tapKey('reader-perf-verbose');
    expect(store.getBool(ReaderPerfLabStore.verboseDiagnosticsKey), isTrue);
    await tapKey('reader-perf-overlay');
    expect(store.getBool(ReaderPerfLabStore.frameOverlayKey), isTrue);
    await tapKey('reader-perf-trim');
    expect(store.getBool(ReaderPerfLabStore.autoTrimKey), isFalse);
    await tapKey('reader-perf-low-mem');
    expect(store.getBool(ReaderPerfLabStore.lowMemoryGuardKey), isFalse);
    await tapKey('reader-perf-compress');
    expect(store.getBool(ReaderPerfLabStore.compressCacheKey), isTrue);
    await tapKey('reader-perf-clear-exit');
    expect(store.getBool(ReaderPerfLabStore.clearCacheOnExitKey), isTrue);
    await tapKey('reader-perf-lazy-thumb');
    expect(store.getBool(ReaderPerfLabStore.lazyThumbnailsKey), isFalse);
    expect(changed, greaterThan(0));

    final copy = find.byKey(const ValueKey('reader-perf-copy'));
    await tester.ensureVisible(copy);
    await tester.pumpAndSettle();
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(copied, isNotNull);
    expect(copied, contains('Performance lab'));
    expect(copied, contains('Frame budget: 33 ms'));
    expect(copied, contains('Slow frame threshold: 120 ms'));
    expect(copied, contains('Warmup pages ahead: 3 pages'));
    expect(copied, contains('Page cache budget: 128 MB'));
    expect(copied, contains('Offline cache policy: Quality first'));
    expect(copied, contains('Retry attempts: 4 tries'));
    expect(copied, contains('Backoff base delay: 1000 ms'));
    expect(copied, contains('Image format: WebP'));
    expect(copied, contains('Thumbnail quality: High'));
    expect(copied, contains('Preload on Wi-Fi only: Off'));
    expect(copied, contains('Share anonymous diagnostics: On'));
    expect(find.text('Performance summary copied'), findsOneWidget);

    final reset = find.byKey(const ValueKey('reader-perf-reset'));
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    for (final key in ReaderPerfLabStore.allKeys) {
      expect(store.get(key), isNull, reason: key);
    }
    expect(store.getString('foreign_key'), 'keep');
    expect(ReaderPerfLabStore.frameBudgetMs(store), 16);
    expect(ReaderPerfLabStore.pageCacheMb(store), 64);
    expect(ReaderPerfLabStore.offlinePolicy(store), 'lru');
    expect(ReaderPerfLabStore.telemetry(store), isFalse);
    expect(find.text('Performance lab reset'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
