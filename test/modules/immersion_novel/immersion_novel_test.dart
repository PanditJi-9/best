import 'package:best_app/app/l10n/app_localizations.dart';
import 'package:best_app/modules/immersion_novel/immersion_hub_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'ImmersionNovelScreen enforces Anki consent and renders EPUB tab',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
          ],
          home: ImmersionNovelScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('immersion_dict_search')),
        findsOneWidget,
      );
      expect(find.textContaining('待つ'), findsWidgets);

      // Clicking export before checking consent shows consent guard.
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('anki_export_btn')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('anki_export_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Explicit consent required'), findsOneWidget);

      // Checking consent unlocks Anki export.
      await tester.tap(
        find.byKey(const ValueKey<String>('anki_consent_checkbox')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('anki_export_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Anki card payload ready'), findsOneWidget);

      // Switch to Light Novels tab.
      await tester.tap(find.text('Light Novels'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('epub_reader_preview')),
        findsOneWidget,
      );
    },
  );
}
