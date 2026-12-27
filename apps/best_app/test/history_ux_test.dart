import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/screens/history_screen.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Media _work(String key, {int lastOpenedAt = 0, bool inLibrary = false}) =>
    Media(
      ref: SourceRef('test', key),
      title: 'Work $key',
      kind: MediaKind.manga,
      inLibrary: inLibrary,
      lastOpenedAt: lastOpenedAt,
    );

Future<void> _pumpHistory(
  WidgetTester tester,
  MemoryLibraryRepository repository, {
  DateTime Function()? now,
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
        home: Scaffold(body: HistoryScreen(now: now)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 12, 26, 12);

  testWidgets('removing a history row offers undo that restores it', (
    tester,
  ) async {
    final repository = MemoryLibraryRepository();
    final work = _work(
      'removed',
      lastOpenedAt: DateTime(2026, 12, 26, 10).millisecondsSinceEpoch,
    );
    await repository.saveMedia(work);
    await _pumpHistory(tester, repository, now: () => now);
    expect(find.text(work.title), findsWidgets);

    await tester.tap(find.byKey(ValueKey('history-menu-${work.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from history').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove from history'));
    await tester.pumpAndSettle();

    expect(await repository.recent(), isEmpty);
    expect(find.widgetWithText(SnackBarAction, 'Undo'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    final restored = await repository.recent();
    expect(restored.map((media) => media.id), contains(work.id));
    expect(restored.single.lastOpenedAt, work.lastOpenedAt);
    expect(find.text(work.title), findsWidgets);
  });

  testWidgets('resetting reading progress offers undo that restores it', (
    tester,
  ) async {
    final repository = MemoryLibraryRepository();
    final work = _work(
      'reset',
      inLibrary: true,
      lastOpenedAt: DateTime(2026, 12, 26, 10).millisecondsSinceEpoch,
    );
    final unit = MediaUnit(
      mediaId: work.id,
      url: 'chapter-1',
      number: 1,
      title: 'Chapter 1',
      kind: UnitKind.chapter,
      pageCount: 20,
    );
    await repository.saveMedia(work);
    await repository.saveUnits([unit]);
    await repository.saveProgress(
      UnitProgress(
        unitId: unit.id,
        position: 4,
        total: 20,
        started: true,
        updatedAt: 5,
      ),
    );
    await _pumpHistory(tester, repository, now: () => now);

    await tester.tap(find.byKey(ValueKey('history-menu-${work.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset progress').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Reset progress'));
    await tester.pumpAndSettle();

    expect(await repository.progressFor(unit.id), isNull);
    expect(find.widgetWithText(SnackBarAction, 'Undo'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    final restored = await repository.progressFor(unit.id);
    expect(restored, isNotNull);
    expect(restored!.position, 4);
    expect(restored.total, 20);
    expect(restored.started, isTrue);
  });

  testWidgets('day labels roll over at midnight', (tester) async {
    final repository = MemoryLibraryRepository();
    final work = _work(
      'midnight',
      lastOpenedAt: DateTime(2026, 12, 26, 10).millisecondsSinceEpoch,
    );
    await repository.saveMedia(work);
    var current = DateTime(2026, 12, 26, 23, 59, 30);
    await _pumpHistory(tester, repository, now: () => current);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsNothing);

    current = DateTime(2026, 12, 27, 0, 0, 30);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();

    expect(find.text('Today'), findsNothing);
    expect(find.text('Yesterday'), findsOneWidget);
  });

  testWidgets('active filter badge exposes a labelled semantic node', (
    tester,
  ) async {
    final repository = MemoryLibraryRepository();
    final work = _work(
      'filter',
      lastOpenedAt: DateTime(2026, 12, 26, 10).millisecondsSinceEpoch,
    );
    await repository.saveMedia(work);
    await _pumpHistory(tester, repository, now: () => now);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(HistoryScreen)),
    );
    container
        .read(historyFilterProvider.notifier)
        .setKind(HistoryKindFilter.reading);
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Filter history · 1' &&
            widget.excludeSemantics,
      ),
      findsOneWidget,
    );
  });
}
