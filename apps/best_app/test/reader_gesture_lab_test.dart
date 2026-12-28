import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_gesture_lab.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SharedPreferences> _pumpSheet(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  Map<String, Object> preferences = const {},
  VoidCallback? onChanged,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(preferences);
  final store = await SharedPreferences.getInstance();
  final media = Media(
    ref: const SourceRef('test', 'reader-gesture-fixture'),
    title: 'Gesture manga',
    kind: MediaKind.manga,
    inLibrary: true,
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
  });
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
          body: ReaderGestureSheet(media: media, onChanged: onChanged),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey<String>(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void _mockClipboard(void Function(String text) onCopied) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      final arguments = call.arguments;
      if (arguments is Map) {
        final text = arguments['text'];
        if (text is String) onCopied(text);
      }
    }
    return null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });
}

void main() {
  testWidgets('gesture lab renders and persists every gesture choice', (
    tester,
  ) async {
    var changed = 0;
    final store = await _pumpSheet(tester, onChanged: () => changed++);
    expect(find.byKey(const ValueKey('reader-gesture-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-gesture-preview')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('reader-gesture-preview-zoom')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('reader-gesture-close')), findsOneWidget);

    await _tapKey(tester, 'reader-gesture-sens-high');
    expect(store.getString(ReaderGestureLabStore.sensitivityKey), 'high');

    await _tapKey(tester, 'reader-gesture-zoom-toggle');
    expect(store.getBool(ReaderGestureLabStore.doubleTapZoomKey), isFalse);
    await _tapKey(tester, 'reader-gesture-zoom-2.5');
    expect(store.getDouble(ReaderGestureLabStore.zoomStepKey), 2.5);

    await _tapKey(tester, 'reader-gesture-tap-toggle');
    expect(store.getBool(ReaderGestureLabStore.tapZonesKey), isFalse);
    await _tapKey(tester, 'reader-gesture-tap-wide');
    expect(store.getString(ReaderGestureLabStore.tapZoneSizeKey), 'wide');
    await _tapKey(tester, 'reader-gesture-mirror');
    expect(store.getBool(ReaderGestureLabStore.mirrorTapKey), isTrue);

    await _tapKey(tester, 'reader-gesture-invert-h');
    expect(store.getBool(ReaderGestureLabStore.invertHKey), isTrue);
    await _tapKey(tester, 'reader-gesture-invert-v');
    expect(store.getBool(ReaderGestureLabStore.invertVKey), isTrue);

    await _tapKey(tester, 'reader-gesture-long-bookmark');
    expect(store.getString(ReaderGestureLabStore.longPressKey), 'bookmark');

    await _tapKey(tester, 'reader-gesture-edge-guard');
    expect(store.getBool(ReaderGestureLabStore.edgeGuardKey), isFalse);
    await _tapKey(tester, 'reader-gesture-haptic');
    expect(store.getBool(ReaderGestureLabStore.hapticKey), isFalse);
    await _tapKey(tester, 'reader-gesture-one-hand');
    expect(store.getBool(ReaderGestureLabStore.oneHandKey), isTrue);

    expect(changed, greaterThanOrEqualTo(12));
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview mirrors zones and shows direction hints', (
    tester,
  ) async {
    await _pumpSheet(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ReaderGestureSheet)),
    );
    final prev = find.byKey(
      const ValueKey('reader-gesture-preview-zone-prev'),
    );
    final next = find.byKey(
      const ValueKey('reader-gesture-preview-zone-next'),
    );
    expect(tester.getCenter(prev).dx, lessThan(tester.getCenter(next).dx));
    expect(
      find.byKey(const ValueKey('reader-gesture-preview-vertical')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('reader-gesture-preview-onehand')),
      findsNothing,
    );

    await _tapKey(tester, 'reader-gesture-mirror');
    expect(tester.getCenter(prev).dx, greaterThan(tester.getCenter(next).dx));

    await _tapKey(tester, 'reader-gesture-invert-v');
    expect(
      find.byKey(const ValueKey('reader-gesture-preview-vertical')),
      findsOneWidget,
    );
    await _tapKey(tester, 'reader-gesture-one-hand');
    expect(
      find.byKey(const ValueKey('reader-gesture-preview-onehand')),
      findsOneWidget,
    );

    await _tapKey(tester, 'reader-gesture-tap-toggle');
    expect(
      find.byKey(const ValueKey('reader-gesture-preview-zone-prev')),
      findsNothing,
    );
    expect(find.text(l10n.readerGestureLabTapOff), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('copy writes summary and reset restores defaults', (
    tester,
  ) async {
    var copied = '';
    _mockClipboard((text) => copied = text);
    final store = await _pumpSheet(
      tester,
      preferences: const {
        ReaderGestureLabStore.sensitivityKey: ReaderGestureLabStore.sensHigh,
        ReaderGestureLabStore.zoomStepKey: 2.5,
        ReaderGestureLabStore.longPressKey: ReaderGestureLabStore.longOcr,
        ReaderGestureLabStore.invertHKey: true,
      },
    );

    await _tapKey(tester, 'reader-gesture-copy');
    expect(copied, contains('Gesture tuning lab'));
    expect(copied, contains('High'));
    expect(copied, contains('2.5×'));
    expect(copied, contains('OCR'));
    expect(copied, contains('Invert horizontal swipe: On'));
    expect(find.text('Gesture settings copied'), findsOneWidget);

    await _tapKey(tester, 'reader-gesture-reset');
    for (final key in ReaderGestureLabStore.allKeys) {
      expect(store.get(key), isNull, reason: key);
    }
    expect(
      ReaderGestureLabStore.sensitivityName(store),
      ReaderGestureLabStore.sensMedium,
    );
    expect(ReaderGestureLabStore.zoomStep(store), 2.0);
    expect(ReaderGestureLabStore.tapZonesEnabled(store), isTrue);
    expect(ReaderGestureLabStore.hapticEnabled(store), isTrue);
    expect(find.text('Gesture settings reset'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('gesture lab scrolls cleanly on a 320x640 screen', (
    tester,
  ) async {
    final store = await _pumpSheet(
      tester,
      size: const Size(320, 640),
      preferences: const {
        ReaderGestureLabStore.oneHandKey: true,
        ReaderGestureLabStore.invertVKey: true,
      },
    );
    expect(find.byKey(const ValueKey('reader-gesture-sheet')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('reader-gesture-preview-onehand')),
      findsOneWidget,
    );

    await _tapKey(tester, 'reader-gesture-sens-low');
    expect(store.getString(ReaderGestureLabStore.sensitivityKey), 'low');
    await _tapKey(tester, 'reader-gesture-long-off');
    expect(store.getString(ReaderGestureLabStore.longPressKey), 'off');
    await _tapKey(tester, 'reader-gesture-zoom-1.5');
    expect(store.getDouble(ReaderGestureLabStore.zoomStepKey), 1.5);
    await _tapKey(tester, 'reader-gesture-tap-narrow');
    expect(store.getString(ReaderGestureLabStore.tapZoneSizeKey), 'narrow');

    final reset = find.byKey(const ValueKey('reader-gesture-reset'));
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    expect(reset, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('store clamps invalid and out-of-range values', () {
    expect(
      ReaderGestureLabStore.clampSensitivity('warp'),
      ReaderGestureLabStore.sensMedium,
    );
    expect(
      ReaderGestureLabStore.clampTapZoneSize('huge'),
      ReaderGestureLabStore.tapStandard,
    );
    expect(
      ReaderGestureLabStore.clampLongPressAction('zoom'),
      ReaderGestureLabStore.longMenu,
    );
    expect(ReaderGestureLabStore.clampZoomStep(9.0), 2.5);
    expect(ReaderGestureLabStore.clampZoomStep(0.1), 1.5);
    expect(ReaderGestureLabStore.clampZoomStep(2.1), 2.0);
    expect(ReaderGestureLabStore.clampZoomStep(2.4), 2.5);
  });
}
