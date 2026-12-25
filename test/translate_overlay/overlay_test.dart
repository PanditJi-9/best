import 'package:best_app/features/translate_overlay/widgets/vector_typeset_overlay.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Arabic and CJK disable hyphenation while Latin >=6 chars allows it',
    () {
      expect(
        shouldHyphenateWord('مرحباًبكم', isRtlArabic: true, isCjk: false),
        isFalse,
      );
      expect(
        shouldHyphenateWord('こんにちは世界', isRtlArabic: false, isCjk: true),
        isFalse,
      );
      expect(
        shouldHyphenateWord('hello', isRtlArabic: false, isCjk: false),
        isFalse,
      );
      expect(
        shouldHyphenateWord('extraordinary', isRtlArabic: false, isCjk: false),
        isTrue,
      );
    },
  );

  test('Arabic line height prevents tashkeel clipping', () {
    expect(
      recommendedLineHeight(isRtlArabic: true),
      greaterThanOrEqualTo(1.35),
    );
    expect(recommendedLineHeight(isRtlArabic: false), lessThan(1.35));
  });
}
