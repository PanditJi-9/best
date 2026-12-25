import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/reader_models.dart';

@immutable
class ReaderState {
  const ReaderState({
    required this.chapterTitle,
    required this.pages,
    required this.currentPage,
    required this.settings,
    this.hudVisible = false,
    this.holdingOriginal = false,
    this.isFlinging = false,
    this.activePreloadIndices = const <int>[],
  });

  final String chapterTitle;
  final List<ReaderPageItem> pages;
  final int currentPage;
  final ReaderSettings settings;
  final bool hudVisible;
  final bool holdingOriginal;
  final bool isFlinging;
  final List<int> activePreloadIndices;

  bool get isRtl =>
      settings.mode == ReadingMode.pagedRtl ||
      settings.mode == ReadingMode.continuousRtl ||
      settings.mode == ReadingMode.adaptive;

  bool get isContinuous =>
      settings.mode == ReadingMode.continuousTtb ||
      settings.mode == ReadingMode.continuousLtr ||
      settings.mode == ReadingMode.continuousRtl;

  ReaderState copyWith({
    int? currentPage,
    ReaderSettings? settings,
    bool? hudVisible,
    bool? holdingOriginal,
    bool? isFlinging,
    List<int>? activePreloadIndices,
  }) {
    return ReaderState(
      chapterTitle: chapterTitle,
      pages: pages,
      currentPage: currentPage ?? this.currentPage,
      settings: settings ?? this.settings,
      hudVisible: hudVisible ?? this.hudVisible,
      holdingOriginal: holdingOriginal ?? this.holdingOriginal,
      isFlinging: isFlinging ?? this.isFlinging,
      activePreloadIndices: activePreloadIndices ?? this.activePreloadIndices,
    );
  }
}

class ReaderController extends StateNotifier<ReaderState> {
  ReaderController({
    required String chapterTitle,
    required List<ReaderPageItem> pages,
    ReaderSettings settings = const ReaderSettings(),
  }) : super(
         ReaderState(
           chapterTitle: chapterTitle,
           pages: pages,
           currentPage: 0,
           settings: settings,
           activePreloadIndices: _computePreloadWindow(
             0,
             pages.length,
             settings.preloadAhead,
             settings.preloadBehind,
           ),
         ),
       );

  static List<int> _computePreloadWindow(
    int current,
    int total,
    int ahead,
    int behind,
  ) {
    if (total <= 0) return const <int>[];
    final List<int> indices = <int>[];
    final int start = (current - behind).clamp(0, total - 1);
    final int end = (current + ahead).clamp(0, total - 1);
    for (int i = start; i <= end; i++) {
      if (i != current) indices.add(i);
    }
    return indices;
  }

  void goToPage(int index) {
    if (state.pages.isEmpty) return;
    final int clamped = index.clamp(0, state.pages.length - 1);
    state = state.copyWith(
      currentPage: clamped,
      activePreloadIndices: state.isFlinging
          ? const <int>[]
          : _computePreloadWindow(
              clamped,
              state.pages.length,
              state.settings.preloadAhead,
              state.settings.preloadBehind,
            ),
    );
  }

  void nextPage() => goToPage(state.currentPage + 1);
  void previousPage() => goToPage(state.currentPage - 1);

  void toggleHud() {
    state = state.copyWith(hudVisible: !state.hudVisible);
  }

  void setHoldingOriginal(bool value) {
    state = state.copyWith(holdingOriginal: value);
  }

  void setFlinging(bool flinging) {
    state = state.copyWith(
      isFlinging: flinging,
      activePreloadIndices: flinging
          ? const <int>[]
          : _computePreloadWindow(
              state.currentPage,
              state.pages.length,
              state.settings.preloadAhead,
              state.settings.preloadBehind,
            ),
    );
  }

  void updateSettings(ReaderSettings next) {
    state = state.copyWith(settings: next);
  }

  void toggleCoverAloneShift() {
    state = state.copyWith(
      settings: state.settings.copyWith(
        coverAloneShift: !state.settings.coverAloneShift,
      ),
    );
  }

  void toggleEInkMode() {
    state = state.copyWith(
      settings: state.settings.copyWith(eInkMode: !state.settings.eInkMode),
    );
  }

  void toggleLiveTranslation() {
    state = state.copyWith(
      settings: state.settings.copyWith(
        liveTranslationEnabled: !state.settings.liveTranslationEnabled,
      ),
    );
  }

  void toggleGuidedMode() {
    state = state.copyWith(
      settings: state.settings.copyWith(guidedMode: !state.settings.guidedMode),
    );
  }

  void setOverlayFontFamily(String family) {
    state = state.copyWith(
      settings: state.settings.copyWith(overlayFontFamily: family),
    );
  }

  void setOverlayFontScale(double scale) {
    state = state.copyWith(
      settings: state.settings.copyWith(
        overlayFontScale: scale.clamp(0.75, 1.6),
      ),
    );
  }
}

final List<ReaderPageItem> sampleReaderPages = List<ReaderPageItem>.generate(
  8,
  (int i) => ReaderPageItem(
    index: i,
    label: '${i + 1}',
    width: i == 3 ? 2000 : 1000,
    height: i == 3 ? 1400 : 1450,
  ),
);

final StateNotifierProvider<ReaderController, ReaderState>
readerControllerProvider = StateNotifierProvider<ReaderController, ReaderState>(
  (Ref ref) =>
      ReaderController(chapterTitle: 'Chapter 1', pages: sampleReaderPages),
);
