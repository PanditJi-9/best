import 'package:best_app/src/app.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_data/best_data.dart';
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
}
