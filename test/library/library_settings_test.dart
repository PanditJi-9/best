import 'package:best_app/features/library/library_screen.dart';
import 'package:best_app/features/reader/widgets/reader_viewport.dart';
import 'package:best_app/features/settings/settings_hub_screen.dart';
import 'package:best_app/features/translate_overlay/widgets/vector_typeset_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('LibraryScreen filters Arabic titles without diacritics', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: LibraryScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('أميرة الظلال'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('library_search_field')),
      'اميره',
    );
    await tester.pumpAndSettle();

    expect(find.text('أميرة الظلال'), findsOneWidget);
    expect(find.text('رحلة الشمال'), findsNothing);
  });

  testWidgets('SettingsHubScreen renders all 6 Tier-1 categories', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: SettingsHubScreen())),
      ),
    );
    await tester.pumpAndSettle();

    for (final String key in const <String>[
      'settings_row_reading',
      'settings_row_translation',
      'settings_row_models',
      'settings_row_sources',
      'settings_row_sync',
      'settings_row_appearance',
    ]) {
      expect(find.byKey(ValueKey<String>(key)), findsOneWidget);
    }
  });

  testWidgets(
    'ReaderScreen renders live VectorTypesetOverlay and toggles HUD',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: ReaderScreen())),
      );
      await tester.pumpAndSettle();

      expect(find.byType(VectorTypesetOverlay), findsWidgets);
      await tester.tapAt(const Offset(195, 422));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('reader_hud')), findsOneWidget);
    },
  );
}
