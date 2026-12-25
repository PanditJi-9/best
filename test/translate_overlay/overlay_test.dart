import 'package:best_app/features/translate_overlay/arabic_polisher.dart';
import 'package:best_app/features/translate_overlay/widgets/vector_typeset_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'ArabicTranslationPolisher polishes machine blunders and punctuation',
    () {
      expect(ArabicTranslationPolisher.polish('أنت يمين!'), 'أنت محق!');
      expect(ArabicTranslationPolisher.polish('هل هذا صحيح?'), 'هل هذا صحيح؟');
    },
  );

  testWidgets('VectorTypesetOverlay renders RTL Arabic blocks', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 400,
            child: VectorTypesetOverlay(
              blocks: <OverlayTextBlock>[
                OverlayTextBlock(
                  id: 'b1',
                  xNorm: 0.1,
                  yNorm: 0.1,
                  wNorm: 0.5,
                  hNorm: 0.2,
                  sourceText: 'Hello!',
                  translatedText: 'مرحبًا!',
                  isRtl: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('مرحبًا!'), findsOneWidget);
  });
}
