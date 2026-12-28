import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_cleanup_lab.dart';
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
  ref: const SourceRef('test', 'reader-cleanup-fixture'),
  title: 'Cleanup manga',
  kind: MediaKind.manga,
  inLibrary: true,
);

void main() {
  group('ReaderCleanupLabStore pure helpers', () {
    test('defaults cover every cleanup, dictionary and Anki choice', () async {
      final store = await _mockPrefs(<String, Object>{});
      expect(ReaderCleanupLabStore.maskExpansion(store), 4);
      expect(ReaderCleanupLabStore.feather(store), 'medium');
      expect(ReaderCleanupLabStore.inpaintQuality(store), 'balanced');
      expect(ReaderCleanupLabStore.protectSensitive(store), isTrue);
      expect(ReaderCleanupLabStore.previewBeforeApply(store), isTrue);
      expect(ReaderCleanupLabStore.autoApplyOnOcr(store), isFalse);
      expect(ReaderCleanupLabStore.skipCoverPage(store), isTrue);
      expect(ReaderCleanupLabStore.minBubbleArea(store), 'medium');
      expect(ReaderCleanupLabStore.lineMergeStrength(store), 'medium');
      expect(ReaderCleanupLabStore.memoryCapMb(store), 256);
      expect(ReaderCleanupLabStore.maxRetries(store), 1);
      expect(ReaderCleanupLabStore.cacheCleanedPages(store), isTrue);
      expect(ReaderCleanupLabStore.eraseSfx(store), isTrue);
      expect(ReaderCleanupLabStore.keepPanelBackgrounds(store), isFalse);
      expect(ReaderCleanupLabStore.fillStyle(store), 'auto');
      expect(ReaderCleanupLabStore.lookupLanguage(store), 'auto');
      expect(ReaderCleanupLabStore.tapToExtract(store), isTrue);
      expect(ReaderCleanupLabStore.longPressCopy(store), isTrue);
      expect(ReaderCleanupLabStore.popupStyle(store), 'compact');
      expect(ReaderCleanupLabStore.includeReadings(store), isTrue);
      expect(ReaderCleanupLabStore.stripPunctuation(store), isTrue);
      expect(ReaderCleanupLabStore.lowercaseTerms(store), isFalse);
      expect(ReaderCleanupLabStore.maxTermLength(store), 20);
      expect(ReaderCleanupLabStore.recentLimit(store), 10);
      expect(ReaderCleanupLabStore.ankiEnabled(store), isFalse);
      expect(ReaderCleanupLabStore.deckName(store), 'Manga');
      expect(ReaderCleanupLabStore.tags(store), '');
      expect(ReaderCleanupLabStore.noteType(store), 'basic');
      expect(ReaderCleanupLabStore.duplicatePolicy(store), 'skip');
      expect(ReaderCleanupLabStore.exportFormat(store), 'tsv');
      expect(ReaderCleanupLabStore.includeContextSentence(store), isTrue);
      expect(ReaderCleanupLabStore.includeSourceTitle(store), isTrue);
    });

    test('clampInt bounds without num.clamp artifacts', () {
      expect(ReaderCleanupLabStore.clampInt(5, 0, 20), 5);
      expect(ReaderCleanupLabStore.clampInt(-3, 0, 20), 0);
      expect(ReaderCleanupLabStore.clampInt(99, 0, 20), 20);
      expect(ReaderCleanupLabStore.clampInt(0, 0, 3), 0);
    });

    test('normalizeTerm strips punctuation, whitespace and optional case', () {
      expect(
        ReaderCleanupLabStore.normalizeTerm('  Hello, World!  '),
        'Hello World',
      );
      expect(
        ReaderCleanupLabStore.normalizeTerm(
          '  Hello, World!  ',
          stripPunctuation: false,
        ),
        'Hello, World!',
      );
      expect(
        ReaderCleanupLabStore.normalizeTerm(
          '  Hello, World!  ',
          lowercase: true,
        ),
        'hello world',
      );
      expect(
        ReaderCleanupLabStore.normalizeTerm('«كتابٌ»'),
        'كتابٌ',
      );
      expect(ReaderCleanupLabStore.normalizeTerm(' ... '), '');
    });

    test('ankiTags splits, trims, dedupes case-insensitively and caps', () {
      expect(
        ReaderCleanupLabStore.ankiTags(' manga, #Action; manga , One Piece '),
        <String>['manga', 'Action', 'One Piece'],
      );
      expect(ReaderCleanupLabStore.ankiTags('  ,,, ;;;  '), isEmpty);
      expect(ReaderCleanupLabStore.ankiTags('Manga\nMANGA\nanime'), <String>[
        'Manga',
        'anime',
      ]);
      final raw = List<String>.generate(30, (i) => 'tag$i').join(', ');
      final parsed = ReaderCleanupLabStore.ankiTags(raw);
      expect(parsed.length, ReaderCleanupLabStore.maxAnkiTagCount);
      expect(parsed.first, 'tag0');
      expect(parsed.last, 'tag19');
    });
  });

  group('ReaderCleanupLabStore persistence', () {
    test('setters clamp/validate and reset only touches own prefix', () async {
      final store = await _mockPrefs(<String, Object>{
        'reader_gesture_lab_haptic_v1': true,
      });
      await ReaderCleanupLabStore.setMaskExpansion(store, 99);
      expect(ReaderCleanupLabStore.maskExpansion(store), 20);
      await ReaderCleanupLabStore.setMaskExpansion(store, -5);
      expect(ReaderCleanupLabStore.maskExpansion(store), 0);
      await store.setInt(ReaderCleanupLabStore.maskExpansionKey, 4);

      await ReaderCleanupLabStore.setFeather(store, 'bogus');
      expect(ReaderCleanupLabStore.feather(store), 'medium');
      await ReaderCleanupLabStore.setInpaintQuality(store, 'quality');
      expect(ReaderCleanupLabStore.inpaintQuality(store), 'quality');

      await ReaderCleanupLabStore.setMemoryCapMb(store, 999);
      expect(ReaderCleanupLabStore.memoryCapMb(store), 256);
      await ReaderCleanupLabStore.setMaxRetries(store, 9);
      expect(ReaderCleanupLabStore.maxRetries(store), 3);
      await ReaderCleanupLabStore.setMaxTermLength(store, 13);
      expect(ReaderCleanupLabStore.maxTermLength(store), 20);
      await ReaderCleanupLabStore.setRecentLimit(store, 7);
      expect(ReaderCleanupLabStore.recentLimit(store), 10);

      await ReaderCleanupLabStore.setAnkiEnabled(store, true);
      await ReaderCleanupLabStore.setNoteType(store, 'cloze');
      await ReaderCleanupLabStore.setDuplicatePolicy(store, 'update');
      await ReaderCleanupLabStore.setExportFormat(store, 'json');
      await ReaderCleanupLabStore.setDeckName(store, '  Kanji Deck  ');
      await ReaderCleanupLabStore.setTags(store, '  manga, jlpt  ');
      expect(ReaderCleanupLabStore.ankiEnabled(store), isTrue);
      expect(ReaderCleanupLabStore.noteType(store), 'cloze');
      expect(ReaderCleanupLabStore.duplicatePolicy(store), 'update');
      expect(ReaderCleanupLabStore.exportFormat(store), 'json');
      expect(ReaderCleanupLabStore.deckName(store), 'Kanji Deck');
      expect(ReaderCleanupLabStore.tags(store), 'manga, jlpt');

      await ReaderCleanupLabStore.clear(store);
      expect(store.getInt(ReaderCleanupLabStore.maskExpansionKey), isNull);
      expect(store.getString(ReaderCleanupLabStore.deckNameKey), isNull);
      expect(store.getBool('reader_gesture_lab_haptic_v1'), isTrue);

      await ReaderCleanupLabStore.setDeckName(store, 'Temporary');
      await ReaderCleanupLabStore.setAutoApplyOnOcr(store, true);
      await ReaderCleanupLabStore.resetAll(store);
      expect(ReaderCleanupLabStore.deckName(store), 'Manga');
      expect(ReaderCleanupLabStore.autoApplyOnOcr(store), isFalse);
      expect(ReaderCleanupLabStore.maskExpansion(store), 4);
      expect(ReaderCleanupLabStore.feather(store), 'medium');
      expect(ReaderCleanupLabStore.ankiEnabled(store), isFalse);
      expect(store.getBool('reader_gesture_lab_haptic_v1'), isTrue);
    });
  });

  testWidgets(
    'sheet renders at 320x640 and persists chips, steppers, text, copy and reset',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = await _mockPrefs(<String, Object>{
        'reader_gesture_lab_haptic_v1': true,
      });
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (
        call,
      ) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<Object?, Object?>;
          copied = args['text'] as String?;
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
              body: ReaderCleanupLabSheet(
                media: _media(),
                onChanged: () => changed++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reader-cleanup-sheet')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('reader-cleanup-preview')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('reader-cleanup-close')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      Future<void> tapKey(String key) async {
        final finder = find.byKey(ValueKey(key));
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tapKey('reader-cleanup-quality-quality');
      expect(store.getString(ReaderCleanupLabStore.inpaintQualityKey), 'quality');
      await tapKey('reader-cleanup-feather-high');
      expect(store.getString(ReaderCleanupLabStore.featherKey), 'high');
      await tapKey('reader-cleanup-fill-paper');
      expect(store.getString(ReaderCleanupLabStore.fillStyleKey), 'paper');
      await tapKey('reader-cleanup-area-high');
      expect(store.getString(ReaderCleanupLabStore.minBubbleAreaKey), 'high');
      await tapKey('reader-cleanup-merge-low');
      expect(store.getString(ReaderCleanupLabStore.lineMergeKey), 'low');
      await tapKey('reader-cleanup-memory-384');
      expect(store.getInt(ReaderCleanupLabStore.memoryCapKey), 384);

      await tapKey('reader-cleanup-mask-inc');
      expect(store.getInt(ReaderCleanupLabStore.maskExpansionKey), 5);
      await tapKey('reader-cleanup-mask-dec');
      await tapKey('reader-cleanup-mask-dec');
      expect(store.getInt(ReaderCleanupLabStore.maskExpansionKey), 3);
      await tapKey('reader-cleanup-retries-inc');
      expect(store.getInt(ReaderCleanupLabStore.maxRetriesKey), 2);

      await tapKey('reader-cleanup-toggle-protect');
      expect(store.getBool(ReaderCleanupLabStore.protectSensitiveKey), isFalse);
      await tapKey('reader-cleanup-toggle-preview');
      expect(store.getBool(ReaderCleanupLabStore.previewBeforeApplyKey), isFalse);
      await tapKey('reader-cleanup-toggle-auto-ocr');
      expect(store.getBool(ReaderCleanupLabStore.autoApplyOcrKey), isTrue);
      await tapKey('reader-cleanup-toggle-skip-cover');
      expect(store.getBool(ReaderCleanupLabStore.skipCoverKey), isFalse);
      await tapKey('reader-cleanup-toggle-cache');
      expect(store.getBool(ReaderCleanupLabStore.cacheCleanedKey), isFalse);
      await tapKey('reader-cleanup-toggle-sfx');
      expect(store.getBool(ReaderCleanupLabStore.eraseSfxKey), isFalse);
      await tapKey('reader-cleanup-toggle-panels');
      expect(store.getBool(ReaderCleanupLabStore.keepPanelsKey), isTrue);

      await tapKey('reader-cleanup-lang-ja');
      expect(store.getString(ReaderCleanupLabStore.lookupLangKey), 'ja');
      await tapKey('reader-cleanup-popup-detailed');
      expect(store.getString(ReaderCleanupLabStore.popupStyleKey), 'detailed');
      await tapKey('reader-cleanup-maxlen-32');
      expect(store.getInt(ReaderCleanupLabStore.maxTermLengthKey), 32);
      await tapKey('reader-cleanup-recent-5');
      expect(store.getInt(ReaderCleanupLabStore.recentLimitKey), 5);
      await tapKey('reader-cleanup-toggle-extract');
      expect(store.getBool(ReaderCleanupLabStore.tapToExtractKey), isFalse);
      await tapKey('reader-cleanup-toggle-longcopy');
      expect(store.getBool(ReaderCleanupLabStore.longPressCopyKey), isFalse);
      await tapKey('reader-cleanup-toggle-readings');
      expect(store.getBool(ReaderCleanupLabStore.includeReadingsKey), isFalse);
      await tapKey('reader-cleanup-toggle-punct');
      expect(store.getBool(ReaderCleanupLabStore.stripPunctuationKey), isFalse);
      await tapKey('reader-cleanup-toggle-lower');
      expect(store.getBool(ReaderCleanupLabStore.lowercaseTermsKey), isTrue);

      await tapKey('reader-cleanup-toggle-anki');
      expect(store.getBool(ReaderCleanupLabStore.ankiEnabledKey), isTrue);
      await tapKey('reader-cleanup-notetype-basicReading');
      expect(
        store.getString(ReaderCleanupLabStore.noteTypeKey),
        'basicReading',
      );
      await tapKey('reader-cleanup-dup-update');
      expect(store.getString(ReaderCleanupLabStore.duplicatePolicyKey), 'update');
      await tapKey('reader-cleanup-format-csv');
      expect(store.getString(ReaderCleanupLabStore.exportFormatKey), 'csv');
      await tapKey('reader-cleanup-toggle-context');
      expect(store.getBool(ReaderCleanupLabStore.includeContextKey), isFalse);
      await tapKey('reader-cleanup-toggle-source');
      expect(store.getBool(ReaderCleanupLabStore.includeSourceKey), isFalse);

      final deckField = find.byKey(const ValueKey('reader-cleanup-field-deck'));
      await tester.ensureVisible(deckField);
      await tester.pumpAndSettle();
      await tester.enterText(deckField, 'Japanese Deck');
      await tester.pumpAndSettle();
      final tagsField = find.byKey(const ValueKey('reader-cleanup-field-tags'));
      await tester.ensureVisible(tagsField);
      await tester.pumpAndSettle();
      await tester.enterText(tagsField, 'manga, JLPT; manga');
      await tester.pumpAndSettle();
      expect(store.getString(ReaderCleanupLabStore.deckNameKey), 'Manga');

      await tapKey('reader-cleanup-apply');
      expect(store.getString(ReaderCleanupLabStore.deckNameKey), 'Japanese Deck');
      expect(
        store.getString(ReaderCleanupLabStore.tagsKey),
        'manga, JLPT; manga',
      );
      expect(find.text('Cleanup settings applied'), findsOneWidget);
      expect(changed, greaterThan(0));

      await tapKey('reader-cleanup-copy');
      expect(copied, isNotNull);
      expect(copied, contains('Cleanup & dictionary lab'));
      expect(copied, contains('Japanese Deck'));
      expect(copied, contains('manga, JLPT'));
      expect(copied, contains('Inpaint quality: Quality'));
      expect(copied, contains('Export format: CSV'));
      expect(copied, contains('Mask expansion: 3 px'));
      expect(find.text('Cleanup settings copied'), findsOneWidget);

      await tapKey('reader-cleanup-reset');
      expect(ReaderCleanupLabStore.deckName(store), 'Manga');
      expect(ReaderCleanupLabStore.feather(store), 'medium');
      expect(ReaderCleanupLabStore.inpaintQuality(store), 'balanced');
      expect(ReaderCleanupLabStore.maskExpansion(store), 4);
      expect(ReaderCleanupLabStore.maxRetries(store), 1);
      expect(ReaderCleanupLabStore.memoryCapMb(store), 256);
      expect(ReaderCleanupLabStore.fillStyle(store), 'auto');
      expect(ReaderCleanupLabStore.ankiEnabled(store), isFalse);
      expect(ReaderCleanupLabStore.noteType(store), 'basic');
      expect(ReaderCleanupLabStore.duplicatePolicy(store), 'skip');
      expect(ReaderCleanupLabStore.exportFormat(store), 'tsv');
      expect(ReaderCleanupLabStore.lookupLanguage(store), 'auto');
      expect(ReaderCleanupLabStore.stripPunctuation(store), isTrue);
      expect(ReaderCleanupLabStore.tags(store), '');
      expect(store.getBool('reader_gesture_lab_haptic_v1'), isTrue);
      expect(find.text('Cleanup lab reset'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
