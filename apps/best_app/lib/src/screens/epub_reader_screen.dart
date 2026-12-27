import 'dart:async';
import 'dart:convert';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../native/best_rust_bridge.dart';
import '../providers.dart';
import 'cbz_reader_screen.dart';

/// Native Android SAF archive picker (`MethodChannel('app.best/files')`)
/// supporting `.epub` Light Novels and `.cbz` / `.zip` manga archives.
class LocalArchivePicker {
  const LocalArchivePicker._();

  static const MethodChannel _channel = MethodChannel('app.best/files');

  static Future<void> pickAndOpen(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'pickArchive',
      );
      if (res == null || !context.mounted) return;
      final path = res['path']?.toString() ?? '';
      final name = res['name']?.toString() ?? '';
      if (path.isEmpty) return;

      final lower = name.toLowerCase();
      if (lower.endsWith('.epub')) {
        final vol = BestRustBridge.instance.parseEpub(path);
        if (!context.mounted) return;
        if (vol == null || vol.chapters.isEmpty) {
          _showOpenFailed(context, l10n);
          return;
        }
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => EpubReaderScreen(volume: vol),
          ),
        );
      } else {
        RustCbzInfo? info;
        try {
          info = BestRustBridge.instance.inspectCbz(path);
        } catch (_) {
          info = null;
        }
        if (!context.mounted) return;
        final series = info?.series?.trim() ?? '';
        final title = series.isNotEmpty
            ? series
            : (name.trim().isEmpty ? l10n.archiveVerifiedTitle : name.trim());
        final callerContext = context;
        await Navigator.of(callerContext).push<void>(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => CbzReaderScreen(
              filePath: path,
              title: title,
              onPickAnother: () {
                if (callerContext.mounted) {
                  unawaited(LocalArchivePicker.pickAndOpen(callerContext));
                }
              },
            ),
          ),
        );
      }
    } catch (_) {
      if (!context.mounted) return;
      _showOpenFailed(context, l10n);
    }
  }

  static void _showOpenFailed(
    BuildContext context,
    AppLocalizations l10n,
  ) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.epubOpenFailed),
        action: SnackBarAction(
          label: l10n.retry,
          onPressed: () {
            if (context.mounted) {
              unawaited(LocalArchivePicker.pickAndOpen(context));
            }
          },
        ),
      ),
    );
  }
}

/// Editorial Light Novel EPUB reader powered by Rust `best_novel`.
/// Supports Arabic RTL / LTR detection, Light / Sepia / Dark tones, font scaling,
/// persisted reading position and saved reading options.
class EpubReaderScreen extends ConsumerStatefulWidget {
  const EpubReaderScreen({
    super.key,
    required this.volume,
    this.sourcePath,
    this.isPlainText = false,
    this.showTabsAction = false,
  });

  final RustEpubVolume volume;
  final String? sourcePath;
  final bool isPlainText;
  final bool showTabsAction;

  @override
  ConsumerState<EpubReaderScreen> createState() => _EpubReaderScreenState();
}

enum _NovelTone { light, sepia, dark }

(Color, Color) _toneColors(_NovelTone tone) => switch (tone) {
      _NovelTone.light => (const Color(0xFFFFFFFF), const Color(0xFF181512)),
      _NovelTone.sepia => (const Color(0xFFF4ECDA), const Color(0xFF2B2115)),
      _NovelTone.dark => (const Color(0xFF000000), const Color(0xFFEBE6DC)),
    };

/// One full-text hit inside an EPUB chapter paragraph.
@immutable
class EpubSearchMatch {
  const EpubSearchMatch({
    required this.chapterIndex,
    required this.paragraphIndex,
    required this.snippet,
  });

  final int chapterIndex;
  final int paragraphIndex;
  final String snippet;
}

const String _arabicDiacritics = '\u064B\u064C\u064D\u064E\u064F\u0650\u0651\u0652\u0670\u0640';

String _foldSearchChar(String ch) {
  if (_arabicDiacritics.contains(ch)) return '';
  return switch (ch) {
    'أ' || 'إ' || 'آ' => 'ا',
    'ى' => 'ي',
    'ة' => 'ه',
    _ => ch.toLowerCase(),
  };
}

String _normalizeEpubSearch(String text) {
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    buffer.write(_foldSearchChar(text[i]));
  }
  return buffer.toString();
}

(String, List<int>) _normalizeEpubSearchWithMap(String text) {
  final buffer = StringBuffer();
  final map = <int>[];
  for (var i = 0; i < text.length; i++) {
    final folded = _foldSearchChar(text[i]);
    if (folded.isEmpty) continue;
    for (var k = 0; k < folded.length; k++) {
      buffer.write(folded[k]);
      map.add(i);
    }
  }
  return (buffer.toString(), map);
}

String _snippetAround(String paragraph, int start, int end) {
  const int context = 48;
  final int from = start - context < 0 ? 0 : start - context;
  final int to = end + context > paragraph.length
      ? paragraph.length
      : end + context;
  final text = paragraph
      .substring(from, to)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final prefix = from > 0 ? '…' : '';
  final suffix = to < paragraph.length ? '…' : '';
  return '$prefix$text$suffix';
}

/// Full-text search across every chapter of [volume], ignoring case and
/// Arabic diacritics. Returns one match per matching paragraph, in reading
/// order, capped at [limit].
List<EpubSearchMatch> searchEpubVolume(
  RustEpubVolume volume,
  String query, {
  int limit = 100,
}) {
  final needle = _normalizeEpubSearch(query).trim();
  if (needle.isEmpty || limit <= 0) return const <EpubSearchMatch>[];
  final matches = <EpubSearchMatch>[];
  for (var c = 0; c < volume.chapters.length; c++) {
    final paragraphs = volume.chapters[c].paragraphs;
    for (var p = 0; p < paragraphs.length; p++) {
      final paragraph = paragraphs[p];
      final (String normalized, List<int> map) =
          _normalizeEpubSearchWithMap(paragraph);
      final at = normalized.indexOf(needle);
      if (at < 0 || map.isEmpty) continue;
      final start = map[at];
      final end = map[at + needle.length - 1] + 1;
      matches.add(
        EpubSearchMatch(
          chapterIndex: c,
          paragraphIndex: p,
          snippet: _snippetAround(paragraph, start, end),
        ),
      );
      if (matches.length >= limit) return matches;
    }
  }
  return matches;
}

class _EpubBookSearchSheet extends StatefulWidget {
  const _EpubBookSearchSheet({required this.volume, required this.onSelect});

  final RustEpubVolume volume;
  final ValueChanged<int> onSelect;

  @override
  State<_EpubBookSearchSheet> createState() => _EpubBookSearchSheetState();
}

class _EpubBookSearchSheetState extends State<_EpubBookSearchSheet> {
  final TextEditingController _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _chapterLabel(AppLocalizations l10n, int index) {
    final title = widget.volume.chapters[index].title.trim();
    return title.isEmpty ? l10n.unitChapterTitle('${index + 1}') : title;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final trimmed = _query.trim();
    final matches = trimmed.isEmpty
        ? const <EpubSearchMatch>[]
        : searchEpubVolume(widget.volume, trimmed);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.78,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  BestSpace.lg,
                  BestSpace.lg,
                  BestSpace.lg,
                  BestSpace.sm,
                ),
                child: TextField(
                  key: const ValueKey('epub-book-search-field'),
                  controller: _controller,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: (String value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    hintText: l10n.searchTitle,
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                    border: const OutlineInputBorder(),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: l10n.cancel,
                            icon: const Icon(Icons.clear_rounded),
                            onPressed: () {
                              _controller.clear();
                              setState(() => _query = '');
                            },
                          ),
                  ),
                ),
              ),
              Expanded(
                child: trimmed.isEmpty
                    ? const SizedBox.shrink()
                    : matches.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(BestSpace.xl),
                          child: Text(
                            l10n.searchNoMatch(trimmed),
                            key: const ValueKey('epub-book-search-empty'),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: EdgeInsets.zero,
                        itemCount: matches.length,
                        itemBuilder: (BuildContext _, int index) {
                          final match = matches[index];
                          return ListTile(
                            key: ValueKey<String>('epub-book-search-hit-$index'),
                            title: Text(
                              _chapterLabel(l10n, match.chapterIndex),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall,
                            ),
                            subtitle: Text(
                              match.snippet,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () {
                              Navigator.of(context).pop();
                              widget.onSelect(match.chapterIndex);
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EpubReaderScreenState extends ConsumerState<EpubReaderScreen> {
  static const String _fontSizeKey = 'epub_reader_font_size';
  static const String _toneKey = 'epub_reader_tone';
  static const String _lineHeightKey = 'epub_reader_line_spacing';
  static const String _chapterPrefix = 'epub_reader_chapter_';
  static const String _offsetPrefix = 'epub_reader_offset_';
  static const double _minFontSize = 14;
  static const double _maxFontSize = 30;
  static const double _minLineHeight = 1.4;
  static const double _maxLineHeight = 2.2;

  final ScrollController _scroll = ScrollController();
  final TextEditingController _tocSearch = TextEditingController();
  Timer? _saveTimer;
  SharedPreferences? _prefs;
  String _chapterKey = _chapterPrefix;
  String _offsetKey = _offsetPrefix;
  int _chapterIndex = 0;
  double _fontSize = 18.0;
  double _lineHeight = 1.6;
  double _restoreFraction = 0;
  bool _restoring = true;
  _NovelTone _tone = _NovelTone.sepia;
  String _tocQuery = '';

  @override
  void initState() {
    super.initState();
    _prefs = ref.read(preferencesProvider);
    _loadSettings();
    _loadProgress();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreScroll());
  }

  void _loadSettings() {
    final prefs = _prefs;
    final savedFont = prefs?.getDouble(_fontSizeKey) ?? _fontSize;
    _fontSize = savedFont.clamp(_minFontSize, _maxFontSize).toDouble();
    final savedLine =
        prefs?.getDouble(_lineHeightKey) ?? (widget.volume.isRtl ? 1.75 : 1.6);
    _lineHeight = savedLine.clamp(_minLineHeight, _maxLineHeight).toDouble();
    final toneName = prefs?.getString(_toneKey);
    for (final tone in _NovelTone.values) {
      if (tone.name == toneName) {
        _tone = tone;
        break;
      }
    }
  }

  void _loadProgress() {
    final chapters = widget.volume.chapters;
    final id =
        '${widget.volume.title}|${widget.volume.author ?? ''}|${widget.volume.language}';
    final encoded = base64Url.encode(utf8.encode(id)).replaceAll('=', '');
    _chapterKey = '$_chapterPrefix$encoded';
    _offsetKey = '$_offsetPrefix$encoded';
    if (chapters.isEmpty) {
      _restoring = false;
      return;
    }
    final savedChapter = _prefs?.getInt(_chapterKey) ?? 0;
    _chapterIndex = savedChapter.clamp(0, chapters.length - 1).toInt();
    final savedFraction = _prefs?.getDouble(_offsetKey) ?? 0;
    _restoreFraction = savedFraction.isFinite
        ? savedFraction.clamp(0.0, 1.0).toDouble()
        : 0;
  }

  void _restoreScroll() {
    if (!mounted) return;
    if (widget.volume.chapters.isEmpty) {
      _restoring = false;
      return;
    }
    if (!_scroll.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _restoreScroll());
      return;
    }
    final position = _scroll.position;
    if (!position.hasContentDimensions) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _restoreScroll());
      return;
    }
    final target = _restoreFraction;
    _restoreFraction = 0;
    if (target > 0 &&
        position.maxScrollExtent > 0 &&
        position.hasViewportDimension) {
      _scroll.jumpTo(
        (target * position.maxScrollExtent)
            .clamp(0.0, position.maxScrollExtent)
            .toDouble(),
      );
    }
    _restoring = false;
  }

  void _onScroll() {
    if (_restoring || !_scroll.hasClients) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 350), _persistProgress);
  }

  void _persistProgress([double? override]) {
    final prefs = _prefs;
    if (prefs == null) return;
    final maxExtent =
        _scroll.hasClients ? _scroll.position.maxScrollExtent : 0.0;
    final fraction = override ??
        (_scroll.hasClients && maxExtent > 0
            ? (_scroll.position.pixels / maxExtent)
                .clamp(0.0, 1.0)
                .toDouble()
            : 0.0);
    unawaited(prefs.setInt(_chapterKey, _chapterIndex));
    unawaited(prefs.setDouble(_offsetKey, fraction));
  }

  void _goToChapter(int index) {
    final chapters = widget.volume.chapters;
    if (index < 0 || index >= chapters.length || index == _chapterIndex) {
      return;
    }
    _saveTimer?.cancel();
    setState(() {
      _chapterIndex = index;
      _restoring = true;
    });
    _persistProgress(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scroll.hasClients) {
        _scroll.jumpTo(0);
      }
      _restoring = false;
    });
  }

  void _setFontSize(double value) {
    final next = value.clamp(_minFontSize, _maxFontSize).toDouble();
    if (next == _fontSize) return;
    setState(() => _fontSize = next);
    unawaited(_prefs?.setDouble(_fontSizeKey, next));
  }

  void _setLineHeight(double value) {
    final next = value.clamp(_minLineHeight, _maxLineHeight).toDouble();
    if (next == _lineHeight) return;
    setState(() => _lineHeight = next);
    unawaited(_prefs?.setDouble(_lineHeightKey, next));
  }

  void _setTone(_NovelTone tone) {
    if (tone == _tone) return;
    setState(() => _tone = tone);
    unawaited(_prefs?.setString(_toneKey, tone.name));
  }

  String _chapterLabel(AppLocalizations l10n, int index) {
    final title = widget.volume.chapters[index].title.trim();
    return title.isEmpty ? l10n.unitChapterTitle('${index + 1}') : title;
  }

  Future<void> _openBookSearch() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext _) => _EpubBookSearchSheet(
        volume: widget.volume,
        onSelect: (int index) {
          if (!mounted) return;
          if (index == _chapterIndex) {
            if (_scroll.hasClients) _scroll.jumpTo(0);
            return;
          }
          _goToChapter(index);
        },
      ),
    );
  }

  Future<void> _openOptions() async {
    final l10n = AppLocalizations.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => StatefulBuilder(
        builder: (BuildContext sheetContext, StateSetter setSheetState) {
          final theme = Theme.of(sheetContext);
          void refresh(VoidCallback change) {
            change();
            setSheetState(() {});
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                BestSpace.xl,
                0,
                BestSpace.xl,
                BestSpace.xl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.epubReaderOptions,
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: BestSpace.lg),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.epubFontSize,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      Text(
                        _fontSize.toStringAsFixed(0),
                        style: theme.textTheme.labelLarge,
                      ),
                    ],
                  ),
                  Slider(
                    value: _fontSize,
                    min: _minFontSize,
                    max: _maxFontSize,
                    divisions: 8,
                    label: _fontSize.toStringAsFixed(0),
                    onChanged: (double value) =>
                        refresh(() => _setFontSize(value)),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.epubLineSpacing,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      Text(
                        _lineHeight.toStringAsFixed(2),
                        style: theme.textTheme.labelLarge,
                      ),
                    ],
                  ),
                  Slider(
                    value: _lineHeight,
                    min: _minLineHeight,
                    max: _maxLineHeight,
                    divisions: 16,
                    label: _lineHeight.toStringAsFixed(2),
                    onChanged: (double value) =>
                        refresh(() => _setLineHeight(value)),
                  ),
                  const SizedBox(height: BestSpace.md),
                  Text(
                    l10n.epubPageTone,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: BestSpace.sm),
                  SegmentedButton<_NovelTone>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment<_NovelTone>(
                        value: _NovelTone.light,
                        label: Text(l10n.themeLight),
                      ),
                      ButtonSegment<_NovelTone>(
                        value: _NovelTone.sepia,
                        label: Text(l10n.readerBackgroundSepia),
                      ),
                      ButtonSegment<_NovelTone>(
                        value: _NovelTone.dark,
                        label: Text(l10n.themeDark),
                      ),
                    ],
                    selected: <_NovelTone>{_tone},
                    onSelectionChanged: (Set<_NovelTone> selection) {
                      if (selection.isEmpty) return;
                      refresh(() => _setTone(selection.first));
                    },
                  ),
                  const SizedBox(height: BestSpace.lg),
                  OutlinedButton.icon(
                    key: const ValueKey('epub-options-book-search'),
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) unawaited(_openBookSearch());
                      });
                    },
                    icon: const Icon(Icons.search_rounded),
                    label: Text(l10n.searchTitle),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    if (!_restoring) _persistProgress();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _tocSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (Color bg, Color fg) = _toneColors(_tone);
    final chapters = widget.volume.chapters;
    if (chapters.isEmpty) {
      return Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: bg,
          foregroundColor: fg,
          title: Text(widget.volume.title),
        ),
        body: Center(
          child: Text(l10n.chapters, style: TextStyle(color: fg)),
        ),
      );
    }

    final chapter = chapters[_chapterIndex];
    final chapterTitle =
        chapter.title.trim().isEmpty ? widget.volume.title : chapter.title;
    final author = widget.volume.author?.trim();
    final query = _tocQuery.trim().toLowerCase();
    final matches = <int>[
      for (var i = 0; i < chapters.length; i++)
        if (query.isEmpty ||
            _chapterLabel(l10n, i).toLowerCase().contains(query))
          i,
    ];
    final isRtlUi = Directionality.of(context) == TextDirection.rtl;
    final previousIcon = isRtlUi
        ? Icons.chevron_right_rounded
        : Icons.chevron_left_rounded;
    final nextIcon =
        isRtlUi ? Icons.chevron_left_rounded : Icons.chevron_right_rounded;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: fg,
        title: Text(
          chapterTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            key: const ValueKey('epub-book-search'),
            tooltip: l10n.searchTitle,
            icon: const Icon(Icons.search_rounded),
            onPressed: _openBookSearch,
          ),
          IconButton(
            key: const ValueKey('epub-reader-options'),
            tooltip: l10n.epubReaderOptions,
            icon: const Icon(Icons.tune_rounded),
            onPressed: _openOptions,
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DrawerHeader(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      widget.volume.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (author != null && author.isNotEmpty) Text(author),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  BestSpace.lg,
                  0,
                  BestSpace.lg,
                  BestSpace.sm,
                ),
                child: TextField(
                  key: const ValueKey('epub-toc-search'),
                  controller: _tocSearch,
                  onChanged: (String value) =>
                      setState(() => _tocQuery = value),
                  decoration: InputDecoration(
                    hintText: l10n.readerChapterSearch,
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                    border: const OutlineInputBorder(),
                    suffixIcon: _tocQuery.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            onPressed: () {
                              _tocSearch.clear();
                              setState(() => _tocQuery = '');
                            },
                          ),
                  ),
                ),
              ),
              Expanded(
                child: matches.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(BestSpace.xl),
                          child: Text(
                            l10n.readerNoChapterMatch,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: EdgeInsets.zero,
                        itemCount: matches.length,
                        itemBuilder: (BuildContext _, int position) {
                          final index = matches[position];
                          return ListTile(
                            selected: index == _chapterIndex,
                            title: Text(
                              _chapterLabel(l10n, index),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () {
                              Navigator.of(context).pop();
                              _goToChapter(index);
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
      body: Directionality(
        textDirection: widget.volume.isRtl
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: ListView.separated(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(
            BestSpace.xl,
            BestSpace.lg,
            BestSpace.xl,
            BestSpace.huge,
          ),
          itemCount: chapter.paragraphs.length,
          separatorBuilder: (BuildContext _, int _) =>
              const SizedBox(height: BestSpace.md),
          itemBuilder: (BuildContext _, int i) => SelectableText(
            chapter.paragraphs[i],
            style: TextStyle(
              color: fg,
              fontSize: _fontSize,
              height: _lineHeight,
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              value: ((_chapterIndex + 1) / chapters.length)
                  .clamp(0.0, 1.0)
                  .toDouble(),
              minHeight: 2,
              backgroundColor: fg.withValues(alpha: 0.12),
              color: fg.withValues(alpha: 0.55),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: BestSpace.sm,
                vertical: BestSpace.xs,
              ),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('epub-prev-chapter'),
                    tooltip: l10n.readerPreviousChapter,
                    color: fg,
                    disabledColor: fg.withValues(alpha: 0.28),
                    onPressed: _chapterIndex > 0
                        ? () => _goToChapter(_chapterIndex - 1)
                        : null,
                    icon: Icon(previousIcon),
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        l10n.epubChapterPosition(
                          _chapterIndex + 1,
                          chapters.length,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: fg, fontSize: 13),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('epub-next-chapter'),
                    tooltip: l10n.readerNextChapter,
                    color: fg,
                    disabledColor: fg.withValues(alpha: 0.28),
                    onPressed: _chapterIndex < chapters.length - 1
                        ? () => _goToChapter(_chapterIndex + 1)
                        : null,
                    icon: Icon(nextIcon),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
