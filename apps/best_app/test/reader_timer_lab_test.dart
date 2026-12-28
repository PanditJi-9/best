import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_timer_lab.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SharedPreferences> _mockPrefs(
  Map<String, Object> values,
) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

Media _media() => Media(
  ref: const SourceRef('test', 'reader-timer-fixture'),
  title: 'Timer manga',
  kind: MediaKind.manga,
  inLibrary: true,
);

void main() {
  group('ReaderTimerLabStore pure helpers', () {
    test('formatCountdown clamps, pads and caps', () {
      expect(ReaderTimerLabStore.formatCountdown(Duration.zero), '00:00');
      expect(
        ReaderTimerLabStore.formatCountdown(const Duration(seconds: -5)),
        '00:00',
      );
      expect(
        ReaderTimerLabStore.formatCountdown(const Duration(seconds: 65)),
        '01:05',
      );
      expect(
        ReaderTimerLabStore.formatCountdown(const Duration(minutes: 75)),
        '75:00',
      );
      expect(
        ReaderTimerLabStore.formatCountdown(const Duration(hours: 2)),
        '99:59',
      );
    });

    test('remainingUntil never goes negative', () {
      final now = DateTime(2026, 1, 1, 12);
      expect(
        ReaderTimerLabStore.remainingUntil(
          now.add(const Duration(seconds: 30)),
          now,
        ),
        const Duration(seconds: 30),
      );
      expect(
        ReaderTimerLabStore.remainingUntil(
          now.subtract(const Duration(seconds: 30)),
          now,
        ),
        Duration.zero,
      );
    });

    test('breakDue supports off and threshold', () {
      final start = DateTime(2026, 1, 1, 12);
      expect(
        ReaderTimerLabStore.breakDue(
          sessionStart: start,
          now: start.add(const Duration(minutes: 30)),
          breakMinutes: 0,
        ),
        isFalse,
      );
      expect(
        ReaderTimerLabStore.breakDue(
          sessionStart: start,
          now: start.add(const Duration(minutes: 4)),
          breakMinutes: 5,
        ),
        isFalse,
      );
      expect(
        ReaderTimerLabStore.breakDue(
          sessionStart: start,
          now: start.add(const Duration(minutes: 5)),
          breakMinutes: 5,
        ),
        isTrue,
      );
    });

    test('sessionProgress clamps within zero and one', () {
      final start = DateTime(2026, 1, 1, 12);
      expect(
        ReaderTimerLabStore.sessionProgress(
          sessionStart: start,
          now: start.add(const Duration(minutes: 10)),
          goalMinutes: 20,
        ),
        0.5,
      );
      expect(
        ReaderTimerLabStore.sessionProgress(
          sessionStart: start,
          now: start.subtract(const Duration(minutes: 1)),
          goalMinutes: 20,
        ),
        0,
      );
      expect(
        ReaderTimerLabStore.sessionProgress(
          sessionStart: start,
          now: start.add(const Duration(minutes: 90)),
          goalMinutes: 20,
        ),
        1,
      );
      expect(
        ReaderTimerLabStore.sessionProgress(
          sessionStart: start,
          now: start.add(const Duration(minutes: 10)),
          goalMinutes: 0,
        ),
        0,
      );
    });

    test('sleepEndsAt returns null when off', () {
      final start = DateTime(2026, 1, 1, 12);
      expect(
        ReaderTimerLabStore.sleepEndsAt(startedAt: start, sleepMinutes: 0),
        isNull,
      );
      expect(
        ReaderTimerLabStore.sleepEndsAt(startedAt: start, sleepMinutes: 15),
        DateTime(2026, 1, 1, 12, 15),
      );
    });
  });

  group('ReaderTimerLabStore persistence', () {
    test('defaults, setters, validation, clear and reset', () async {
      final store = await _mockPrefs(<String, Object>{});
      expect(ReaderTimerLabStore.goalMinutes(store), 20);
      expect(ReaderTimerLabStore.breakMinutes(store), 0);
      expect(ReaderTimerLabStore.sleepMinutes(store), 0);
      expect(ReaderTimerLabStore.dimOnSleep(store), isTrue);
      expect(ReaderTimerLabStore.pauseWhenHidden(store), isTrue);
      expect(ReaderTimerLabStore.showSessionChip(store), isTrue);
      expect(ReaderTimerLabStore.softBreakPrompt(store), isFalse);
      expect(ReaderTimerLabStore.autoMarkBreakAcknowledged(store), isFalse);

      await ReaderTimerLabStore.setGoalMinutes(store, 45);
      await ReaderTimerLabStore.setBreakMinutes(store, 15);
      await ReaderTimerLabStore.setSleepMinutes(store, 10);
      await ReaderTimerLabStore.setGoalMinutes(store, 17);
      await ReaderTimerLabStore.setDimOnSleep(store, false);
      await ReaderTimerLabStore.setPauseWhenHidden(store, false);
      await ReaderTimerLabStore.setShowSessionChip(store, false);
      await ReaderTimerLabStore.setSoftBreakPrompt(store, true);
      await ReaderTimerLabStore.setAutoMarkBreakAcknowledged(store, true);

      expect(ReaderTimerLabStore.goalMinutes(store), 45);
      expect(ReaderTimerLabStore.breakMinutes(store), 15);
      expect(ReaderTimerLabStore.sleepMinutes(store), 10);
      expect(ReaderTimerLabStore.dimOnSleep(store), isFalse);
      expect(ReaderTimerLabStore.pauseWhenHidden(store), isFalse);
      expect(ReaderTimerLabStore.showSessionChip(store), isFalse);
      expect(ReaderTimerLabStore.softBreakPrompt(store), isTrue);
      expect(ReaderTimerLabStore.autoMarkBreakAcknowledged(store), isTrue);
      expect(store.getInt('reader_timer_lab_goal_v1'), 45);
      expect(store.getInt('reader_timer_lab_break_v1'), 15);
      expect(store.getInt('reader_timer_lab_sleep_v1'), 10);

      await ReaderTimerLabStore.clear(store);
      expect(store.getString(ReaderTimerLabStore.goalKey), isNull);
      expect(store.getString(ReaderTimerLabStore.breakKey), isNull);
      expect(store.getString(ReaderTimerLabStore.sleepKey), isNull);
      expect(store.getString(ReaderTimerLabStore.dimOnSleepKey), isNull);
      expect(store.getString(ReaderTimerLabStore.autoMarkBreakKey), isNull);
      expect(ReaderTimerLabStore.goalMinutes(store), 20);
      expect(ReaderTimerLabStore.softBreakPrompt(store), isFalse);

      await ReaderTimerLabStore.setGoalMinutes(store, 60);
      await ReaderTimerLabStore.setSleepMinutes(store, 30);
      await ReaderTimerLabStore.resetAll(store);
      expect(ReaderTimerLabStore.goalMinutes(store), 20);
      expect(ReaderTimerLabStore.breakMinutes(store), 0);
      expect(ReaderTimerLabStore.sleepMinutes(store), 0);
      expect(ReaderTimerLabStore.dimOnSleep(store), isTrue);
      expect(ReaderTimerLabStore.pauseWhenHidden(store), isTrue);
      expect(ReaderTimerLabStore.showSessionChip(store), isTrue);
      expect(ReaderTimerLabStore.softBreakPrompt(store), isFalse);
      expect(ReaderTimerLabStore.autoMarkBreakAcknowledged(store), isFalse);
    });
  });

  testWidgets('sheet renders at 320x640 and persists chips, toggles, copy and reset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = await _mockPrefs(<String, Object>{});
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
            body: ReaderTimerLabSheet(
              media: _media(),
              onChanged: () => changed++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('reader-timer-lab-sheet')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('reader-timer-card')), findsOneWidget);
    expect(tester.takeException(), isNull);

    Future<void> tapKey(String key) async {
      final finder = find.byKey(ValueKey(key));
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tapKey('reader-timer-goal-30');
    expect(store.getInt(ReaderTimerLabStore.goalKey), 30);
    await tapKey('reader-timer-break-15');
    expect(store.getInt(ReaderTimerLabStore.breakKey), 15);
    await tapKey('reader-timer-sleep-5');
    expect(store.getInt(ReaderTimerLabStore.sleepKey), 5);

    await tapKey('reader-timer-toggle-dim');
    expect(store.getBool(ReaderTimerLabStore.dimOnSleepKey), isFalse);
    await tapKey('reader-timer-toggle-hidden');
    expect(store.getBool(ReaderTimerLabStore.pauseWhenHiddenKey), isFalse);
    await tapKey('reader-timer-toggle-chip');
    expect(store.getBool(ReaderTimerLabStore.showSessionChipKey), isFalse);
    await tapKey('reader-timer-toggle-soft');
    expect(store.getBool(ReaderTimerLabStore.softBreakPromptKey), isTrue);
    await tapKey('reader-timer-toggle-auto');
    expect(store.getBool(ReaderTimerLabStore.autoMarkBreakKey), isTrue);
    expect(changed, greaterThan(0));

    final copy = find.byKey(const ValueKey('reader-timer-copy'));
    await tester.ensureVisible(copy);
    await tester.pumpAndSettle();
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(copied, isNotNull);
    expect(copied, contains('Session timer lab'));
    expect(copied, contains('Session goal: 30 min'));
    expect(copied, contains('Sleep timer: 5 min'));
    expect(find.text('Timer summary copied'), findsOneWidget);

    expect(
      find.byKey(const ValueKey('reader-timer-reset')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('reader-timer-reset-all')),
      findsOneWidget,
    );
    final resetAction = find.byKey(
      const ValueKey('reader-timer-reset-all'),
    );
    await tester.ensureVisible(resetAction);
    await tester.pumpAndSettle();
    await tester.tap(resetAction);
    await tester.pumpAndSettle();
    expect(ReaderTimerLabStore.goalMinutes(store), 20);
    expect(ReaderTimerLabStore.breakMinutes(store), 0);
    expect(ReaderTimerLabStore.sleepMinutes(store), 0);
    expect(ReaderTimerLabStore.dimOnSleep(store), isTrue);
    expect(ReaderTimerLabStore.pauseWhenHidden(store), isTrue);
    expect(ReaderTimerLabStore.showSessionChip(store), isTrue);
    expect(ReaderTimerLabStore.softBreakPrompt(store), isFalse);
    expect(ReaderTimerLabStore.autoMarkBreakAcknowledged(store), isFalse);
    expect(find.text('Timer lab reset'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('timer card starts, ticks, pauses, resets and reports break/sleep', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = await _mockPrefs(<String, Object>{
      ReaderTimerLabStore.goalKey: 30,
      ReaderTimerLabStore.breakKey: 5,
      ReaderTimerLabStore.sleepKey: 10,
    });
    var now = DateTime(2026, 1, 1, 12);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: bestTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ReaderSessionTimerCard(clock: () => now)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-timer-card')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('reader-timer-remaining'))).data,
      '30:00',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('reader-timer-break'))).data,
      contains('05:00'),
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('reader-timer-sleep'))).data,
      contains('10:00'),
    );

    await tester.tap(find.byKey(const ValueKey('reader-timer-start')));
    await tester.pump();
    now = now.add(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('reader-timer-remaining'))).data,
      '29:50',
    );

    now = now.add(const Duration(minutes: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('reader-timer-break'))).data,
      contains('Break due'),
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('reader-timer-remaining'))).data,
      '24:50',
    );

    now = now.add(const Duration(minutes: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('reader-timer-sleep'))).data,
      contains('Sleep timer finished'),
    );

    await tester.tap(find.byKey(const ValueKey('reader-timer-pause')));
    await tester.pump();
    now = now.add(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 2));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('reader-timer-remaining'))).data,
      '19:50',
    );

    await tester.tap(find.byKey(const ValueKey('reader-timer-reset')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('reader-timer-remaining'))).data,
      '30:00',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('reader-timer-break'))).data,
      contains('05:00'),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
