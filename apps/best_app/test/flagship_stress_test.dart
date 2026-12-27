import 'package:best_app/src/app.dart';
import 'package:best_app/src/ocr/bubble_overlay_widget.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _pumpFlagshipApp(
  WidgetTester tester, {
  required Size size,
  double textScale = 1.0,
  String language = 'en',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues(<String, Object>{
    'library_last_refresh_at': DateTime.now().millisecondsSinceEpoch,
  });
  final preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
      ),
      child: ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(MemoryLibraryRepository()),
          preferencesProvider.overrideWithValue(preferences),
        ],
        child: const BestApp(),
      ),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
  });
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(BestApp)),
    listen: false,
  );
  container.read(settingsProvider.notifier).setLanguage(language);
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets(
    '320 dp Arabic RTL at 1.35x text scale shows 4 tabs with zero overflow',
    (tester) async {
      await _pumpFlagshipApp(
        tester,
        size: const Size(320, 720),
        textScale: 1.35,
        language: 'ar',
      );

      for (final label in ['الرئيسية', 'مكتبتي', 'الموسوعة', 'النشاط']) {
        expect(find.text(label), findsWidgets, reason: '$label tab missing');
      }
      expect(
        Directionality.of(tester.element(find.text('مكتبتي').first)),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('840 dp tablet width renders NavigationRail', (tester) async {
    await _pumpFlagshipApp(tester, size: const Size(840, 1024));

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'obsidianAmoled uses true pure black surface and midnightCobalt default',
    () {
      final amoled = bestThemeForPreset(
        BestThemePreset.obsidianAmoled,
        Brightness.dark,
      );
      expect(amoled.colorScheme.surface, const Color(0xFF000000));
      expect(
        amoled.colorScheme.surfaceContainerLowest,
        const Color(0xFF000000),
      );

      final defaultDark = bestTheme(Brightness.dark);
      final cobaltDark = bestThemeForPreset(
        BestThemePreset.midnightCobalt,
        Brightness.dark,
      );
      expect(defaultDark.colorScheme.primary, cobaltDark.colorScheme.primary);
      expect(defaultDark.colorScheme.surface, cobaltDark.colorScheme.surface);
    },
  );

  testWidgets('BestCover editorial fallback renders full title text', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: bestTheme(Brightness.dark),
        home: const Scaffold(
          body: SizedBox(
            width: 120,
            height: 180,
            child: BestCover(title: 'Silent Folio'),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Silent Folio'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BestThemePreviewCard renders label, selected state, and tap', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: bestTheme(Brightness.dark),
        home: Scaffold(
          body: SizedBox(
            width: 140,
            child: BestThemePreviewCard(
              preset: BestThemePreset.obsidianAmoled,
              brightness: Brightness.dark,
              label: 'Obsidian',
              selected: true,
              onTap: () => tapped = true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Obsidian'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    await tester.tap(find.text('Obsidian'));
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BestPaperGrain wraps child without blocking interaction', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: bestTheme(Brightness.dark),
        home: const Scaffold(
          body: SizedBox(
            width: 240,
            height: 240,
            child: BestPaperGrain(child: Center(child: Text('Grain OK'))),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Grain OK'), findsOneWidget);
    expect(find.byType(IgnorePointer), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BestFavoritePulse transitions cleanly when active flips true', (
    tester,
  ) async {
    var active = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: bestTheme(Brightness.dark),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Center(
              child: GestureDetector(
                onTap: () => setState(() => active = true),
                child: BestFavoritePulse(
                  active: active,
                  child: const Icon(Icons.favorite_rounded),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.favorite_rounded));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BubbleOverlayWidget renders 3 roles and honors forceHide fade', (
    tester,
  ) async {
    const bubbles = <Bubble>[
      // Dialogue: balanced aspect ratio.
      Bubble(
        text: 'مرحبا بك في الفصل الجديد',
        box: BoundingBox(left: 20, top: 20, width: 120, height: 100),
        bgColorHex: '#FFFFFF',
        textColorHex: '#000000',
      ),
      // Narration: wide aspect ratio (> 2.6).
      Bubble(
        text: 'في تلك الليلة الهادئة بدأ كل شيء',
        box: BoundingBox(left: 20, top: 140, width: 320, height: 50),
        bgColorHex: '#F4F1EA',
        textColorHex: '#111111',
      ),
      // SFX: short exclamation with boxHeight < 72.
      Bubble(
        text: 'بوم!',
        box: BoundingBox(left: 180, top: 220, width: 90, height: 48),
        bgColorHex: '#111111',
        textColorHex: '#FFFFFF',
      ),
    ];

    Widget buildOverlay({required bool forceHide}) => MaterialApp(
      theme: bestTheme(Brightness.dark),
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 600,
          child: BubbleOverlayWidget(
            bubbles: bubbles,
            imageWidth: 400,
            imageHeight: 600,
            displayWidth: 400,
            displayHeight: 600,
            forceHide: forceHide,
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildOverlay(forceHide: false));
    await tester.pumpAndSettle();

    expect(find.text('مرحبا بك في الفصل الجديد'), findsOneWidget);
    expect(find.text('في تلك الليلة الهادئة بدأ كل شيء'), findsOneWidget);
    // SFX renders both stroke and fill layers with the same text.
    expect(find.text('بوم!'), findsNWidgets(2));
    final shownOpacity = tester.widget<AnimatedOpacity>(
      find.byType(AnimatedOpacity).first,
    );
    expect(shownOpacity.opacity, 1.0);

    await tester.pumpWidget(buildOverlay(forceHide: true));
    await tester.pump(const Duration(milliseconds: 100));

    final hiddenOpacity = tester.widget<AnimatedOpacity>(
      find.byType(AnimatedOpacity).first,
    );
    expect(hiddenOpacity.opacity, 0.0);
    expect(tester.takeException(), isNull);
  });
}
