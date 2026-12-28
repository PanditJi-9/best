import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_nav_lab.dart';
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
  ref: const SourceRef('test', 'reader-nav-fixture'),
  title: 'Navigation manga',
  kind: MediaKind.manga,
  inLibrary: true,
);

void main() {
  group('ReaderNavLabStore pure helpers', () {
    test('pagePercent is 1-based, clamped and empty-safe', () {
      expect(ReaderNavLabStore.pagePercent(9, 10), 90);
      expect(ReaderNavLabStore.pagePercent(5, 10), 50);
      expect(ReaderNavLabStore.pagePercent(0, 10), 0);
      expect(ReaderNavLabStore.pagePercent(15, 10), 100);
      expect(ReaderNavLabStore.pagePercent(-2, 10), 0);
      expect(ReaderNavLabStore.pagePercent(3, 0), 100);
    });

    test('isMarkedRead respects threshold and empty totals', () {
      expect(ReaderNavLabStore.isMarkedRead(9, 10, 90), isTrue);
      expect(ReaderNavLabStore.isMarkedRead(8, 10, 90), isFalse);
      expect(ReaderNavLabStore.isMarkedRead(94, 100, 95), isFalse);
      expect(ReaderNavLabStore.isMarkedRead(95, 100, 95), isTrue);
      expect(ReaderNavLabStore.isMarkedRead(1, 1, 100), isTrue);
      expect(ReaderNavLabStore.isMarkedRead(1, 0, 90), isTrue);
    });

    test('clampPage keeps a valid 1-based page', () {
      expect(ReaderNavLabStore.clampPage(0, 10), 1);
      expect(ReaderNavLabStore.clampPage(5, 10), 5);
      expect(ReaderNavLabStore.clampPage(11, 10), 10);
      expect(ReaderNavLabStore.clampPage(4, 0), 1);
      expect(ReaderNavLabStore.thresholdOptions, <int>[80, 90, 95, 100]);
      expect(ReaderNavLabStore.gapOptions, <int>[0, 4, 8, 12]);
    });

    test('historyDepth is capped by available entries', () async {
      final store = await _mockPrefs(<String, Object>{});
      expect(ReaderNavLabStore.jumpDepthSetting(store), 10);
      expect(ReaderNavLabStore.historyDepth(store, 30), 10);
      expect(ReaderNavLabStore.historyDepth(store, 4), 4);
      expect(ReaderNavLabStore.historyDepth(store, 0), 0);
      await ReaderNavLabStore.setJumpDepth(store, 20);
      expect(ReaderNavLabStore.jumpDepthSetting(store), 20);
      expect(ReaderNavLabStore.historyDepth(store, 30), 20);
      expect(ReaderNavLabStore.historyDepth(store, 5), 5);
    });
  });

  group('ReaderNavLabStore persistence', () {
    test('defaults, setters, invalid fallback and reset only own keys', () async {
      final store = await _mockPrefs(<String, Object>{
        'other_feature_key': 'keep me',
      });
      expect(ReaderNavLabStore.panelDetect(store), 'auto');
      expect(ReaderNavLabStore.panelGap(store), 8);
      expect(ReaderNavLabStore.panelTap(store), 'off');
      expect(ReaderNavLabStore.direction(store), 'rtl');
      expect(ReaderNavLabStore.webtoonWidth(store), 'full');
      expect(ReaderNavLabStore.doublePage(store), 'auto');
      expect(ReaderNavLabStore.coverAlone(store), isTrue);
      expect(ReaderNavLabStore.endOfChapter(store), 'stop');
      expect(ReaderNavLabStore.tapZones(store), 'medium');
      expect(ReaderNavLabStore.edgeTurn(store), isTrue);
      expect(ReaderNavLabStore.swipeTurn(store), isTrue);
      expect(ReaderNavLabStore.resumeMode(store), 'lastPage');
      expect(ReaderNavLabStore.resumeCard(store), isTrue);
      expect(ReaderNavLabStore.rememberWork(store), isTrue);
      expect(ReaderNavLabStore.saveBackground(store), isTrue);
      expect(ReaderNavLabStore.markThreshold(store), 90);
      expect(ReaderNavLabStore.autoNextChapter(store), isFalse);
      expect(ReaderNavLabStore.prefetchNext(store), isTrue);
      expect(ReaderNavLabStore.sourceFallback(store), isTrue);
      expect(ReaderNavLabStore.chapterSort(store), 'number');
      expect(ReaderNavLabStore.skipFillers(store), isFalse);
      expect(ReaderNavLabStore.keepHistoryDays(store), 30);
      expect(ReaderNavLabStore.jumpDepthSetting(store), 10);
      expect(ReaderNavLabStore.confirmBigJump(store), isTrue);
      expect(ReaderNavLabStore.chapterProgress(store), isTrue);
      expect(ReaderNavLabStore.quickReturnCount(store), 3);
      expect(ReaderNavLabStore.pageRestoreClamp(store), isTrue);
      expect(ReaderNavLabStore.rotationPreserve(store), isTrue);

      await ReaderNavLabStore.setPanelDetect(store, 'manual');
      await ReaderNavLabStore.setPanelGap(store, 12);
      await ReaderNavLabStore.setPanelTap(store, 'zoom');
      await ReaderNavLabStore.setDirection(store, 'vertical');
      await ReaderNavLabStore.setWebtoonWidth(store, 'narrow');
      await ReaderNavLabStore.setDoublePage(store, 'always');
      await ReaderNavLabStore.setCoverAlone(store, false);
      await ReaderNavLabStore.setEndOfChapter(store, 'prompt');
      await ReaderNavLabStore.setTapZones(store, 'wide');
      await ReaderNavLabStore.setEdgeTurn(store, false);
      await ReaderNavLabStore.setSwipeTurn(store, false);
      await ReaderNavLabStore.setResumeMode(store, 'ask');
      await ReaderNavLabStore.setResumeCard(store, false);
      await ReaderNavLabStore.setRememberWork(store, false);
      await ReaderNavLabStore.setSaveBackground(store, false);
      await ReaderNavLabStore.setMarkThreshold(store, 95);
      await ReaderNavLabStore.setAutoNextChapter(store, true);
      await ReaderNavLabStore.setPrefetchNext(store, false);
      await ReaderNavLabStore.setSourceFallback(store, false);
      await ReaderNavLabStore.setChapterSort(store, 'date');
      await ReaderNavLabStore.setSkipFillers(store, true);
      await ReaderNavLabStore.setKeepHistoryDays(store, 0);
      await ReaderNavLabStore.setJumpDepth(store, 20);
      await ReaderNavLabStore.setConfirmBigJump(store, false);
      await ReaderNavLabStore.setChapterProgress(store, false);
      await ReaderNavLabStore.setQuickReturnCount(store, 5);
      await ReaderNavLabStore.setPageRestoreClamp(store, false);
      await ReaderNavLabStore.setRotationPreserve(store, false);

      expect(store.getString(ReaderNavLabStore.panelDetectKey), 'manual');
      expect(ReaderNavLabStore.panelGap(store), 12);
      expect(ReaderNavLabStore.direction(store), 'vertical');
      expect(ReaderNavLabStore.webtoonWidth(store), 'narrow');
      expect(ReaderNavLabStore.doublePage(store), 'always');
      expect(ReaderNavLabStore.coverAlone(store), isFalse);
      expect(ReaderNavLabStore.endOfChapter(store), 'prompt');
      expect(ReaderNavLabStore.tapZones(store), 'wide');
      expect(ReaderNavLabStore.resumeMode(store), 'ask');
      expect(ReaderNavLabStore.markThreshold(store), 95);
      expect(ReaderNavLabStore.chapterSort(store), 'date');
      expect(ReaderNavLabStore.keepHistoryDays(store), 0);
      expect(ReaderNavLabStore.jumpDepthSetting(store), 20);
      expect(ReaderNavLabStore.quickReturnCount(store), 5);

      // Invalid choices are rejected and leave the last valid value in place.
      await ReaderNavLabStore.setDirection(store, 'diagonal');
      await ReaderNavLabStore.setMarkThreshold(store, 42);
      expect(ReaderNavLabStore.direction(store), 'vertical');
      expect(ReaderNavLabStore.markThreshold(store), 95);

      // Hand-edited invalid stored values fall back to defaults on read.
      await store.setString(ReaderNavLabStore.directionKey, 'diagonal');
      await store.setInt(ReaderNavLabStore.panelGapKey, 99);
      expect(ReaderNavLabStore.direction(store), 'rtl');
      expect(ReaderNavLabStore.panelGap(store), 8);

      await ReaderNavLabStore.resetAll(store);
      for (final key in ReaderNavLabStore.allKeys) {
        expect(store.containsKey(key), isFalse, reason: 'left $key behind');
      }
      expect(store.getString('other_feature_key'), 'keep me');
      expect(ReaderNavLabStore.direction(store), 'rtl');
      expect(ReaderNavLabStore.markThreshold(store), 90);
      expect(ReaderNavLabStore.keepHistoryDays(store), 30);
    });

    test('exportSummary lists labels and values', () async {
      final store = await _mockPrefs(<String, Object>{});
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      await ReaderNavLabStore.setDirection(store, 'ltr');
      await ReaderNavLabStore.setMarkThreshold(store, 95);
      await ReaderNavLabStore.setPanelGap(store, 4);
      final summary = ReaderNavLabStore.exportSummary(store, l10n);
      expect(summary, contains('Navigation lab'));
      expect(summary, contains('Reading direction: Left to right'));
      expect(summary, contains('Mark-read threshold: 95%'));
      expect(summary, contains('Panel gap: 4 px'));
      expect(summary, contains('Show cover alone: On'));
    });
  });

  testWidgets('sheet renders at 320x640, persists controls, copies and resets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = await _mockPrefs(<String, Object>{
      'other_feature_key': 'keep me',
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
            body: ReaderNavLabSheet(
              media: _media(),
              onChanged: () => changed++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-nav-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-nav-preview')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-nav-close')), findsOneWidget);
    expect(tester.takeException(), isNull);

    Future<void> tapKey(String key) async {
      final finder = find.byKey(ValueKey(key));
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tapKey('reader-nav-direction-ltr');
    expect(store.getString(ReaderNavLabStore.directionKey), 'ltr');
    await tapKey('reader-nav-threshold-95');
    expect(store.getInt(ReaderNavLabStore.thresholdKey), 95);
    await tapKey('reader-nav-panel-gap-12');
    expect(store.getInt(ReaderNavLabStore.panelGapKey), 12);
    await tapKey('reader-nav-resume-always');
    expect(store.getString(ReaderNavLabStore.resumeModeKey), 'always');
    await tapKey('reader-nav-history-forever');
    expect(store.getInt(ReaderNavLabStore.keepHistoryKey), 0);

    await tapKey('reader-nav-toggle-edge-turn');
    expect(store.getBool(ReaderNavLabStore.edgeTurnKey), isFalse);
    await tapKey('reader-nav-toggle-swipe-turn');
    expect(store.getBool(ReaderNavLabStore.swipeTurnKey), isFalse);
    await tapKey('reader-nav-toggle-cover-alone');
    expect(store.getBool(ReaderNavLabStore.coverAloneKey), isFalse);
    await tapKey('reader-nav-toggle-auto-next');
    expect(store.getBool(ReaderNavLabStore.autoNextChapterKey), isTrue);
    await tapKey('reader-nav-toggle-skip-fillers');
    expect(store.getBool(ReaderNavLabStore.skipFillersKey), isTrue);
    await tapKey('reader-nav-toggle-rotation-preserve');
    expect(store.getBool(ReaderNavLabStore.rotationPreserveKey), isFalse);
    expect(changed, greaterThan(0));

    final copy = find.byKey(const ValueKey('reader-nav-copy'));
    await tester.ensureVisible(copy);
    await tester.pumpAndSettle();
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(copied, isNotNull);
    expect(copied, contains('Navigation lab'));
    expect(copied, contains('Reading direction: Left to right'));
    expect(copied, contains('Mark-read threshold: 95%'));
    expect(copied, contains('Keep history: Forever'));
    expect(find.text('Navigation settings copied'), findsOneWidget);

    final reset = find.byKey(const ValueKey('reader-nav-reset'));
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(store.getString(ReaderNavLabStore.directionKey), isNull);
    expect(store.getInt(ReaderNavLabStore.thresholdKey), isNull);
    expect(ReaderNavLabStore.direction(store), 'rtl');
    expect(ReaderNavLabStore.markThreshold(store), 90);
    expect(ReaderNavLabStore.coverAlone(store), isTrue);
    expect(store.getString('other_feature_key'), 'keep me');
    expect(find.text('Navigation settings reset'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
