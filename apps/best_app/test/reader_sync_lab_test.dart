import 'dart:convert';

import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_sync_lab.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SheetFixture {
  const _SheetFixture(this.store, this.changed);

  final SharedPreferences store;
  final List<int> changed;
}

Future<_SheetFixture> _pumpSheet(
  WidgetTester tester, {
  required Map<String, Object> initial,
}) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(initial);
  final store = await SharedPreferences.getInstance();
  final changed = <int>[];
  final media = Media(
    ref: const SourceRef('test', 'reader-sync-lab-fixture'),
    title: 'Sync lab manga',
    kind: MediaKind.manga,
    inLibrary: true,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [preferencesProvider.overrideWithValue(store)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: bestTheme(Brightness.dark),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ReaderSyncLabSheet(
            media: media,
            onChanged: () => changed.add(1),
            clock: () => DateTime.utc(2026, 1, 2, 3, 4, 5),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _SheetFixture(store, changed);
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey<String>(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Map<String, dynamic> _decode(String raw) =>
    jsonDecode(raw) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ReaderSyncLabStore helpers', () {
    test('checksum is deterministic FNV-1a 32-bit hex', () {
      expect(ReaderSyncLabStore.checksum(''), '811c9dc5');
      expect(ReaderSyncLabStore.checksum('a'), 'e40c292c');
      expect(ReaderSyncLabStore.checksum('foobar'), 'bf9cf968');
      expect(
        ReaderSyncLabStore.checksum('reader'),
        ReaderSyncLabStore.checksum('reader'),
      );
      expect(ReaderSyncLabStore.checksum('reader').length, 8);
    });

    test('exportBundle writes a versioned envelope and honours formatting', () async {
      SharedPreferences.setMockInitialValues({
        'reader_mode': 'paged',
        'reader_flag': true,
        'reader_count': 3,
        'other_key': 'skip',
      });
      final store = await SharedPreferences.getInstance();
      final raw = ReaderSyncLabStore.exportBundle(
        store,
        now: DateTime.utc(2026, 1, 2, 3, 4, 5),
      );
      expect(raw, isNotNull);
      expect(raw!.contains('\n'), isTrue);
      final decoded = _decode(raw);
      expect(decoded['format'], 'best_reader_sync');
      expect(decoded['version'], 1);
      expect(decoded['exportedAt'], DateTime.utc(2026, 1, 2, 3, 4, 5).millisecondsSinceEpoch);
      expect(decoded['checksum'], isA<String>());
      final data = decoded['data'] as Map<String, dynamic>;
      expect(data.keys.toList(), [
        'reader_count',
        'reader_flag',
        'reader_mode',
      ]);
      expect(data['reader_mode'], 'paged');
      expect(data['reader_flag'], true);
      expect(data['reader_count'], 3);

      await ReaderSyncLabStore.setPrettyJson(store, false);
      final plain = ReaderSyncLabStore.exportBundle(store)!;
      expect(plain.contains('\n'), isFalse);

      await ReaderSyncLabStore.setCompactExport(store, true);
      final compact = ReaderSyncLabStore.exportBundle(store)!;
      expect(compact.contains('\n'), isFalse);
      expect(compact.contains('  '), isFalse);

      expect(ReaderSyncLabStore.exportBundle(null), isNull);
    });

    test('include toggles filter keys by category', () async {
      SharedPreferences.setMockInitialValues({
        'reader_mode': 'paged',
        'reader_comfort_presets_v1': '{}',
        'reader_notes_v1_a': 'note',
        'reader_bookmarks_v1': '[]',
        'reader_history_v1': '{}',
        'reader_daily_goal_v1': 20,
        'reader_timer_lab_goal_v1': 30,
        'reader_sync_lab_backups_v1': '[]',
        'reader_sync_lab_stats_v1': '{}',
        'other': 'keep',
      });
      final store = await SharedPreferences.getInstance();
      expect(ReaderSyncLabStore.filterReaderKeys(store), [
        'reader_bookmarks_v1',
        'reader_comfort_presets_v1',
        'reader_daily_goal_v1',
        'reader_history_v1',
        'reader_mode',
        'reader_notes_v1_a',
        'reader_timer_lab_goal_v1',
      ]);
      await ReaderSyncLabStore.setIncludeNotes(store, false);
      await ReaderSyncLabStore.setIncludeHistory(store, false);
      final data = _decode(ReaderSyncLabStore.exportBundle(store)!)['data']
          as Map<String, dynamic>;
      expect(data.containsKey('reader_notes_v1_a'), isFalse);
      expect(data.containsKey('reader_history_v1'), isFalse);
      expect(data.containsKey('reader_mode'), isTrue);
      expect(data.containsKey('reader_daily_goal_v1'), isTrue);
      expect(data.containsKey('other'), isFalse);
      expect(data.containsKey('reader_sync_lab_backups_v1'), isFalse);
    });

    test('redaction hides titles and notes when enabled', () async {
      SharedPreferences.setMockInitialValues({
        'reader_media_title_v1': 'Secret title',
        'reader_notes_v1_a': 'private note',
        'reader_mode': 'paged',
      });
      final store = await SharedPreferences.getInstance();
      var data = _decode(ReaderSyncLabStore.exportBundle(store)!)['data']
          as Map<String, dynamic>;
      expect(data['reader_media_title_v1'], 'Secret title');
      expect(data['reader_notes_v1_a'], 'private note');

      await ReaderSyncLabStore.setRedactTitles(store, true);
      data = _decode(ReaderSyncLabStore.exportBundle(store)!)['data']
          as Map<String, dynamic>;
      expect(data['reader_media_title_v1'], ReaderSyncLabStore.redactedMarker);
      expect(data['reader_notes_v1_a'], 'private note');

      await ReaderSyncLabStore.setRedactNotes(store, true);
      data = _decode(ReaderSyncLabStore.exportBundle(store)!)['data']
          as Map<String, dynamic>;
      expect(data['reader_notes_v1_a'], ReaderSyncLabStore.redactedMarker);
      expect(data['reader_mode'], 'paged');
    });

    test('export/import round trip adds and updates without touching others', () async {
      SharedPreferences.setMockInitialValues({
        'reader_alpha': 'a',
        'reader_flag': true,
        'reader_count': 3,
        'reader_ratio': 1.5,
      });
      final source = await SharedPreferences.getInstance();
      final bundle = ReaderSyncLabStore.exportBundle(source)!;
      final preview = ReaderSyncLabStore.previewBundle(bundle);
      expect(preview.valid, isTrue);
      expect(preview.keyCount, 4);
      expect(preview.checksumPresent, isTrue);
      expect(preview.checksumValid, isTrue);
      expect(preview.approxBytes, greaterThan(0));

      SharedPreferences.setMockInitialValues({
        'reader_alpha': 'old',
        'other_key': 'keep',
      });
      final target = await SharedPreferences.getInstance();
      final result = ReaderSyncLabStore.importBundle(target, bundle);
      expect(result.error, isNull);
      expect(result.added, 3);
      expect(result.updated, 1);
      expect(result.skipped, 0);
      expect(target.getString('reader_alpha'), 'a');
      expect(target.getBool('reader_flag'), true);
      expect(target.getInt('reader_count'), 3);
      expect(target.getDouble('reader_ratio'), 1.5);
      expect(target.getString('other_key'), 'keep');
    });

    test('import stores list and map values and skips unsafe keys', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      final payload = jsonEncode(<String, Object>{
        'format': 'best_reader_sync',
        'version': 1,
        'exportedAt': 1,
        'data': <String, Object>{
          'reader_list': <int>[1, 2, 3],
          'reader_map': <String, Object>{'a': 1},
          'other_key': 'skip',
          'reader_': 'empty',
          'reader_bad key': 'skip',
          'reader_sync_lab_backups_v1': '[]',
        },
      });
      final result = ReaderSyncLabStore.importBundle(store, payload);
      expect(result.error, isNull);
      expect(result.added, 2);
      expect(result.skipped, 4);
      expect(store.getString('reader_list'), '[1,2,3]');
      expect(store.getString('reader_map'), '{"a":1}');
      expect(store.containsKey('other_key'), isFalse);
      expect(store.containsKey('reader_sync_lab_backups_v1'), isFalse);
    });

    test('import reports errors for malformed input without throwing', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      expect(
        ReaderSyncLabStore.importBundle(store, 'not json').error,
        ReaderSyncLabStore.errorInvalidJson,
      );
      expect(
        ReaderSyncLabStore.importBundle(store, '{').error,
        ReaderSyncLabStore.errorInvalidJson,
      );
      expect(
        ReaderSyncLabStore.importBundle(store, '[]').error,
        ReaderSyncLabStore.errorInvalidFormat,
      );
      expect(
        ReaderSyncLabStore.importBundle(store, '42').error,
        ReaderSyncLabStore.errorInvalidFormat,
      );
      expect(
        ReaderSyncLabStore.importBundle(store, 'null').error,
        ReaderSyncLabStore.errorInvalidFormat,
      );
      expect(
        ReaderSyncLabStore
            .importBundle(
              store,
              jsonEncode(<String, Object>{'format': 'other', 'version': 1}),
            )
            .error,
        ReaderSyncLabStore.errorInvalidFormat,
      );
      expect(
        ReaderSyncLabStore
            .importBundle(
              store,
              jsonEncode(<String, Object>{
                'format': 'best_reader_sync',
                'version': 'x',
                'data': <String, Object>{},
              }),
            )
            .error,
        ReaderSyncLabStore.errorInvalidFormat,
      );
      expect(
        ReaderSyncLabStore
            .importBundle(
              store,
              jsonEncode(<String, Object>{
                'format': 'best_reader_sync',
                'version': 9,
                'data': <String, Object>{},
              }),
            )
            .error,
        ReaderSyncLabStore.errorUnsupportedVersion,
      );
      expect(
        ReaderSyncLabStore
            .importBundle(
              store,
              jsonEncode(<String, Object>{
                'format': 'best_reader_sync',
                'version': 1,
                'data': <Object>[],
              }),
            )
            .error,
        ReaderSyncLabStore.errorInvalidFormat,
      );
      expect(
        ReaderSyncLabStore.importBundle(null, '{}').error,
        ReaderSyncLabStore.errorStorageUnavailable,
      );
      expect(
        ReaderSyncLabStore.previewBundle('not json').error,
        ReaderSyncLabStore.errorInvalidJson,
      );
      expect(
        ReaderSyncLabStore.previewBundle('[]').error,
        ReaderSyncLabStore.errorInvalidFormat,
      );
    });

    test('checksum verification rejects tampered bundles unless disabled', () async {
      SharedPreferences.setMockInitialValues({'reader_alpha': 'a'});
      final store = await SharedPreferences.getInstance();
      final decoded = _decode(ReaderSyncLabStore.exportBundle(store)!);
      final data = decoded['data'] as Map<String, dynamic>;
      data['reader_alpha'] = 'tampered';
      final tampered = jsonEncode(decoded);
      final rejected = ReaderSyncLabStore.importBundle(store, tampered);
      expect(rejected.error, ReaderSyncLabStore.errorChecksumMismatch);
      expect(rejected.applied, 0);
      expect(store.getString('reader_alpha'), 'a');
      expect(ReaderSyncLabStore.previewBundle(tampered).checksumValid, isFalse);

      await ReaderSyncLabStore.setChecksumVerify(store, false);
      final accepted = ReaderSyncLabStore.importBundle(store, tampered);
      expect(accepted.error, isNull);
      expect(accepted.updated, 1);
      expect(store.getString('reader_alpha'), 'tampered');
    });

    test('conflict policies keep local, merge newest or overwrite', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      final payload = jsonEncode(<String, Object>{
        'format': 'best_reader_sync',
        'version': 1,
        'exportedAt': 1,
        'data': <String, Object>{
          'reader_notes_v1_a': 'short',
          'reader_notes_v1_b': 'much longer incoming',
          'reader_flag': false,
        },
      });

      await ReaderSyncLabStore.setConflictPolicy(
        store,
        ReaderSyncLabStore.conflictKeepLocal,
      );
      await store.setString('reader_notes_v1_a', 'local note');
      await store.setString('reader_notes_v1_b', 'local');
      await store.setBool('reader_flag', true);
      final kept = ReaderSyncLabStore.importBundle(store, payload);
      expect(kept.added, 0);
      expect(kept.updated, 0);
      expect(kept.skipped, 3);
      expect(store.getString('reader_notes_v1_a'), 'local note');
      expect(store.getBool('reader_flag'), true);

      await ReaderSyncLabStore.setConflictPolicy(
        store,
        ReaderSyncLabStore.conflictMergeNewest,
      );
      final merged = ReaderSyncLabStore.importBundle(store, payload);
      expect(merged.updated, 1);
      expect(merged.skipped, 2);
      expect(store.getString('reader_notes_v1_a'), 'local note');
      expect(store.getString('reader_notes_v1_b'), 'much longer incoming');
      expect(store.getBool('reader_flag'), true);

      await ReaderSyncLabStore.setConflictPolicy(
        store,
        ReaderSyncLabStore.conflictOverwrite,
      );
      final overwritten = ReaderSyncLabStore.importBundle(store, payload);
      expect(overwritten.updated, 3);
      expect(store.getString('reader_notes_v1_a'), 'short');
      expect(store.getBool('reader_flag'), false);

      final noOverwrite = ReaderSyncLabStore.importBundle(
        store,
        payload,
        overwrite: false,
      );
      expect(noOverwrite.skipped, 3);
    });

    test('resetAll only clears sync lab keys and targeted clears stay scoped', () async {
      SharedPreferences.setMockInitialValues({
        'reader_sync_lab_cadence_v1': 'daily',
        'reader_sync_lab_backups_v1': '[]',
        'reader_sync_lab_stats_v1': '{}',
        'reader_mode': 'paged',
        'other_key': 'keep',
      });
      final store = await SharedPreferences.getInstance();
      expect(await ReaderSyncLabStore.clearBackups(store), isTrue);
      expect(store.containsKey(ReaderSyncLabStore.backupsKey), isFalse);
      expect(store.containsKey(ReaderSyncLabStore.statsKey), isTrue);
      expect(await ReaderSyncLabStore.resetStats(store), isTrue);
      expect(store.containsKey(ReaderSyncLabStore.statsKey), isFalse);
      expect(store.containsKey(ReaderSyncLabStore.cadenceKey), isTrue);

      final removed = await ReaderSyncLabStore.resetAll(store);
      expect(removed, 1);
      expect(store.containsKey(ReaderSyncLabStore.cadenceKey), isFalse);
      expect(store.getString('reader_mode'), 'paged');
      expect(store.getString('other_key'), 'keep');
      expect(await ReaderSyncLabStore.resetAll(null), 0);
    });

    test('choice getters validate and default safely', () async {
      final store = await SharedPreferences.getInstance();
      expect(ReaderSyncLabStore.backupCadence(store), 'off');
      expect(ReaderSyncLabStore.backupRetention(store), 5);
      expect(ReaderSyncLabStore.conflictPolicy(store), 'overwrite');
      expect(ReaderSyncLabStore.statsRetentionDays(store), 90);
      expect(ReaderSyncLabStore.statsScope(store), 'device');
      expect(ReaderSyncLabStore.sessionLogLimit(store), 50);
      expect(ReaderSyncLabStore.checksumVerify(store), isTrue);
      expect(ReaderSyncLabStore.prettyJson(store), isTrue);
      expect(ReaderSyncLabStore.compactExport(store), isFalse);
      expect(ReaderSyncLabStore.autoTrimHistory(store), isTrue);

      await ReaderSyncLabStore.setBackupCadence(store, 'bogus');
      await ReaderSyncLabStore.setBackupRetention(store, 7);
      await ReaderSyncLabStore.setStatsRetentionDays(store, 0);
      await ReaderSyncLabStore.setSessionLogLimit(store, 100);
      await ReaderSyncLabStore.setStatsScope(store, 'both');
      expect(ReaderSyncLabStore.backupCadence(store), 'off');
      expect(ReaderSyncLabStore.backupRetention(store), 5);
      expect(ReaderSyncLabStore.statsRetentionDays(store), 0);
      expect(ReaderSyncLabStore.sessionLogLimit(store), 100);
      expect(ReaderSyncLabStore.statsScope(store), 'both');

      await store.setString(ReaderSyncLabStore.cadenceKey, 'corrupt');
      expect(ReaderSyncLabStore.backupCadence(store), 'off');
      await store.setString(ReaderSyncLabStore.statsKey, 'not json');
      expect(ReaderSyncLabStore.stats(store)['exports'], 0);
      await store.setString(ReaderSyncLabStore.backupsKey, 'not json');
      expect(ReaderSyncLabStore.backups(store), isEmpty);
    });

    test('saveBackup trims to retention and bumps stats', () async {
      SharedPreferences.setMockInitialValues({
        'reader_mode': 'paged',
        'reader_notes_v1_a': 'note',
      });
      final store = await SharedPreferences.getInstance();
      await ReaderSyncLabStore.setBackupRetention(store, 3);
      for (var i = 0; i < 5; i++) {
        final saved = await ReaderSyncLabStore.saveBackup(
          store,
          now: DateTime.utc(2026, 1, 1 + i),
        );
        expect(saved, isTrue);
      }
      final backups = ReaderSyncLabStore.backups(store);
      expect(backups.length, 3);
      expect(backups.first['at'], DateTime.utc(2026, 1, 5).millisecondsSinceEpoch);
      expect(backups.last['at'], DateTime.utc(2026, 1, 3).millisecondsSinceEpoch);
      expect(backups.first['keys'], 3);
      expect(ReaderSyncLabStore.stats(store)['backups'], 5);
      expect(await ReaderSyncLabStore.saveBackup(null), isFalse);
    });
  });

  group('ReaderSyncLabSheet', () {
    testWidgets('renders controls at 320x640 without overflow', (tester) async {
      final fixture = await _pumpSheet(
        tester,
        initial: const {
          'reader_mode': 'paged',
          'reader_notes_v1_a': 'private note',
          'other': 'keep',
        },
      );
      for (final key in const [
        'reader-sync-sheet',
        'reader-sync-close',
        'reader-sync-preview',
        'reader-sync-export',
        'reader-sync-export-field',
        'reader-sync-copy',
        'reader-sync-import-field',
        'reader-sync-import',
        'reader-sync-status',
        'reader-sync-cadence-daily',
        'reader-sync-retention-10',
        'reader-sync-toggle-settings',
        'reader-sync-toggle-checksum',
        'reader-sync-backup-now',
        'reader-sync-clear-backups',
        'reader-sync-reset-stats',
        'reader-sync-reset',
      ]) {
        expect(find.byKey(ValueKey<String>(key)), findsOneWidget, reason: key);
      }
      expect(fixture.store.getString('other'), 'keep');
      expect(tester.takeException(), isNull);
    });

    testWidgets('choices and toggles persist', (tester) async {
      final fixture = await _pumpSheet(
        tester,
        initial: const {'reader_mode': 'paged'},
      );
      await _tapKey(tester, 'reader-sync-cadence-daily');
      expect(
        ReaderSyncLabStore.backupCadence(fixture.store),
        'daily',
      );
      await _tapKey(tester, 'reader-sync-cadence-weekly');
      expect(ReaderSyncLabStore.backupCadence(fixture.store), 'weekly');
      await _tapKey(tester, 'reader-sync-retention-10');
      expect(ReaderSyncLabStore.backupRetention(fixture.store), 10);
      await _tapKey(tester, 'reader-sync-conflict-keep_local');
      expect(
        ReaderSyncLabStore.conflictPolicy(fixture.store),
        'keep_local',
      );
      await _tapKey(tester, 'reader-sync-history-0');
      expect(ReaderSyncLabStore.statsRetentionDays(fixture.store), 0);
      await _tapKey(tester, 'reader-sync-scope-both');
      expect(ReaderSyncLabStore.statsScope(fixture.store), 'both');
      await _tapKey(tester, 'reader-sync-limit-100');
      expect(ReaderSyncLabStore.sessionLogLimit(fixture.store), 100);
      await _tapKey(tester, 'reader-sync-toggle-compact');
      expect(ReaderSyncLabStore.compactExport(fixture.store), isTrue);
      await _tapKey(tester, 'reader-sync-toggle-redact-titles');
      expect(ReaderSyncLabStore.redactTitles(fixture.store), isTrue);
      await _tapKey(tester, 'reader-sync-toggle-checksum');
      expect(ReaderSyncLabStore.checksumVerify(fixture.store), isFalse);
      await _tapKey(tester, 'reader-sync-toggle-auto-trim');
      expect(ReaderSyncLabStore.autoTrimHistory(fixture.store), isFalse);
      await _tapKey(tester, 'reader-sync-toggle-share');
      expect(ReaderSyncLabStore.shareExportTarget(fixture.store), isTrue);
      expect(fixture.changed, isNotEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('backup, clear and reset stats actions work', (tester) async {
      final fixture = await _pumpSheet(
        tester,
        initial: const {'reader_mode': 'paged', 'other': 'keep'},
      );
      await _tapKey(tester, 'reader-sync-backup-now');
      expect(
        ReaderSyncLabStore.backups(fixture.store).length,
        1,
      );
      expect(
        ReaderSyncLabStore.backups(fixture.store).first['at'],
        DateTime.utc(2026, 1, 2, 3, 4, 5).millisecondsSinceEpoch,
      );
      await _tapKey(tester, 'reader-sync-reset-stats');
      expect(fixture.store.containsKey(ReaderSyncLabStore.statsKey), isFalse);
      await _tapKey(tester, 'reader-sync-clear-backups');
      expect(fixture.store.containsKey(ReaderSyncLabStore.backupsKey), isFalse);
      expect(fixture.store.getString('other'), 'keep');
      expect(tester.takeException(), isNull);
    });

    testWidgets('export, copy, paste import restores bundle and shows status', (
      tester,
    ) async {
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final Object? args = call.arguments;
          if (args is Map<Object?, Object?>) {
            final Object? text = args['text'];
            if (text is String) copied = text;
          }
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      final fixture = await _pumpSheet(
        tester,
        initial: const {
          'reader_mode': 'paged',
          'reader_notes_v1_a': 'private note',
          'other': 'keep',
        },
      );
      await _tapKey(tester, 'reader-sync-cadence-daily');
      await _tapKey(tester, 'reader-sync-copy');
      expect(copied, isNotNull);
      expect(copied!, contains('best_reader_sync'));
      expect(find.text('Bundle copied'), findsOneWidget);

      await _tapKey(tester, 'reader-sync-export');
      final exportField = tester.widget<TextField>(
        find.byKey(const ValueKey<String>('reader-sync-export-field')),
      );
      final exported = exportField.controller!.text;
      expect(exported, contains('best_reader_sync'));
      expect(_decode(exported)['format'], 'best_reader_sync');
      final data = _decode(exported)['data'] as Map<String, dynamic>;
      expect(data['reader_sync_lab_cadence_v1'], 'daily');

      await fixture.store.setString(ReaderSyncLabStore.cadenceKey, 'off');
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('reader-sync-import-field')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('reader-sync-import-field')),
        exported,
      );
      await _tapKey(tester, 'reader-sync-import');
      expect(
        ReaderSyncLabStore.backupCadence(fixture.store),
        'daily',
      );
      expect(fixture.store.getString('reader_notes_v1_a'), 'private note');
      expect(fixture.store.getString('other'), 'keep');
      final status = tester.widget<Text>(
        find.byKey(const ValueKey<String>('reader-sync-status')),
      );
      expect(status.data ?? '', contains('Import complete'));
      expect(fixture.changed, isNotEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('reader-sync-import-field')),
        'not json',
      );
      await _tapKey(tester, 'reader-sync-import');
      final invalid = tester.widget<Text>(
        find.byKey(const ValueKey<String>('reader-sync-status')),
      );
      expect(invalid.data, 'Invalid JSON.');
      expect(
        ReaderSyncLabStore.backupCadence(fixture.store),
        'daily',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('reset requires confirmation and clears only sync lab keys', (
      tester,
    ) async {
      final fixture = await _pumpSheet(
        tester,
        initial: const {'reader_mode': 'paged', 'other': 'keep'},
      );
      await _tapKey(tester, 'reader-sync-cadence-daily');
      expect(fixture.store.containsKey(ReaderSyncLabStore.cadenceKey), isTrue);
      await _tapKey(tester, 'reader-sync-reset');
      expect(
        find.byKey(const ValueKey<String>('reader-sync-confirm-reset')),
        findsOneWidget,
      );
      await _tapKey(tester, 'reader-sync-confirm-cancel');
      expect(fixture.store.containsKey(ReaderSyncLabStore.cadenceKey), isTrue);

      await _tapKey(tester, 'reader-sync-reset');
      await _tapKey(tester, 'reader-sync-confirm-reset');
      expect(
        fixture.store
            .getKeys()
            .where((String k) => k.startsWith(ReaderSyncLabStore.prefix)),
        isEmpty,
      );
      expect(fixture.store.getString('reader_mode'), 'paged');
      expect(fixture.store.getString('other'), 'keep');
      expect(tester.takeException(), isNull);
    });
  });
}
