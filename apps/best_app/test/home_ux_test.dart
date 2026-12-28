import 'package:best_app/src/app.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

Future<void> _pumpHome(
  WidgetTester tester,
  MemoryLibraryRepository repository,
) async {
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
        sourceRegistryProvider.overrideWithValue(
          SourceRegistry.fixed([_Source()]),
        ),
      ],
      child: const BestApp(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('continue rail appears only with reading progress', (
    tester,
  ) async {
    final repository = MemoryLibraryRepository();
    final work = Media(
      ref: const SourceRef('test', 'blue'),
      title: 'Blue Echo',
      kind: MediaKind.manhwa,
      inLibrary: true,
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
      UnitProgress(unitId: unit.id, position: 4, total: 20, updatedAt: 5),
    );

    await _pumpHome(tester, repository);

    // Continue-reading rail was intentionally removed from Home per user UX request.
    expect(find.byKey(const ValueKey('home-continue-rail')), findsNothing);
    expect(find.byKey(ValueKey('home-continue-${work.id}')), findsNothing);
    expect(find.text('Pick up where you left off'), findsNothing);
    expect(find.byKey(const ValueKey('home-unified-search')), findsOneWidget);

    final empty = MemoryLibraryRepository();
    await _pumpHome(tester, empty);
    expect(find.byKey(const ValueKey('home-continue-rail')), findsNothing);
  });

  testWidgets('long press opens card actions and adds to the shelf', (
    tester,
  ) async {
    final repository = MemoryLibraryRepository();
    await repository.saveMedia(_fresh);
    await _pumpHome(tester, repository);

    await tester.longPress(find.text('A new story').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-card-actions')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-card-action-open')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home-card-action-download')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('home-card-action-shelf')));
    await tester.pumpAndSettle();
    final saved = await repository.mediaById(_fresh.id);
    expect(saved?.inLibrary, isTrue);
  });

  testWidgets('home cards mark a work with an active download', (tester) async {
    final repository = MemoryLibraryRepository();
    await repository.saveMedia(_fresh);
    await repository.saveDownload(
      DownloadTask(
        unitId: '${_fresh.id}::chapter-1',
        mediaId: _fresh.id,
        sourceId: _fresh.ref.sourceId,
        mediaUrl: _fresh.ref.url,
        unitUrl: 'chapter-1',
        mediaTitle: _fresh.title,
        unitTitle: 'Chapter 1',
        total: 10,
        completed: 4,
        status: DownloadStatus.queued,
        updatedAt: 10,
      ),
    );
    await _pumpHome(tester, repository);

    expect(find.textContaining('↓'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
