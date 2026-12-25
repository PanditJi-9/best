import 'package:best_app/app/app.dart';
import 'package:best_app/app/theme/app_themes.dart';
import 'package:best_app/core/bridge/rust_bridge.dart';
import 'package:best_app/core/providers/app_providers.dart';
import 'package:best_app/core/storage/sqflite_library_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Arabic locale renders RTL cleanly', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          localeProvider.overrideWith((Ref ref) => const Locale('ar')),
          libraryRepositoryProvider.overrideWithValue(
            InMemoryLibraryRepository(),
          ),
        ],
        child: const BestApp(),
      ),
    );
    await tester.pumpAndSettle();

    final Directionality dir = tester.widget<Directionality>(
      find.byType(Directionality).first,
    );
    expect(dir.textDirection, TextDirection.rtl);
    expect(
      find.byKey(const ValueKey<String>('bottom_nav_bar')),
      findsOneWidget,
    );
  });

  testWidgets('English locale renders LTR cleanly', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          localeProvider.overrideWith((Ref ref) => const Locale('en')),
          libraryRepositoryProvider.overrideWithValue(
            InMemoryLibraryRepository(),
          ),
        ],
        child: const BestApp(),
      ),
    );
    await tester.pumpAndSettle();

    final Directionality dir = tester.widget<Directionality>(
      find.byType(Directionality).first,
    );
    expect(dir.textDirection, TextDirection.ltr);
  });

  testWidgets('Adaptive breakpoints switch at 600 and 840 dp', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(700, 1024);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          libraryRepositoryProvider.overrideWithValue(
            InMemoryLibraryRepository(),
          ),
        ],
        child: const BestApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('rail_compact')), findsOneWidget);

    tester.view.physicalSize = const Size(1024, 768);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('rail_extended')), findsOneWidget);
  });

  testWidgets('All 4 curated themes render without error', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final BestThemePreset preset in BestThemePreset.values) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            themePresetProvider.overrideWith((Ref ref) => preset),
            libraryRepositoryProvider.overrideWithValue(
              InMemoryLibraryRepository(),
            ),
          ],
          child: const BestApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
