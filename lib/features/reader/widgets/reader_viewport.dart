import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/services/engine_interfaces.dart';
import '../../../modules/optical_night/optical_comfort_sheet.dart';
import '../../sources/adapters/local_cbz_importer.dart';
import '../../sources/models/catalog_models.dart';
import '../../translate_overlay/widgets/vector_typeset_overlay.dart';
import '../controllers/reader_controller.dart';
import '../models/reader_models.dart';
import 'cached_manga_image.dart';

/// Real production reader viewport backed by:
/// - Real images via [PageImageCache] (disk + RAM LRU), downloaded files, or CBZ entries
/// - Live SQLite progress, history & reading-session duration recording
/// - Live Optical Comfort filter (`opticalSettingsProvider`)
/// - Real Dual-Path Translation (OCR + Text LLM for DeepSeek OR Multimodal Vision)
class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({
    super.key,
    this.series,
    this.chapter,
    this.chapterPages = const <ChapterPage>[],
    this.initialPage = 0,
    this.overlayBuilder,
  });

  final MangaSeries? series;
  final MangaChapter? chapter;
  final List<ChapterPage> chapterPages;
  final int initialPage;
  final Widget Function(BuildContext context, ReaderPageItem page)?
  overlayBuilder;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  late final PageController _pageController;
  final Map<int, List<TranslatedBubble>> _pageTranslations =
      <int, List<TranslatedBubble>>{};
  final Set<int> _translatingPages = <int>{};
  int _currentIndex = 0;
  DateTime _sessionStart = DateTime.now();
  bool _holdingOriginal = false;
  bool _hudVisible = true;
  bool _continuousMode = true;
  bool _isRtl = true;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialPage;
    _pageController = PageController(initialPage: widget.initialPage);
    _sessionStart = DateTime.now();
    _loadCachedTranslations();
  }

  @override
  void dispose() {
    _saveSessionAndProgress();
    _pageController.dispose();
    super.dispose();
  }

  String _cacheKeyForPage(int index) {
    final String cid = widget.chapter?.id ?? 'unknown';
    return '$cid:p$index';
  }

  Future<void> _loadCachedTranslations() async {
    final LibraryRepository repo = ref.read(libraryRepositoryProvider);
    for (int i = 0; i < widget.chapterPages.length; i++) {
      final List<TranslatedBubble>? cached = await repo.getPageTranslation(
        _cacheKeyForPage(i),
      );
      if (cached != null && cached.isNotEmpty && mounted) {
        setState(() => _pageTranslations[i] = cached);
      }
    }
  }

  void _onPageChanged(int index) {
    if (_currentIndex == index) return;
    setState(() => _currentIndex = index);
    unawaited(_persistProgress(index));
  }

  Future<void> _persistProgress(int index) async {
    final MangaSeries? series = widget.series;
    final MangaChapter? chapter = widget.chapter;
    if (series == null || chapter == null) return;
    final LibraryRepository repo = ref.read(libraryRepositoryProvider);
    final int now = DateTime.now().millisecondsSinceEpoch;
    await repo.saveProgress(
      ReadingProgressRecord(
        seriesId: series.id,
        chapterId: chapter.id,
        chapterTitle: chapter.title,
        pageIndex: index,
        pageCount: widget.chapterPages.length,
        updatedAtMs: now,
      ),
    );
    await repo.recordHistory(
      HistoryEntryRecord(
        id: '${series.id}:${chapter.id}',
        seriesId: series.id,
        sourceId: series.sourceId,
        remoteSeriesId: series.remoteId,
        seriesTitle: series.title,
        coverUrl: series.coverUrl,
        chapterId: chapter.id,
        chapterTitle: chapter.title,
        pageIndex: index,
        pageCount: widget.chapterPages.length,
        readAtMs: now,
        localArchivePath: series.localArchivePath,
      ),
    );
    ref.read(historyVersionProvider.notifier).state++;
  }

  void _saveSessionAndProgress() {
    final MangaSeries? series = widget.series;
    final MangaChapter? chapter = widget.chapter;
    if (series == null || chapter == null) return;
    final int elapsed = DateTime.now().difference(_sessionStart).inSeconds;
    final LibraryRepository repo = ref.read(libraryRepositoryProvider);
    unawaited(_persistProgress(_currentIndex));
    if (elapsed >= 3) {
      unawaited(
        repo.recordReadingSession(
          seriesId: series.id,
          chapterId: chapter.id,
          durationSeconds: elapsed,
          pagesRead: (_currentIndex + 1).clamp(1, 500),
          endedAt: DateTime.now(),
        ),
      );
    }
  }

  Future<void> _translateCurrentPage() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (widget.chapterPages.isEmpty) return;
    final int pageIndex = _currentIndex.clamp(
      0,
      widget.chapterPages.length - 1,
    );
    if (_translatingPages.contains(pageIndex)) return;

    final TranslationConfig config = await ref.read(
      translationConfigProvider.future,
    );
    if (!mounted) return;

    setState(() => _translatingPages.add(pageIndex));
    try {
      final ChapterPage page = widget.chapterPages[pageIndex];
      File? diskFile;
      Uint8List? bytes;

      if (page.localFilePath != null) {
        diskFile = File(page.localFilePath!);
      } else if (page.remoteUrl != null) {
        final ImageCacheEngine cache = ref.read(pageImageCacheProvider);
        diskFile = await cache.cachedFile(
          page.remoteUrl!,
          headers: page.headers,
        );
        bytes = await cache.load(page.remoteUrl!, headers: page.headers);
      } else if (page.archivePath != null && page.archiveEntryName != null) {
        final Directory tmp = await getTemporaryDirectory();
        final File out = File(
          p.join(tmp.path, 'ocr_${widget.chapter?.id ?? 'ch'}_$pageIndex.img'),
        );
        if (!await out.exists()) {
          final Uint8List? loaded =
              await LocalCbzImporter.readArchiveEntryBytes(
                page.archivePath!,
                page.archiveEntryName!,
              );
          if (loaded != null && loaded.isNotEmpty) {
            await out.writeAsBytes(loaded, flush: true);
            bytes = loaded;
          }
        }
        if (await out.exists()) {
          diskFile = out;
          bytes ??= await out.readAsBytes();
        }
      }

      final TranslationEngine engine = ref.read(translationEngineProvider);
      final TranslationPageResult result = await engine.translatePage(
        imageFile: diskFile,
        imageBytes: bytes,
        cacheKey: _cacheKeyForPage(pageIndex),
        config: config,
      );

      final LibraryRepository repo = ref.read(libraryRepositoryProvider);
      await repo.savePageTranslation(
        _cacheKeyForPage(pageIndex),
        result.bubbles,
      );
      if (result.promptTokens > 0 || result.completionTokens > 0) {
        await repo.recordTokenUsage(
          TokenUsageRecord(
            provider: result.provider,
            model: result.model,
            promptTokens: result.promptTokens,
            completionTokens: result.completionTokens,
            recordedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        _pageTranslations[pageIndex] = result.bubbles;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.isArabic
                ? 'تمت ترجمة ${result.bubbles.length} فقاعة وحفظها.'
                : 'Translated ${result.bubbles.length} bubbles and cached.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) {
        setState(() => _translatingPages.remove(pageIndex));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ReaderState readerState = ref.watch(readerControllerProvider);
    final OpticalSettingsState optical = ref.watch(opticalSettingsProvider);
    final bool isEInk = optical.eInkMode || readerState.settings.eInkMode;
    final VectorInkStyle ink = adaptVectorInk(optical.tint, eInkMode: isEInk);
    final Color bg = isEInk
        ? Colors.white
        : (optical.tint == OpticalTintMode.amoled
              ? const Color(0xFF050608)
              : Colors.black);
    final Color fg = isEInk ? Colors.black : Colors.white;

    if (widget.chapterPages.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.chapter?.title ?? l10n.appTitle)),
        body: Center(
          child: Text(
            l10n.isArabic
                ? 'لا توجد صفحات في هذا الفصل.'
                : 'No pages available for this chapter.',
          ),
        ),
      );
    }

    Widget pageContent(int index) {
      final ChapterPage page = widget.chapterPages[index];
      final List<TranslatedBubble> translated =
          _pageTranslations[index] ?? const <TranslatedBubble>[];
      final List<OverlayTextBlock> overlayBlocks = translated
          .map(
            (TranslatedBubble b) => OverlayTextBlock(
              id: b.id,
              xNorm: b.xNorm,
              yNorm: b.yNorm,
              wNorm: b.wNorm,
              hNorm: b.hNorm,
              sourceText: b.sourceText,
              translatedText: b.translatedText,
              isRtl: b.isRtl,
            ),
          )
          .toList(growable: false);

      return Stack(
        fit: StackFit.loose,
        children: <Widget>[
          pageToCachedImage(
            page,
            fit: _continuousMode ? BoxFit.fitWidth : BoxFit.contain,
          ),
          if (!_holdingOriginal && overlayBlocks.isNotEmpty)
            Positioned.fill(
              child: VectorTypesetOverlay(
                blocks: overlayBlocks,
                fontFamily: readerState.settings.overlayFontFamily,
                fontScale: readerState.settings.overlayFontScale,
                invertForNight:
                    optical.tint == OpticalTintMode.amoled ||
                    optical.tint == OpticalTintMode.dimRed,
              ),
            ),
          if (_translatingPages.contains(index))
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black45,
                child: Center(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const CircularProgressIndicator(strokeWidth: 2),
                          const SizedBox(width: 12),
                          Text(
                            l10n.isArabic
                                ? 'جارٍ ترجمة الصفحة...'
                                : 'Translating page...',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    Widget body = _continuousMode
        ? NotificationListener<ScrollNotification>(
            onNotification: (ScrollNotification n) {
              if (n is ScrollUpdateNotification &&
                  n.metrics.maxScrollExtent > 0) {
                final int est =
                    ((n.metrics.pixels / n.metrics.maxScrollExtent) *
                            (widget.chapterPages.length - 1))
                        .round()
                        .clamp(0, widget.chapterPages.length - 1);
                if (est != _currentIndex) {
                  setState(() => _currentIndex = est);
                }
              }
              return false;
            },
            child: ListView.builder(
              itemCount: widget.chapterPages.length,
              itemBuilder: (BuildContext context, int index) =>
                  pageContent(index),
            ),
          )
        : PageView.builder(
            controller: _pageController,
            reverse: _isRtl,
            itemCount: widget.chapterPages.length,
            onPageChanged: _onPageChanged,
            itemBuilder: (BuildContext context, int index) =>
                InteractiveViewer(maxScale: 5.0, child: pageContent(index)),
          );

    if (isEInk) {
      body = ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.2126, 0.7152, 0.0722, 0, 0, //
          0.2126, 0.7152, 0.0722, 0, 0, //
          0.2126, 0.7152, 0.0722, 0, 0, //
          0, 0, 0, 1, 0,
        ]),
        child: body,
      );
    }

    final Color tintColor = switch (optical.tint) {
      OpticalTintMode.none => Colors.transparent,
      OpticalTintMode.warm => const Color(0xFFFFB74D),
      OpticalTintMode.sepia => const Color(0xFF8D6E63),
      OpticalTintMode.amoled => const Color(0xFF000000),
      OpticalTintMode.dimRed => const Color(0xFF6A1B1A),
    };

    return Focus(
      autofocus: true,
      onKeyEvent: (FocusNode _, KeyEvent event) {
        if (event is! KeyDownEvent || _continuousMode) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.audioVolumeDown) {
          _pageController.nextPage(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.audioVolumeUp) {
          _pageController.previousPage(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: bg,
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => setState(() => _hudVisible = !_hudVisible),
          onLongPressStart: (LongPressStartDetails _) =>
              setState(() => _holdingOriginal = true),
          onLongPressEnd: (LongPressEndDetails _) =>
              setState(() => _holdingOriginal = false),
          child: Stack(
            children: <Widget>[
              Positioned.fill(child: body),
              if (optical.tint != OpticalTintMode.none)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: tintColor.withValues(
                        alpha: optical.tintIntensity.clamp(0.10, 0.85) * 0.45,
                      ),
                    ),
                  ),
                ),
              if (_hudVisible)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    child: Container(
                      key: const ValueKey<String>('reader_hud'),
                      margin: const EdgeInsets.all(12),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: bg.withValues(alpha: 0.90),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: ink.outline.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          IconButton(
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: Icon(Icons.arrow_back, color: fg),
                          ),
                          Expanded(
                            child: Text(
                              '${_currentIndex + 1} / ${widget.chapterPages.length}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: fg,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey<String>('reader_translate_btn'),
                            tooltip: l10n.isArabic
                                ? 'ترجمة هذه الصفحة'
                                : 'Translate page',
                            onPressed: _translateCurrentPage,
                            icon: Icon(Icons.translate, color: fg),
                          ),
                          IconButton(
                            tooltip: l10n.isArabic
                                ? 'تبديل ويبتون / صفحات'
                                : 'Toggle webtoon / paged',
                            onPressed: () => setState(
                              () => _continuousMode = !_continuousMode,
                            ),
                            icon: Icon(
                              _continuousMode
                                  ? Icons.view_day_outlined
                                  : Icons.menu_book_outlined,
                              color: fg,
                            ),
                          ),
                          IconButton(
                            key: const ValueKey<String>(
                              'reader_quick_sheet_btn',
                            ),
                            tooltip: l10n.isArabic ? 'إعدادات' : 'Quick Sheet',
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
      builder: (BuildContext sheetContext) => Consumer(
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
                  Text(
                    l10n.isArabic
                        ? 'إعدادات القراءة السريعة'
                        : 'In-Reader Quick Sheet',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      l10n.isArabic ? 'قراءة متصلة (ويبتون)' : 'Webtoon scroll',
                    ),
                    value: _continuousMode,
                    onChanged: (bool v) => setState(() => _continuousMode = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      l10n.isArabic ? 'اتجاه من اليمين لليسار (RTL)' : 'RTL',
                    ),
                    value: _isRtl,
                    onChanged: (bool v) => setState(() => _isRtl = v),
                  ),
                  Wrap(
                    spacing: 8,
                    children: <String>['Cairo', 'Amiri', 'Tajawal']
                        .map(
                          (String font) => ChoiceChip(
                            label: Text(font),
                            selected: state.settings.overlayFontFamily == font,
                            onSelected: (bool _) =>
                                ctrl.setOverlayFontFamily(font),
                          ),
                        )
                        .toList(growable: false),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: <Widget>[
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          unawaited(_translateCurrentPage());
                        },
                        icon: const Icon(Icons.translate),
                        label: Text(
                          l10n.isArabic ? 'ترجمة الصفحة' : 'Translate Page',
                        ),
                      ),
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
                          l10n.isArabic ? 'الراحة البصرية' : 'Optical Comfort',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
