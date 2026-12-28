import 'dart:convert';

import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/reader/reader_typography_lab.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Harness {
  _Harness(this.store, this.media);

  final SharedPreferences store;
  final Media media;
  int changes = 0;
  String? copied;
}

const ReaderTypoProfile _customProfile = ReaderTypoProfile(
  fontScale: 1.25,
  lineHeight: 1.7,
  opacity: 0.8,
  padding: 14,
  radius: 18,
  outline: false,
  weight: ReaderTypoProfile.weightBold,
  align: ReaderTypoProfile.alignCenter,
  scriptMode: ReaderTypoProfile.scriptRtl,
  bubbleFill: ReaderTypoProfile.fillNight,
);

Future<_Harness> _pumpSheet(
  WidgetTester tester, {
  Map<String, Object> initial = const <String, Object>{},
}) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(initial);
  final store = await SharedPreferences.getInstance();
  final media = Media(
    ref: const SourceRef('test', 'reader-typo-fixture'),
    title: 'Typography manga',
    kind: MediaKind.manga,
    inLibrary: true,
  );
  final harness = _Harness(store, media);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      final args = call.arguments;
      if (args is Map<Object?, Object?>) {
        final text = args['text'];
        if (text is String) harness.copied = text;
      }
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
          body: ReaderTypographyLabSheet(
            media: media,
            onChanged: () => harness.changes++,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('profile JSON round-trips and clamps out-of-range values', () {
    final roundTrip = ReaderTypoProfile.fromJson(
      jsonDecode(jsonEncode(_customProfile.toJson())),
    );
    expect(roundTrip, _customProfile);
    expect(_customProfile.toJson()['version'], ReaderTypoProfile.schemaVersion);
    expect(
      _customProfile.copyWith(fontScale: 1.4).weight,
      ReaderTypoProfile.weightBold,
    );

    final clamped = ReaderTypoProfile.fromJson(const <String, Object>{
      'fontScale': 9.0,
      'lineHeight': 0.1,
      'opacity': 5,
      'padding': 100,
      'radius': -9,
      'outline': 'yes',
      'weight': 'black',
      'align': 'justify',
      'scriptMode': 'klingon',
      'bubbleFill': 'glass',
    });
    expect(clamped, isNotNull);
    expect(clamped?.fontScale, ReaderTypoProfile.maxFontScale);
    expect(clamped?.lineHeight, ReaderTypoProfile.minLineHeight);
    expect(clamped?.opacity, ReaderTypoProfile.maxOpacity);
    expect(clamped?.padding, ReaderTypoProfile.maxPadding);
    expect(clamped?.radius, ReaderTypoProfile.minRadius);
    expect(clamped?.outline, isTrue);
    expect(clamped?.weight, ReaderTypoProfile.weightRegular);
    expect(clamped?.align, ReaderTypoProfile.alignStart);
    expect(clamped?.scriptMode, ReaderTypoProfile.scriptAuto);
    expect(clamped?.bubbleFill, ReaderTypoProfile.fillAuto);

    final low = ReaderTypoProfile.fromJson(const <String, Object>{
      'fontScale': 0.1,
      'lineHeight': 9.0,
      'opacity': 0.01,
      'padding': -4,
      'radius': 90,
    });
    expect(low?.fontScale, ReaderTypoProfile.minFontScale);
    expect(low?.lineHeight, ReaderTypoProfile.maxLineHeight);
    expect(low?.opacity, ReaderTypoProfile.minOpacity);
    expect(low?.padding, ReaderTypoProfile.minPadding);
    expect(low?.radius, ReaderTypoProfile.maxRadius);

    final nan = ReaderTypoProfile.fromJson(<String, Object>{
      'fontScale': double.nan,
      'lineHeight': double.infinity,
    });
    expect(nan?.fontScale, 1.0);
    expect(nan?.lineHeight, 1.35);
    expect(ReaderTypoProfile.fromJson('nope'), isNull);
    expect(ReaderTypoProfile.fromJson(null), isNull);
  });

  test('store saves profile and slots, clears, resets and survives bad JSON', () async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    final store = await SharedPreferences.getInstance();
    expect(
      ReaderTypographyStore.profileKey.startsWith(
        ReaderTypographyStore.keyPrefix,
      ),
      isTrue,
    );
    expect(
      ReaderTypographyStore.slotsKey.startsWith(ReaderTypographyStore.keyPrefix),
      isTrue,
    );
    expect(
      ReaderTypographyStore.loadProfile(store),
      const ReaderTypoProfile(),
    );
    expect(ReaderTypographyStore.loadSlots(store), isEmpty);

    await ReaderTypographyStore.saveProfile(store, _customProfile);
    expect(ReaderTypographyStore.loadProfile(store), _customProfile);

    await ReaderTypographyStore.saveSlot(store, 0, _customProfile);
    await ReaderTypographyStore.saveSlot(
      store,
      1,
      ReaderTypographyStore.tallLines,
    );
    await ReaderTypographyStore.saveSlot(store, 5, _customProfile);
    final slots = ReaderTypographyStore.loadSlots(store);
    expect(slots.keys.toSet(), <int>{0, 1});
    expect(slots[0], _customProfile);
    expect(slots[1], ReaderTypographyStore.tallLines);

    await ReaderTypographyStore.clearSlot(store, 0);
    final afterClear = ReaderTypographyStore.loadSlots(store);
    expect(afterClear.containsKey(0), isFalse);
    expect(afterClear[1], ReaderTypographyStore.tallLines);
    await ReaderTypographyStore.clearSlot(store, 1);
    expect(store.getString(ReaderTypographyStore.slotsKey), isNull);

    await ReaderTypographyStore.applyPreset(
      store,
      ReaderTypoPreset.highContrast,
    );
    expect(
      ReaderTypographyStore.loadProfile(store),
      ReaderTypographyStore.highContrast,
    );
    expect(
      ReaderTypographyStore.exportSummary(
        ReaderTypographyStore.highContrast,
      ),
      contains('Font scale'),
    );

    await ReaderTypographyStore.resetAll(store);
    expect(store.getString(ReaderTypographyStore.profileKey), isNull);
    expect(store.getString(ReaderTypographyStore.slotsKey), isNull);
    expect(
      ReaderTypographyStore.loadProfile(store),
      const ReaderTypoProfile(),
    );
    expect(ReaderTypographyStore.loadSlots(store), isEmpty);

    await store.setString(ReaderTypographyStore.profileKey, 'not-json');
    await store.setString(ReaderTypographyStore.slotsKey, '{bad');
    expect(
      ReaderTypographyStore.loadProfile(store),
      const ReaderTypoProfile(),
    );
    expect(ReaderTypographyStore.loadSlots(store), isEmpty);
  });

  testWidgets('sheet renders at 320x640 with preview and no overflow', (
    tester,
  ) async {
    final harness = await _pumpSheet(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ReaderTypographyLabSheet)),
    );
    expect(find.byKey(const ValueKey('reader-typo-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-typo-preview')), findsOneWidget);
    expect(find.byType(ReaderTypoPreview), findsOneWidget);
    expect(find.text(l10n.readerTypoLabSample), findsWidgets);
    expect(find.text(harness.media.displayTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey('reader-typo-preset-balanced')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('reader-typo-preset-large')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('reader-typo-preset-tall')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('reader-typo-preset-contrast')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('reader-typo-save-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-typo-apply-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-typo-clear-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-typo-close')), findsOneWidget);
    expect(tester.takeException(), isNull);
    for (final key in const <String>[
      'reader-typo-font-dec',
      'reader-typo-font-inc',
      'reader-typo-line-dec',
      'reader-typo-line-inc',
      'reader-typo-opacity-low',
      'reader-typo-opacity-mid',
      'reader-typo-opacity-high',
      'reader-typo-padding-dec',
      'reader-typo-padding-inc',
      'reader-typo-radius-dec',
      'reader-typo-radius-inc',
      'reader-typo-outline',
      'reader-typo-weight-regular',
      'reader-typo-weight-medium',
      'reader-typo-weight-bold',
      'reader-typo-align-start',
      'reader-typo-align-center',
      'reader-typo-align-end',
      'reader-typo-script-auto',
      'reader-typo-script-rtl',
      'reader-typo-script-cjk',
      'reader-typo-script-latin',
      'reader-typo-fill-auto',
      'reader-typo-fill-paper',
      'reader-typo-fill-ink',
      'reader-typo-fill-night',
      'reader-typo-copy',
      'reader-typo-reset',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
  });

  testWidgets('preset applies profile, persists it and announces it', (
    tester,
  ) async {
    final harness = await _pumpSheet(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ReaderTypographyLabSheet)),
    );
    await _tapKey(tester, 'reader-typo-preset-large');
    expect(
      ReaderTypographyStore.loadProfile(harness.store),
      ReaderTypographyStore.largePrint,
    );
    expect(harness.changes, 1);
    expect(find.text(l10n.readerTypoLabPresetApplied), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('font and line steps persist immediately and call onChanged', (
    tester,
  ) async {
    final harness = await _pumpSheet(tester);
    await _tapKey(tester, 'reader-typo-font-inc');
    expect(
      ReaderTypographyStore.loadProfile(harness.store).fontScale,
      closeTo(1.1, 0.001),
    );
    expect(harness.changes, 1);
    await _tapKey(tester, 'reader-typo-line-inc');
    expect(
      ReaderTypographyStore.loadProfile(harness.store).lineHeight,
      closeTo(1.45, 0.001),
    );
    await _tapKey(tester, 'reader-typo-font-dec');
    expect(
      ReaderTypographyStore.loadProfile(harness.store).fontScale,
      closeTo(1.0, 0.001),
    );
    expect(harness.changes, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('slot save, apply and clear round-trip the active profile', (
    tester,
  ) async {
    final harness = await _pumpSheet(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ReaderTypographyLabSheet)),
    );
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const ValueKey('reader-typo-apply-0')),
          )
          .onPressed,
      isNull,
    );
    await _tapKey(tester, 'reader-typo-font-inc');
    await _tapKey(tester, 'reader-typo-save-0');
    expect(
      ReaderTypographyStore.loadSlots(harness.store)[0]?.fontScale,
      closeTo(1.1, 0.001),
    );
    expect(find.text(l10n.readerTypoLabSlotSaved), findsOneWidget);

    await _tapKey(tester, 'reader-typo-font-inc');
    expect(
      ReaderTypographyStore.loadProfile(harness.store).fontScale,
      closeTo(1.2, 0.001),
    );
    await _tapKey(tester, 'reader-typo-apply-0');
    expect(
      ReaderTypographyStore.loadProfile(harness.store).fontScale,
      closeTo(1.1, 0.001),
    );
    expect(find.text(l10n.readerTypoLabSlotApplied), findsOneWidget);

    await _tapKey(tester, 'reader-typo-clear-0');
    expect(ReaderTypographyStore.loadSlots(harness.store), isEmpty);
    expect(harness.store.getString(ReaderTypographyStore.slotsKey), isNull);
    expect(find.text(l10n.readerTypoLabSlotCleared), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('copy writes the profile summary to the clipboard', (
    tester,
  ) async {
    final harness = await _pumpSheet(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ReaderTypographyLabSheet)),
    );
    await _tapKey(tester, 'reader-typo-copy');
    expect(harness.copied, isNotNull);
    expect(harness.copied, contains('Font scale'));
    expect(harness.copied, contains('1.00'));
    expect(find.text(l10n.readerTypoLabCopied), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reset clears profile and slots and restores defaults', (
    tester,
  ) async {
    final harness = await _pumpSheet(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ReaderTypographyLabSheet)),
    );
    await _tapKey(tester, 'reader-typo-preset-large');
    await _tapKey(tester, 'reader-typo-save-0');
    await _tapKey(tester, 'reader-typo-reset');
    expect(
      ReaderTypographyStore.loadProfile(harness.store),
      const ReaderTypoProfile(),
    );
    expect(ReaderTypographyStore.loadSlots(harness.store), isEmpty);
    expect(harness.store.getString(ReaderTypographyStore.profileKey), isNull);
    expect(harness.store.getString(ReaderTypographyStore.slotsKey), isNull);
    expect(find.text(l10n.readerTypoLabResetDone), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('chips, steps and outline switch persist every field', (
    tester,
  ) async {
    final harness = await _pumpSheet(tester);
    await _tapKey(tester, 'reader-typo-outline');
    expect(
      ReaderTypographyStore.loadProfile(harness.store).outline,
      isFalse,
    );
    await _tapKey(tester, 'reader-typo-opacity-low');
    await _tapKey(tester, 'reader-typo-padding-inc');
    await _tapKey(tester, 'reader-typo-radius-dec');
    await _tapKey(tester, 'reader-typo-weight-bold');
    await _tapKey(tester, 'reader-typo-align-center');
    await _tapKey(tester, 'reader-typo-script-rtl');
    await _tapKey(tester, 'reader-typo-fill-paper');

    final profile = ReaderTypographyStore.loadProfile(harness.store);
    expect(profile.opacity, closeTo(0.6, 0.001));
    expect(profile.padding, 12);
    expect(profile.radius, 10);
    expect(profile.weight, ReaderTypoProfile.weightBold);
    expect(profile.align, ReaderTypoProfile.alignCenter);
    expect(profile.scriptMode, ReaderTypoProfile.scriptRtl);
    expect(profile.bubbleFill, ReaderTypoProfile.fillPaper);
    expect(profile.outline, isFalse);

    await _tapKey(tester, 'reader-typo-opacity-mid');
    await _tapKey(tester, 'reader-typo-opacity-high');
    expect(
      ReaderTypographyStore.loadProfile(harness.store).opacity,
      1.0,
    );
    await _tapKey(tester, 'reader-typo-weight-medium');
    await _tapKey(tester, 'reader-typo-weight-regular');
    await _tapKey(tester, 'reader-typo-align-start');
    await _tapKey(tester, 'reader-typo-align-end');
    await _tapKey(tester, 'reader-typo-script-cjk');
    await _tapKey(tester, 'reader-typo-script-latin');
    await _tapKey(tester, 'reader-typo-script-auto');
    await _tapKey(tester, 'reader-typo-fill-auto');
    await _tapKey(tester, 'reader-typo-fill-ink');
    await _tapKey(tester, 'reader-typo-fill-night');
    await _tapKey(tester, 'reader-typo-padding-dec');
    await _tapKey(tester, 'reader-typo-radius-inc');
    await _tapKey(tester, 'reader-typo-line-dec');
    await _tapKey(tester, 'reader-typo-font-dec');

    final latest = ReaderTypographyStore.loadProfile(harness.store);
    expect(latest.padding, 10);
    expect(latest.radius, 12);
    expect(latest.lineHeight, closeTo(1.25, 0.001));
    expect(latest.fontScale, closeTo(0.9, 0.001));
    expect(latest.bubbleFill, ReaderTypoProfile.fillNight);
    expect(harness.changes, greaterThan(10));
    expect(tester.takeException(), isNull);
  });
}
