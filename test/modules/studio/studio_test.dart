import 'package:best_app/modules/studio/studio_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('StudioScreen edits bubble text with 400ms debounced autosave', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: StudioScreen()));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('studio_compare_selector')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('studio_field_p1_b1')),
      'تمهل قليلًا!',
    );
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.textContaining('400'), findsOneWidget);
  });
}
