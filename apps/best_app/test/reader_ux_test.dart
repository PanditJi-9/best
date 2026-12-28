import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/ocr/bubble_overlay_widget.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_a11y.dart';
import 'package:best_app/src/reader/reader_comfort.dart';
import 'package:best_app/src/reader/reader_control_center.dart';
import 'package:best_app/src/reader/filter_profiles.dart';
import 'package:best_app/src/reader/reader_extras.dart';
import 'package:best_app/src/reader/reader_insights.dart';
import 'package:best_app/src/reader/reader_extras_sheets.dart';
import 'package:best_app/src/screens/reader_screen.dart';
import 'package:best_app/src/widgets/reader_gesture_viewport.dart';
import 'package:best_app/src/widgets/reader_reading_hud.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fixture {
  const _Fixture(this.repository, this.units, this.container, this.preferences);

  final MemoryLibraryRepository repository;
  final List<MediaUnit> units;
  final ProviderContainer container;
  final SharedPreferences preferences;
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
  return _Fixture(repository, units, container, store);
}

Future<void> _ensureChrome(WidgetTester tester) async {
  final controls = find.ancestor(
    of: find.byKey(const ValueKey('reader-controls')),
    matching: find.byType(AnimatedOpacity),
  );
  if (controls.evaluate().isNotEmpty &&
      tester.widget<AnimatedOpacity>(controls.first).opacity == 0) {
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tapAt(tester.getCenter(find.byType(ReaderGestureViewport)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
  }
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
    final l10n = AppLocalizations.of(tester.element(find.byType(ReaderScreen)));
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
    final l10n = AppLocalizations.of(tester.element(find.byType(ReaderScreen)));
    final controls = find.ancestor(
      of: find.byKey(const ValueKey('reader-controls')),
      matching: find.byType(AnimatedOpacity),
    );
    if (tester.widget<AnimatedOpacity>(controls).opacity == 0) {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tapAt(tester.getCenter(find.byType(ReaderGestureViewport)));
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

  testWidgets('direction toggle flips reading direction from the controls', (
    tester,
  ) async {
    final fixture = await _openReader(tester);
    await _ensureChrome(tester);
    final toggle = find.byKey(const ValueKey('reader-direction-toggle'));
    expect(toggle, findsOneWidget);
    expect(
      fixture.container.read(settingsProvider).readerDirection,
      ReaderDirection.ltr,
    );

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(
      fixture.container.read(settingsProvider).readerDirection,
      ReaderDirection.rtl,
    );
    expect(find.textContaining('Right to left'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(
      fixture.container.read(settingsProvider).readerDirection,
      ReaderDirection.ltr,
    );
    expect(find.textContaining('Left to right'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shortcuts sheet opens from reader settings', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await _openReader(tester);
      await _ensureChrome(tester);
      await tester.tap(find.byTooltip('Reader settings'));
      await tester.pumpAndSettle();
      final open = find.byKey(const ValueKey('reader-shortcuts-open'));
      await tester.ensureVisible(open);
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reader-shortcuts-sheet')),
        findsOneWidget,
      );
      expect(find.text('G'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('reader-shortcuts-close')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reader-shortcuts-sheet')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('volume keys are ignored when the option is off', (tester) async {
    await _openReader(tester, pages: 4);
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeUp);
    await tester.pumpAndSettle();
    expect(
      tester.widget<PageView>(find.byType(PageView)).controller!.page,
      closeTo(0, 0.01),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('volume keys turn pages when the option is on', (tester) async {
    await _openReader(
      tester,
      pages: 4,
      preferences: const {'reader_volume_keys': true},
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeUp);
    await tester.pumpAndSettle();
    expect(
      tester.widget<PageView>(find.byType(PageView)).controller!.page,
      closeTo(1, 0.01),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeDown);
    await tester.pumpAndSettle();
    expect(
      tester.widget<PageView>(find.byType(PageView)).controller!.page,
      closeTo(0, 0.01),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('forced two-page override pairs pages on a phone', (
    tester,
  ) async {
    await _openReader(
      tester,
      pages: 4,
      preferences: const {
        'reader_spread_override': 'double',
        'reader_cover_alone': false,
      },
    );
    expect(find.text('Scan 1'), findsOneWidget);
    expect(find.text('Scan 2'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('Scan 3'), findsOneWidget);
    expect(find.text('Scan 4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reader reset restores defaults and undo brings the state back', (
    tester,
  ) async {
    final fixture = await _openReader(
      tester,
      preferences: const {
        'reader_volume_keys': true,
        'reader_page_turn_haptic': false,
        'reader_data_saver': true,
      },
    );
    await _ensureChrome(tester);
    await tester.tap(find.byTooltip('Reader settings'));
    await tester.pumpAndSettle();
    final reset = find.byKey(const ValueKey('reader-reset-profile'));
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reader-reset-confirm')));
    await tester.pumpAndSettle();
    expect(fixture.preferences.getBool('reader_volume_keys'), isFalse);
    expect(fixture.preferences.getBool('reader_page_turn_haptic'), isTrue);
    expect(fixture.preferences.getBool('reader_data_saver'), isFalse);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(fixture.preferences.getBool('reader_volume_keys'), isTrue);
    expect(fixture.preferences.getBool('reader_page_turn_haptic'), isFalse);
    expect(fixture.preferences.getBool('reader_data_saver'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bubble overlay honors opacity and text scale preferences', (
    tester,
  ) async {
    const bubble = Bubble(
      text: 'ترجمة تجريبية طويلة',
      box: BoundingBox(left: 10, top: 10, width: 120, height: 80),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 220,
              height: 220,
              child: BubbleOverlayWidget(
                bubbles: [bubble],
                imageWidth: 220,
                imageHeight: 220,
                displayWidth: 220,
                displayHeight: 220,
                opacity: 0.6,
                textScale: 1.2,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('ترجمة تجريبية طويلة'), findsOneWidget);
    final layers = find.descendant(
      of: find.byType(BubbleOverlayWidget),
      matching: find.byType(AnimatedOpacity),
    );
    expect(tester.widget<AnimatedOpacity>(layers.first).opacity, 0.6);
    final text = tester.widget<Text>(find.text('ترجمة تجريبية طويلة'));
    expect(text.style!.fontSize, greaterThan(17.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reading HUD draws chapter progress inline', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReaderReadingHud(
            chapterTitle: 'Chapter 1',
            pageLabel: '2 / 8',
            visible: true,
            progress: 0.25,
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('reader-hud-label')), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('reader-hud-progress')),
    );
    expect(bar.value, closeTo(0.25, 0.001));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('data saver setting toggles and persists', (tester) async {
    final fixture = await _openReader(
      tester,
      preferences: const {'reader_data_saver': true},
    );
    await _ensureChrome(tester);
    await tester.tap(find.byTooltip('Reader settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eye Comfort'));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('reader-data-saver'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(fixture.preferences.getBool('reader_data_saver'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('notes sheet shares every note at once', (tester) async {
    SharedPreferences.setMockInitialValues(const {});
    final store = await SharedPreferences.getInstance();
    await ReaderExtrasStore.upsertNote(
      store,
      const ReaderNote(
        mediaId: 'm1',
        unitId: 'u1',
        unitUrl: 'chapter-1',
        unitTitle: 'Chapter 1',
        page: 1,
        text: 'First note',
        updatedAt: 1,
      ),
    );
    await ReaderExtrasStore.upsertNote(
      store,
      const ReaderNote(
        mediaId: 'm1',
        unitId: 'u2',
        unitUrl: 'chapter-2',
        unitTitle: 'Chapter 2',
        page: 2,
        text: 'Second note',
        updatedAt: 2,
      ),
    );
    String? shared;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: bestTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReaderNotesSheet(
              mediaId: 'm1',
              unitId: 'u1',
              unitUrl: 'chapter-1',
              unitTitle: 'Chapter 1',
              page: 1,
              onJump: (_) {},
              onShareNote: (text) => shared = text,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('reader-notes-share-all')),
    );
    await tester.pumpAndSettle();
    expect(shared, isNotNull);
    expect(shared, contains('First note'));
    expect(shared, contains('Second note'));
    expect(shared, contains('Chapter 2'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('note copy puts chapter and text on clipboard', (tester) async {
    SharedPreferences.setMockInitialValues(const {});
    final store = await SharedPreferences.getInstance();
    await ReaderExtrasStore.upsertNote(
      store,
      const ReaderNote(
        mediaId: 'm1',
        unitId: 'u1',
        unitUrl: 'chapter-1',
        unitTitle: 'Chapter 1',
        page: 1,
        text: 'First note',
        updatedAt: 1,
      ),
    );
    await ReaderExtrasStore.upsertNote(
      store,
      const ReaderNote(
        mediaId: 'm1',
        unitId: 'u2',
        unitUrl: 'chapter-2',
        unitTitle: 'Chapter 2',
        page: 3,
        text: 'Second note',
        updatedAt: 2,
      ),
    );
    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: bestTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReaderNotesSheet(
              mediaId: 'm1',
              unitId: 'u1',
              unitUrl: 'chapter-1',
              unitTitle: 'Chapter 1',
              page: 1,
              onJump: (_) {},
              onShareNote: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('reader-note-copy-u1-1')),
    );
    await tester.pumpAndSettle();
    expect(copied, isNotNull);
    expect(copied, contains('Chapter 1'));
    expect(copied, contains('First note'));
    expect(find.text('Note copied'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('reader-notes-copy-all')),
    );
    await tester.pumpAndSettle();
    expect(copied, contains('First note'));
    expect(copied, contains('Second note'));
    expect(copied, contains('Chapter 2'));
    expect(find.text('All notes copied'), findsOneWidget);

    final search = find.byKey(const ValueKey('reader-notes-search'));
    await tester.ensureVisible(search);
    await tester.enterText(search, 'second');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('reader-note-copy-u2-3')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('reader-note-copy-u1-1')),
      findsNothing,
    );
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    final newer = find.byKey(const ValueKey('reader-note-copy-u2-3'));
    final older = find.byKey(const ValueKey('reader-note-copy-u1-1'));
    expect(tester.getTopLeft(newer).dy, lessThan(tester.getTopLeft(older).dy));
    final sort = find.byKey(const ValueKey('reader-notes-sort'));
    await tester.ensureVisible(sort);
    await tester.tap(sort);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(older).dy, lessThan(tester.getTopLeft(newer).dy));
    expect(find.text('Oldest first'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('extras sheet shows session reading stats', (tester) async {
    SharedPreferences.setMockInitialValues(const {});
    final store = await SharedPreferences.getInstance();
    final remaining = ValueNotifier<int>(900);
    addTearDown(remaining.dispose);
    String? copied;
    var resets = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: bestTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReaderExtrasSheet(
              regionMode: false,
              onRegionModeChanged: (_) {},
              sessionMinutes: 15,
              sessionRunning: false,
              sessionRemaining: remaining,
              onSessionMinutesChanged: (_) {},
              onSessionToggle: () {},
              onSessionReset: () {},
              onSessionStatsReset: () => resets++,
              onOpenNotes: () {},
              onOpenJump: () {},
              onOpenReadAloud: () {},
              onSharePage: () {},
              onChanged: () {},
              sessionElapsedSeconds: 125,
              sessionPagesRead: 4,
              currentPage: 4,
              totalPages: 8,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-session-stats')), findsOneWidget);
    expect(find.text('Pages read: 4'), findsOneWidget);
    expect(find.text('Reading time · 02:05'), findsOneWidget);
    expect(find.text('Avg. per page · 00:31'), findsOneWidget);
    expect(find.text('Progress · 4 / 8 · 50%'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('reader-session-copy-stats')),
    );
    await tester.pumpAndSettle();
    expect(copied, contains('Pages read: 4'));
    expect(copied, contains('Reading time: 02:05'));
    expect(copied, contains('Avg. per page: 00:31'));
    expect(copied, contains('Progress: 4 / 8 · 50%'));
    expect(find.text('Session stats copied'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('reader-session-reset-stats')),
    );
    await tester.pumpAndSettle();
    expect(resets, 1);
    expect(find.text('Pages read: 0'), findsOneWidget);
    expect(find.text('Reading time · 00:00'), findsOneWidget);
    expect(find.text('Avg. per page · 00:31'), findsNothing);
    expect(find.text('Progress · 4 / 8 · 50%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('jump sheet shows the current position out of the chapter', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(const {});
    final store = await SharedPreferences.getInstance();
    final jumps = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: bestTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  key: const ValueKey('open-jump-sheet'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        body: ReaderJumpSheet(
                          currentPage: 5,
                          totalPages: 12,
                          recents: const [],
                          onJump: jumps.add,
                          onOpenRecent: (_) {},
                          onOpenChapters: () {},
                        ),
                      ),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-jump-sheet')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-jump-current')), findsOneWidget);
    expect(find.text('Current page · 5 / 12'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reader-jump-first')));
    await tester.pumpAndSettle();
    expect(jumps, [0]);
    await tester.tap(find.byKey(const ValueKey('open-jump-sheet')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reader-jump-last')));
    await tester.pumpAndSettle();
    expect(jumps, [0, 11]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('control center jumps, toggles tuning, applies presets and copies', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(const {});
    final store = await SharedPreferences.getInstance();
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    final media = Media(
      ref: const SourceRef('test', 'reader-control-fixture'),
      title: 'Control center manga',
      kind: MediaKind.manga,
      inLibrary: true,
    );
    final unit = MediaUnit(
      mediaId: media.id,
      url: 'chapter-1',
      number: 1,
      title: 'Chapter 1',
      kind: UnitKind.chapter,
      pageCount: 10,
    );
    final jumps = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: bestTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  key: const ValueKey('open-control-center'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        body: ReaderControlCenterSheet(
                          media: media,
                          unit: unit,
                          currentPage: 2,
                          totalPages: 10,
                          bookmarked: false,
                          autoScrolling: false,
                          autoScrollSpeedLabel: 'Normal',
                          sessionElapsedSeconds: 125,
                          sessionPagesRead: 4,
                          hasPreviousUnit: false,
                          hasNextUnit: true,
                          onJump: jumps.add,
                          onPreviousUnit: () {},
                          onNextUnit: () {},
                          onOpenJump: () {},
                          onOpenPageGrid: () {},
                          onOpenBookmarks: () {},
                          onOpenChapters: () {},
                          onOpenNotes: () {},
                          onOpenExtras: () {},
                          onOpenSettings: () {},
                          onOpenShortcuts: () {},
                          onOpenColorFilter: () {},
                          onToggleBookmark: () {},
                          onToggleMode: () {},
                          onToggleDirection: () {},
                          onToggleAutoScroll: () {},
                          onCycleAutoScrollSpeed: () {},
                          onResetZoom: () {},
                          onSharePage: () {},
                          onReadAloud: () {},
                        ),
                      ),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-control-center')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-control-center')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('reader-control-diagnostics-text')),
      findsOneWidget,
    );
    final positionText = tester.widget<Text>(
      find.byKey(const ValueKey('reader-control-position-text')),
    );
    expect(positionText.data, contains('Position: 3 / 10'));
    expect(positionText.data, contains('30%'));

    final hudToggle = find.byKey(
      const ValueKey('reader-control-toggle-hud-visible'),
    );
    await tester.ensureVisible(hudToggle);
    await tester.pumpAndSettle();
    await tester.tap(hudToggle);
    await tester.pumpAndSettle();
    expect(store.getBool('reader_hud_visible'), isFalse);

    final dataSaver = find.byKey(
      const ValueKey('reader-control-preset-data-saver'),
    );
    await tester.ensureVisible(dataSaver);
    await tester.pumpAndSettle();
    await tester.tap(dataSaver);
    await tester.pumpAndSettle();
    expect(store.getBool('reader_data_saver'), isTrue);
    expect(store.getString('reader_prefetch_depth'), 'near');

    final copyPosition = find.byKey(
      const ValueKey('reader-control-copy-position'),
    );
    await tester.ensureVisible(copyPosition);
    await tester.pumpAndSettle();
    await tester.tap(copyPosition);
    await tester.pumpAndSettle();
    expect(copied, contains('Position: 3 / 10'));
    expect(copied, contains('30%'));
    expect(find.text('Copied'), findsOneWidget);

    final plusFive = find.byKey(const ValueKey('reader-control-plus-5'));
    await tester.ensureVisible(plusFive);
    await tester.pumpAndSettle();
    await tester.tap(plusFive);
    await tester.pumpAndSettle();
    expect(jumps, [7]);
    expect(find.byKey(const ValueKey('reader-control-center')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('control center opens from reader settings', (tester) async {
    await _openReader(tester);
    await _ensureChrome(tester);
    await tester.tap(find.byTooltip('Reader settings'));
    await tester.pumpAndSettle();
    final open = find.byKey(const ValueKey('reader-control-center-open'));
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-control-center')), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('reader-control-insights-open')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-insights-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reader-insights-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-insights-sheet')), findsNothing);
    expect(find.byKey(const ValueKey('reader-control-center')), findsOneWidget);

    final comfort = find.byKey(const ValueKey('reader-control-open-comfort'));
    await tester.ensureVisible(comfort);
    await tester.pumpAndSettle();
    await tester.tap(comfort);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-comfort-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reader-comfort-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-comfort-sheet')), findsNothing);
    expect(find.byKey(const ValueKey('reader-control-center')), findsOneWidget);

    final a11y = find.byKey(const ValueKey('reader-control-open-a11y'));
    await tester.ensureVisible(a11y);
    await tester.pumpAndSettle();
    await tester.tap(a11y);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-a11y-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reader-a11y-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-a11y-sheet')), findsNothing);
    expect(find.byKey(const ValueKey('reader-control-center')), findsOneWidget);

    final labCases = <(String, String, String)>[
      ('reader-control-open-data', 'reader-data-sheet', 'reader-data-close'),
      (
        'reader-control-open-gesture',
        'reader-gesture-sheet',
        'reader-gesture-close',
      ),
      ('reader-control-open-page', 'reader-page-sheet', 'reader-page-close'),
      ('reader-control-open-typo', 'reader-typo-sheet', 'reader-typo-close'),
      (
        'reader-control-open-timer',
        'reader-timer-lab-sheet',
        'reader-timer-lab-close',
      ),
      ('reader-control-open-perf', 'reader-perf-sheet', 'reader-perf-close'),
      ('reader-control-open-text', 'reader-text-sheet', 'reader-text-close'),
      (
        'reader-control-open-cleanup',
        'reader-cleanup-sheet',
        'reader-cleanup-close',
      ),
      ('reader-control-open-nav', 'reader-nav-sheet', 'reader-nav-close'),
      ('reader-control-open-sync', 'reader-sync-sheet', 'reader-sync-close'),
    ];
    for (final (openKey, sheetKey, closeKey) in labCases) {
      final open = find.byKey(ValueKey(openKey));
      await tester.ensureVisible(open);
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(sheetKey)), findsOneWidget);
      await tester.tap(find.byKey(ValueKey(closeKey)));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(sheetKey)), findsNothing);
      expect(find.byKey(const ValueKey('reader-control-center')), findsOneWidget);
    }

    await tester.tap(find.byKey(const ValueKey('reader-control-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-control-center')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('insights show daily progress, goals, copy and milestone jump', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final todayKey = ReaderInsightsStore.dayKey(DateTime.now());
    SharedPreferences.setMockInitialValues({
      ReaderInsightsStore.historyKey:
          '{"$todayKey":{"pages":12,"seconds":600}}',
      ReaderInsightsStore.dailyPagesGoalKey: 20,
      ReaderInsightsStore.dailyMinutesGoalKey: 15,
    });
    final store = await SharedPreferences.getInstance();
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    final media = Media(
      ref: const SourceRef('test', 'reader-insights-fixture'),
      title: 'Insights manga',
      kind: MediaKind.manga,
      inLibrary: true,
    );
    final unit = MediaUnit(
      mediaId: media.id,
      url: 'chapter-1',
      number: 1,
      title: 'Chapter 1',
      kind: UnitKind.chapter,
      pageCount: 10,
    );
    final jumps = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: bestTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  key: const ValueKey('open-insights'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        body: ReaderInsightsSheet(
                          media: media,
                          unit: unit,
                          currentPage: 2,
                          totalPages: 10,
                          bookmarked: false,
                          autoScrolling: false,
                          autoScrollSpeedLabel: 'Normal',
                          sessionElapsedSeconds: 125,
                          sessionPagesRead: 4,
                          hasPreviousUnit: false,
                          hasNextUnit: true,
                          onJump: jumps.add,
                          onPreviousUnit: () {},
                          onNextUnit: () {},
                          onOpenJump: () {},
                          onOpenPageGrid: () {},
                          onOpenBookmarks: () {},
                          onOpenChapters: () {},
                          onOpenNotes: () {},
                          onOpenExtras: () {},
                          onOpenSettings: () {},
                          onOpenShortcuts: () {},
                          onOpenColorFilter: () {},
                          onToggleBookmark: () {},
                          onToggleMode: () {},
                          onToggleDirection: () {},
                          onToggleAutoScroll: () {},
                          onCycleAutoScrollSpeed: () {},
                          onResetZoom: () {},
                          onSharePage: () {},
                          onReadAloud: () {},
                        ),
                      ),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-insights')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-insights-sheet')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('reader-insights-today-pages')),
        matching: find.text('12 / 20'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('reader-insights-today-minutes')),
        matching: find.textContaining('10'),
      ),
      findsOneWidget,
    );

    final goal30 = find.byKey(
      const ValueKey('reader-insights-goal-pages-30'),
    );
    await tester.ensureVisible(goal30);
    await tester.pumpAndSettle();
    await tester.tap(goal30);
    await tester.pumpAndSettle();
    expect(store.getInt(ReaderInsightsStore.dailyPagesGoalKey), 30);

    final hudToggle = find.byKey(
      const ValueKey('reader-insights-toggle-hud-visible'),
    );
    await tester.ensureVisible(hudToggle);
    await tester.pumpAndSettle();
    await tester.tap(hudToggle);
    await tester.pumpAndSettle();
    expect(store.getBool('reader_hud_visible'), isFalse);

    final copySummary = find.byKey(
      const ValueKey('reader-insights-copy-summary'),
    );
    await tester.ensureVisible(copySummary);
    await tester.pumpAndSettle();
    await tester.tap(copySummary);
    await tester.pumpAndSettle();
    expect(copied, isNotNull);
    expect(copied, contains('3 / 10'));
    expect(copied, contains('12'));

    final resetToday = find.byKey(
      const ValueKey('reader-insights-reset-today'),
    );
    await tester.ensureVisible(resetToday);
    await tester.pumpAndSettle();
    await tester.tap(resetToday);
    await tester.pumpAndSettle();
    expect(ReaderInsightsStore.today(store).pages, 0);

    final milestone = find.byKey(
      const ValueKey('reader-insights-milestone-100'),
    );
    await tester.ensureVisible(milestone);
    await tester.pumpAndSettle();
    await tester.tap(milestone);
    await tester.pumpAndSettle();
    expect(jumps, [9]);
    expect(find.byKey(const ValueKey('reader-insights-sheet')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comfort lab applies presets, saves slots, copies and resets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await SharedPreferences.getInstance();
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    final media = Media(
      ref: const SourceRef('test', 'reader-comfort-fixture'),
      title: 'Comfort manga',
      kind: MediaKind.manga,
      inLibrary: true,
    );
    var changed = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: bestTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReaderComfortSheet(
              media: media,
              onChanged: () => changed++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-comfort-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-comfort-preview')), findsOneWidget);

    final night = find.byKey(const ValueKey('reader-comfort-preset-night'));
    await tester.ensureVisible(night);
    await tester.pumpAndSettle();
    await tester.tap(night);
    await tester.pumpAndSettle();
    expect(store.getString('reader_filter_mode'), 'amoledNight');
    expect(store.getInt('reader_brightness'), -35);
    expect(store.getString('reader_background'), 'black');
    expect(store.getString(ReaderFilterProfiles.key), contains('amoledNight'));
    expect(changed, greaterThan(0));

    final save = find.byKey(const ValueKey('reader-comfort-save-0'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(ReaderComfortStore.loadPresets(store).containsKey(0), isTrue);
    expect(store.getString(ReaderComfortStore.presetsKey), contains('amoledNight'));

    final day = find.byKey(const ValueKey('reader-comfort-preset-day'));
    await tester.ensureVisible(day);
    await tester.pumpAndSettle();
    await tester.tap(day);
    await tester.pumpAndSettle();
    expect(store.getString('reader_filter_mode'), 'none');
    expect(store.getString('reader_background'), 'white');

    final apply = find.byKey(const ValueKey('reader-comfort-apply-0'));
    await tester.ensureVisible(apply);
    await tester.pumpAndSettle();
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(store.getString('reader_filter_mode'), 'amoledNight');
    expect(store.getInt('reader_brightness'), -35);

    final copy = find.byKey(const ValueKey('reader-comfort-copy'));
    await tester.ensureVisible(copy);
    await tester.pumpAndSettle();
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(copied, isNotNull);
    expect(copied, contains('Comfort lab'));
    expect(copied, contains('AMOLED'));

    final reset = find.byKey(const ValueKey('reader-comfort-reset'));
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(ReaderComfortStore.loadPresets(store), isEmpty);
    expect(store.getString(ReaderFilterProfiles.key), isNull);
    expect(store.getString('reader_filter_mode'), 'none');
    expect(store.getInt('reader_brightness'), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('accessibility lab persists HUD, focus, haptic and resets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await SharedPreferences.getInstance();
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    final media = Media(
      ref: const SourceRef('test', 'reader-a11y-fixture'),
      title: 'Accessible manga',
      kind: MediaKind.manga,
      inLibrary: true,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: bestTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ReaderA11ySheet(media: media)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-a11y-sheet')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('reader-a11y-focus-preview')),
      findsOneWidget,
    );

    final longLinger = find.byKey(
      const ValueKey('reader-a11y-linger-long'),
    );
    await tester.ensureVisible(longLinger);
    await tester.pumpAndSettle();
    await tester.tap(longLinger);
    await tester.pumpAndSettle();
    expect(
      store.getString(ReaderA11yStore.hudLingerKey),
      ReaderA11yStore.lingerLong,
    );

    final largeScale = find.byKey(
      const ValueKey('reader-a11y-scale-1.30'),
    );
    await tester.ensureVisible(largeScale);
    await tester.pumpAndSettle();
    await tester.tap(largeScale);
    await tester.pumpAndSettle();
    expect(store.getDouble(ReaderA11yStore.hudScaleKey), 1.3);

    final focus = find.byKey(const ValueKey('reader-a11y-toggle-focus'));
    await tester.ensureVisible(focus);
    await tester.pumpAndSettle();
    await tester.tap(focus);
    await tester.pumpAndSettle();
    expect(store.getBool(ReaderA11yStore.focusMaskKey), isTrue);
    expect(find.byType(ReaderFocusMask), findsWidgets);

    final nightPreset = find.byKey(
      const ValueKey('reader-a11y-preset-night'),
    );
    await tester.ensureVisible(nightPreset);
    await tester.pumpAndSettle();
    await tester.tap(nightPreset);
    await tester.pumpAndSettle();
    expect(
      store.getString(ReaderA11yStore.focusColorKey),
      ReaderA11yStore.maskNavy,
    );
    expect(
      store.getDouble(ReaderA11yStore.focusHeightKey),
      0.55,
    );

    final hapticStrong = find.byKey(
      const ValueKey('reader-a11y-haptic-strong'),
    );
    await tester.ensureVisible(hapticStrong);
    await tester.pumpAndSettle();
    await tester.tap(hapticStrong);
    await tester.pumpAndSettle();
    expect(
      store.getString(ReaderA11yStore.hapticStrengthKey),
      ReaderA11yStore.hapticStrong,
    );

    final copy = find.byKey(const ValueKey('reader-a11y-copy'));
    await tester.ensureVisible(copy);
    await tester.pumpAndSettle();
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(copied, isNotNull);
    expect(copied, contains('Reading accessibility'));
    expect(copied, contains('Strong'));

    final reset = find.byKey(const ValueKey('reader-a11y-reset'));
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(store.getString(ReaderA11yStore.hudLingerKey), isNull);
    expect(store.getDouble(ReaderA11yStore.hudScaleKey), isNull);
    expect(store.getBool(ReaderA11yStore.focusMaskKey), isNull);
    expect(store.getString(ReaderA11yStore.focusColorKey), isNull);
    expect(store.getString(ReaderA11yStore.hapticStrengthKey), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reader draws the focus mask when accessibility enables it', (
    tester,
  ) async {
    await _openReader(
      tester,
      preferences: {
        ReaderA11yStore.focusMaskKey: true,
        ReaderA11yStore.focusHeightKey: 0.45,
        ReaderA11yStore.focusOpacityKey: 0.55,
        ReaderA11yStore.hudScaleKey: 1.3,
        ReaderA11yStore.hudLingerKey: ReaderA11yStore.lingerLong,
      },
    );
    expect(find.byKey(const ValueKey('reader-focus-mask')), findsOneWidget);
    expect(find.byType(ReaderFocusMask), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}
