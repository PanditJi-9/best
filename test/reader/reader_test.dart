import 'package:best_app/features/reader/controllers/reader_controller.dart';
import 'package:best_app/features/reader/models/reader_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Cover-alone shift pairs pages cleanly and isolates landscape spreads',
    () {
      final List<ReaderPageItem> pages = <ReaderPageItem>[
        const ReaderPageItem(index: 0, label: '1', width: 1000, height: 1400),
        const ReaderPageItem(index: 1, label: '2', width: 1000, height: 1400),
        const ReaderPageItem(index: 2, label: '3', width: 1000, height: 1400),
        const ReaderPageItem(index: 3, label: '4', width: 2000, height: 1400),
        const ReaderPageItem(index: 4, label: '5', width: 1000, height: 1400),
      ];

      final List<List<ReaderPageItem>> shifted = buildSpreadPairs(
        pages,
        coverAloneShift: true,
      );
      expect(shifted.length, 4);
      expect(shifted[0].length, 1);
      expect(shifted[1].length, 2);
      expect(shifted[2].length, 1); // landscape spread isolated
      expect(shifted[3].length, 1);
    },
  );

  test('Tap zones respect RTL direction', () {
    expect(
      resolveTapZone(
        dxNorm: 0.1,
        dyNorm: 0.5,
        preset: TapZonePreset.standard,
        isRtl: true,
      ),
      TapZoneAction.next,
    );
    expect(
      resolveTapZone(
        dxNorm: 0.1,
        dyNorm: 0.5,
        preset: TapZonePreset.standard,
        isRtl: false,
      ),
      TapZoneAction.previous,
    );
    expect(
      resolveTapZone(
        dxNorm: 0.5,
        dyNorm: 0.5,
        preset: TapZonePreset.standard,
        isRtl: true,
      ),
      TapZoneAction.toggleHud,
    );
  });

  test('Preload window cancels during fling and resumes when idle', () {
    final ReaderController ctrl = ReaderController(
      chapterTitle: 'Ch 1',
      pages: sampleReaderPages,
    );
    expect(ctrl.state.activePreloadIndices, isNotEmpty);

    ctrl.setFlinging(true);
    expect(ctrl.state.activePreloadIndices, isEmpty);

    ctrl.setFlinging(false);
    expect(ctrl.state.activePreloadIndices, isNotEmpty);
  });
}
