import 'dart:io';

import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/screens/series_screen.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Source implements SourceAdapter {
  _Source(this.chapters);

  final List<MediaUnit> chapters;
  int unitCalls = 0;

  @override
  String get id => 'test';
  @override
  String get name => 'Test source';
  @override
  String get language => 'all';
  @override
  Future<Media> details(Media media) async => media;
  @override
  Future<List<Media>> popular({int page = 1}) async => [];
  @override
  Future<List<Media>> search(String query, {int page = 1}) async => [];
  @override
  Future<List<MediaUnit>> units(Media media) async {
    unitCalls++;
    return chapters;
  }
  @override
  Future<List<MediaResource>> resources(MediaUnit unit) async => const [
        SyntheticPage(0, 'First scan'),
      ];
}

class _FakeManager extends DownloadManager {
  _FakeManager(MemoryLibraryRepository repository, SourceRegistry registry)
      : this._(
          repository,
          registry,
          MockClient((_) async => throw StateError('No fetch in series UX test')),
        );

  _FakeManager._(this.repository, SourceRegistry registry, this.client)
      : super(
          repository: repository,
          registry: registry,
          client: client,
          root: Directory('/test/downloads'),
        );

  final MemoryLibraryRepository repository;
  final http.Client client;
  final enqueued = <MediaUnit>[];

  @override
  Future<DownloadTask> enqueue(Media media, MediaUnit unit) async {
    enqueued.add(unit);
    final task = DownloadTask(
      unitId: unit.id,
      mediaId: media.id,
      sourceId: media.ref.sourceId,
      mediaUrl: media.ref.url,
      unitUrl: unit.url,
      mediaTitle: media.title,
      unitTitle: unit.title,
      total: unit.pageCount > 0 ? unit.pageCount : 1,
      status: DownloadStatus.queued,
    );
    await repository.saveDownload(task);
    return task;
  }

  @override
  void dispose() {
    client.close();
    super.dispose();
  }
}

class _Env {
  _Env({
    required this.prefs,
    required this.repository,
    required this.media,
    required this.units,
    required this.source,
    required this.manager,
    required this.missing,
  });

  final SharedPreferences prefs;
  final MemoryLibraryRepository repository;
  final Media media;
  final List<MediaUnit> units;
  final _Source source;
  final _FakeManager manager;
  final bool missing;
}

class _Session {
  _Session(this.tester, this.container, this.router);

  final WidgetTester tester;
  final ProviderContainer container;
  final GoRouter router;
  bool _closed = false;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    container.dispose();
  }
}

Future<_Env> _setup({
  List<int> chapterNumbers = const [1, 2, 3],
  Map<int, int> inProgressPages = const {},
  Set<int> completed = const {},
  List<MediaUnit> Function(Media media)? storedBuilder,
  List<DownloadTask> Function(Media media, List<MediaUnit> units)?
      taskBuilder,
  bool missing = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final repository = MemoryLibraryRepository();
  addTearDown(repository.close);
  final media = Media(
    ref: const SourceRef('test', 'blue-echo'),
    title: 'Blue Echo',
    kind: MediaKind.manhwa,
    inLibrary: true,
    synopsis: 'A short, spoiler-free introduction.',
  );
  final units = [
    for (final number in chapterNumbers)
      MediaUnit(
        mediaId: media.id,
        url: 'chapter-$number',
        number: number.toDouble(),
        title: 'Chapter $number',
        kind: UnitKind.chapter,
        pageCount: 10,
      ),
  ];
  await repository.saveMedia(media);
  await repository.saveUnits(units.reversed);
  for (final unit in units) {
    final number = unit.number.toInt();
    if (completed.contains(number)) {
      await repository.saveProgress(UnitProgress(
        unitId: unit.id,
        position: 9,
        total: 10,
        completed: true,
        started: true,
        updatedAt: number,
      ));
    } else if (inProgressPages[number] != null) {
      await repository.saveProgress(UnitProgress(
        unitId: unit.id,
        position: inProgressPages[number]!,
        total: 10,
        started: true,
        updatedAt: number,
      ));
    }
  }
  final stored = storedBuilder?.call(media) ?? const <MediaUnit>[];
  if (stored.isNotEmpty) await repository.saveUnits(stored);
  final tasks = taskBuilder?.call(media, units) ?? const <DownloadTask>[];
  for (final task in tasks) {
    await repository.saveDownload(task);
  }
  final source = _Source(units);
  final manager = _FakeManager(repository, SourceRegistry.fixed([source]));
  return _Env(
    prefs: prefs,
    repository: repository,
    media: media,
    units: units,
    source: source,
    manager: manager,
    missing: missing,
  );
}

Future<_Session> _mount(WidgetTester tester, _Env env) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      preferencesProvider.overrideWithValue(env.prefs),
      repositoryProvider.overrideWithValue(env.repository),
      sourceRegistryProvider.overrideWithValue(
        SourceRegistry.fixed(env.missing ? [] : [env.source]),
      ),
      downloadManagerProvider.overrideWithValue(env.manager),
    ],
  );
  final router = GoRouter(
    initialLocation: '/series',
    routes: [
      GoRoute(
        path: '/series',
        builder: (context, state) => const SeriesScreen(
          sourceId: 'test',
          url: 'blue-echo',
        ),
      ),
      GoRoute(
        path: '/browse',
        builder: (context, state) => const Scaffold(body: Text('Browse source')),
      ),
      GoRoute(
        path: '/sources',
        builder: (context, state) =>
            const Scaffold(body: Text('Sources screen')),
      ),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: bestTheme(Brightness.dark),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Session(tester, container, router);
}

Future<_Session> _open(WidgetTester tester, _Env env) async {
  final session = await _mount(tester, env);
  addTearDown(session.close);
  return session;
}

Future<void> _scrollToTools(WidgetTester tester) async {
  final search = find.byKey(const ValueKey('series-unit-search'));
  await tester.scrollUntilVisible(
    search,
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

Future<void> _revealGapDownload(WidgetTester tester) async {
  final banner = find.byKey(const ValueKey('series-gaps'));
  await tester.ensureVisible(banner);
  await tester.pumpAndSettle();
  // Same reveal as the existing gap-banner test: the banner's top would sit
  // under the pinned app bar, so drag it back into the tappable body.
  await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 160));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('view preferences persist per work across leaving and reopening',
      (tester) async {
    final env = await _setup(
      chapterNumbers: const [1, 2, 3, 4],
      completed: const {1},
    );
    final first = await _open(tester, env);
    await _scrollToTools(tester);
    final row = find.byKey(ValueKey('series-unit-${env.units[1].id}'));
    final comfortableHeight = tester.getSize(row).height;

    await tester.tap(find.byTooltip('Sort chapters/episodes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Newest first').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('series-density-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Not finished'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(ValueKey('series-unit-${env.units.first.id}')),
      findsNothing,
    );
    final compactHeight = tester.getSize(row).height;
    expect(compactHeight, lessThan(comfortableHeight));
    expect(
      env.prefs
          .getKeys()
          .any((key) => key.contains(env.media.id) && key.contains('test')),
      isTrue,
    );

    await first.close();
    final second = await _mount(tester, env);
    addTearDown(second.close);
    await _scrollToTools(tester);

    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('series-density-toggle')),
          )
          .isSelected,
      isTrue,
    );
    expect(
      find.byKey(ValueKey('series-unit-${env.units.first.id}')),
      findsNothing,
    );
    expect(
      find.byKey(ValueKey('series-unit-${env.units[3].id}')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(
        find.byKey(ValueKey('series-unit-${env.units[3].id}')),
      ).dy,
      lessThan(
        tester.getTopLeft(
          find.byKey(ValueKey('series-unit-${env.units[1].id}')),
        ).dy,
      ),
    );
    expect(
      tester.getSize(
        find.byKey(ValueKey('series-unit-${env.units[1].id}')),
      ).height,
      compactHeight,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('chapter rows show page icon, read progress and download details',
      (tester) async {
    final env = await _setup(
      chapterNumbers: const [1, 2, 3],
      inProgressPages: const {2: 4},
      taskBuilder: (media, units) => [
        DownloadTask(
          unitId: units[0].id,
          mediaId: media.id,
          sourceId: 'test',
          mediaUrl: media.ref.url,
          unitUrl: units[0].url,
          mediaTitle: media.title,
          unitTitle: units[0].title,
          total: 10,
          completed: 10,
          bytes: 12000,
          status: DownloadStatus.done,
        ),
        DownloadTask(
          unitId: units[2].id,
          mediaId: media.id,
          sourceId: 'test',
          mediaUrl: media.ref.url,
          unitUrl: units[2].url,
          mediaTitle: media.title,
          unitTitle: units[2].title,
          total: 20,
          completed: 5,
          bytes: 2500,
          status: DownloadStatus.queued,
        ),
      ],
    );
    await _open(tester, env);
    await _scrollToTools(tester);
    final doneRow = find.byKey(ValueKey('series-unit-${env.units[0].id}'));
    final readingRow = find.byKey(ValueKey('series-unit-${env.units[1].id}'));
    final queuedRow = find.byKey(ValueKey('series-unit-${env.units[2].id}'));

    expect(
      find.descendant(of: doneRow, matching: find.textContaining('Downloaded')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: doneRow, matching: find.textContaining('11.7 KB')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: readingRow,
        matching: find.textContaining('Page 5 of 10'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: readingRow,
        matching: find.byIcon(Icons.description_outlined),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: queuedRow, matching: find.textContaining('Queued')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: queuedRow, matching: find.textContaining('2.4 KB')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: queuedRow,
        matching: find.byType(LinearProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('gap download opens source when missing chapters are not known',
      (tester) async {
    final env = await _setup(chapterNumbers: const [1, 2, 5]);
    await _open(tester, env);
    await _revealGapDownload(tester);
    await tester.tap(find.byKey(const ValueKey('series-gap-download')));
    await tester.pumpAndSettle();

    expect(find.text('Browse source'), findsOneWidget);
    expect(env.source.unitCalls, 1);
    expect(env.manager.enqueued, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('gap download queues locally stored missing chapters',
      (tester) async {
    final env = await _setup(
      chapterNumbers: const [1, 2, 5],
      storedBuilder: (media) => [
        MediaUnit(
          mediaId: media.id,
          url: 'chapter-3',
          number: 3,
          title: 'Chapter 3',
          kind: UnitKind.chapter,
          pageCount: 10,
        ),
      ],
    );
    await _open(tester, env);
    await _revealGapDownload(tester);
    await tester.tap(find.byKey(const ValueKey('series-gap-download')));
    await tester.pumpAndSettle();

    expect(env.manager.enqueued.map((unit) => unit.number), [3.0]);
    expect(find.textContaining('Added 1'), findsOneWidget);
    expect(env.source.unitCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('range selection marks chosen chapters as read',
      (tester) async {
    final env = await _setup(chapterNumbers: const [1, 2, 3, 4]);
    await _open(tester, env);
    await _scrollToTools(tester);
    await tester.tap(find.byKey(const ValueKey('series-range-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('series-unit-${env.units[1].id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('series-unit-${env.units[2].id}')));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('series-range-mark-read')));
    await tester.pumpAndSettle();

    expect(
      (await env.repository.progressFor(env.units[1].id))?.completed,
      isTrue,
    );
    expect(
      (await env.repository.progressFor(env.units[2].id))?.completed,
      isTrue,
    );
    expect(await env.repository.progressFor(env.units[0].id), isNull);
    expect(find.byKey(const ValueKey('series-range-mark-read')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('range selection queues chosen downloadable chapters',
      (tester) async {
    final env = await _setup(chapterNumbers: const [1, 2, 3]);
    await _open(tester, env);
    await _scrollToTools(tester);
    await tester.tap(find.byKey(const ValueKey('series-range-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('series-unit-${env.units[0].id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('series-unit-${env.units[2].id}')));
    await tester.pumpAndSettle();
    expect(find.text('3 selected'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('series-range-download')));
    await tester.pumpAndSettle();

    expect(env.manager.enqueued.map((unit) => unit.number), [1.0, 2.0, 3.0]);
    expect(find.byKey(const ValueKey('series-range-download')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
