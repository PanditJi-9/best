import 'dart:convert';

import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_data_lab.dart';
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
    ref: const SourceRef('test', 'reader-data-lab-fixture'),
    title: 'Data lab manga',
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
          body: ReaderDataLabSheet(
            media: media,
            onChanged: () => changed.add(1),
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ReaderDataLabStore', () {
    test('exportJson is deterministic and only includes reader primitives', () async {
      SharedPreferences.setMockInitialValues({
        'reader_alpha': 'a',
        'reader_flag': true,
        'reader_count': 3,
        'reader_ratio': 1.5,
        'reader_list': <String>['x'],
        'unrelated': 'skip',
      });
      final store = await SharedPreferences.getInstance();
      final first = ReaderDataLabStore.exportJson(store);
      final second = ReaderDataLabStore.exportJson(store);
      expect(second, first);
      final decoded = jsonDecode(first) as Map<String, dynamic>;
      expect(decoded['version'], 1);
      final keys = decoded['keys'] as Map<String, dynamic>;
      expect(keys.keys.toList(), [
        'reader_alpha',
        'reader_count',
        'reader_flag',
        'reader_ratio',
      ]);
      expect(keys['reader_alpha'], 'a');
      expect(keys['reader_flag'], true);
      expect(keys['reader_count'], 3);
      expect(keys['reader_ratio'], 1.5);
      expect(keys.containsKey('reader_list'), isFalse);
      expect(keys.containsKey('unrelated'), isFalse);
      expect(ReaderDataLabStore.exportJson(null), '{"version":1,"keys":{}}');
    });

    test('round-trip import adds values, updates existing and skips non-reader keys',
        () async {
      SharedPreferences.setMockInitialValues({
        'reader_alpha': 'a',
        'reader_flag': true,
        'reader_count': 3,
        'reader_ratio': 1.5,
        'unrelated': 'skip',
      });
      final source = await SharedPreferences.getInstance();
      final backup = ReaderDataLabStore.exportJson(source);
      SharedPreferences.setMockInitialValues({'reader_alpha': 'old'});
      final target = await SharedPreferences.getInstance();
      final result = ReaderDataLabStore.importJson(target, backup);
      expect(result.error, isNull);
      expect(result.updated, 1);
      expect(result.added, 3);
      expect(result.skipped, 0);
      expect(target.getString('reader_alpha'), 'a');
      expect(target.getBool('reader_flag'), true);
      expect(target.getInt('reader_count'), 3);
      expect(target.getDouble('reader_ratio'), 1.5);
      expect(target.containsKey('unrelated'), isFalse);
    });

    test('importJson skips non-reader keys and unsupported value types',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'version': 1,
        'keys': {
          'reader_ok': 'yes',
          'other_key': 'no',
          '': 'empty',
          'reader_bad': [1, 2],
        },
      });
      final result = ReaderDataLabStore.importJson(store, payload);
      expect(result.error, isNull);
      expect(result.added, 1);
      expect(result.skipped, 3);
      expect(store.getString('reader_ok'), 'yes');
      expect(store.containsKey('other_key'), isFalse);
      expect(store.containsKey('reader_bad'), isFalse);
    });

    test('importJson returns errors without throwing', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      final invalid = ReaderDataLabStore.importJson(store, 'not json');
      expect(invalid.error, ReaderDataLabStore.errorInvalidJson);
      expect(invalid.applied, 0);
      final badFormat = ReaderDataLabStore.importJson(store, '[]');
      expect(badFormat.error, ReaderDataLabStore.errorInvalidFormat);
      final badVersion = ReaderDataLabStore.importJson(
        store,
        jsonEncode({'version': 9, 'keys': <String, Object>{}}),
      );
      expect(badVersion.error, ReaderDataLabStore.errorUnsupportedVersion);
      final noStorage = ReaderDataLabStore.importJson(null, '{}');
      expect(noStorage.error, ReaderDataLabStore.errorStorageUnavailable);
      expect(() => ReaderDataLabStore.importJson(store, '{'), returnsNormally);
    });

    test('clear helpers remove only their matching reader keys', () async {
      SharedPreferences.setMockInitialValues({
        'reader_history_v1': '{}',
        'reader_daily_pages_goal_v1': 20,
        'reader_notes_v1_a': 'note',
        'reader_bookmarks_v1': '[]',
        'reader_recents_v1_a': '[]',
        'reader_comfort_presets_v1': '{}',
        'reader_filter_profiles_v1': '{}',
        'reader_a11y_hud_scale_v1': 1.0,
        'reader_profiles_v1': '{}',
        'reader_mode': 'paged',
        'other_key': 'keep',
      });
      final store = await SharedPreferences.getInstance();

      expect(await ReaderDataLabStore.clearHistory(store), 2);
      expect(store.containsKey('reader_history_v1'), isFalse);
      expect(store.containsKey('reader_daily_pages_goal_v1'), isFalse);
      expect(store.containsKey('reader_notes_v1_a'), isTrue);

      expect(await ReaderDataLabStore.clearNotes(store), 3);
      expect(store.containsKey('reader_notes_v1_a'), isFalse);
      expect(store.containsKey('reader_bookmarks_v1'), isFalse);
      expect(store.containsKey('reader_recents_v1_a'), isFalse);
      expect(store.containsKey('reader_comfort_presets_v1'), isTrue);

      expect(await ReaderDataLabStore.clearPresets(store), 2);
      expect(store.containsKey('reader_comfort_presets_v1'), isFalse);
      expect(store.containsKey('reader_filter_profiles_v1'), isFalse);
      expect(store.containsKey('reader_a11y_hud_scale_v1'), isTrue);

      expect(await ReaderDataLabStore.clearA11y(store), 1);
      expect(store.containsKey('reader_a11y_hud_scale_v1'), isFalse);
      expect(store.containsKey('reader_profiles_v1'), isTrue);
      expect(store.getString('other_key'), 'keep');

      expect(await ReaderDataLabStore.clearAllReader(store), 2);
      expect(store.containsKey('reader_profiles_v1'), isFalse);
      expect(store.containsKey('reader_mode'), isFalse);
      expect(store.getString('other_key'), 'keep');
    });

    test('storageSummary counts categories and approximate size', () async {
      SharedPreferences.setMockInitialValues({
        'reader_mode': 'paged',
        'reader_profiles_v1': '{}',
        'reader_notes_v1_a': 'hello',
        'reader_history_v1': '{}',
        'reader_a11y_hud_scale_v1': 1.0,
        'reader_comfort_presets_v1': '{}',
        'reader_filter_profiles_v1': '{}',
        'other_key': 'ignored',
      });
      final store = await SharedPreferences.getInstance();
      final summary = ReaderDataLabStore.storageSummary(store);
      expect(summary.totalKeys, 7);
      expect(summary.prefs, 1);
      expect(summary.profiles, 1);
      expect(summary.notes, 1);
      expect(summary.history, 1);
      expect(summary.comfortA11y, 1);
      expect(summary.presets, 2);
      expect(summary.approxBytes, greaterThan(0));
    });
  });

  group('ReaderDataLabSheet', () {
    testWidgets('renders all controls at 320x640 without overflow', (
      tester,
    ) async {
      final fixture = await _pumpSheet(
        tester,
        initial: const {'reader_mode': 'paged', 'other': 'keep'},
      );
      expect(fixture.store.getString('reader_mode'), 'paged');
      for (final key in const [
        'reader-data-sheet',
        'reader-data-close',
        'reader-data-summary',
        'reader-data-export',
        'reader-data-copy',
        'reader-data-import-field',
        'reader-data-import',
        'reader-data-import-status',
        'reader-data-clear-history',
        'reader-data-clear-notes',
        'reader-data-clear-presets',
        'reader-data-clear-a11y',
        'reader-data-clear-all',
      ]) {
        expect(find.byKey(ValueKey<String>(key)), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('copy writes exported JSON to the clipboard', (tester) async {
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
        initial: const {'reader_mode': 'paged'},
      );
      await _tapKey(tester, 'reader-data-copy');
      expect(copied, ReaderDataLabStore.exportJson(fixture.store));
      expect(find.text('Reader data copied'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('import field applies backup JSON and reports status', (
      tester,
    ) async {
      final fixture = await _pumpSheet(
        tester,
        initial: const {'reader_mode': 'paged', 'other': 'keep'},
      );
      final payload = jsonEncode({
        'version': 1,
        'keys': {
          'reader_foo': 'bar',
          'reader_count': 7,
          'other_key': 'skip',
        },
      });
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('reader-data-import-field')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('reader-data-import-field')),
        payload,
      );
      await _tapKey(tester, 'reader-data-import');
      expect(fixture.store.getString('reader_foo'), 'bar');
      expect(fixture.store.getInt('reader_count'), 7);
      expect(fixture.store.containsKey('other_key'), isFalse);
      expect(find.text('Import complete.'), findsWidgets);
      expect(fixture.changed, isNotEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('clear buttons require confirmation and reset all works', (
      tester,
    ) async {
      final fixture = await _pumpSheet(
        tester,
        initial: const {
          'reader_history_v1': '{}',
          'reader_notes_v1_a': 'note',
          'reader_a11y_hud_scale_v1': 1.0,
          'reader_comfort_presets_v1': '{}',
          'reader_mode': 'paged',
          'other_key': 'keep',
        },
      );
      await _tapKey(tester, 'reader-data-clear-history');
      expect(
        find.byKey(const ValueKey<String>('reader-data-confirm-clear')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('reader-data-confirm-cancel')),
      );
      await tester.pumpAndSettle();
      expect(fixture.store.containsKey('reader_history_v1'), isTrue);
      expect(fixture.changed, isEmpty);

      await _tapKey(tester, 'reader-data-clear-history');
      await tester.tap(
        find.byKey(const ValueKey<String>('reader-data-confirm-clear')),
      );
      await tester.pumpAndSettle();
      expect(fixture.store.containsKey('reader_history_v1'), isFalse);
      expect(fixture.store.containsKey('reader_notes_v1_a'), isTrue);
      expect(fixture.changed, isNotEmpty);

      await _tapKey(tester, 'reader-data-clear-all');
      await tester.tap(
        find.byKey(const ValueKey<String>('reader-data-confirm-clear')),
      );
      await tester.pumpAndSettle();
      expect(fixture.store.containsKey('reader_mode'), isFalse);
      expect(fixture.store.containsKey('reader_notes_v1_a'), isFalse);
      expect(fixture.store.containsKey('reader_a11y_hud_scale_v1'), isFalse);
      expect(fixture.store.containsKey('reader_comfort_presets_v1'), isFalse);
      expect(fixture.store.getString('other_key'), 'keep');
      expect(tester.takeException(), isNull);
    });
  });
}
