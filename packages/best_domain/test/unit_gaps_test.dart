import 'package:best_domain/best_domain.dart';
import 'package:test/test.dart';

MediaUnit unit(double n, {String? url}) => MediaUnit(
      mediaId: 'source::work',
      url: url ?? 'chapter-$n',
      number: n,
      title: 'Chapter $n',
      kind: UnitKind.chapter,
      pageCount: 10,
    );

void main() {
  group('UnitGapRadar', () {
    test('consecutive chapters have no gaps', () {
      final gaps = UnitGapRadar.scan(<MediaUnit>[
        unit(1),
        unit(2),
        unit(3),
      ]);
      expect(gaps, isEmpty);
    });

    test('finds a single missing chapter between neighbours', () {
      final gaps = UnitGapRadar.scan(<MediaUnit>[
        unit(1),
        unit(2),
        unit(4),
        unit(5),
      ]);
      expect(gaps, hasLength(1));
      expect(gaps.single.from, 3);
      expect(gaps.single.to, 3);
      expect(gaps.single.count, 1);
      expect(gaps.single.after, 2);
      expect(gaps.single.before, 4);
      expect(gaps.single.key, '3-3');
    });

    test('reports several holes and merges runs split by a half chapter', () {
      final gaps = UnitGapRadar.scan(<MediaUnit>[
        unit(1),
        unit(3),
        unit(4),
        unit(6),
        unit(7.5),
        unit(9),
      ]);
      expect(gaps.map((gap) => '${gap.from}-${gap.to}').toList(),
          <String>['2-2', '5-5', '7-8']);
      expect(gaps[1].after, 4);
      expect(gaps[1].before, 6);
      expect(gaps[2].after, 6);
      expect(gaps[2].before, 9);
      expect(gaps[2].count, 2);
    });

    test('adjacent half chapters, prologues and fractions are not gaps', () {
      expect(
        UnitGapRadar.scan(<MediaUnit>[
          unit(0),
          unit(1),
          unit(2),
        ]),
        isEmpty,
      );
      expect(
        UnitGapRadar.scan(<MediaUnit>[
          unit(12),
          unit(12.5),
          unit(13),
        ]),
        isEmpty,
      );
      expect(
        UnitGapRadar.scan(<MediaUnit>[
          unit(12.5),
          unit(13),
          unit(13.5),
        ]),
        isEmpty,
      );
    });

    test('a fractional neighbour exposes the whole number it skips', () {
      final gaps = UnitGapRadar.scan(<MediaUnit>[unit(1.5), unit(4)]);
      expect(gaps, hasLength(1));
      expect(gaps.single.from, 2);
      expect(gaps.single.to, 3);
      expect(gaps.single.after, 1.5);
      expect(gaps.single.before, 4);
    });

    test('a missing chapter after zero is detected', () {
      final gaps = UnitGapRadar.scan(<MediaUnit>[unit(0), unit(2)]);
      expect(gaps, hasLength(1));
      expect(gaps.single.from, 1);
      expect(gaps.single.to, 1);
    });

    test('starts late are not reported as gaps from chapter one', () {
      expect(
        UnitGapRadar.scan(<MediaUnit>[
          unit(50),
          unit(51),
          unit(52),
        ]),
        isEmpty,
      );
    });

    test('sorts input and ignores duplicates, negatives and non-finite values',
        () {
      final gaps = UnitGapRadar.scan(<MediaUnit>[
        unit(5),
        unit(2, url: 'two-a'),
        unit(2, url: 'two-b'),
        unit(double.nan, url: 'nan'),
        unit(double.infinity, url: 'inf'),
        unit(-3, url: 'negative'),
      ]);
      expect(gaps.map((gap) => '${gap.from}-${gap.to}').toList(),
          <String>['3-4']);
    });

    test('empty and single-chapter works have no gaps', () {
      expect(UnitGapRadar.scan(const <MediaUnit>[]), isEmpty);
      expect(UnitGapRadar.scan(<MediaUnit>[unit(7)]), isEmpty);
    });
  });
}
