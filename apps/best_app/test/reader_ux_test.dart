import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/screens/reader_screen.dart';
import 'package:best_app/src/widgets/reader_gesture_viewport.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fixture {
  const _Fixture(this.repository, this.units);

  final MemoryLibraryRepository repository;
  final List<MediaUnit> units;
}

Future<_Fixture> _openReader(
  WidgetTester tester, {
  int pages = 8,
  int initialPage = 0,
  Map<String, Object> preferences = const {},
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(preferences);
  final store = await SharedPreferences.getInstance();
  final repository = MemoryLibraryRepository();
  final media = Media(
    ref: const SourceRef('test', 'reader-ux-fixture'),
    title: 'A quiet place to read manga',
    kind: MediaKind.manga,
    inLibrary: true,
  );
  final units = [
    for (var chapter = 1; chapter <= 3; chapter++)
      MediaUnit(
        mediaId: media.id,
        url: 'chapter-$chapter',
        number: chapter.toDouble(),
        title: 'Chapter $chapter',
        kind: UnitKind.chapter,
        pageCount: pages,
      ),
  ];
  await repository.saveMedia(media);
  await repository.saveUnits(units);
  if (initialPage > 0) {
    await repository.saveProgress(
      UnitProgress(
        unitId: units.first.id,
        position: initialPage,
        total: pages,
        updatedAt: 1,
      ),
    );
  }
  final container = ProviderContainer(
    overrides: [
      repositoryProvider.overrideWithValue(repository),
      preferencesProvider.overrideWithValue(store),
      readerProvider.overrideWith((ref, key) async {
        final unit = units.firstWhere((unit) => unit.url == key.unitUrl);
        return ReaderData(
          media: media,
          unit: unit,
          units: units,
          resources: [
            for (var page = 0; page < pages; page++)
              SyntheticPage(page, 'Scan ${page + 1}'),
          ],
          progress: await repository.progressFor(unit.id),
        );
      }),
    ],
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await repository.close();
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: bestTheme(Brightness.dark),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const ReaderScreen(
          sourceId: 'test',
          url: 'reader-ux-fixture',
          unitUrl: 'chapter-1',
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Fixture(repository, units);
}

Future<void> _pinch(WidgetTester tester, double factor) async {
  final center = tester.getCenter(find.byType(ReaderGestureViewport));
  final first = await tester.startGesture(
    center - const Offset(40, 0),
    pointer: 11,
  );
  final second = await tester.startGesture(
    center + const Offset(40, 0),
    pointer: 12,
  );
  await tester.pump();
  await first.moveTo(center - Offset(40 * factor, 0));
  await second.moveTo(center + Offset(40 * factor, 0));
  await tester.pump();
  await second.up();
  await first.up();
  await tester.pumpAndSettle();
}

ReaderGestureViewportState _viewport(WidgetTester tester) => tester
    .state<ReaderGestureViewportState>(find.byType(ReaderGestureViewport));

void main() {
  testWidgets('a zoomed edge tap explains once how to turn pages again', (
    tester,
  ) async {
    await _openReader(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ReaderScreen)),
    );
    final center = tester.getCenter(find.byType(ReaderGestureViewport));

    await _pinch(tester, 2);
    expect(_viewport(tester).scale, closeTo(2, 0.01));

    await tester.tapAt(Offset(12, center.dy));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text(l10n.readerZoomedTapHint), findsOneWidget);

    await tester.tap(find.text(l10n.readerZoomReset));
    await tester.pumpAndSettle();
    expect(_viewport(tester).scale, closeTo(1, 0.01));

    // The hint is a one-time courtesy per reader session.
    await _pinch(tester, 2);
    await tester.tapAt(Offset(12, center.dy));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text(l10n.readerZoomedTapHint), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scrubber jump offers undo back to the previous page', (
    tester,
  ) async {
    final fixture = await _openReader(tester, initialPage: 1);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ReaderScreen)),
    );
    final controls = find.ancestor(
      of: find.byKey(const ValueKey('reader-controls')),
      matching: find.byType(AnimatedOpacity),
    );
    if (tester.widget<AnimatedOpacity>(controls).opacity == 0) {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tapAt(
        tester.getCenter(find.byType(ReaderGestureViewport)),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }
    final slider = find.byKey(const ValueKey('reader-progress-slider'));
    final rect = tester.getRect(slider);
    final trackWidth = rect.width - 44;
    final gesture = await tester.startGesture(
      Offset(rect.left + 22 + trackWidth / 7, rect.center.dy),
    );
    await tester.pump();
    await gesture.moveTo(
      Offset(rect.left + 22 + trackWidth * 0.65, rect.center.dy),
    );
    await tester.pump();
    final preview = tester.widget<Slider>(slider).value.round() - 1;
    expect(preview, greaterThan(1));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      tester.widget<PageView>(find.byType(PageView)).controller!.page,
      closeTo(preview.toDouble(), 0.01),
    );
    expect(find.text(l10n.readerBackToPage(2)), findsOneWidget);

    await tester.tap(find.text(l10n.undo));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PageView>(find.byType(PageView)).controller!.page,
      closeTo(1, 0.01),
    );
    expect(
      (await fixture.repository.progressFor(fixture.units.first.id))!.position,
      1,
    );
    expect(tester.takeException(), isNull);
  });
}
