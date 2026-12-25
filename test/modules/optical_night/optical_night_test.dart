import 'package:best_app/app/l10n/app_localizations.dart';
import 'package:best_app/modules/optical_night/optical_comfort_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('adaptVectorInk returns crisp dark/light palettes across modes', () {
    final VectorInkStyle amoled = adaptVectorInk(OpticalTintMode.amoled);
    expect(amoled.bubbleBg, const Color(0xF00F1115));
    expect(amoled.textInk, const Color(0xFFEFECE6));

    final VectorInkStyle eInk = adaptVectorInk(
      OpticalTintMode.dimRed,
      eInkMode: true,
    );
    expect(eInk.bubbleBg, const Color(0xFFFFFFFF));
    expect(eInk.textInk, const Color(0xFF000000));
  });

  testWidgets('OpticalComfortScreen renders split preview and BYOM card', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
          ],
          home: OpticalComfortScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('optical_split_preview')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('tint_amoled')));
    await tester.pumpAndSettle();
    expect(find.text('AMOLED'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('tier2_byom_night_card')),
      250,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('tier2_byom_night_card')),
      findsOneWidget,
    );
  });
}
