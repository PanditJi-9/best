import 'package:best_app/features/sources/models/source_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Arabic search normalization folds hamza, taa marbuta, and diacritics',
    () {
      expect(
        normalizeSearchQuery('أَمِيرَةُ الظِّلالِ'),
        normalizeSearchQuery('اميره الظلال'),
      );
    },
  );
}
