import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_text_lab.dart';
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
  ref: const SourceRef('test', 'reader-text-fixture'),
  title: 'Text manga',
  kind: MediaKind.manga,
  inLibrary: true,
);

void main() {
  group('ReaderTextLabStore pure helpers', () {
    test('defaults are explicit and stable', () async {
      final store = await _mockPrefs(<String, Object>{});
      expect(ReaderTextLabStore.ocrLanguage(store), 'auto');
      expect(ReaderTextLabStore.script(store), 'auto');
      expect(ReaderTextLabStore.confidenceThreshold(store), 'medium');
      expect(ReaderTextLabStore.denoise(store), isTrue);
      expect(ReaderTextLabStore.contrast(store), isFalse);
      expect(ReaderTextLabStore.deskew(store), isFalse);
      expect(ReaderTextLabStore.regionPadding(store), 8);
      expect(ReaderTextLabStore.detectPanels(store), isTrue);
      expect(ReaderTextLabStore.mergeLines(store), isTrue);
      expect(ReaderTextLabStore.verticalText(store), isFalse);
      expect(ReaderTextLabStore.autoOcrOnOpen(store), isTrue);
      expect(ReaderTextLabStore.prefetchNextPage(store), isTrue);
      expect(ReaderTextLabStore.translationCacheDays(store), 7);
      expect(ReaderTextLabStore.retryLimit(store), 2);
      expect(ReaderTextLabStore.maskSensitiveRegions(store), isTrue);
      expect(ReaderTextLabStore.showConfidenceOverlay(store), isFalse);
      expect(ReaderTextLabStore.targetLanguage(store), 'en');
      expect(ReaderTextLabStore.tone(store), 'natural');
      expect(ReaderTextLabStore.contextPages(store), 1);
      expect(ReaderTextLabStore.preserveNames(store), isTrue);
      expect(ReaderTextLabStore.keepHonorifics(store), isTrue);
      expect(ReaderTextLabStore.glossaryEnabled(store), isTrue);
      expect(ReaderTextLabStore.autoTranslateAfterOcr(store), isTrue);
      expect(ReaderTextLabStore.translateOnlyVisible(store), isFalse);
      expect(ReaderTextLabStore.cacheTranslations(store), isTrue);
      expect(ReaderTextLabStore.bilingualMode(store), 'both');
      expect(ReaderTextLabStore.fontFit(store), isTrue);
      expect(ReaderTextLabStore.smartLineBreaks(store), isTrue);
      expect(ReaderTextLabStore.glossaryEntries(store), isEmpty);
      expect(ReaderTextLabStore.doNotTranslateEntries(store), isEmpty);
    });

    test('sanitizeGlossary trims, dedupes and caps entries', () {
      final input = <Map<String, String>>[
        <String, String>{'term': '  Hero ', 'translation': ' بطل '},
        <String, String>{'term': 'hero', 'translation': 'duplicate'},
        <String, String>{'term': '', 'translation': 'x'},
        <String, String>{'term': 'Empty', 'translation': '   '},
        <String, String>{'term': 'Villain', 'translation': 'شرير'},
      ];
      final result = ReaderTextLabStore.sanitizeGlossary(input);
      expect(result.length, 2);
      expect(result[0], <String, String>{
        'term': 'Hero',
        'translation': 'بطل',
      });
      expect(result[1], <String, String>{
        'term': 'Villain',
        'translation': 'شرير',
      });

      final many = List<Map<String, String>>.generate(
        70,
        (index) => <String, String>{
          'term': 'Term$index',
          'translation': 'Value$index',
        },
      );
      final capped = ReaderTextLabStore.sanitizeGlossary(many);
      expect(capped.length, ReaderTextLabStore.maxGlossaryEntries);
    });

    test('glossary json round trip and invalid json is ignored', () async {
      final store = await _mockPrefs(<String, Object>{});
      await ReaderTextLabStore.saveGlossary(store, <Map<String, String>>[
        <String, String>{'term': ' Hero ', 'translation': ' بطل '},
        <String, String>{'term': 'Hero', 'translation': 'duplicate'},
        <String, String>{'term': 'Villain', 'translation': 'شرير'},
      ]);
      final raw = store.getString(ReaderTextLabStore.glossaryKey);
      expect(raw, isNotNull);
      final loaded = ReaderTextLabStore.glossaryEntries(store);
      expect(loaded.length, 2);
      expect(loaded[0]['term'], 'Hero');
      expect(loaded[0]['translation'], 'بطل');
      expect(loaded[1]['term'], 'Villain');

      await store.setString(ReaderTextLabStore.glossaryKey, '{not json');
      expect(ReaderTextLabStore.glossaryEntries(store), isEmpty);

      await store.setString(
        ReaderTextLabStore.glossaryKey,
        '{"term":"Hero","translation":"hero"}',
      );
      expect(ReaderTextLabStore.glossaryEntries(store), isEmpty);

      await store.setString(
        ReaderTextLabStore.glossaryKey,
        '[{"term":1,"translation":2},{"term":"Ok","translation":"تم"},'
            '"junk"]',
      );
      final partial = ReaderTextLabStore.glossaryEntries(store);
      expect(partial.length, 1);
      expect(partial[0]['term'], 'Ok');

      final parsed = ReaderTextLabStore.parseGlossaryText(
        'Hero = البطل\nbad line\n=no\nVillain = شرير',
      );
      expect(parsed.length, 2);
      expect(
        ReaderTextLabStore.formatGlossaryText(parsed),
        'Hero = البطل\nVillain = شرير',
      );
    });

    test('do-not-translate list round trips and rejects invalid json', () async {
      final store = await _mockPrefs(<String, Object>{});
      await ReaderTextLabStore.saveSkipList(store, <String>[
        ' Kirito ',
        'kirito',
        '',
        'Asuna',
      ]);
      expect(ReaderTextLabStore.doNotTranslateEntries(store), <String>[
        'Kirito',
        'Asuna',
      ]);

      await store.setString(ReaderTextLabStore.skipListKey, 'not-json');
      expect(ReaderTextLabStore.doNotTranslateEntries(store), isEmpty);

      await store.setString(
        ReaderTextLabStore.skipListKey,
        '[1,"Kirito","kirito","","Asuna"]',
      );
      expect(ReaderTextLabStore.doNotTranslateEntries(store), <String>[
        'Kirito',
        'Asuna',
      ]);

      expect(
        ReaderTextLabStore.parseSkipText('Kirito, Asuna\nKirito'),
        <String>['Kirito', 'Asuna'],
      );
      expect(
        ReaderTextLabStore.formatSkipText(<String>['Kirito', 'Asuna']),
        'Kirito, Asuna',
      );
    });

    test('thresholds, choices and steppers clamp to supported ranges', () async {
      final store = await _mockPrefs(<String, Object>{});
      expect(ReaderTextLabStore.clampPadding(-4), 0);
      expect(ReaderTextLabStore.clampPadding(99), 24);
      await ReaderTextLabStore.setRegionPadding(store, -3);
      expect(ReaderTextLabStore.regionPadding(store), 0);
      await ReaderTextLabStore.setRegionPadding(store, 99);
      expect(ReaderTextLabStore.regionPadding(store), 24);

      await ReaderTextLabStore.setRetryLimit(store, 0);
      expect(ReaderTextLabStore.retryLimit(store), 1);
      await ReaderTextLabStore.setRetryLimit(store, 9);
      expect(ReaderTextLabStore.retryLimit(store), 3);

      await ReaderTextLabStore.setContextPages(store, -1);
      expect(ReaderTextLabStore.contextPages(store), 0);
      await ReaderTextLabStore.setContextPages(store, 12);
      expect(ReaderTextLabStore.contextPages(store), 4);

      await ReaderTextLabStore.setCacheDays(store, 30);
      expect(ReaderTextLabStore.translationCacheDays(store), 30);
      await ReaderTextLabStore.setCacheDays(store, 12);
      expect(ReaderTextLabStore.translationCacheDays(store), 30);
      await store.setInt(ReaderTextLabStore.cacheDaysKey, 55);
      expect(ReaderTextLabStore.translationCacheDays(store), 7);

      await ReaderTextLabStore.setOcrLanguage(store, 'klingon');
      expect(ReaderTextLabStore.ocrLanguage(store), 'auto');
      await ReaderTextLabStore.setScript(store, 'runic');
      expect(ReaderTextLabStore.script(store), 'auto');
      await ReaderTextLabStore.setTargetLanguage(store, 'de');
      expect(ReaderTextLabStore.targetLanguage(store), 'en');
      await ReaderTextLabStore.setTone(store, 'dramatic');
      expect(ReaderTextLabStore.tone(store), 'natural');
      await ReaderTextLabStore.setBilingualMode(store, 'sideways');
      expect(ReaderTextLabStore.bilingualMode(store), 'both');
    });

    test('export summary and reset only touch text-lab keys', () async {
      final store = await _mockPrefs(<String, Object>{
        'other_key': 'keep',
        'reader_timer_lab_goal_v1': 45,
      });
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      expect(
        ReaderTextLabStore.exportSummary(store, l10n),
        contains('Reader text lab'),
      );
      expect(
        ReaderTextLabStore.exportSummary(store, l10n),
        contains('OCR language: Auto'),
      );

      await ReaderTextLabStore.setOcrLanguage(store, 'ja');
      await ReaderTextLabStore.setTargetLanguage(store, 'ar');
      await ReaderTextLabStore.setTone(store, 'formal');
      await ReaderTextLabStore.setRegionPadding(store, 12);
      await ReaderTextLabStore.saveGlossary(store, <Map<String, String>>[
        <String, String>{'term': 'Hero', 'translation': 'بطل'},
      ]);
      final summary = ReaderTextLabStore.exportSummary(store, l10n);
      expect(summary, contains('OCR language: Japanese'));
      expect(summary, contains('Target language: Arabic'));
      expect(summary, contains('Tone: Formal'));
      expect(summary, contains('Region padding: 12'));
      expect(summary, contains('Glossary entries: 1'));

      await ReaderTextLabStore.resetAll(store);
      expect(store.getString('other_key'), 'keep');
      expect(store.getInt('reader_timer_lab_goal_v1'), 45);
      for (final key in ReaderTextLabStore.allKeys) {
        expect(store.get(key), isNull, reason: key);
      }
      expect(ReaderTextLabStore.ocrLanguage(store), 'auto');
      expect(ReaderTextLabStore.targetLanguage(store), 'en');
      expect(ReaderTextLabStore.regionPadding(store), 8);
      expect(ReaderTextLabStore.glossaryEntries(store), isEmpty);
    });
  });

  testWidgets(
    'sheet renders at 320x640 and persists chips, toggles, glossary, copy and reset',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = await _mockPrefs(<String, Object>{'other_key': 'keep'});
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (
        call,
      ) async {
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
              body: ReaderTextLabSheet(
                media: _media(),
                onChanged: () => changed++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('reader-text-sheet')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reader-text-preview')),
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

      Future<void> enterKey(String key, String text) async {
        final finder = find.byKey(ValueKey(key));
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.enterText(finder, text);
        await tester.pumpAndSettle();
      }

      Future<void> dismissSnack() async {
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }

      await tapKey('reader-text-ocr-lang-ja');
      expect(store.getString(ReaderTextLabStore.ocrLangKey), 'ja');
      await tapKey('reader-text-script-rtl');
      expect(store.getString(ReaderTextLabStore.scriptKey), 'rtl');
      await tapKey('reader-text-confidence-high');
      expect(store.getString(ReaderTextLabStore.confidenceKey), 'high');
      await tapKey('reader-text-target-ja');
      expect(store.getString(ReaderTextLabStore.targetLangKey), 'ja');
      await tapKey('reader-text-tone-formal');
      expect(store.getString(ReaderTextLabStore.toneKey), 'formal');

      await tapKey('reader-text-toggle-denoise');
      expect(store.getBool(ReaderTextLabStore.denoiseKey), isFalse);
      await tapKey('reader-text-toggle-contrast');
      expect(store.getBool(ReaderTextLabStore.contrastKey), isTrue);
      await tapKey('reader-text-toggle-panels');
      expect(store.getBool(ReaderTextLabStore.detectPanelsKey), isFalse);
      await tapKey('reader-text-toggle-mask-sensitive');
      expect(store.getBool(ReaderTextLabStore.maskSensitiveKey), isFalse);
      await tapKey('reader-text-toggle-confidence-overlay');
      expect(store.getBool(ReaderTextLabStore.confidenceOverlayKey), isTrue);
      await tapKey('reader-text-cache-days-30');
      expect(store.getInt(ReaderTextLabStore.cacheDaysKey), 30);

      await tapKey('reader-text-padding-inc');
      expect(store.getInt(ReaderTextLabStore.regionPaddingKey), 9);
      await tapKey('reader-text-padding-dec');
      await tapKey('reader-text-padding-dec');
      expect(store.getInt(ReaderTextLabStore.regionPaddingKey), 7);
      await tapKey('reader-text-retry-inc');
      expect(store.getInt(ReaderTextLabStore.retryLimitKey), 3);
      await tapKey('reader-text-context-inc');
      expect(store.getInt(ReaderTextLabStore.contextPagesKey), 2);

      await tapKey('reader-text-toggle-preserve-names');
      expect(store.getBool(ReaderTextLabStore.preserveNamesKey), isFalse);
      await tapKey('reader-text-toggle-honorifics');
      expect(store.getBool(ReaderTextLabStore.keepHonorificsKey), isFalse);
      await tapKey('reader-text-toggle-glossary');
      expect(store.getBool(ReaderTextLabStore.glossaryEnabledKey), isFalse);
      await tapKey('reader-text-toggle-auto-translate');
      expect(store.getBool(ReaderTextLabStore.autoTranslateKey), isFalse);
      await tapKey('reader-text-toggle-translate-visible');
      expect(store.getBool(ReaderTextLabStore.translateVisibleKey), isTrue);
      await tapKey('reader-text-toggle-cache-translations');
      expect(
        store.getBool(ReaderTextLabStore.cacheTranslationsKey),
        isFalse,
      );
      await tapKey('reader-text-bilingual-translated');
      expect(store.getString(ReaderTextLabStore.bilingualKey), 'translated');
      await tapKey('reader-text-toggle-font-fit');
      expect(store.getBool(ReaderTextLabStore.fontFitKey), isFalse);
      await tapKey('reader-text-toggle-smart-breaks');
      expect(store.getBool(ReaderTextLabStore.smartBreaksKey), isFalse);
      expect(changed, greaterThan(0));

      await enterKey(
        'reader-text-glossary-field',
        'Hero = البطل\nHero = البطل\nbad line\nVillain = الشرير',
      );
      await tapKey('reader-text-glossary-apply');
      final glossary = ReaderTextLabStore.glossaryEntries(store);
      expect(glossary.length, 2);
      expect(glossary[0]['term'], 'Hero');
      expect(glossary[0]['translation'], 'البطل');
      expect(glossary[1]['term'], 'Villain');
      expect(
        store.getString(ReaderTextLabStore.glossaryKey),
        contains('Hero'),
      );
      expect(find.text('Glossary applied'), findsOneWidget);
      await dismissSnack();

      await enterKey('reader-text-skip-field', 'Kirito, Asuna\nKirito');
      expect(ReaderTextLabStore.doNotTranslateEntries(store), <String>[
        'Kirito',
        'Asuna',
      ]);

      await tapKey('reader-text-copy');
      expect(copied, isNotNull);
      expect(copied, contains('Reader text lab'));
      expect(copied, contains('OCR language: Japanese'));
      expect(copied, contains('Target language: Japanese'));
      expect(copied, contains('Tone: Formal'));
      expect(copied, contains('Glossary entries: 2'));
      expect(copied, contains('Do not translate: Kirito, Asuna'));
      expect(find.text('Text lab summary copied'), findsOneWidget);
      await dismissSnack();

      await tapKey('reader-text-reset');
      expect(ReaderTextLabStore.ocrLanguage(store), 'auto');
      expect(ReaderTextLabStore.script(store), 'auto');
      expect(ReaderTextLabStore.targetLanguage(store), 'en');
      expect(ReaderTextLabStore.tone(store), 'natural');
      expect(ReaderTextLabStore.denoise(store), isTrue);
      expect(ReaderTextLabStore.regionPadding(store), 8);
      expect(ReaderTextLabStore.retryLimit(store), 2);
      expect(ReaderTextLabStore.contextPages(store), 1);
      expect(ReaderTextLabStore.bilingualMode(store), 'both');
      expect(ReaderTextLabStore.glossaryEntries(store), isEmpty);
      expect(ReaderTextLabStore.doNotTranslateEntries(store), isEmpty);
      expect(store.getString('other_key'), 'keep');
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('reader-text-glossary-field')),
            )
            .controller
            ?.text,
        isEmpty,
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('reader-text-skip-field')),
            )
            .controller
            ?.text,
        isEmpty,
      );
      expect(find.text('Text lab reset'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
