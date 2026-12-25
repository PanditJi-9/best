import 'package:best_app/modules/insights/insights_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'InsightsScreen renders heatmap and performs non-empty random draw',
    (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: InsightsScreen()));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('insights_heatmap_grid')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey<String>('random_draw_three')));
      await tester.pumpAndSettle();
      expect(find.byType(Chip), findsNWidgets(3));
    },
  );
}
