import 'dart:async';

import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/meta/meta_models.dart';
import 'package:best_app/src/meta/meta_providers.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/screens/meta_search_screen.dart';
import 'package:best_data/best_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _anime = MetaWork(
  id: '1',
  source: MetaSource.anilist,
  title: 'Blue Echo',
  kind: MetaKind.anime,
  year: 2024,
  score: 8.4,
  scoreSource: 'AniList',
);

Widget _app(
  MemoryLibraryRepository repository,
  SharedPreferences preferences,
  Future<MetaSearchResults> Function(String) search,
) {
  return ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repository),
      preferencesProvider.overrideWithValue(preferences),
      metaSearchProvider.overrideWith((ref, query) => search(query)),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: const MetaSearchScreen(),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('debounce is ~260ms and submit remembers a trimmed query', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = await SharedPreferences.getInstance();
    final repository = MemoryLibraryRepository();
    final requested = <String>[];
    Future<MetaSearchResults> search(String query) async {
      requested.add(query);
      return MetaSearchResults(query: query, anime: const [_anime]);
    }
    await tester.pumpWidget(_app(repository, preferences, search));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '  Blue  ');
    await tester.pump(const Duration(milliseconds: 250));
    expect(requested, isEmpty);
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pumpAndSettle();
    expect(requested, ['Blue']);
    expect(find.text('Blue Echo'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '  Frieren  ');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(requested.last, 'Frieren');
    expect(
      preferences.getStringList('meta_search_history_v1'),
      ['Frieren'],
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await repository.close();
  });

  testWidgets('a late result for an older query is not shown', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = await SharedPreferences.getInstance();
    final repository = MemoryLibraryRepository();
    final pending = Completer<MetaSearchResults>();
    await tester.pumpWidget(
      _app(repository, preferences, (query) {
        if (query == 'Blue') return pending.future;
        return Future.value(MetaSearchResults(query: query));
      }),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Blue');
    await tester.pump(const Duration(milliseconds: 280));
    expect(find.byType(LinearProgressIndicator), findsWidgets);
    await tester.enterText(find.byType(TextField), 'Solo');
    await tester.pump(const Duration(milliseconds: 280));
    await tester.pumpAndSettle();
    expect(find.text('Blue Echo'), findsNothing);
    // Completing the abandoned query must not overwrite the newer search.
    pending.complete(
      const MetaSearchResults(
        query: 'Blue',
        anime: [_anime],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Blue Echo'), findsNothing);
    expect(find.text('No results'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await repository.close();
  });

  testWidgets('query and scroll offset survive the screen being recreated', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = await SharedPreferences.getInstance();
    final repository = MemoryLibraryRepository();
    final works = <MetaWork>[
      for (var i = 0; i < 30; i++)
        MetaWork(
          id: '$i',
          source: MetaSource.anilist,
          title: 'Result ${i.toString().padLeft(2, '0')}',
          kind: MetaKind.anime,
        ),
    ];
    Future<MetaSearchResults> search(String query) async =>
        MetaSearchResults(query: query, anime: works);

    await tester.pumpWidget(_app(repository, preferences, search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Blue');
    await tester.pump(const Duration(milliseconds: 280));
    await tester.pumpAndSettle();
    expect(find.text('Result 00'), findsOneWidget);

    final results = find.byType(ListView);
    await tester.drag(results, const Offset(0, -500));
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: results, matching: find.byType(Scrollable)),
    );
    final offset = scrollable.position.pixels;
    expect(offset, greaterThan(0));

    // Simulate returning from details after the route rebuilt the screen.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_app(repository, preferences, search));
    await tester.pumpAndSettle();
    expect(find.text('Blue'), findsOneWidget);
    // Offset is restored lower in the list, so row 00 lives in the cache
    // area above the viewport and is offstage to the default finder.
    expect(find.text('Result 00', skipOffstage: false), findsOneWidget);
    final restored = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(restored.position.pixels, closeTo(offset, 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await repository.close();
  });
}
