import 'dart:async';
import 'dart:io';

import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/screens/download_history_screen.dart';
import 'package:best_app/src/screens/downloads_screen.dart';
import 'package:best_app/src/widgets/download_integrity_dialog.dart';
import 'package:best_app/src/widgets/reader_download_tile.dart';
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

import 'support/render_capture.dart';

class _Source implements SourceAdapter {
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
  Future<List<MediaUnit>> units(Media media) async => [];
  @override
  Future<List<MediaResource>> resources(MediaUnit unit) async => [];
}

/// UI boundary fixture only. Real hashes, files, signed requests and repair
/// byte accounting are exercised by best_data's download-manager tests.
class _Manager extends DownloadManager {
  _Manager(MemoryLibraryRepository repository, SourceRegistry registry)
    : this._(
        repository,
        registry,
        MockClient(
          (_) async => throw StateError('No UI check may fetch bytes'),
        ),
      );

  _Manager._(this.repository, SourceRegistry registry, this.client)
    : super(
        repository: repository,
        registry: registry,
        client: client,
        root: Directory('/test/downloads'),
      );

  final MemoryLibraryRepository repository;
  final http.Client client;
  DownloadIntegrityReport report = const DownloadIntegrityReport(
    total: 3,
    available: 3,
    verified: 3,
  );
  int checks = 0;
  int repairs = 0;
  int pauses = 0;
  int resumes = 0;
  int enqueues = 0;
  Completer<void>? enqueueGate;
  Completer<void>? pauseGate;

  @override
  Future<DownloadIntegrityReport> checkStored(String unitId) async {
    checks++;
    final task = await repository.downloadFor(unitId);
    if (task != null && task.isFinished && report.hasProblems && !report.busy) {
      await repository.saveDownload(
        task.copyWith(
          status: DownloadStatus.failed,
          completed: report.available,
          error: DownloadException.storedPagesChanged,
        ),
      );
    }
    return report;
  }

  @override
  Future<DownloadIntegrityReport> repair(String unitId) async {
    repairs++;
    final task = (await repository.downloadFor(unitId))!;
    await repository.saveDownload(
      task.copyWith(
        status: report.isComplete ? DownloadStatus.done : DownloadStatus.queued,
        completed: report.available,
        clearError: true,
      ),
    );
    return report;
  }

  @override
  Future<void> pause(String unitId) async {
    pauses++;
    await pauseGate?.future;
    final task = (await repository.downloadFor(unitId))!;
    await repository.saveDownload(task.copyWith(status: DownloadStatus.paused));
    report = DownloadIntegrityReport(
      total: report.total,
      available: report.available,
      verified: report.verified,
      missing: report.missing,
      changed: report.changed,
    );
  }

  @override
  Future<void> resume(String unitId) async {
    resumes++;
    final task = (await repository.downloadFor(unitId))!;
    await repository.saveDownload(task.copyWith(status: DownloadStatus.queued));
  }

  @override
  Future<void> retry(String unitId) => resume(unitId);

  @override
  Future<void> cancel(String unitId) async {
    await repository.deleteDownload(unitId);
  }

  @override
  Future<DownloadTask> enqueue(Media media, MediaUnit unit) async {
    enqueues++;
    await enqueueGate?.future;
    final task = DownloadTask(
      unitId: unit.id,
      mediaId: media.id,
      sourceId: media.ref.sourceId,
      mediaUrl: media.ref.url,
      unitUrl: unit.url,
      mediaTitle: media.title,
      unitTitle: unit.title,
      total: unit.pageCount,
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

const _media = Media(
  ref: SourceRef('test', 'blue-echo'),
  title: 'Blue Echo',
  kind: MediaKind.manga,
);
final _unit = MediaUnit(
  mediaId: _media.id,
  url: 'chapter-1',
  number: 1,
  title: 'Chapter 1',
  kind: UnitKind.chapter,
  pageCount: 3,
);

DownloadTask _task({
  Media media = _media,
  int chapter = 1,
  DownloadStatus status = DownloadStatus.done,
}) {
  final unit = MediaUnit(
    mediaId: media.id,
    url: 'chapter-$chapter',
    number: chapter.toDouble(),
    title: 'Chapter $chapter',
    kind: UnitKind.chapter,
  );
  return DownloadTask(
    unitId: unit.id,
    mediaId: media.id,
    sourceId: media.ref.sourceId,
    mediaUrl: media.ref.url,
    unitUrl: unit.url,
    mediaTitle: media.title,
    unitTitle: unit.title,
    total: 3,
    completed: status == DownloadStatus.done ? 3 : 1,
    bytes: status == DownloadStatus.done ? 12000 : 4000,
    directory: '/test/offline/${media.ref.url}/chapter-$chapter',
    status: status,
  );
}

class _Fixture {
  const _Fixture(
    this.repository,
    this.manager,
    this.container,
    this.capture,
    this.preferences,
  );
  final MemoryLibraryRepository repository;
  final _Manager manager;
  final ProviderContainer container;
  final GlobalKey capture;
  final SharedPreferences preferences;
}

Future<_Fixture> _open(
  WidgetTester tester, {
  List<DownloadTask> tasks = const [],
  bool readerTile = false,
  bool history = false,
  bool sourceMissing = false,
  String language = 'en',
  Size size = const Size(390, 844),
  double textScale = 1,
  DownloadIntegrityReport? report,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  final repository = MemoryLibraryRepository();
  await repository.saveMedia(_media);
  await repository.saveUnits([_unit]);
  for (final task in tasks) {
    await repository.saveDownload(task);
  }
  final registry = SourceRegistry.fixed(sourceMissing ? [] : [_Source()]);
  final manager = _Manager(repository, registry);
  if (report != null) manager.report = report;
  final container = ProviderContainer(
    overrides: [
      repositoryProvider.overrideWithValue(repository),
      preferencesProvider.overrideWithValue(preferences),
      sourceRegistryProvider.overrideWithValue(registry),
      downloadManagerProvider.overrideWithValue(manager),
    ],
  );
  final capture = GlobalKey();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, state) => Scaffold(
          body: readerTile
              ? SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: ReaderDownloadTile(media: _media, unit: _unit),
                  ),
                )
              : history
              ? const DownloadHistoryScreen()
              : const DownloadsScreen(),
        ),
      ),
      GoRoute(
        path: '/sources',
        builder: (_, state) => const Scaffold(body: Text('Source directory')),
      ),
      GoRoute(
        path: '/read',
        builder: (_, state) => const Scaffold(body: Text('Offline reader')),
      ),
      GoRoute(
        path: '/downloads/history',
        builder: (context, state) => const DownloadHistoryScreen(),
      ),
    ],
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    container.dispose();
    manager.dispose();
    await repository.close();
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: capture,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: bestTheme(Brightness.dark),
          locale: Locale(language),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Fixture(repository, manager, container, capture, preferences);
}

Future<void> _checkFromRow(WidgetTester tester, DownloadTask task) async {
  final row = find.byKey(ValueKey('download-${task.unitId}'));
  // Finished work lives folded under its cover in history; open the work
  // before reaching the chapter row.
  if (row.evaluate().isEmpty) {
    await tester.tap(find.text(task.mediaTitle).last);
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: row, matching: find.byTooltip('More')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Check saved pages'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    WidgetController.hitTestWarningShouldBeFatal = true;
    await loadBestTestFonts();
  });

  testWidgets(
    'file checks do not queue repair until it is explicitly selected',
    (tester) async {
      final task = _task();
      final fixture = await _open(
        tester,
        history: true,
        tasks: [task],
        report: const DownloadIntegrityReport(
          total: 3,
          available: 1,
          verified: 1,
          missing: [1],
          changed: [2],
        ),
      );
      await fixture.repository.saveProgress(
        UnitProgress(
          unitId: task.unitId,
          position: 8,
          total: 20,
          started: true,
          updatedAt: 1,
        ),
      );
      await _checkFromRow(tester, task);
      expect(fixture.manager.checks, 1);
      expect(fixture.manager.repairs, 0);
      expect(find.text('Missing files: 1'), findsOneWidget);
      expect(find.text('Empty or changed files: 1'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Repair download'));
      await tester.pumpAndSettle();
      expect(fixture.manager.repairs, 1);
      expect(find.text('Repair queued'), findsOneWidget);
      expect((await fixture.repository.progressFor(task.unitId))!.position, 8);
      expect(
        (await fixture.repository.downloadFor(task.unitId))!.directory,
        task.directory,
      );
    },
  );

  testWidgets('legacy files are not presented as checksum-verified', (
    tester,
  ) async {
    final task = _task();
    await _open(
      tester,
      history: true,
      tasks: [task],
      report: const DownloadIntegrityReport(total: 3, available: 3),
    );
    await _checkFromRow(tester, task);
    expect(find.textContaining('no saved checksum'), findsOneWidget);
    expect(find.textContaining('match their saved SHA-256'), findsNothing);
    expect(find.text('Repair download'), findsNothing);
  });

  testWidgets('finished chapters move from transfers into a folded history', (
    tester,
  ) async {
    const arabic = Media(
      ref: SourceRef('test', 'forest'),
      title: 'أسرار الغابة',
      kind: MediaKind.manga,
    );
    final done = _task();
    final failed = _task(
      media: arabic,
      chapter: 2,
      status: DownloadStatus.failed,
    );
    final paused = _task(chapter: 3, status: DownloadStatus.paused);
    final fixture = await _open(tester, tasks: [done, failed, paused]);
    await captureRender(tester, fixture.capture, 'download-tools-list-en.png');

    // Finished chapters are not transfers: the running and failed rows stay
    // under In progress, the finished chapter shows in the compact Completed
    // section, and the full history stays one tap away.
    expect(find.byKey(ValueKey('download-${done.unitId}')), findsNothing);
    expect(find.byKey(ValueKey('download-${failed.unitId}')), findsOneWidget);
    expect(find.byKey(ValueKey('download-${paused.unitId}')), findsOneWidget);
    expect(
      find.byKey(ValueKey('download-completed-${done.unitId}')),
      findsOneWidget,
    );
    expect(find.text('Completed'), findsOneWidget);
    expect(find.byKey(const ValueKey('downloads-history')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('downloads-history')));
    await tester.pumpAndSettle();
    expect(find.text('Download history'), findsOneWidget);
    // The work card starts folded and opens to show its chapter.
    expect(find.byKey(ValueKey('download-${done.unitId}')), findsNothing);
    expect(find.text('1 chapter · 11.7 KB'), findsOneWidget);
    await tester.tap(find.text('1 chapter · 11.7 KB'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('download-${done.unitId}')), findsOneWidget);
    expect(await fixture.repository.downloads(), hasLength(3));
  });

  testWidgets(
    'reader controls pause and resume the same task rather than enqueue it again',
    (tester) async {
      final task = _task(status: DownloadStatus.queued);
      final fixture = await _open(tester, tasks: [task], readerTile: true);
      await tester.tap(find.byTooltip('Pause download'));
      await tester.pumpAndSettle();
      expect(find.text('Paused'), findsOneWidget);
      expect(fixture.manager.pauses, 1);
      await tester.tap(find.byTooltip('Resume download'));
      await tester.pumpAndSettle();
      expect(fixture.manager.resumes, 1);
      expect(fixture.manager.enqueues, 0);
      expect((await fixture.repository.downloadFor(task.unitId))!.completed, 1);
    },
  );

  testWidgets('a new reader download ignores overlapping taps', (tester) async {
    final fixture = await _open(tester, readerTile: true);
    final gate = Completer<void>();
    fixture.manager.enqueueGate = gate;
    await tester.tap(find.byTooltip('Download chapter'));
    await tester.tap(find.byTooltip('Download chapter'));
    gate.complete();
    await tester.pumpAndSettle();
    expect(fixture.manager.enqueues, 1);
  });

  testWidgets(
    'a source-free damaged archive offers recovery, not destructive replacement',
    (tester) async {
      final task = _task();
      final fixture = await _open(
        tester,
        history: true,
        tasks: [task],
        sourceMissing: true,
        report: const DownloadIntegrityReport(
          total: 3,
          available: 2,
          missing: [1],
        ),
      );
      await _checkFromRow(tester, task);
      expect(find.text('Repair download'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Source directory'));
      await tester.pumpAndSettle();
      expect(find.text('Source directory'), findsOneWidget);
      expect(await fixture.repository.downloads(), hasLength(1));
      expect(fixture.manager.repairs, 0);
    },
  );

  testWidgets(
    'Arabic integrity and paused controls fit a narrow large-text phone',
    (tester) async {
      final task = _task(status: DownloadStatus.paused);
      final fixture = await _open(
        tester,
        tasks: [task],
        readerTile: true,
        language: 'ar',
        size: const Size(320, 640),
        textScale: 1.35,
        report: const DownloadIntegrityReport(
          total: 3,
          available: 1,
          missing: [1],
          changed: [2],
        ),
      );
      await captureRender(
        tester,
        fixture.capture,
        'download-tools-reader-ar.png',
      );
      await tester.tap(find.text('فحص الصفحات المحفوظة'));
      await tester.pumpAndSettle();
      expect(find.text('الملفات الناقصة: 1'), findsOneWidget);
      await captureRender(
        tester,
        fixture.capture,
        'download-tools-integrity-ar.png',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('completed downloads stay visible and See all opens history', (
    tester,
  ) async {
    final done = _task();
    await _open(tester, tasks: [done]);
    expect(find.text('Completed'), findsOneWidget);
    expect(
      find.byKey(ValueKey('download-completed-${done.unitId}')),
      findsOneWidget,
    );
    expect(find.text('Downloaded · 3 of 3 pages · 11.7 KB'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('downloads-completed-all')));
    await tester.pumpAndSettle();
    expect(find.text('Download history'), findsOneWidget);
  });

  testWidgets('clear completed asks once and only removes finished chapters', (
    tester,
  ) async {
    final done = _task();
    final done2 = _task(chapter: 2);
    final paused = _task(chapter: 3, status: DownloadStatus.paused);
    final fixture = await _open(tester, tasks: [done, done2, paused]);
    await tester.tap(find.byKey(const ValueKey('downloads-clear-completed')));
    await tester.pumpAndSettle();
    expect(find.text('Delete finished downloads?'), findsOneWidget);
    expect(
      find.text('This removes 2 finished chapters from this device.'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Finished downloads deleted'), findsOneWidget);
    final remaining = await fixture.repository.downloads();
    expect(remaining.map((task) => task.unitId), [paused.unitId]);
  });

  testWidgets('queue header pauses every active download and resumes them', (
    tester,
  ) async {
    final running = _task(chapter: 1, status: DownloadStatus.running);
    final queued = _task(chapter: 2, status: DownloadStatus.queued);
    final fixture = await _open(tester, tasks: [running, queued]);
    expect(find.byKey(const ValueKey('downloads-resume-all')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('downloads-pause-all')));
    await tester.pumpAndSettle();
    expect(fixture.manager.pauses, 2);
    expect(find.byKey(const ValueKey('downloads-pause-all')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('downloads-resume-all')));
    await tester.pumpAndSettle();
    expect(fixture.manager.resumes, 2);
    expect(find.byKey(const ValueKey('downloads-pause-all')), findsOneWidget);
  });

  testWidgets('active rows show pages written and bytes saved per chapter', (
    tester,
  ) async {
    final running = _task(status: DownloadStatus.running);
    await _open(tester, tasks: [running]);
    expect(find.text('1 of 3 pages · 3.9 KB'), findsOneWidget);
  });

  testWidgets(
    'queue pause shows progress, blocks double taps and offers undo',
    (tester) async {
      final running = _task(chapter: 1, status: DownloadStatus.running);
      final paused = _task(chapter: 2, status: DownloadStatus.paused);
      final fixture = await _open(tester, tasks: [running, paused]);
      final gate = Completer<void>();
      fixture.manager.pauseGate = gate;
      await tester.tap(find.byKey(const ValueKey('downloads-pause-all')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('downloads-bulk-progress')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('downloads-pause-all')), findsNothing);
      final history = tester.widget<IconButton>(
        find.byKey(const ValueKey('downloads-history')),
      );
      expect(history.onPressed, isNull);
      gate.complete();
      await tester.pumpAndSettle();
      expect(fixture.manager.pauses, 1);
      expect(find.text('Downloads paused'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(fixture.manager.resumes, 1);
    },
  );

  testWidgets('cancel all asks once and removes unfinished downloads only', (
    tester,
  ) async {
    final running = _task(chapter: 1, status: DownloadStatus.running);
    final paused = _task(chapter: 2, status: DownloadStatus.paused);
    final done = _task(chapter: 3);
    final fixture = await _open(tester, tasks: [running, paused, done]);
    await tester.tap(find.byKey(const ValueKey('downloads-cancel-all')));
    await tester.pumpAndSettle();
    expect(find.text('Cancel all downloads?'), findsOneWidget);
    expect(
      find.text('Cancels 2 unfinished downloads and their saved pages.'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Unfinished downloads cancelled'), findsOneWidget);
    final remaining = await fixture.repository.downloads();
    expect(remaining.map((task) => task.unitId), [done.unitId]);
  });

  testWidgets('finishing while the screen is open announces completion', (
    tester,
  ) async {
    final running = _task(status: DownloadStatus.running);
    final fixture = await _open(tester, tasks: [running]);
    expect(find.text('Blue Echo finished downloading'), findsNothing);
    await fixture.repository.saveDownload(
      running.copyWith(status: DownloadStatus.done, completed: 3, bytes: 12000),
    );
    await tester.pumpAndSettle();
    expect(find.text('Blue Echo finished downloading'), findsOneWidget);
    await tester.tap(find.text('Read offline').last);
    await tester.pumpAndSettle();
    expect(find.text('Offline reader'), findsOneWidget);
  });

  testWidgets('completed row opens the file check from its own badge', (
    tester,
  ) async {
    final done = _task();
    final fixture = await _open(tester, tasks: [done]);
    await tester.tap(find.byKey(ValueKey('download-check-${done.unitId}')));
    await tester.pumpAndSettle();
    expect(fixture.manager.checks, 1);
    expect(find.text('All expected page files are available'), findsOneWidget);
  });

  testWidgets('download conditions persist charging and battery saver prefs', (
    tester,
  ) async {
    final paused = _task(status: DownloadStatus.paused);
    final fixture = await _open(tester, tasks: [paused]);
    await tester.tap(find.byKey(const ValueKey('downloads-conditions')));
    await tester.pumpAndSettle();
    expect(find.text('Download conditions'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('downloads-charging-only')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('downloads-battery-saver')));
    await tester.pumpAndSettle();
    expect(fixture.preferences.getBool('downloads_charging_only'), isTrue);
    expect(fixture.preferences.getBool('downloads_battery_saver'), isTrue);
  });

  testWidgets(
    'active checks require a pause and then run another local check',
    (tester) async {
      final task = _task(status: DownloadStatus.running);
      final fixture = await _open(
        tester,
        tasks: [task],
        report: const DownloadIntegrityReport(
          total: 3,
          available: 1,
          busy: true,
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: fixture.container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: DownloadIntegrityDialog(task: task),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Repair download'), findsNothing);
      await tester.tap(find.text('Pause download'));
      await tester.pumpAndSettle();
      expect(fixture.manager.pauses, 1);
      expect(fixture.manager.checks, 2);
    },
  );
}
