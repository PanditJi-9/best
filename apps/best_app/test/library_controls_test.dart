import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/screens/library_screen.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Media _work(String title, {int lastOpenedAt = 0}) => Media(
  ref: SourceRef('test', title),
  title: title,
  kind: MediaKind.manga,
  inLibrary: true,
  lastOpenedAt: lastOpenedAt,
);

Future<SharedPreferences> _pumpLibrary(
  WidgetTester tester,
  MemoryLibraryRepository repository, {
  Map<String, Object> prefs = const <String, Object>{},
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'library.grid': false,
    ...prefs,
  });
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
        home: const Scaffold(body: LibraryScreen()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return preferences;
}

void main() {
  testWidgets('sort button shows the active sort and direction reverses it', (
    tester,
  ) async {
    final repository = MemoryLibraryRepository(
      seed: [
        _work('Alpha', lastOpenedAt: 100),
        _work('Beta', lastOpenedAt: 200),
      ],
    );
    final preferences = await _pumpLibrary(tester, repository);

    double top(String title) => tester.getTopLeft(find.text(title).last).dy;
    expect(top('Beta'), lessThan(top('Alpha')));

    await tester.tap(find.byKey(const ValueKey('library-sort')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('library-sort-option-title')), findsOne);

    await tester.tap(find.byKey(const ValueKey('library-sort-option-title')));
    await tester.pumpAndSettle();
    expect(top('Alpha'), lessThan(top('Beta')));

    await tester.tap(find.byKey(const ValueKey('library-sort-direction')));
    await tester.pumpAndSettle();
    expect(top('Beta'), lessThan(top('Alpha')));
    expect(preferences.getBool('library.sort_reversed'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('toolbar select button enters selection with visible controls', (
    tester,
  ) async {
    final repository = MemoryLibraryRepository(
      seed: [_work('Alpha'), _work('Beta')],
    );
    await _pumpLibrary(tester, repository);

    await tester.tap(find.byKey(const ValueKey('library-select')));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.byKey(const ValueKey('library-selection-all')), findsOne);
    expect(find.byKey(const ValueKey('library-selection-clear')), findsOne);

    await tester.tap(find.byKey(const ValueKey('library-selection-clear')));
    await tester.pumpAndSettle();
    expect(find.text('0 selected'), findsOneWidget);

    await tester.tap(find.text('Alpha').last);
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('library-selection-exit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('library-select')), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('library search trims, remembers and reuses recent queries', (
    tester,
  ) async {
    final repository = MemoryLibraryRepository(
      seed: [_work('Alpha'), _work('Beta')],
    );
    final preferences = await _pumpLibrary(tester, repository);

    await tester.tap(find.byTooltip('Search your library'));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('library-search'));
    await tester.enterText(field, '  Beta  ');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(preferences.getStringList('library_search_history_v1'), ['beta']);
    expect(find.text('Alpha'), findsNothing);

    await tester.tap(
      find.descendant(of: field, matching: find.byIcon(Icons.close)),
    );
    await tester.pumpAndSettle();
    final chip = find.byKey(const ValueKey('library-recent-search-beta'));
    expect(chip, findsOne);

    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsNothing);

    await tester.tap(
      find.descendant(of: field, matching: find.byIcon(Icons.close)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library-recent-clear')));
    await tester.pumpAndSettle();
    expect(preferences.getStringList('library_search_history_v1'), isEmpty);
    expect(
      find.byKey(const ValueKey('library-recent-search-beta')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
