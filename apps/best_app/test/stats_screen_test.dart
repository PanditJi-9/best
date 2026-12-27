import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/screens/stats_screen.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _key(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}'
    '-${date.day.toString().padLeft(2, '0')}';

Future<void> _pumpStats(
  WidgetTester tester,
  MemoryLibraryRepository repository, {
  required DateTime now,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final preferences = await SharedPreferences.getInstance();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await repository.close();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repository),
        preferencesProvider.overrideWithValue(preferences),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: StatsScreen(now: () => now),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 12, 26, 12);
  final yesterday = DateTime(2026, 12, 25, 12);

  testWidgets('heatmap selects a day and shows its pages, minutes and units', (
    tester,
  ) async {
    final repository = MemoryLibraryRepository();
    await repository.mergeActivity([
      DailyActivity(day: _key(now), pages: 12, minutes: 4, units: 1),
      DailyActivity(day: _key(yesterday), pages: 3, minutes: 7, units: 0),
    ]);
    await _pumpStats(tester, repository, now: now);

    expect(find.text('28-day activity heatmap'), findsOneWidget);
    final detail = find.byKey(const ValueKey('stats-heatmap-detail'));
    expect(detail, findsOneWidget);
    expect(
      find.descendant(of: detail, matching: find.text('Dec 26, 2026')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detail, matching: find.text('12')),
      findsOneWidget,
    );

    final yesterdayCell = find.byKey(
      const ValueKey('stats-heatmap-day-2026-12-25'),
    );
    expect(yesterdayCell, findsOneWidget);
    await tester.ensureVisible(yesterdayCell);
    await tester.pumpAndSettle();
    await tester.tap(yesterdayCell);
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: detail, matching: find.text('Dec 25, 2026')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detail, matching: find.text('3')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detail, matching: find.text('7')),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            (widget.properties.label ?? '').contains('Dec 25, 2026') &&
            (widget.properties.label ?? '').contains('3 pages'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('heatmap cells are 48dp tap targets with date and count labels', (
    tester,
  ) async {
    final repository = MemoryLibraryRepository();
    await repository.mergeActivity([
      DailyActivity(day: _key(now), pages: 5, minutes: 2, units: 0),
    ]);
    await _pumpStats(tester, repository, now: now);

    final cell = find.byKey(const ValueKey('stats-heatmap-day-2026-12-26'));
    expect(cell, findsOneWidget);
    expect(tester.getSize(cell), const Size(48, 48));
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.button == true &&
            (widget.properties.label ?? '').contains('Dec 26, 2026') &&
            (widget.properties.label ?? '').contains('5 pages'),
      ),
      findsOneWidget,
    );
  });
}
