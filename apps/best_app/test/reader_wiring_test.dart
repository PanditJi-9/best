import 'dart:convert';

import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_gesture_lab.dart';
import 'package:best_app/src/reader/reader_page_lab.dart';
import 'package:best_app/src/reader/reader_perf_lab.dart';
import 'package:best_app/src/reader/reader_timer_lab.dart';
import 'package:best_app/src/reader/reader_typography_lab.dart';
import 'package:best_app/src/screens/reader_screen.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _openReader(
  WidgetTester tester, {
  Map<String, Object> preferences = const <String, Object>{},
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(preferences);
  final SharedPreferences store = await SharedPreferences.getInstance();
  final MemoryLibraryRepository repository = MemoryLibraryRepository();
  final Media media = Media(
    ref: const SourceRef('test', 'reader-wiring-fixture'),
    title: 'Wiring manga',
    kind: MediaKind.manga,
    inLibrary: true,
  );
  final List<MediaUnit> units = <MediaUnit>[
    for (var chapter = 1; chapter <= 3; chapter++)
      MediaUnit(
        mediaId: media.id,
        url: 'chapter-$chapter',
        number: chapter.toDouble(),
        title: 'Chapter $chapter',
        kind: UnitKind.chapter,
        pageCount: 8,
      ),
  ];
  await repository.saveMedia(media);
  await repository.saveUnits(units);
  final ProviderContainer container = ProviderContainer(
    overrides: [
      repositoryProvider.overrideWithValue(repository),
      preferencesProvider.overrideWithValue(store),
      readerProvider.overrideWith((ref, key) async {
        final MediaUnit unit = units.firstWhere(
          (MediaUnit unit) => unit.url == key.unitUrl,
        );
        return ReaderData(
          media: media,
          unit: unit,
          units: units,
          resources: [
            for (var page = 0; page < 8; page++)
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
          url: 'reader-wiring-fixture',
          unitUrl: 'chapter-1',
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('reader renders with the perf overlay hidden by default', (
    tester,
  ) async {
    await _openReader(tester);
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-perf-overlay')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('perf-lab pref surfaces the live overlay inside the reader', (
    tester,
  ) async {
    await _openReader(
      tester,
      preferences: <String, Object>{
        ReaderPerfLabStore.frameOverlayKey: true,
      },
    );
    expect(
      find.byKey(const ValueKey('reader-perf-overlay')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('reader honours page, gesture, timer and typography labs', (
    tester,
  ) async {
    final String profile = jsonEncode(
      const ReaderTypoProfile().toJson(),
    );
    await _openReader(
      tester,
      preferences: <String, Object>{
        ReaderPerfLabStore.frameOverlayKey: true,
        ReaderPageLabStore.speedKey: ReaderPageLabStore.speedInstant,
        ReaderPageLabStore.reduceMotionKey: true,
        ReaderPageLabStore.turnAnimationKey: true,
        ReaderGestureLabStore.tapZonesKey: true,
        ReaderGestureLabStore.invertHKey: true,
        ReaderGestureLabStore.tapZoneSizeKey: ReaderGestureLabStore.tapWide,
        ReaderGestureLabStore.mirrorTapKey: true,
        ReaderTimerLabStore.goalKey: 10,
        ReaderTypographyStore.profileKey: profile,
      },
    );
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(
      find.byKey(const ValueKey('reader-perf-overlay')),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(30, 400));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(360, 400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
