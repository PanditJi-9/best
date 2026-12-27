import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:best_app/src/app.dart';
import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/meta/meta_models.dart';
import 'package:best_app/src/meta/meta_providers.dart';
import 'package:best_app/src/navigation.dart';
import 'package:best_app/src/network.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/screens/meta_search_screen.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _work = Media(
  ref: const SourceRef('test', 'blue'),
  title: 'Blue Echo',
  kind: MediaKind.manhwa,
  inLibrary: true,
  addedAt: 1,
  lastOpenedAt: 2,
);

final _fresh = Media(
  ref: const SourceRef('test', 'fresh'),
  title: 'A new story',
  kind: MediaKind.manhwa,
);

class _Source implements SourceAdapter {
  @override
  String get id => 'test';
  @override
  String get name => 'Test source';
  @override
  String get language => 'all';
  @override
  Future<List<Media>> popular({int page = 1}) async => [_fresh];
  @override
  Future<List<Media>> search(String query, {int page = 1}) async => [_fresh];
  @override
  Future<Media> details(Media media) async => media;
  @override
  Future<List<MediaUnit>> units(Media media) async => [];
  @override
  Future<List<MediaResource>> resources(MediaUnit unit) async => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    WidgetController.hitTestWarningShouldBeFatal = true;
    for (final font in [
      (
        BestFonts.text,
        'packages/best_ui/assets/fonts/IBMPlexSansArabic-Regular.ttf',
      ),
      (BestFonts.display, 'packages/best_ui/assets/fonts/Amiri-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(font.$1)..addFont(rootBundle.load(font.$2))).load();
    }
  });

  final capture = GlobalKey();
  void viewport(WidgetTester tester, {double width = 390}) {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> image(WidgetTester tester, String name) async {
    await tester.pump();
    await tester.runAsync(() async {
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final rendered = await boundary.toImage();
      final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
      rendered.dispose();
      await Directory('build').create(recursive: true);
      await File('build/redesign-$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  Future<void> openSearch(
    WidgetTester tester, {
    required Future<MetaSearchResults> Function(String) search,
    bool local = true,
    String locale = 'en',
    double width = 390,
  }) async {
    viewport(tester, width: width);
    final repository = MemoryLibraryRepository();
    if (local) await repository.saveMedia(_work);
    final router = GoRouter(
      initialLocation: Routes.metaSearch,
      routes: [
        GoRoute(
          path: Routes.metaSearch,
          builder: (context, state) => const MetaSearchScreen(),
        ),
        GoRoute(
          path: Routes.browse,
          builder: (_, state) => Scaffold(
            body: Text('Forwarded: ${state.uri.queryParameters['q']}'),
          ),
        ),
      ],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      await repository.close();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repository),
          metaSearchProvider.overrideWith((ref, query) => search(query)),
        ],
        child: RepaintBoundary(
          key: capture,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: bestTheme(Brightness.dark),
            locale: Locale(locale),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            routerConfig: router,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Blue');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
  }

  testWidgets(
    'local shelf and source forwarding survive online loading and failure',
    (tester) async {
      final pending = Completer<MetaSearchResults>();
      await openSearch(tester, search: (_) => pending.future);
      expect(find.text('Blue Echo'), findsWidgets);
      expect(find.text('On your shelf'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await image(tester, 'search-loading-en');
      pending.completeError(StateError('Catalogue offline'));
      await tester.pumpAndSettle();
      expect(find.text('Blue Echo'), findsWidgets);
      expect(find.textContaining('Catalogue offline'), findsOneWidget);
      await tester.tap(find.text('Search your sources for “Blue”'));
      await tester.pumpAndSettle();
      expect(find.text('Forwarded: Blue'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty catalogue keeps named failures and source fallback at 320 RTL',
    (tester) async {
      await openSearch(
        tester,
        width: 320,
        locale: 'ar',
        local: false,
        search: (query) async => MetaSearchResults(
          query: query,
          failures: const {
            MetaSource.anilist: 'offline',
            MetaSource.hwa: 'timeout',
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('AniList'), findsWidgets);
      expect(find.textContaining('hwa.so'), findsWidgets);
      expect(
        Directionality.of(tester.element(find.byType(TextField))),
        TextDirection.rtl,
      );
      await image(tester, 'search-empty-ar-320');
      await tester.tap(find.text('ابحث في مصادرك عن «Blue»'));
      await tester.pumpAndSettle();
      expect(find.text('Forwarded: Blue'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('clearing or changing query never leaks previous local matches', (
    tester,
  ) async {
    await openSearch(tester, search: (q) async => MetaSearchResults(query: q));
    await tester.pumpAndSettle();
    expect(find.text('Blue Echo'), findsWidgets);
    await tester.enterText(find.byType(TextField), 'Missing');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(find.text('Blue Echo'), findsNothing);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.textContaining('Search your sources for'), findsNothing);
    expect(find.text('Blue Echo'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final locale in ['en', 'ar']) {
    testWidgets(
      '$locale front door, shelf, history and settings render coherently',
      (tester) async {
        viewport(tester, width: locale == 'ar' ? 320 : 390);
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        final repository = MemoryLibraryRepository();
        await repository.saveMedia(_work);
        final unit = MediaUnit(
          mediaId: _work.id,
          url: 'chapter-1',
          number: 1,
          title: 'Chapter 1',
          kind: UnitKind.chapter,
          pageCount: 20,
        );
        await repository.saveUnits([unit]);
        await repository.saveProgress(
          UnitProgress(unitId: unit.id, position: 4, total: 20, updatedAt: 1),
        );
        await repository.saveDownload(
          DownloadTask(
            unitId: unit.id,
            mediaId: _work.id,
            sourceId: 'test',
            mediaUrl: 'blue',
            unitUrl: unit.url,
            mediaTitle: _work.title,
            unitTitle: unit.title,
            status: DownloadStatus.done,
            completed: 20,
            total: 20,
            bytes: 1048576,
            updatedAt: 1,
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              repositoryProvider.overrideWithValue(repository),
              preferencesProvider.overrideWithValue(preferences),
              networkProvider.overrideWith(
                (ref) => Stream.value(NetworkKind.none),
              ),
              sourceRegistryProvider.overrideWithValue(
                SourceRegistry.fixed([_Source()]),
              ),
            ],
            child: RepaintBoundary(key: capture, child: const BestApp()),
          ),
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(BestApp)),
        );
        container.read(settingsProvider.notifier).setLanguage(locale);
        container
            .read(settingsProvider.notifier)
            .setThemeMode(locale == 'en' ? ThemeMode.dark : ThemeMode.light);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await repository.close();
        });
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(Scaffold).first),
        );
        // Home is the chosen source's catalogue, not a merged feed.
        expect(find.text(_fresh.title), findsWidgets);
        expect(
          find.byKey(const ValueKey('home-unified-search')).hitTestable(),
          findsOneWidget,
        );
        await image(tester, 'home-$locale');

        await tester.tap(find.text(l10n.navLibrary).last);
        await tester.pumpAndSettle();
        expect(find.text('Blue Echo'), findsWidgets);
        // The shelf is a shelf again: downloads have their own destination.
        expect(find.text(l10n.downloadsFinished), findsNothing);
        await image(tester, 'library-$locale');
        await tester.tap(find.byTooltip(l10n.libraryListView));
        await tester.pumpAndSettle();
        expect(preferences.getBool('library.grid'), isFalse);
        await image(tester, 'library-list-$locale');

        await tester.tap(find.text(l10n.navActivity).last);
        await tester.pumpAndSettle();
        expect(find.text(l10n.historyTitle), findsWidgets);
        expect(find.text('Blue Echo'), findsWidgets);
        await image(tester, 'history-$locale');

        await tester.tap(find.byKey(const ValueKey('activity-tab-downloads')));
        await tester.pumpAndSettle();
        // Everything is downloaded, so the recent Completed section lists it.
        expect(find.text(l10n.downloadsFinished), findsNothing);
        expect(find.text(l10n.downloadsEmptyTitle), findsNothing);
        expect(find.text(l10n.statusCompleted), findsOneWidget);
        expect(find.text('Chapter 1'), findsOneWidget);
        await image(tester, 'downloads-$locale');

        await tester.tap(find.text(l10n.navHome).last);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('home-settings')));
        await tester.pumpAndSettle();
        expect(find.text(l10n.settingsTitle), findsWidgets);
        await tester.dragUntilVisible(
          find.text(l10n.readerAutoAdvance),
          find.byType(CustomScrollView).last,
          const Offset(0, -300),
        );
        expect(find.text(l10n.readerAutoAdvance), findsOneWidget);
        await image(tester, 'settings-$locale');
        await tester.drag(
          find.byType(CustomScrollView).last,
          const Offset(0, 140),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        await tester.tap(find.text(l10n.navHome).last);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('home-unified-search')));
        await tester.pumpAndSettle();
        expect(find.text(l10n.searchEverything), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
