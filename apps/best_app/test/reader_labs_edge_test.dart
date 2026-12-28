import 'package:best_app/src/reader/reader_cleanup_lab.dart';
import 'package:best_app/src/reader/reader_gesture_lab.dart';
import 'package:best_app/src/reader/reader_nav_lab.dart';
import 'package:best_app/src/reader/reader_page_lab.dart';
import 'package:best_app/src/reader/reader_perf_lab.dart';
import 'package:best_app/src/reader/reader_text_lab.dart';
import 'package:best_app/src/reader/reader_timer_lab.dart';
import 'package:best_app/src/reader/reader_typography_lab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SharedPreferences> _prefs(Map<String, Object> initial) async {
  SharedPreferences.setMockInitialValues(initial);
  return SharedPreferences.getInstance();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ReaderPageLabStore edge cases', () {
    test('invalid persisted values fall back to defaults', () async {
      final SharedPreferences store = await _prefs(<String, Object>{
        ReaderPageLabStore.speedKey: 'warp',
        ReaderPageLabStore.transitionKey: 'spin',
      });
      expect(ReaderPageLabStore.speed(store), ReaderPageLabStore.defaultSpeed);
      expect(
        ReaderPageLabStore.transition(store),
        ReaderPageLabStore.defaultTransition,
      );
    });

    test('clampAutoScroll handles non-finite and out-of-range input', () {
      expect(
        ReaderPageLabStore.clampAutoScroll(double.nan),
        ReaderPageLabStore.defaultAutoScrollSpeed,
      );
      expect(
        ReaderPageLabStore.clampAutoScroll(double.infinity),
        ReaderPageLabStore.defaultAutoScrollSpeed,
      );
      expect(
        ReaderPageLabStore.clampAutoScroll(-5),
        ReaderPageLabStore.autoScrollSlow,
      );
      expect(
        ReaderPageLabStore.clampAutoScroll(50),
        ReaderPageLabStore.autoScrollTurbo,
      );
    });

    test('transitionDuration respects reduce motion and speed', () async {
      final SharedPreferences slow = await _prefs(<String, Object>{
        ReaderPageLabStore.speedKey: ReaderPageLabStore.speedRelaxed,
      });
      expect(
        ReaderPageLabStore.transitionDuration(slow),
        const Duration(milliseconds: 360),
      );
      await ReaderPageLabStore.setReduceMotion(slow, true);
      expect(ReaderPageLabStore.transitionDuration(slow), Duration.zero);
      final SharedPreferences instant = await _prefs(<String, Object>{
        ReaderPageLabStore.speedKey: ReaderPageLabStore.speedInstant,
      });
      expect(ReaderPageLabStore.transitionDuration(instant), Duration.zero);
    });

    test('resetAll clears only its own keys', () async {
      final SharedPreferences store = await _prefs(<String, Object>{
        'foreign_key': 'keep',
        ReaderPageLabStore.speedKey: ReaderPageLabStore.speedFast,
        ReaderPageLabStore.reduceMotionKey: true,
      });
      await ReaderPageLabStore.resetAll(store);
      expect(store.getString('foreign_key'), 'keep');
      expect(store.containsKey(ReaderPageLabStore.speedKey), isFalse);
      expect(store.containsKey(ReaderPageLabStore.reduceMotionKey), isFalse);
    });
  });

  group('ReaderGestureLabStore edge cases', () {
    test('invalid persisted values are clamped safely', () async {
      final SharedPreferences store = await _prefs(<String, Object>{
        ReaderGestureLabStore.tapZoneSizeKey: 'giant',
        ReaderGestureLabStore.zoomStepKey: 99.0,
        ReaderGestureLabStore.longPressKey: 'explode',
      });
      expect(
        ReaderGestureLabStore.tapZoneSizeName(store),
        ReaderGestureLabStore.tapStandard,
      );
      expect(ReaderGestureLabStore.zoomStep(store), 2.5);
      expect(
        ReaderGestureLabStore.longPressActionName(store),
        ReaderGestureLabStore.longMenu,
      );
    });

    test('clamp helpers handle bounds', () {
      expect(
        ReaderGestureLabStore.clampSensitivity('turbo'),
        ReaderGestureLabStore.sensMedium,
      );
      expect(
        ReaderGestureLabStore.clampTapZoneSize('wide'),
        ReaderGestureLabStore.tapWide,
      );
      expect(ReaderGestureLabStore.clampZoomStep(1.4), 1.5);
      expect(ReaderGestureLabStore.clampZoomStep(2.4), 2.5);
      expect(ReaderGestureLabStore.clampZoomStep(2.2), 2.0);
    });

    test('resetAll clears only its own keys', () async {
      final SharedPreferences store = await _prefs(<String, Object>{
        'other': 7,
        ReaderGestureLabStore.invertHKey: true,
        ReaderGestureLabStore.hapticKey: false,
      });
      await ReaderGestureLabStore.resetAll(store);
      expect(store.getInt('other'), 7);
      expect(store.containsKey(ReaderGestureLabStore.invertHKey), isFalse);
      expect(store.containsKey(ReaderGestureLabStore.hapticKey), isFalse);
    });
  });

  group('ReaderTimerLabStore edge cases', () {
    test('invalid stored choices fall back and reset keeps foreign keys', () async {
      final SharedPreferences store = await _prefs(<String, Object>{
        ReaderTimerLabStore.goalKey: 7,
        ReaderTimerLabStore.breakKey: 99,
        ReaderTimerLabStore.sleepKey: -1,
        'foreign': 'keep',
      });
      expect(
        ReaderTimerLabStore.goalMinutes(store),
        ReaderTimerLabStore.defaultGoalMinutes,
      );
      expect(
        ReaderTimerLabStore.breakMinutes(store),
        ReaderTimerLabStore.defaultBreakMinutes,
      );
      expect(
        ReaderTimerLabStore.sleepMinutes(store),
        ReaderTimerLabStore.defaultSleepMinutes,
      );
      await ReaderTimerLabStore.setGoalMinutes(store, 15);
      expect(
        ReaderTimerLabStore.goalMinutes(store),
        ReaderTimerLabStore.defaultGoalMinutes,
      );
      await ReaderTimerLabStore.setGoalMinutes(store, 45);
      expect(ReaderTimerLabStore.goalMinutes(store), 45);
      await ReaderTimerLabStore.resetAll(store);
      expect(
        ReaderTimerLabStore.goalMinutes(store),
        ReaderTimerLabStore.defaultGoalMinutes,
      );
      expect(store.getString('foreign'), 'keep');
    });
  });

  group('ReaderTypographyStore edge cases', () {
    test('corrupt or wrong-typed profiles fall back to defaults', () async {
      final SharedPreferences corrupt = await _prefs(<String, Object>{
        ReaderTypographyStore.profileKey: '{not-json',
      });
      final ReaderTypoProfile first = ReaderTypographyStore.loadProfile(
        corrupt,
      );
      expect(first.fontScale, ReaderTypoProfile.defaults.fontScale);
      expect(first.opacity, ReaderTypoProfile.defaults.opacity);
      final SharedPreferences wrong = await _prefs(<String, Object>{
        ReaderTypographyStore.profileKey: '"just-a-string"',
      });
      final ReaderTypoProfile second = ReaderTypographyStore.loadProfile(
        wrong,
      );
      expect(second.fontScale, ReaderTypoProfile.defaults.fontScale);
    });

    test('out-of-range fields are clamped on load', () async {
      final SharedPreferences store = await _prefs(<String, Object>{
        ReaderTypographyStore.profileKey:
            '{"version":1,"fontScale":99,"opacity":-2,"unknown":true}',
      });
      final ReaderTypoProfile profile = ReaderTypographyStore.loadProfile(
        store,
      );
      expect(profile.fontScale, inInclusiveRange(0.8, 1.6));
      expect(profile.opacity, inInclusiveRange(0.4, 1.0));
    });
  });

  group('ReaderPerfLabStore edge cases', () {
    test('invalid persisted choices fall back safely', () async {
      final SharedPreferences store = await _prefs(<String, Object>{
        ReaderPerfLabStore.frameBudgetKey: 999,
        ReaderPerfLabStore.imageFormatKey: 'bmp',
        ReaderPerfLabStore.thumbnailQualityKey: 'ultra',
      });
      expect(
        ReaderPerfLabStore.frameBudgetMs(store),
        ReaderPerfLabStore.defaultFrameBudgetMs,
      );
      expect(
        ReaderPerfLabStore.imageFormat(store),
        ReaderPerfLabStore.defaultImageFormat,
      );
      expect(
        ReaderPerfLabStore.thumbnailQuality(store),
        ReaderPerfLabStore.defaultThumbnailQuality,
      );
      await ReaderPerfLabStore.resetAll(store);
      expect(
        ReaderPerfLabStore.frameBudgetMs(store),
        ReaderPerfLabStore.defaultFrameBudgetMs,
      );
    });

    test('budgetVerdict handles boundary values', () {
      expect(
        ReaderPerfLabStore.budgetVerdict(16, budgetMs: 16, slowThresholdMs: 80),
        'ok',
      );
      expect(
        ReaderPerfLabStore.budgetVerdict(80, budgetMs: 16, slowThresholdMs: 80),
        'warn',
      );
      expect(
        ReaderPerfLabStore.budgetVerdict(81, budgetMs: 16, slowThresholdMs: 80),
        'slow',
      );
    });
  });

  group('ReaderNavLabStore edge cases', () {
    test('page helpers clamp empty and out-of-range pages', () {
      expect(ReaderNavLabStore.pagePercent(0, 0), 100);
      expect(ReaderNavLabStore.pagePercent(5, 10), 50);
      expect(ReaderNavLabStore.pagePercent(99, 10), 100);
      expect(ReaderNavLabStore.clampPage(0, 10), 1);
      expect(ReaderNavLabStore.clampPage(99, 10), 10);
      expect(ReaderNavLabStore.clampPage(5, 0), 1);
      expect(ReaderNavLabStore.isMarkedRead(0, 0, 50), isTrue);
      expect(ReaderNavLabStore.isMarkedRead(9, 10, 90), isTrue);
      expect(ReaderNavLabStore.isMarkedRead(5, 10, 90), isFalse);
    });
  });

  group('ReaderTextLabStore edge cases', () {
    test('glossary sanitisation trims, dedupes and drops empties', () {
      final List<Map<String, String>> clean = ReaderTextLabStore
          .sanitizeGlossary(<Map<String, String>>[
            <String, String>{'term': '  Hero ', 'translation': ' بطل '},
            <String, String>{
              'term': 'hero',
              'translation': 'duplicate',
            },
            <String, String>{'term': '   ', 'translation': 'x'},
            <String, String>{'term': 'x', 'translation': '  '},
          ]);
      expect(clean.length, 1);
      expect(clean.first['term'], 'Hero');
      expect(clean.first['translation'], 'بطل');
    });

    test('invalid JSON yields empty helpers and reset keeps foreign keys', () async {
      final SharedPreferences store = await _prefs(<String, Object>{
        ReaderTextLabStore.glossaryKey: '{bad',
        ReaderTextLabStore.skipListKey: '["Hero","","hero","Villain"]',
        'foreign': 'keep',
      });
      expect(ReaderTextLabStore.glossaryEntries(store), isEmpty);
      expect(
        ReaderTextLabStore.doNotTranslateEntries(store),
        <String>['Hero', 'Villain'],
      );
      await ReaderTextLabStore.resetAll(store);
      expect(store.getString('foreign'), 'keep');
      expect(store.containsKey(ReaderTextLabStore.glossaryKey), isFalse);
    });

    test('parseGlossaryText ignores malformed lines', () {
      final List<Map<String, String>> parsed = ReaderTextLabStore
          .parseGlossaryText('Hero = بطل\nno equals\n = x\nTerm=');
      expect(parsed.length, 1);
      expect(parsed.first['term'], 'Hero');
      expect(parsed.first['translation'], 'بطل');
    });
  });

  group('ReaderCleanupLabStore edge cases', () {
    test('normalizeTerm strips punctuation and optionally lowercases', () {
      expect(
        ReaderCleanupLabStore.normalizeTerm('  Hello, world!  '),
        'Hello world',
      );
      expect(
        ReaderCleanupLabStore.normalizeTerm(
          '  Hello, world!  ',
          lowercase: true,
        ),
        'hello world',
      );
      expect(ReaderCleanupLabStore.normalizeTerm('...'), '');
    });

    test('ankiTags splits, dedupes case-insensitively and trims', () {
      final List<String> tags = ReaderCleanupLabStore.ankiTags(
        'Kanji, kanji;#N5; novel\n',
      );
      expect(tags, <String>['Kanji', 'N5', 'novel']);
    });

    test('clear removes only its own keys', () async {
      final SharedPreferences store = await _prefs(<String, Object>{
        'foreign': 'keep',
        ReaderCleanupLabStore.ankiEnabledKey: false,
      });
      await ReaderCleanupLabStore.clear(store);
      expect(store.getString('foreign'), 'keep');
      expect(
        store.containsKey(ReaderCleanupLabStore.ankiEnabledKey),
        isFalse,
      );
    });
  });
}
