import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/screens/browse_screen.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PagedSource implements SourceAdapter {
  _PagedSource(this.pages);

  final List<List<Media>> pages;
  final List<int> requestedPages = <int>[];

  @override
  String get id => 'test';
  @override
  String get name => 'Test source';
  @override
  String get language => 'all';
  @override
  Future<Media> details(Media media) async => media;
  @override
  Future<List<Media>> popular({int page = 1}) async {
    requestedPages.add(page);
    return page >= 1 && page <= pages.length
        ? pages[page - 1]
        : const <Media>[];
  }

  @override
  Future<List<Media>> search(String query, {int page = 1}) =>
      popular(page: page);
  @override
  Future<List<MediaUnit>> units(Media media) async => [];
  @override
  Future<List<MediaResource>> resources(MediaUnit unit) async => [];
}

Media _media(
  String slug,
  String title,
  MediaKind kind, {
  double? rating,
  int? year,
}) => Media(
  ref: SourceRef('test', slug),
  title: title,
  kind: kind,
  rating: rating,
  year: year,
);

Future<_PagedSource> _pumpBrowse(
  WidgetTester tester, {
  String query = 'blue',
}) async {
  final source = _PagedSource([
    [
      _media('a', 'Manga A', MediaKind.manga, rating: 7, year: 2020),
      _media('b', 'Manhwa B', MediaKind.manhwa, rating: 9, year: 2019),
    ],
    [
      _media('c', 'Manga C', MediaKind.manga, rating: 8, year: 2022),
      _media('a', 'Manga A', MediaKind.manga, rating: 7, year: 2020),
    ],
  ]);
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final preferences = await SharedPreferences.getInstance();
  final repository = MemoryLibraryRepository();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await repository.close();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repository),
        preferencesProvider.overrideWithValue(preferences),
        sourceRegistryProvider.overrideWithValue(
          SourceRegistry.fixed([source]),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: BrowseScreen(initialSourceId: 'test', initialQuery: query),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return source;
}

List<String> _cardTitles(WidgetTester tester) => [
  for (final card in tester.widgetList<MediaCard>(find.byType(MediaCard)))
    card.title,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('kind chips only list present kinds and filter the grid', (
    tester,
  ) async {
    await _pumpBrowse(tester);
    expect(find.byKey(const ValueKey('browse-filter-manga')), findsOneWidget);
    expect(find.byKey(const ValueKey('browse-filter-manhwa')), findsOneWidget);
    expect(find.byKey(const ValueKey('browse-filter-anime')), findsNothing);
    expect(find.text('Manga 1'), findsOneWidget);
    expect(find.text('Manhwa 1'), findsOneWidget);
    expect(_cardTitles(tester), ['Manga A', 'Manhwa B']);

    await tester.tap(find.byKey(const ValueKey('browse-filter-manhwa')));
    await tester.pumpAndSettle();
    expect(_cardTitles(tester), ['Manhwa B']);
    final chip = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('browse-filter-manhwa')),
    );
    expect(chip.selected, isTrue);

    await tester.tap(find.byKey(const ValueKey('browse-filter-all')));
    await tester.pumpAndSettle();
    expect(_cardTitles(tester), ['Manga A', 'Manhwa B']);
  });

  testWidgets('sort reorders results and query change resets filters', (
    tester,
  ) async {
    await _pumpBrowse(tester);
    await tester.tap(find.byKey(const ValueKey('browse-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Top rated'));
    await tester.pumpAndSettle();
    expect(_cardTitles(tester), ['Manhwa B', 'Manga A']);

    await tester.tap(find.byKey(const ValueKey('browse-filter-manga')));
    await tester.pumpAndSettle();
    expect(_cardTitles(tester), ['Manga A']);

    await tester.enterText(find.byType(TextField), 'red');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(_cardTitles(tester), ['Manga A', 'Manhwa B']);
    final all = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('browse-filter-all')),
    );
    expect(all.selected, isTrue);
  });

  testWidgets('load more appends new works, dedupes, and ends on empty page', (
    tester,
  ) async {
    final source = await _pumpBrowse(tester);
    expect(find.text('Manga C'), findsNothing);

    final grid = find.byType(CustomScrollView);
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('browse-load-more')),
      grid,
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('browse-load-more')));
    await tester.pumpAndSettle();
    expect(source.requestedPages, [1, 2]);
    expect(find.text('Manga C'), findsWidgets);
    expect(
      find.byWidgetPredicate(
        (w) => w is Text && w.data == 'Manga A' && w.maxLines == 2,
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is Text && w.data == 'Manga 2' && w.maxLines == 2,
      ),
      findsOneWidget,
    );

    await tester.dragUntilVisible(
      find.byKey(const ValueKey('browse-load-more')),
      grid,
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('browse-load-more')));
    await tester.pumpAndSettle();
    expect(source.requestedPages, [1, 2, 3]);
    expect(find.byKey(const ValueKey('browse-load-more')), findsNothing);
  });
}
