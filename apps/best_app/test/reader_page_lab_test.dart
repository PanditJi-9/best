import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_page_lab.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LabFixture {
  const _LabFixture(this.store, this.readChanged, this.readCopied);

  final SharedPreferences store;
  final int Function() readChanged;
  final String? Function() readCopied;
}

Future<_LabFixture> _pumpLab(
  WidgetTester tester, {
  Map<String, Object> initial = const {},
}) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(initial);
  final store = await SharedPreferences.getInstance();
  String? copied;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied =
              (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      });
  addTearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });
  final media = Media(
    ref: const SourceRef('test', 'reader-page-lab-fixture'),
    title: 'Motion manga',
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
          body: ReaderPageLabSheet(
            media: media,
            onChanged: () => changed++,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _LabFixture(store, () => changed, () => copied);
}

Future<void> _tapVisible(WidgetTester tester, Key key) async {
  final target = find.byKey(key);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('page lab persists style, speed, auto-scroll and toggles', (
    tester,
  ) async {
    final fixture = await _pumpLab(tester);
    final store = fixture.store;
    expect(find.byKey(const ValueKey('reader-page-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-page-preview')), findsOneWidget);

    await _tapVisible(tester, const ValueKey('reader-page-style-fade'));
    expect(store.getString(ReaderPageLabStore.transitionKey), 'fade');

    await _tapVisible(tester, const ValueKey('reader-page-style-none'));
    expect(store.getString(ReaderPageLabStore.transitionKey), 'none');

    await _tapVisible(tester, const ValueKey('reader-page-speed-relaxed'));
    expect(store.getString(ReaderPageLabStore.speedKey), 'relaxed');

    await _tapVisible(tester, const ValueKey('reader-page-autoscroll-3.0'));
    expect(store.getDouble(ReaderPageLabStore.autoScrollKey), 3.0);

    await _tapVisible(tester, const ValueKey('reader-page-toggle-anim'));
    expect(store.getBool(ReaderPageLabStore.turnAnimationKey), isFalse);

    await _tapVisible(tester, const ValueKey('reader-page-toggle-reduce'));
    expect(store.getBool(ReaderPageLabStore.reduceMotionKey), isTrue);

    await _tapVisible(tester, const ValueKey('reader-page-toggle-parallax'));
    expect(store.getBool(ReaderPageLabStore.parallaxKey), isFalse);

    await _tapVisible(tester, const ValueKey('reader-page-toggle-snap'));
    expect(store.getBool(ReaderPageLabStore.snapKey), isFalse);

    await _tapVisible(tester, const ValueKey('reader-page-toggle-awake'));
    expect(store.getBool(ReaderPageLabStore.keepAwakeKey), isTrue);

    expect(fixture.readChanged(), greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('page lab copies settings and resets defaults', (tester) async {
    final fixture = await _pumpLab(
      tester,
      initial: {
        ReaderPageLabStore.transitionKey: 'fade',
        ReaderPageLabStore.speedKey: 'relaxed',
        ReaderPageLabStore.autoScrollKey: 2.0,
        ReaderPageLabStore.turnAnimationKey: false,
        ReaderPageLabStore.reduceMotionKey: true,
        ReaderPageLabStore.parallaxKey: false,
        ReaderPageLabStore.snapKey: false,
        ReaderPageLabStore.keepAwakeKey: true,
      },
    );
    final store = fixture.store;
    final l10n = AppLocalizations.of(
      tester.element(find.byKey(const ValueKey('reader-page-sheet'))),
    );
    expect(l10n.readerPageLabTitle, isNotEmpty);

    await _tapVisible(tester, const ValueKey('reader-page-copy'));
    final copied = fixture.readCopied();
    expect(copied, isNotNull);
    expect(copied, startsWith(l10n.readerPageLabTitle));
    expect(copied, contains('Style: Fade'));
    expect(copied, contains('Speed: Relaxed'));
    expect(copied, contains('Auto-scroll: 2.0×'));
    expect(copied, contains('Keep screen awake: On'));
    expect(find.text(l10n.readerPageLabCopied), findsOneWidget);

    await _tapVisible(tester, const ValueKey('reader-page-reset'));
    for (final key in ReaderPageLabStore.allKeys) {
      expect(store.get(key), isNull, reason: key);
    }
    expect(ReaderPageLabStore.transition(store), 'slide');
    expect(ReaderPageLabStore.speed(store), 'balanced');
    expect(ReaderPageLabStore.autoScrollSpeed(store), 1.0);
    expect(ReaderPageLabStore.turnAnimation(store), isTrue);
    expect(ReaderPageLabStore.reduceMotion(store), isFalse);
    expect(ReaderPageLabStore.parallax(store), isTrue);
    expect(ReaderPageLabStore.snapToPage(store), isTrue);
    expect(ReaderPageLabStore.keepScreenAwake(store), isFalse);
    expect(find.text(l10n.readerPageLabResetDone), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('page lab close button pops the sheet', (tester) async {
    final media = Media(
      ref: const SourceRef('test', 'reader-page-lab-close'),
      title: 'Motion manga',
      kind: MediaKind.manga,
      inLibrary: true,
    );
    SharedPreferences.setMockInitialValues(const {});
    final store = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: bestTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (_) => ReaderPageLabSheet(media: media),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-page-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reader-page-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-page-sheet')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('transitionDuration maps speeds, reduce motion and clamps prefs', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    expect(
      ReaderPageLabStore.transitionDuration(prefs),
      const Duration(milliseconds: 240),
    );
    expect(
      ReaderPageLabStore.transitionDuration(null),
      const Duration(milliseconds: 240),
    );

    await ReaderPageLabStore.setSpeed(prefs, ReaderPageLabStore.speedInstant);
    expect(ReaderPageLabStore.transitionDuration(prefs), Duration.zero);
    await ReaderPageLabStore.setSpeed(prefs, ReaderPageLabStore.speedFast);
    expect(
      ReaderPageLabStore.transitionDuration(prefs),
      const Duration(milliseconds: 120),
    );
    await ReaderPageLabStore.setSpeed(
      prefs,
      ReaderPageLabStore.speedBalanced,
    );
    expect(
      ReaderPageLabStore.transitionDuration(prefs),
      const Duration(milliseconds: 240),
    );
    await ReaderPageLabStore.setSpeed(prefs, ReaderPageLabStore.speedRelaxed);
    expect(
      ReaderPageLabStore.transitionDuration(prefs),
      const Duration(milliseconds: 360),
    );
    await ReaderPageLabStore.setReduceMotion(prefs, true);
    expect(ReaderPageLabStore.transitionDuration(prefs), Duration.zero);

    await ReaderPageLabStore.setSpeed(prefs, 'bogus');
    expect(ReaderPageLabStore.speed(prefs), 'relaxed');
    await ReaderPageLabStore.setTransition(prefs, 'bogus');
    expect(ReaderPageLabStore.transition(prefs), 'slide');
    await prefs.setDouble(ReaderPageLabStore.autoScrollKey, 99);
    expect(ReaderPageLabStore.autoScrollSpeed(prefs), 3.0);
    await prefs.setDouble(ReaderPageLabStore.autoScrollKey, -2);
    expect(ReaderPageLabStore.autoScrollSpeed(prefs), 0.5);
    await prefs.setString(ReaderPageLabStore.transitionKey, 'nope');
    expect(ReaderPageLabStore.transition(prefs), 'slide');
  });
}
