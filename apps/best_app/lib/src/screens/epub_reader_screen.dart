import 'dart:async';
import 'dart:convert';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../documents/background_load.dart';
import '../documents/document_exporter.dart';
import '../documents/keep_awake.dart';
import '../documents/document_models.dart';
import '../documents/document_opener.dart';
import '../documents/document_parsers.dart';
import '../documents/document_store.dart';
import '../documents/document_tabs_screen.dart';
import '../documents/document_widgets.dart';
import '../documents/local_bookshelf_screen.dart';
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
      final fallbackName = name.trim().isEmpty ? null : name.trim();
      final kind = localDocKindFromPath(path) ?? localDocKindFromPath(name);

      if (kind == LocalDocKind.epub) {
        final vol = await openEpubVolumeAsync(
          path,
          fallbackTitle: fallbackName,
        );
        if (!context.mounted) return;
        if (vol == null || vol.chapters.isEmpty) {
          _showOpenFailed(context, l10n);
          return;
        }
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (BuildContext _) =>
                EpubReaderScreen(volume: vol, sourcePath: path),
          ),
        );
        return;
      }
      if (kind == LocalDocKind.txt) {
        final vol = await readTxtVolume(path, fallbackTitle: fallbackName);
        if (!context.mounted) return;
        if (vol == null || vol.chapters.isEmpty) {
          final messenger = ScaffoldMessenger.of(context);
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(l10n.docTxtOpenFailed)));
          return;
        }
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => EpubReaderScreen(
              volume: vol,
              sourcePath: path,
              isPlainText: true,
            ),
          ),
        );
        return;
      }

      {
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

  static void _showOpenFailed(BuildContext context, AppLocalizations l10n) {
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
    this.showTabsAction = true,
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

const String _arabicDiacritics =
    '\u064B\u064C\u064D\u064E\u064F\u0650\u0651\u0652\u0670\u0640';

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
      final (String normalized, List<int> map) = _normalizeEpubSearchWithMap(
        paragraph,
      );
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
                            key: ValueKey<String>(
                              'epub-book-search-hit-$index',
                            ),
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

class _EpubReaderScreenState extends ConsumerState<EpubReaderScreen>
    with KeepAwakeWhileReading<EpubReaderScreen> {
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
  DocumentRepository? _repo;
  String? _docId;
  List<DocumentBookmark> _bookmarks = const <DocumentBookmark>[];
  List<DocumentNote> _notes = const <DocumentNote>[];
  String _txtAlign = 'start';
  double _txtWidth = 720;

  @override
  void initState() {
    super.initState();
    _prefs = ref.read(preferencesProvider);
    _loadSettings();
    _loadProgress();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreScroll());
    unawaited(_loadDocumentState());
  }

  String get _volumeStateId {
    final raw =
        '${widget.volume.title}|${widget.volume.author ?? ''}|${widget.volume.language}';
    return 'vol:${base64Url.encode(utf8.encode(raw)).replaceAll('=', '')}';
  }

  Future<void> _loadDocumentState() async {
    final sourcePath = widget.sourcePath;
    final docId = sourcePath != null && sourcePath.isNotEmpty
        ? documentIdForPath(sourcePath)
        : _volumeStateId;
    _docId = docId;
    DocumentRepository repo;
    final prefs = _prefs;
    if (prefs != null) {
      repo = DocumentRepository.fromPrefs(prefs);
    } else {
      try {
        repo = await DocumentRepository.load();
      } catch (_) {
        repo = DocumentRepository.fromPrefs(null);
      }
    }
    if (!mounted) return;
    final state = repo.stateFor(docId);
    setState(() {
      _repo = repo;
      _bookmarks = state.bookmarks;
      _notes = state.notes;
      if (widget.isPlainText) {
        _txtAlign = state.textAlign == 'justify' ? 'justify' : 'start';
        _txtWidth = (state.textWidth ?? _txtWidth)
            .clamp(420.0, 900.0)
            .toDouble();
      }
    });
    if (state.hasSavedState && widget.volume.chapters.isNotEmpty) {
      final hasLegacy = _prefs?.containsKey(_chapterKey) ?? false;
      if (!hasLegacy) {
        final target = state.position
            .clamp(0, widget.volume.chapters.length - 1)
            .toInt();
        if (target != _chapterIndex || state.fraction > 0) {
          setState(() {
            _chapterIndex = target;
            _restoreFraction = state.fraction.clamp(0.0, 1.0).toDouble();
            _restoring = true;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _restoreScroll();
          });
        }
      }
    }
    if (sourcePath != null && sourcePath.isNotEmpty) {
      unawaited(
        repo.touchDocument(
          path: sourcePath,
          kind: widget.isPlainText ? LocalDocKind.txt : LocalDocKind.epub,
          title: widget.volume.title,
          author: widget.volume.author,
          totalUnits: widget.volume.chapters.length,
        ),
      );
    }
  }

  void _reloadDocumentStateFromRepo() {
    final repo = _repo;
    final id = _docId;
    if (repo == null || id == null || !mounted) return;
    final state = repo.stateFor(id);
    setState(() {
      _bookmarks = state.bookmarks;
      _notes = state.notes;
      if (widget.isPlainText) {
        _txtAlign = state.textAlign == 'justify' ? 'justify' : 'start';
        _txtWidth = (state.textWidth ?? _txtWidth)
            .clamp(420.0, 900.0)
            .toDouble();
      }
    });
  }

  double _currentFraction() {
    if (_scroll.hasClients &&
        _scroll.position.hasContentDimensions &&
        _scroll.position.maxScrollExtent > 0) {
      return (_scroll.position.pixels / _scroll.position.maxScrollExtent)
          .clamp(0.0, 1.0)
          .toDouble();
    }
    return _restoreFraction;
  }

  void _saveDocumentState({double? fraction}) {
    final repo = _repo;
    final id = _docId;
    if (repo == null || id == null) return;
    final state = DocumentState(
      position: _chapterIndex,
      fraction: fraction ?? _currentFraction(),
      bookmarks: _bookmarks,
      notes: _notes,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      textAlign: widget.isPlainText ? _txtAlign : null,
      textWidth: widget.isPlainText ? _txtWidth : null,
    );
    unawaited(repo.saveState(id, state));
  }

  void _snack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _setTxtAlign(String value) {
    if (_txtAlign == value) return;
    setState(() => _txtAlign = value);
    _saveDocumentState();
  }

  void _setTxtWidth(double value) {
    final next = value.clamp(420.0, 900.0).roundToDouble();
    if (next == _txtWidth) return;
    setState(() => _txtWidth = next);
    _saveDocumentState();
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
    final maxExtent = _scroll.hasClients
        ? _scroll.position.maxScrollExtent
        : 0.0;
    final fraction =
        override ??
        (_scroll.hasClients && maxExtent > 0
            ? (_scroll.position.pixels / maxExtent).clamp(0.0, 1.0).toDouble()
            : 0.0);
    _saveDocumentState(fraction: fraction);
    if (prefs == null) return;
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

  String _bookTitle(AppLocalizations l10n) {
    final title = widget.volume.title.trim();
    if (title.isNotEmpty) return title;
    if (widget.volume.chapters.isNotEmpty) return _chapterLabel(l10n, 0);
    return l10n.docKindEpub;
  }

  DocumentNote? _noteAtParagraph(int paragraphIndex) {
    for (final note in _notes) {
      if (note.position == _chapterIndex &&
          note.paragraphIndex == paragraphIndex) {
        return note;
      }
    }
    return null;
  }

  Future<DocumentBookmark?> _promptBookmark({
    String initialName = '',
    int initialColor = kBookmarkColorOrange,
  }) async {
    final l10n = AppLocalizations.of(context);
    final draft = await showBookmarkEditorDialog(
      context,
      initialName: initialName,
      initialColor: initialColor,
    );
    if (draft == null || !mounted) return null;
    final chapterTitle = widget.volume.chapters.isNotEmpty
        ? _chapterLabel(l10n, _chapterIndex)
        : '';
    final bookmark = DocumentBookmark(
      id: newDocumentEntryId(),
      name: draft.name,
      color: draft.color,
      position: _chapterIndex,
      fraction: _currentFraction(),
      chapterTitle: chapterTitle,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    setState(() => _bookmarks = <DocumentBookmark>[..._bookmarks, bookmark]);
    _saveDocumentState();
    return bookmark;
  }

  Future<void> _addBookmark() async {
    final l10n = AppLocalizations.of(context);
    final added = await _promptBookmark();
    if (added != null && mounted) _snack(l10n.docBookmarkSaved);
  }

  Future<void> _openBookmarks() async {
    await showBookmarkPanel(
      context,
      bookmarks: _bookmarks,
      subtitleOf: (DocumentBookmark bookmark) {
        final chapter = bookmark.chapterTitle.trim();
        final percent = '${(bookmark.fraction * 100).round()}%';
        return chapter.isEmpty ? percent : '$chapter · $percent';
      },
      onJump: (DocumentBookmark bookmark) {
        if (!mounted) return;
        _jumpToBookmarkPosition(bookmark.position, bookmark.fraction);
      },
      onDelete: (DocumentBookmark bookmark) async {
        if (!mounted) return _bookmarks;
        setState(() {
          _bookmarks = _bookmarks
              .where((DocumentBookmark item) => item.id != bookmark.id)
              .toList();
        });
        _saveDocumentState();
        return _bookmarks;
      },
      onAdd: () async {
        await _promptBookmark();
        return _bookmarks;
      },
      onEdit: (DocumentBookmark bookmark) async {
        final draft = await showBookmarkEditorDialog(
          context,
          initialName: bookmark.name,
          initialColor: bookmark.color,
        );
        if (draft != null && mounted) {
          setState(() {
            _bookmarks = <DocumentBookmark>[
              for (final item in _bookmarks)
                if (item.id == bookmark.id)
                  DocumentBookmark(
                    id: item.id,
                    name: draft.name,
                    color: draft.color,
                    position: item.position,
                    fraction: item.fraction,
                    chapterTitle: item.chapterTitle,
                    createdAt: item.createdAt,
                  )
                else
                  item,
            ];
          });
          _saveDocumentState();
        }
        return _bookmarks;
      },
    );
  }

  void _jumpToBookmarkPosition(int position, double fraction) {
    if (widget.volume.chapters.isEmpty) return;
    final target = position.clamp(0, widget.volume.chapters.length - 1).toInt();
    if (target != _chapterIndex) {
      _goToChapter(target);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final maxExtent = _scroll.position.maxScrollExtent;
      if (maxExtent > 0) {
        _scroll.jumpTo((fraction * maxExtent).clamp(0.0, maxExtent).toDouble());
      } else {
        _scroll.jumpTo(0);
      }
    });
  }

  Future<DocumentNote?> _showAddNoteDialog({
    int paragraphIndex = -1,
    String quote = '',
    String title = '',
    String initialText = '',
    int initialColor = kBookmarkColorAmber,
    bool allowEmptyText = false,
  }) async {
    final l10n = AppLocalizations.of(context);
    final draft = await showNoteEditorDialog(
      context,
      title: title.isEmpty ? l10n.docNoteAdd : title,
      initialQuote: quote,
      initialText: initialText,
      initialColor: initialColor,
      allowEmptyText: allowEmptyText,
    );
    if (draft == null || !mounted) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    final chapterTitle = widget.volume.chapters.isNotEmpty
        ? _chapterLabel(l10n, _chapterIndex)
        : '';
    final note = DocumentNote(
      id: newDocumentEntryId(),
      text: draft.text,
      color: draft.color,
      position: _chapterIndex,
      quote: quote.trim(),
      paragraphIndex: paragraphIndex,
      fraction: _currentFraction(),
      chapterTitle: chapterTitle,
      createdAt: now,
      updatedAt: now,
    );
    setState(() => _notes = <DocumentNote>[..._notes, note]);
    _saveDocumentState();
    return note;
  }

  Future<void> _addNoteAtPosition() async {
    final l10n = AppLocalizations.of(context);
    final added = await _showAddNoteDialog(
      paragraphIndex: -1,
      title: l10n.docNotePageTitle,
      allowEmptyText: false,
    );
    if (added != null && mounted) _snack(l10n.docNoteSaved);
  }

  Future<void> _addNoteForParagraph(
    int paragraphIndex,
    String quote,
    String title,
  ) async {
    final l10n = AppLocalizations.of(context);
    final added = await _showAddNoteDialog(
      paragraphIndex: paragraphIndex,
      quote: quote,
      title: title,
      allowEmptyText: quote.trim().isNotEmpty,
    );
    if (added != null && mounted) _snack(l10n.docNoteSaved);
  }

  void _removeParagraphNotes(int paragraphIndex) {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _notes = _notes
          .where(
            (DocumentNote note) =>
                !(note.position == _chapterIndex &&
                    note.paragraphIndex == paragraphIndex),
          )
          .toList();
    });
    _saveDocumentState();
    _snack(l10n.docNoteDeleted);
  }

  String _noteSubtitle(AppLocalizations l10n, DocumentNote note) {
    final parts = <String>[];
    final chapter = note.chapterTitle.trim().isNotEmpty
        ? note.chapterTitle.trim()
        : (note.position >= 0 && note.position < widget.volume.chapters.length
              ? _chapterLabel(l10n, note.position)
              : '');
    if (chapter.isNotEmpty) parts.add(chapter);
    final quote = note.quote.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (quote.isNotEmpty) {
      parts.add(quote.length > 72 ? '${quote.substring(0, 72)}…' : quote);
    }
    return parts.join(' · ');
  }

  Future<void> _openNotesPanel() async {
    final l10n = AppLocalizations.of(context);
    await showNotesPanel(
      context,
      notes: _notes,
      subtitleOf: (DocumentNote note) => _noteSubtitle(l10n, note),
      onJump: (DocumentNote note) {
        if (!mounted) return;
        _jumpToBookmarkPosition(note.position, note.fraction);
      },
      onDelete: (DocumentNote note) async {
        if (!mounted) return _notes;
        setState(() {
          _notes = _notes
              .where((DocumentNote item) => item.id != note.id)
              .toList();
        });
        _saveDocumentState();
        return _notes;
      },
      onAdd: () async {
        await _showAddNoteDialog(
          paragraphIndex: -1,
          title: l10n.docNotePageTitle,
          allowEmptyText: false,
        );
        return _notes;
      },
      onEdit: (DocumentNote note) async {
        final draft = await showNoteEditorDialog(
          context,
          title: l10n.docNoteEdit,
          initialQuote: note.quote,
          initialText: note.text,
          initialColor: note.color,
          allowEmptyText: note.quote.trim().isNotEmpty,
        );
        if (draft != null && mounted) {
          setState(() {
            _notes = <DocumentNote>[
              for (final item in _notes)
                if (item.id == note.id)
                  item.copyWith(
                    text: draft.text,
                    color: draft.color,
                    updatedAt: DateTime.now().millisecondsSinceEpoch,
                  )
                else
                  item,
            ];
          });
          _saveDocumentState();
        }
        return _notes;
      },
    );
  }

  Future<void> _openExport() async {
    final l10n = AppLocalizations.of(context);
    final request = await showDocumentExportSheet(
      context,
      supportsScope: true,
      hasNotes: _notes.isNotEmpty,
    );
    if (request == null || !mounted) return;
    final title = _bookTitle(l10n);
    final author = widget.volume.author;
    final rtl = widget.volume.isRtl;
    final chapters = widget.volume.chapters;
    String labelFor(int index) => index >= 0 && index < chapters.length
        ? _chapterLabel(l10n, index)
        : '${index + 1}';

    if (request.action == DocExportAction.notesMarkdown ||
        request.action == DocExportAction.notesHtml ||
        request.action == DocExportAction.notesJson) {
      await runDocumentExport(
        context,
        title: title,
        task: () async {
          final selected = request.wholeBook
              ? _notes
              : _notes
                    .where(
                      (DocumentNote note) => note.position == _chapterIndex,
                    )
                    .toList();
          final String content;
          final String extension;
          if (request.action == DocExportAction.notesMarkdown) {
            content = buildNotesMarkdown(
              bookTitle: title,
              author: author,
              notes: selected,
              positionLabel: (DocumentNote note) => labelFor(note.position),
            );
            extension = 'md';
          } else if (request.action == DocExportAction.notesHtml) {
            content = buildNotesHtml(
              bookTitle: title,
              author: author,
              notes: selected,
              positionLabel: (DocumentNote note) => labelFor(note.position),
              rtl: rtl,
            );
            extension = 'html';
          } else {
            content = buildNotesJson(
              bookTitle: title,
              author: author,
              notes: selected,
              positionLabel: (DocumentNote note) => labelFor(note.position),
            );
            extension = 'json';
          }
          final file = await writeExportedTextFile(
            title: title,
            extension: extension,
            content: content,
            kind: 'notes',
          );
          return ExportResult(path: file.path, pages: 0);
        },
      );
      return;
    }

    final asPdf = request.action == DocExportAction.pdf;
    await runDocumentExport(
      context,
      title: title,
      task: () async {
        final whole = request.wholeBook || chapters.length <= 1;
        final exportChapters = <ExportChapter>[];
        if (whole) {
          for (var i = 0; i < chapters.length; i++) {
            exportChapters.add(
              ExportChapter(
                title: labelFor(i),
                paragraphs: chapters[i].paragraphs,
              ),
            );
          }
        } else if (_chapterIndex >= 0 && _chapterIndex < chapters.length) {
          exportChapters.add(
            ExportChapter(
              title: labelFor(_chapterIndex),
              paragraphs: chapters[_chapterIndex].paragraphs,
            ),
          );
        }
        return exportTextChapters(
          title: title,
          author: author,
          chapters: exportChapters,
          rtl: rtl,
          asPdf: asPdf,
          tocTitle: l10n.docExportTocTitle,
          chapterLabel: (int index) =>
              index >= 0 && index < exportChapters.length
              ? exportChapters[index].title
              : '${index + 1}',
        );
      },
    );
  }

  Future<void> _openTabs() async {
    final path = widget.sourcePath;
    if (path == null || path.isEmpty) return;
    final repo = _repo;
    if (repo == null) return;
    LocalDocument? doc = repo.documentByPath(path);
    doc ??= await repo.touchDocument(
      path: path,
      kind: widget.isPlainText ? LocalDocKind.txt : LocalDocKind.epub,
      title: _bookTitle(AppLocalizations.of(context)),
      author: widget.volume.author,
      totalUnits: widget.volume.chapters.length,
    );
    if (!mounted) return;
    final current = doc;
    final docs = <LocalDocument>[
      current,
      ...repo.documents.where((LocalDocument d) => d.id != current.id),
    ];
    await openDocumentsInTabs(context, documents: docs);
  }

  void _openBookshelf() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => const LocalBookshelfScreen(),
      ),
    );
  }

  Future<void> _repairArchive() async {
    final path = widget.sourcePath;
    if (path == null || path.isEmpty) return;
    final report = await repairArchive(
      path: path,
      kind: widget.isPlainText ? LocalDocKind.txt : LocalDocKind.epub,
    );
    if (!mounted) return;
    final output = report.outputPath;
    await showRepairReportDialog(
      context,
      report: report,
      onOpenRepaired: output == null
          ? null
          : () {
              if (mounted) {
                unawaited(openLocalPath(context, output));
              }
            },
    );
  }

  Future<void> _openLibraryBackup() async {
    final repo = _repo;
    if (repo == null) return;
    final action = await showLibraryBackupMenu(context);
    if (action == null || !mounted) return;
    if (action == 'export') {
      await exportLibraryBackup(context, repo);
      return;
    }
    if (action == 'import') {
      await showLibraryBackupImportDialog(
        context,
        repo: repo,
        onChanged: _reloadDocumentStateFromRepo,
      );
    }
  }

  void _onMenuAction(String action) {
    switch (action) {
      case 'bookmark':
        unawaited(_addBookmark());
        break;
      case 'bookmarks':
        unawaited(_openBookmarks());
        break;
      case 'note':
        unawaited(_addNoteAtPosition());
        break;
      case 'notes':
        unawaited(_openNotesPanel());
        break;
      case 'export':
        unawaited(_openExport());
        break;
      case 'tabs':
        unawaited(_openTabs());
        break;
      case 'shelf':
        _openBookshelf();
        break;
      case 'repair':
        unawaited(_repairArchive());
        break;
      case 'backup':
        unawaited(_openLibraryBackup());
        break;
    }
  }

  Widget _buildParagraph(
    AppLocalizations l10n,
    List<String> paragraphs,
    int index,
    Color fg,
  ) {
    final text = paragraphs[index];
    final note = _noteAtParagraph(index);
    Widget child = SelectableText(
      text,
      textAlign: widget.isPlainText && _txtAlign == 'justify'
          ? TextAlign.justify
          : TextAlign.start,
      style: TextStyle(color: fg, fontSize: _fontSize, height: _lineHeight),
      contextMenuBuilder:
          (BuildContext context, EditableTextState editableTextState) {
            final value = editableTextState.textEditingValue;
            final raw = value.selection.textInside(value.text).trim();
            final selected = raw.isEmpty ? text : raw;
            return AdaptiveTextSelectionToolbar.buttonItems(
              anchors: editableTextState.contextMenuAnchors,
              buttonItems: <ContextMenuButtonItem>[
                ...editableTextState.contextMenuButtonItems,
                ContextMenuButtonItem(
                  label: l10n.docHighlight,
                  onPressed: () {
                    ContextMenuController.removeAny();
                    if (mounted) {
                      unawaited(
                        _addNoteForParagraph(
                          index,
                          selected,
                          l10n.docHighlight,
                        ),
                      );
                    }
                  },
                ),
                if (note != null)
                  ContextMenuButtonItem(
                    label: l10n.docRemoveHighlight,
                    onPressed: () {
                      ContextMenuController.removeAny();
                      if (mounted) _removeParagraphNotes(index);
                    },
                  ),
              ],
            );
          },
    );
    if (note != null) {
      child = Container(
        padding: const EdgeInsets.symmetric(horizontal: BestSpace.xs),
        decoration: BoxDecoration(
          color: Color(note.color).withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(BestRadius.sm),
        ),
        child: child,
      );
    }
    if (widget.isPlainText) {
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: _txtWidth),
          child: child,
        ),
      );
    }
    return child;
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
                  Text(l10n.epubPageTone, style: theme.textTheme.titleSmall),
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
                  if (widget.isPlainText) ...[
                    const SizedBox(height: BestSpace.md),
                    Text(l10n.docTxtAlign, style: theme.textTheme.titleSmall),
                    const SizedBox(height: BestSpace.sm),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: <ButtonSegment<String>>[
                        ButtonSegment<String>(
                          value: 'start',
                          label: Text(l10n.docTxtAlignStart),
                        ),
                        ButtonSegment<String>(
                          value: 'justify',
                          label: Text(l10n.docTxtAlignJustify),
                        ),
                      ],
                      selected: <String>{_txtAlign},
                      onSelectionChanged: (Set<String> selection) {
                        if (selection.isEmpty) return;
                        refresh(() => _setTxtAlign(selection.first));
                      },
                    ),
                    const SizedBox(height: BestSpace.md),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.docTxtReadingWidth,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        Text(
                          _txtWidth.toStringAsFixed(0),
                          style: theme.textTheme.labelLarge,
                        ),
                      ],
                    ),
                    Slider(
                      value: _txtWidth,
                      min: 420,
                      max: 900,
                      divisions: 16,
                      label: _txtWidth.toStringAsFixed(0),
                      onChanged: (double value) =>
                          refresh(() => _setTxtWidth(value)),
                    ),
                  ],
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
          child: Text(
            widget.isPlainText ? l10n.docTxtEmpty : l10n.chapters,
            style: TextStyle(color: fg),
          ),
        ),
      );
    }

    final chapter = chapters[_chapterIndex];
    final chapterTitle = chapter.title.trim().isEmpty
        ? widget.volume.title
        : chapter.title;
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
    final nextIcon = isRtlUi
        ? Icons.chevron_left_rounded
        : Icons.chevron_right_rounded;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: fg,
        title: Text(chapterTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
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
          PopupMenuButton<String>(
            key: const ValueKey('epub-more-menu'),
            tooltip: l10n.docMore,
            color: bg == const Color(0xFF000000)
                ? Theme.of(context).colorScheme.surfaceContainerHigh
                : null,
            iconColor: fg,
            onSelected: _onMenuAction,
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                key: const ValueKey('epub-menu-add-bookmark'),
                value: 'bookmark',
                child: Text(l10n.docBookmarkAtCurrent),
              ),
              PopupMenuItem<String>(
                key: const ValueKey('epub-menu-bookmarks'),
                value: 'bookmarks',
                child: Text(l10n.docBookmarks),
              ),
              PopupMenuItem<String>(
                key: const ValueKey('epub-menu-add-note'),
                value: 'note',
                child: Text(l10n.docNoteThisPage),
              ),
              PopupMenuItem<String>(
                key: const ValueKey('epub-menu-notes'),
                value: 'notes',
                child: Text(l10n.docNotes),
              ),
              const PopupMenuDivider(),
              PopupMenuItem<String>(
                key: const ValueKey('epub-menu-export'),
                value: 'export',
                child: Text(l10n.docExportTitle),
              ),
              if (widget.showTabsAction &&
                  widget.sourcePath != null &&
                  widget.sourcePath!.isNotEmpty)
                PopupMenuItem<String>(
                  key: const ValueKey('epub-menu-tabs'),
                  value: 'tabs',
                  child: Text(l10n.docTabsOpen),
                ),
              PopupMenuItem<String>(
                key: const ValueKey('epub-menu-shelf'),
                value: 'shelf',
                child: Text(l10n.docLocalShelf),
              ),
              PopupMenuItem<String>(
                key: const ValueKey('epub-menu-backup'),
                value: 'backup',
                child: Text(l10n.docBackup),
              ),
              if (widget.sourcePath != null &&
                  widget.sourcePath!.isNotEmpty &&
                  !widget.isPlainText) ...[
                const PopupMenuDivider(),
                PopupMenuItem<String>(
                  key: const ValueKey('epub-menu-repair'),
                  value: 'repair',
                  child: Text(l10n.docRepair),
                ),
              ],
            ],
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
          itemBuilder: (BuildContext _, int i) =>
              _buildParagraph(l10n, chapter.paragraphs, i, fg),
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
