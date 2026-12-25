import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../modules/immersion_novel/immersion_hub_screen.dart';
import '../../../modules/optical_night/optical_comfort_sheet.dart';
import '../../../modules/studio/studio_screen.dart';
import '../../translate_overlay/widgets/vector_typeset_overlay.dart';
import '../controllers/reader_controller.dart';
import '../models/reader_models.dart';

/// Sample live vector blocks proving HarfBuzz RTL reflow without re-OCR/re-inpaint.
const List<OverlayTextBlock> _demoOverlayBlocks = <OverlayTextBlock>[
  OverlayTextBlock(
    id: 'b1',
    xNorm: 0.56,
    yNorm: 0.14,
    wNorm: 0.34,
    hNorm: 0.16,
    sourceText: '待って！',
    translatedText: 'انتظر لحظة!',
    isRtl: true,
  ),
  OverlayTextBlock(
    id: 'b2',
    xNorm: 0.12,
    yNorm: 0.62,
    wNorm: 0.38,
    hNorm: 0.18,
    sourceText: '行こう、時間がない。',
    translatedText: 'هيا بنا، ليس لدينا وقت.',
    isRtl: true,
  ),
];

/// Adaptive 60/120fps reader viewport supporting:
/// - 6 explicit modes + Adaptive
/// - Continuous seam-stitched webtoon sliver scroll
/// - Tablet/foldable double-page spreads (`width > height && width >= 600 dp`)
/// - Live hybrid `VectorTypesetOverlay` (hidden smoothly on long-press Show Original)
/// - Built-in Tier-2 In-Reader Quick Sheet
class ReaderScreen extends ConsumerWidget {
  const ReaderScreen({super.key, this.overlayBuilder});

  final Widget Function(BuildContext context, ReaderPageItem page)?
  overlayBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ReaderState state = ref.watch(readerControllerProvider);
    final ReaderController ctrl = ref.read(readerControllerProvider.notifier);
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Size size = MediaQuery.sizeOf(context);
    final bool useSpreads =
        !state.isContinuous && size.width > size.height && size.width >= 600;

    final Color bg = state.settings.eInkMode ? Colors.white : Colors.black;
    final Color fg = state.settings.eInkMode ? Colors.black : Colors.white;

    Widget buildOverlay(BuildContext ctx, ReaderPageItem page) {
      if (overlayBuilder != null) {
        return overlayBuilder!(ctx, page);
      }
      if (!state.settings.liveTranslationEnabled) {
        return const SizedBox.shrink();
      }
      return VectorTypesetOverlay(
        blocks: _demoOverlayBlocks,
        fontFamily: state.settings.overlayFontFamily,
        fontScale: state.settings.overlayFontScale,
        invertForNight: state.settings.eInkMode,
      );
    }

    Widget content;
    if (state.isContinuous) {
      content = NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification note) {
          if (note is ScrollStartNotification) {
            ctrl.setFlinging(true);
          } else if (note is ScrollEndNotification) {
            ctrl.setFlinging(false);
          }
          return false;
        },
        child: CustomScrollView(
          slivers: <Widget>[
            SliverList.builder(
              itemCount: state.pages.length,
              itemBuilder: (BuildContext context, int index) {
                final ReaderPageItem page = state.pages[index];
                return _PageSurface(
                  page: page,
                  eInkMode: state.settings.eInkMode,
                  holdingOriginal: state.holdingOriginal,
                  overlayBuilder: buildOverlay,
                );
              },
            ),
          ],
        ),
      );
    } else if (useSpreads) {
      final List<List<ReaderPageItem>> spreads = buildSpreadPairs(
        state.pages,
        coverAloneShift: state.settings.coverAloneShift,
      );
      content = PageView.builder(
        reverse: state.isRtl,
        itemCount: spreads.length,
        onPageChanged: (int spreadIdx) {
          ctrl.goToPage(spreads[spreadIdx].first.index);
        },
        itemBuilder: (BuildContext context, int spreadIdx) {
          final List<ReaderPageItem> pair = spreads[spreadIdx];
          final List<ReaderPageItem> ordered = state.isRtl && pair.length == 2
              ? <ReaderPageItem>[pair[1], pair[0]]
              : pair;
          return InteractiveViewer(
            maxScale: 5.0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: ordered
                  .map(
                    (ReaderPageItem p) => Expanded(
                      child: _PageSurface(
                        page: p,
                        eInkMode: state.settings.eInkMode,
                        holdingOriginal: state.holdingOriginal,
                        overlayBuilder: buildOverlay,
                      ),
                    ),
                  )
                  .toList(growable: false),
            ),
          );
        },
      );
    } else {
      content = PageView.builder(
        reverse: state.isRtl,
        itemCount: state.pages.length,
        onPageChanged: ctrl.goToPage,
        itemBuilder: (BuildContext context, int index) {
          final ReaderPageItem page = state.pages[index];
          return InteractiveViewer(
            maxScale: 5.0,
            child: _PageSurface(
              page: page,
              eInkMode: state.settings.eInkMode,
              holdingOriginal: state.holdingOriginal,
              overlayBuilder: buildOverlay,
            ),
          );
        },
      );
    }

    if (state.settings.eInkMode) {
      content = ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.2126, 0.7152, 0.0722, 0, 0, //
          0.2126, 0.7152, 0.0722, 0, 0, //
          0.2126, 0.7152, 0.0722, 0, 0, //
          0, 0, 0, 1, 0,
        ]),
        child: content,
      );
    }

    return Focus(
      autofocus: true,
      onKeyEvent: (FocusNode node, KeyEvent event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.audioVolumeDown ||
            event.logicalKey == LogicalKeyboardKey.arrowRight) {
          state.isRtl ? ctrl.previousPage() : ctrl.nextPage();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.audioVolumeUp ||
            event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          state.isRtl ? ctrl.nextPage() : ctrl.previousPage();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: bg,
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: (TapUpDetails details) {
            final TapZoneAction action = resolveTapZone(
              dxNorm: details.localPosition.dx / size.width.clamp(1, 99999),
              dyNorm: details.localPosition.dy / size.height.clamp(1, 99999),
              preset: state.settings.tapZonePreset,
              isRtl: state.isRtl,
            );
            switch (action) {
              case TapZoneAction.previous:
                ctrl.previousPage();
              case TapZoneAction.next:
                ctrl.nextPage();
              case TapZoneAction.toggleHud:
                ctrl.toggleHud();
            }
          },
          onLongPressStart: (LongPressStartDetails _) =>
              ctrl.setHoldingOriginal(true),
          onLongPressEnd: (LongPressEndDetails _) =>
              ctrl.setHoldingOriginal(false),
          child: Stack(
            children: <Widget>[
              Positioned.fill(child: content),
              if (state.hudVisible)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    child: Container(
                      key: const ValueKey<String>('reader_hud'),
                      margin: const EdgeInsets.all(12),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: bg.withValues(alpha: 0.90),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: fg.withValues(alpha: 0.18)),
                      ),
                      child: Row(
                        children: <Widget>[
                          IconButton(
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: Icon(Icons.arrow_back, color: fg),
                          ),
                          Expanded(
                            child: Text(
                              '${state.currentPage + 1} / ${state.pages.length}',
                              style: TextStyle(
                                color: fg,
                                fontWeight: FontWeight.w600,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          IconButton(
                            tooltip: l10n.isArabic
                                ? 'إزاحة الغلاف'
                                : 'Cover alone shift',
                            onPressed: ctrl.toggleCoverAloneShift,
                            icon: Icon(
                              Icons.menu_book_outlined,
                              color: state.settings.coverAloneShift
                                  ? Colors.lightBlueAccent
                                  : fg,
                            ),
                          ),
                          IconButton(
                            tooltip: l10n.isArabic
                                ? 'وضع الحبر الإلكتروني'
                                : 'E-Ink',
                            onPressed: ctrl.toggleEInkMode,
                            icon: Icon(
                              Icons.contrast,
                              color: state.settings.eInkMode
                                  ? Colors.amber
                                  : fg,
                            ),
                          ),
                          IconButton(
                            key: const ValueKey<String>(
                              'reader_quick_sheet_btn',
                            ),
                            tooltip: l10n.isArabic
                                ? 'إعدادات سريعة'
                                : 'Quick Sheet',
                            onPressed: () => _showQuickSheet(context, l10n),
                            icon: Icon(Icons.tune, color: fg),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showQuickSheet(BuildContext context, AppLocalizations l10n) {
    return showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext sheetContext) {
        return Consumer(
          builder: (BuildContext context, WidgetRef ref, Widget? _) {
            final ReaderState state = ref.watch(readerControllerProvider);
            final ReaderController ctrl = ref.read(
              readerControllerProvider.notifier,
            );
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            l10n.isArabic
                                ? 'إعدادات القراءة السريعة'
                                : 'In-Reader Quick Sheet',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Chip(
                          avatar: const Icon(Icons.shield_outlined, size: 16),
                          label: Text(
                            l10n.isArabic ? 'على الجهاز فقط' : 'On-Device Only',
                          ),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        l10n.isArabic ? 'الترجمة الحيّة' : 'Live Translation',
                      ),
                      value: state.settings.liveTranslationEnabled,
                      onChanged: (bool _) => ctrl.toggleLiveTranslation(),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        l10n.isArabic
                            ? 'التنقل الموجّه بالفقاعات'
                            : 'Guided OCR Navigation',
                      ),
                      value: state.settings.guidedMode,
                      onChanged: (bool _) => ctrl.toggleGuidedMode(),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: <String>['Cairo', 'Amiri', 'Tajawal']
                          .map(
                            (String font) => ChoiceChip(
                              label: Text(font),
                              selected:
                                  state.settings.overlayFontFamily == font,
                              onSelected: (bool _) =>
                                  ctrl.setOverlayFontFamily(font),
                            ),
                          )
                          .toList(growable: false),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        Text(l10n.isArabic ? 'حجم النص' : 'Text size'),
                        Expanded(
                          child: Slider(
                            min: 0.75,
                            max: 1.6,
                            value: state.settings.overlayFontScale,
                            onChanged: ctrl.setOverlayFontScale,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                            Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (BuildContext _) =>
                                    const OpticalComfortScreen(),
                              ),
                            );
                          },
                          icon: const Icon(Icons.nights_stay_outlined),
                          label: Text(
                            l10n.isArabic
                                ? 'الراحة البصرية'
                                : 'Optical Comfort',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                            Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (BuildContext _) =>
                                    const StudioScreen(),
                              ),
                            );
                          },
                          icon: const Icon(Icons.edit_note_outlined),
                          label: Text(
                            l10n.isArabic
                                ? 'فتح استوديو التدقيق'
                                : 'Open Studio',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                            Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (BuildContext _) =>
                                    const ImmersionNovelScreen(),
                              ),
                            );
                          },
                          icon: const Icon(Icons.book_outlined),
                          label: Text(
                            l10n.isArabic ? 'القاموس و Anki' : 'Dict & Anki',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _PageSurface extends StatelessWidget {
  const _PageSurface({
    required this.page,
    required this.eInkMode,
    required this.holdingOriginal,
    this.overlayBuilder,
  });

  final ReaderPageItem page;
  final bool eInkMode;
  final bool holdingOriginal;
  final Widget Function(BuildContext context, ReaderPageItem page)?
  overlayBuilder;

  @override
  Widget build(BuildContext context) {
    final Color surface = eInkMode
        ? const Color(0xFFF6F6F6)
        : const Color(0xFF141418);
    final Color ink = eInkMode ? Colors.black : Colors.white70;

    return AspectRatio(
      aspectRatio: page.width / page.height.clamp(1, 99999),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              border: Border.all(color: ink.withValues(alpha: 0.12)),
            ),
            child: Center(
              child: Text(
                'Page ${page.label}\n${page.width}×${page.height}',
                textAlign: TextAlign.center,
                style: TextStyle(color: ink),
              ),
            ),
          ),
          if (!holdingOriginal && overlayBuilder != null)
            overlayBuilder!(context, page),
        ],
      ),
    );
  }
}
