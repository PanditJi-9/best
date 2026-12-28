import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_perf_lab.dart';
import 'package:best_app/src/reader/reader_perf_monitor.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SharedPreferences> _prefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ReaderFrameStats', () {
    test('empty input returns idle zero stats', () {
      final ReaderFrameStats stats = ReaderFrameStats.fromDurations(
        const <double>[],
      );
      expect(stats.sampleCount, 0);
      expect(stats.averageMs, 0);
      expect(stats.p95Ms, 0);
      expect(stats.fps, 0);
      expect(stats.slowFrameCount, 0);
      expect(stats.verdict, ReaderFrameStats.verdictIdle);
      expect(stats.summary, contains('--'));
    });

    test('filters negative, NaN and infinite samples', () {
      final ReaderFrameStats stats = ReaderFrameStats.fromDurations(<double>[
        10,
        -4,
        double.nan,
        double.infinity,
        20,
      ]);
      expect(stats.sampleCount, 2);
      expect(stats.averageMs, 15);
      expect(stats.fps, closeTo(66.666, 0.01));
      expect(stats.p95Ms, 20);
      expect(stats.slowFrameCount, 0);
      expect(stats.verdict, ReaderFrameStats.verdictWarn);
      expect(
        ReaderFrameStats.fromDurations(
          <double>[10, -4, double.nan, 20],
          budgetMs: 24,
        ).verdict,
        ReaderFrameStats.verdictOk,
      );
    });

    test('p95 and slow counts respect budget and threshold', () {
      final ReaderFrameStats warn = ReaderFrameStats.fromDurations(
        List<double>.filled(18, 10) + <double>[40, 40, 40],
        budgetMs: 16,
        slowThresholdMs: 33,
      );
      expect(warn.sampleCount, 21);
      expect(warn.p95Ms, 40);
      expect(warn.slowFrameCount, 3);
      expect(warn.verdict, ReaderFrameStats.verdictSlow);

      final ReaderFrameStats ok = ReaderFrameStats.fromDurations(
        List<double>.filled(8, 16),
        budgetMs: 16,
        slowThresholdMs: 33,
      );
      expect(ok.verdict, ReaderFrameStats.verdictOk);
      expect(ok.slowFrameCount, 0);
      expect(ok.summary, contains('fps'));
    });

    test('all-zero durations avoid division by zero', () {
      final ReaderFrameStats stats = ReaderFrameStats.fromDurations(
        <double>[0, 0],
      );
      expect(stats.averageMs, 0);
      expect(stats.fps, 0);
      expect(stats.verdict, ReaderFrameStats.verdictOk);
    });
  });

  group('ReaderPerfOverlay', () {
    testWidgets('stays hidden by default and schedules no timers', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final SharedPreferences store = await _prefs(<String, Object>{});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [preferencesProvider.overrideWithValue(store)],
          child: MaterialApp(
            theme: bestTheme(Brightness.dark),
            home: const Scaffold(
              body: Stack(children: <Widget>[ReaderPerfOverlay()]),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('reader-perf-overlay')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('shows a compact chip when the lab pref is enabled', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final SharedPreferences store = await _prefs(<String, Object>{
        ReaderPerfLabStore.frameOverlayKey: true,
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [preferencesProvider.overrideWithValue(store)],
          child: MaterialApp(
            theme: bestTheme(Brightness.dark),
            home: const Scaffold(
              body: Stack(children: <Widget>[ReaderPerfOverlay()]),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const ValueKey('reader-perf-overlay')),
        findsOneWidget,
      );
      expect(find.byType(IgnorePointer), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
