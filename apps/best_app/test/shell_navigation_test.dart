import 'package:best_app/src/app.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/screens/library_screen.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpApp(WidgetTester tester, LibraryRepository repository) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    // Keep the launch auto-refresh from scheduling its per-work background
    // delays while this test drives the shell.
    'library_last_refresh_at': DateTime.now().millisecondsSinceEpoch,
  });
  final preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repository),
        preferencesProvider.overrideWithValue(preferences),
      ],
      child: const BestApp(),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
  });
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('dock badges count unread updates and active downloads', (
    tester,
  ) async {
    final repository = MemoryLibraryRepository();
    final work = Media(
      ref: const SourceRef('test', 'blue-echo'),
      title: 'Blue Echo',
      kind: MediaKind.manhwa,
      inLibrary: true,
    );
    await repository.saveMedia(work);
    await repository.saveUnits([
      MediaUnit(
        mediaId: work.id,
        url: 'unit-1',
        number: 1,
        title: 'Chapter 1',
        kind: UnitKind.chapter,
        pageCount: 10,
        firstSeenAt: 20,
      ),
    ]);
    await repository.saveDownload(
      DownloadTask(
        unitId: '${work.id}::unit-2',
        mediaId: work.id,
        sourceId: work.ref.sourceId,
        mediaUrl: work.ref.url,
        unitUrl: 'unit-2',
        mediaTitle: work.title,
        unitTitle: 'Chapter 2',
        total: 10,
        status: DownloadStatus.queued,
        updatedAt: 20,
      ),
    );

    await _pumpApp(tester, repository);

    final updatesBadge = find.byKey(const ValueKey('nav-badge-updates'));
    final downloadsBadge = find.byKey(const ValueKey('nav-badge-downloads'));
    expect(updatesBadge, findsOneWidget);
    expect(downloadsBadge, findsOneWidget);
    expect(
      find.descendant(of: updatesBadge, matching: find.text('1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: downloadsBadge, matching: find.text('1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('re-tapping the active tab scrolls it back to the top', (
    tester,
  ) async {
    final repository = MemoryLibraryRepository();
    for (var i = 0; i < 30; i++) {
      await repository.saveMedia(
        Media(
          ref: SourceRef('test', 'work-$i'),
          title: 'Work ${i.toString().padLeft(2, '0')}',
          kind: MediaKind.manhwa,
          inLibrary: true,
        ),
      );
    }

    await _pumpApp(tester, repository);
    final navLibrary = find.descendant(
      of: find.byType(NavigationRail),
      matching: find.text('Library'),
    );
    await tester.tap(navLibrary);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final scrollView = find.descendant(
      of: find.byType(LibraryScreen),
      matching: find.byType(CustomScrollView),
    );
    final scrollable = find.descendant(
      of: scrollView,
      matching: find.byType(Scrollable),
    );
    expect(scrollable, findsOneWidget);
    final state = tester.state<ScrollableState>(scrollable);

    await tester.drag(scrollView, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(state.position.pixels, greaterThan(0));

    await tester.tap(navLibrary);
    await tester.pumpAndSettle();
    expect(state.position.pixels, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long-pressing the Home dock tab opens Settings', (tester) async {
    final repository = MemoryLibraryRepository();
    await _pumpApp(tester, repository);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Library'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Home'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
