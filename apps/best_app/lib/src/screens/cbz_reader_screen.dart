import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import '../documents/archive_repair.dart';
import '../documents/document_exporter.dart';
import '../documents/document_models.dart';
import '../documents/document_opener.dart';
import '../documents/document_store.dart';
import '../documents/document_tabs_screen.dart';
import '../documents/document_widgets.dart';
import '../documents/local_bookshelf_screen.dart';

/// One entry in the ZIP central directory of a local CBZ archive.
@immutable
class CbzZipEntry {
  const CbzZipEntry({
    required this.name,
    required this.method,
    required this.flags,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.localHeaderOffset,
  });

  final String name;
  final int method;
  final int flags;
  final int compressedSize;
  final int uncompressedSize;
  final int localHeaderOffset;
}

/// Minimal pure-Dart ZIP reader for local CBZ archives.
///
/// The Rust bridge only lists archive entries; page bytes are read here from
/// the central directory using stored (0) and deflate (8) entries, with
/// zip-slip-irrelevant random access and size/expansion guards. ZIP64 and
/// encrypted entries are rejected with a format error the screen shows as a
/// localized failure with retry.
class CbzArchive {
  CbzArchive._(this._file, this._pages);

  static const int _maxEntryBytes = 128 * 1024 * 1024;
  static const int _maxEntries = 20000;
  static const Set<String> _imageExtensions = <String>{
    '.jpg',
    '.jpeg',
    '.jfif',
    '.png',
    '.webp',
    '.gif',
  };

  final RandomAccessFile _file;
  final List<CbzZipEntry> _pages;
  Future<void> _tail = Future<void>.value();
  bool _closed = false;

  /// Image entries in natural page order.
  List<CbzZipEntry> get pages => _pages;

  static Future<CbzArchive> open(String path) async {
    final file = File(path).openSync(mode: FileMode.read);
    try {
      final length = file.lengthSync();
      if (length < 22) {
        throw const FormatException('zip: file too small');
      }
      final tailLength = length < 22 + 65535 ? length : 22 + 65535;
      file.setPositionSync(length - tailLength);
      final tail = file.readSync(tailLength);
      var eocd = -1;
      for (var i = tail.length - 22; i >= 0; i--) {
        if (_u32(tail, i) == 0x06054b50) {
          eocd = i;
          break;
        }
      }
      if (eocd < 0) {
        throw const FormatException('zip: end record missing');
      }
      final totalEntries = _u16(tail, eocd + 10);
      final directorySize = _u32(tail, eocd + 12);
      final directoryOffset = _u32(tail, eocd + 16);
      if (totalEntries == 0xFFFF ||
          directorySize == 0xFFFFFFFF ||
          directoryOffset == 0xFFFFFFFF) {
        throw const FormatException('zip: zip64 unsupported');
      }
      if (totalEntries > _maxEntries ||
          directoryOffset + directorySize > length) {
        throw const FormatException('zip: central directory out of range');
      }
      file.setPositionSync(directoryOffset);
      final directory = file.readSync(directorySize);
      final entries = <CbzZipEntry>[];
      var offset = 0;
      for (var i = 0; i < totalEntries; i++) {
        if (offset + 46 > directory.length ||
            _u32(directory, offset) != 0x02014b50) {
          throw const FormatException('zip: bad central directory');
        }
        final flags = _u16(directory, offset + 8);
        final method = _u16(directory, offset + 10);
        final compressed = _u32(directory, offset + 20);
        final uncompressed = _u32(directory, offset + 24);
        final nameLength = _u16(directory, offset + 28);
        final extraLength = _u16(directory, offset + 30);
        final commentLength = _u16(directory, offset + 32);
        final localOffset = _u32(directory, offset + 42);
        if (compressed == 0xFFFFFFFF ||
            uncompressed == 0xFFFFFFFF ||
            localOffset == 0xFFFFFFFF) {
          throw const FormatException('zip: zip64 unsupported');
        }
        final nameEnd = offset + 46 + nameLength;
        if (nameLength <= 0 || nameEnd > directory.length) {
          throw const FormatException('zip: bad entry name');
        }
        final name = _decodeName(
          Uint8List.sublistView(directory, offset + 46, nameEnd),
          flags,
        );
        entries.add(
          CbzZipEntry(
            name: name,
            method: method,
            flags: flags,
            compressedSize: compressed,
            uncompressedSize: uncompressed,
            localHeaderOffset: localOffset,
          ),
        );
        offset = nameEnd + extraLength + commentLength;
      }
      final pages =
          entries.where((CbzZipEntry entry) => isPageEntry(entry.name)).toList()
            ..sort(
              (CbzZipEntry a, CbzZipEntry b) =>
                  _naturalCompare(a.name, b.name),
            );
      return CbzArchive._(file, pages);
    } catch (_) {
      file.closeSync();
      rethrow;
    }
  }

  /// Reads and inflates the bytes of [entry], one file operation at a time so
  /// parallel page preloads never race on the shared random-access handle.
  Future<Uint8List> readEntry(CbzZipEntry entry) {
    final completer = Completer<Uint8List>();
    _tail = _tail.then((_) {
      try {
        completer.complete(_readEntry(entry));
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _file.closeSync();
  }

  Uint8List _readEntry(CbzZipEntry entry) {
    if (_closed) {
      throw const FileSystemException('archive closed');
    }
    if ((entry.flags & 0x1) != 0) {
      throw const FormatException('zip: encrypted entry');
    }
    if (entry.uncompressedSize > _maxEntryBytes) {
      throw const FormatException('zip: entry too large');
    }
    _file.setPositionSync(entry.localHeaderOffset);
    final header = _file.readSync(30);
    if (header.length < 30 || _u32(header, 0) != 0x04034b50) {
      throw const FormatException('zip: bad local header');
    }
    final nameLength = _u16(header, 26);
    final extraLength = _u16(header, 28);
    final dataStart = entry.localHeaderOffset + 30 + nameLength + extraLength;
    _file.setPositionSync(dataStart);
    final compressed = _file.readSync(entry.compressedSize);
    if (compressed.length != entry.compressedSize) {
      throw const FormatException('zip: truncated entry');
    }
    final Uint8List bytes = switch (entry.method) {
      0 => compressed,
      8 => Uint8List.fromList(ZLibDecoder(raw: true).convert(compressed)),
      _ => throw FormatException('zip: unsupported compression ${entry.method}'),
    };
    if (bytes.length > _maxEntryBytes) {
      throw const FormatException('zip: entry too large');
    }
    return bytes;
  }

  /// True for decodable image entries, skipping directories and OS junk.
  static bool isPageEntry(String rawName) {
    final name = rawName.replaceAll('\\', '/');
    if (name.isEmpty || name.endsWith('/')) return false;
    if (name.startsWith('__MACOSX/') || name.contains('/__MACOSX/')) {
      return false;
    }
    final base = name.split('/').last;
    if (base.isEmpty || base.startsWith('._')) return false;
    final lower = base.toLowerCase();
    return _imageExtensions.any((String ext) => lower.endsWith(ext));
  }

  static String _decodeName(Uint8List raw, int flags) {
    if ((flags & 0x800) != 0) {
      return utf8.decode(raw, allowMalformed: true);
    }
    try {
      return utf8.decode(raw);
    } on FormatException {
      return latin1.decode(raw);
    }
  }

  static bool _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;

  /// Natural ordering (`page 2` before `page 10`) matching Rust's inspector.
  static int _naturalCompare(String a, String b) {
    var i = 0;
    var j = 0;
    while (i < a.length && j < b.length) {
      final ca = a.codeUnitAt(i);
      final cb = b.codeUnitAt(j);
      if (_isDigit(ca) && _isDigit(cb)) {
        final startA = i;
        final startB = j;
        while (i < a.length && _isDigit(a.codeUnitAt(i))) {
          i++;
        }
        while (j < b.length && _isDigit(b.codeUnitAt(j))) {
          j++;
        }
        final numA = a
            .substring(startA, i)
            .replaceFirst(RegExp(r'^0+(?=\d)'), '');
        final numB = b
            .substring(startB, j)
            .replaceFirst(RegExp(r'^0+(?=\d)'), '');
        if (numA.length != numB.length) {
          return numA.length.compareTo(numB.length);
        }
        final digitCmp = numA.compareTo(numB);
        if (digitCmp != 0) return digitCmp;
        continue;
      }
      final lowerA = String.fromCharCode(ca).toLowerCase();
      final lowerB = String.fromCharCode(cb).toLowerCase();
      final cmp = lowerA.compareTo(lowerB);
      if (cmp != 0) return cmp;
      i++;
      j++;
    }
    return (a.length - i).compareTo(b.length - j);
  }

  static int _u16(Uint8List data, int offset) =>
      data[offset] | (data[offset + 1] << 8);

  static int _u32(Uint8List data, int offset) =>
      data[offset] |
      (data[offset + 1] << 8) |
      (data[offset + 2] << 16) |
      (data[offset + 3] << 24);
}

/// Paged, zoomable reader for a local CBZ/ZIP archive.
class CbzReaderScreen extends StatefulWidget {
  const CbzReaderScreen({
    super.key,
    required this.filePath,
    required this.title,
    this.onPickAnother,
    this.showTabsAction = false,
  });

  final String filePath;
  final String title;
  final bool showTabsAction;

  /// Lets the error state send the reader back to the local file picker.
  final VoidCallback? onPickAnother;

  @override
  State<CbzReaderScreen> createState() => _CbzReaderScreenState();
}

class _CbzReaderScreenState extends State<CbzReaderScreen> {
  static const int _maxCachedPages = 5;

  final PageController _pageController = PageController();
  final PageController _continuousController = PageController();
  final Map<int, Future<Uint8List>> _loads = <int, Future<Uint8List>>{};
  final Map<int, Uint8List> _bytes = <int, Uint8List>{};
  final Map<int, int> _attempts = <int, int>{};
  CbzArchive? _archive;
  List<CbzZipEntry> _pages = const <CbzZipEntry>[];
  bool _loading = true;
  Object? _openError;
  int _index = 0;

  DocumentRepository? _repo;
  String? _docId;
  List<DocumentBookmark> _bookmarks = const <DocumentBookmark>[];
  List<DocumentNote> _notes = const <DocumentNote>[];
  CbzLayoutMode _layout = CbzLayoutMode.single;

  @override
  void initState() {
    super.initState();
    unawaited(_openArchive());
  }

  @override
  void dispose() {
    _pageController.dispose();
    _continuousController.dispose();
    final archive = _archive;
    _archive = null;
    if (archive != null) {
      unawaited(archive.close());
    }
    super.dispose();
  }

  String _displayTitle(AppLocalizations l10n) {
    final title = widget.title.trim();
    return title.isEmpty ? l10n.archiveVerifiedTitle : title;
  }

  String _pageLabel(AppLocalizations l10n, int index) {
    final safe = _pages.isEmpty ? 0 : index.clamp(0, _pages.length - 1).toInt();
    if (_pages.isEmpty) return l10n.docPageNumberHint;
    return l10n.pageOf(safe + 1, _pages.length);
  }

  double get _fraction => _pages.isEmpty
      ? 0
      : ((_index + 1) / _pages.length).clamp(0.0, 1.0).toDouble();

  void _saveState() {
    final repo = _repo;
    final id = _docId;
    if (repo == null || id == null) return;
    unawaited(
      repo.saveState(
        id,
        DocumentState(
          position: _index,
          fraction: _fraction,
          bookmarks: _bookmarks,
          notes: _notes,
          layout: _layout.name,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      ),
    );
  }

  Future<void> _loadDocumentState() async {
    final path = widget.filePath;
    final id = documentIdForPath(path);
    _docId = id;
    DocumentRepository repo;
    try {
      repo = await DocumentRepository.load();
    } catch (_) {
      repo = DocumentRepository.fromPrefs(null);
    }
    if (!mounted) return;
    final state = repo.stateFor(id);
    final restoredLayout = cbzLayoutFromName(state.layout);
    final restored = _pages.isNotEmpty && state.hasSavedState
        ? state.position.clamp(0, _pages.length - 1).toInt()
        : _index;
    setState(() {
      _repo = repo;
      _bookmarks = state.bookmarks;
      _notes = state.notes;
      _layout = restoredLayout;
    });
    unawaited(() async {
      try {
        await repo.touchDocument(
          path: path,
          kind: LocalDocKind.cbz,
          title: widget.title,
          totalUnits: _pages.length,
        );
      } catch (_) {
        // Keeping the in-memory shelf working is enough here.
      }
    }());
    if (restored != _index) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _jumpToPage(restored);
      });
    }
  }

  Future<void> _openArchive() async {
    if (mounted && !_loading) {
      setState(() {
        _loading = true;
        _openError = null;
      });
    }
    CbzArchive? handle;
    try {
      handle = await CbzArchive.open(widget.filePath);
      final archive = handle;
      if (archive.pages.isEmpty) {
        throw const FormatException('zip: no page images');
      }
      if (!mounted) {
        await archive.close();
        return;
      }
      final previous = _archive;
      _loads.clear();
      _bytes.clear();
      _attempts.clear();
      setState(() {
        _archive = archive;
        _pages = archive.pages;
        _index = _index.clamp(0, archive.pages.length - 1).toInt();
        _loading = false;
      });
      handle = null;
      if (previous != null) unawaited(previous.close());
      _prime(_index);
      unawaited(_loadDocumentState());
    } catch (error) {
      final CbzArchive? failed = handle;
      if (failed != null) unawaited(failed.close());
      if (!mounted) return;
      setState(() {
        _archive = null;
        _pages = const <CbzZipEntry>[];
        _loading = false;
        _openError = error;
      });
    }
  }

  Future<Uint8List> _loadPage(int index) {
    final existing = _loads[index];
    if (existing != null) return existing;
    final archive = _archive;
    if (archive == null) {
      return Future<Uint8List>.error(
        StateError('archive is not open'),
      );
    }
    final future = archive.readEntry(_pages[index]).then((Uint8List bytes) {
      if (mounted) {
        _bytes[index] = bytes;
        _trimCache(index);
      }
      return bytes;
    });
    _loads[index] = future;
    unawaited(future.then<void>((_) {}, onError: (Object _) {}));
    return future;
  }

  void _trimCache(int keep) {
    if (_bytes.length <= _maxCachedPages) return;
    final candidates = _bytes.keys
        .where((int page) => (page - keep).abs() > 1)
        .toList(growable: false);
    for (final page in candidates) {
      if (_bytes.length <= _maxCachedPages) break;
      _bytes.remove(page);
      _loads.remove(page);
    }
  }

  void _prime(int index) {
    for (final page in <int>[index, index + 1, index - 1]) {
      if (page >= 0 && page < _pages.length) {
        unawaited(_loadPage(page).then<void>((_) {}, onError: (Object _) {}));
      }
    }
  }

  void _retryPage(int index) {
    _loads.remove(index);
    _bytes.remove(index);
    _attempts[index] = (_attempts[index] ?? 0) + 1;
    setState(() {});
    _prime(index);
  }

  void _jumpToPage(int index) {
    if (_pages.isEmpty) return;
    final target = index.clamp(0, _pages.length - 1).toInt();
    final changed = target != _index;
    if (changed) {
      setState(() => _index = target);
      _prime(target);
    }
    final duration = const Duration(milliseconds: 180);
    switch (_layout) {
      case CbzLayoutMode.continuous:
        if (_continuousController.hasClients) {
          unawaited(
            _continuousController.animateToPage(
              target,
              duration: duration,
              curve: Curves.easeOut,
            ),
          );
        }
      case CbzLayoutMode.twoPage:
        if (_pageController.hasClients) {
          unawaited(
            _pageController.animateToPage(
              target ~/ 2,
              duration: duration,
              curve: Curves.easeOut,
            ),
          );
        }
      case CbzLayoutMode.single:
      case CbzLayoutMode.widthFit:
        if (_pageController.hasClients) {
          unawaited(
            _pageController.animateToPage(
              target,
              duration: duration,
              curve: Curves.easeOut,
            ),
          );
        }
    }
    if (changed) _saveState();
  }

  void _onPageChanged(int index) {
    final safe = _pages.isEmpty ? 0 : index.clamp(0, _pages.length - 1).toInt();
    setState(() => _index = safe);
    _prime(safe);
    _saveState();
  }

  void _selectAnother() {
    final pick = widget.onPickAnother;
    Navigator.of(context).pop();
    pick?.call();
  }

  void _snack(AppLocalizations l10n, String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 112),
        ),
      );
  }

  String _layoutLabel(AppLocalizations l10n, CbzLayoutMode mode) {
    switch (mode) {
      case CbzLayoutMode.single:
        return l10n.docLayoutSingle;
      case CbzLayoutMode.twoPage:
        return l10n.docLayoutTwoPage;
      case CbzLayoutMode.continuous:
        return l10n.docLayoutContinuous;
      case CbzLayoutMode.widthFit:
        return l10n.docLayoutWidthFit;
    }
  }

  IconData _layoutIcon(CbzLayoutMode mode) {
    switch (mode) {
      case CbzLayoutMode.single:
        return Icons.crop_portrait_rounded;
      case CbzLayoutMode.twoPage:
        return Icons.menu_book_outlined;
      case CbzLayoutMode.continuous:
        return Icons.view_agenda_outlined;
      case CbzLayoutMode.widthFit:
        return Icons.fit_screen_rounded;
    }
  }

  Future<void> _promptBookmark(AppLocalizations l10n) async {
    if (_pages.isEmpty) return;
    final draft = await showBookmarkEditorDialog(
      context,
      initialColor: kBookmarkColorOrange,
    );
    if (draft == null || !mounted) return;
    final label = _pageLabel(l10n, _index);
    final name = draft.name.trim();
    final bookmark = DocumentBookmark(
      id: newDocumentEntryId(),
      name: name.isEmpty ? l10n.docBookmarkDefaultName : name,
      color: draft.color,
      position: _index,
      fraction: _fraction,
      chapterTitle: label,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    setState(() => _bookmarks = <DocumentBookmark>[..._bookmarks, bookmark]);
    _saveState();
    _snack(l10n, l10n.docBookmarkSaved);
  }

  String _bookmarkSubtitle(AppLocalizations l10n, DocumentBookmark bookmark) {
    if (bookmark.chapterTitle.trim().isNotEmpty) return bookmark.chapterTitle;
    return _pageLabel(l10n, bookmark.position);
  }

  Future<void> _openBookmarks(AppLocalizations l10n) async {
    await showBookmarkPanel(
      context,
      bookmarks: _bookmarks,
      subtitleOf: (DocumentBookmark bookmark) =>
          _bookmarkSubtitle(l10n, bookmark),
      onJump: (DocumentBookmark bookmark) {
        if (bookmark.position >= 0 && bookmark.position < _pages.length) {
          _jumpToPage(bookmark.position);
        }
      },
      onDelete: (DocumentBookmark bookmark) async {
        if (!mounted) return _bookmarks;
        setState(
          () => _bookmarks = _bookmarks
              .where((DocumentBookmark item) => item.id != bookmark.id)
              .toList(),
        );
        _saveState();
        _snack(l10n, l10n.docBookmarkDeleted);
        return _bookmarks;
      },
      onAdd: () async {
        final draft = await showBookmarkEditorDialog(
          context,
          initialColor: kBookmarkColorOrange,
        );
        if (draft != null && mounted) {
          final label = _pageLabel(l10n, _index);
          final name = draft.name.trim();
          final bookmark = DocumentBookmark(
            id: newDocumentEntryId(),
            name: name.isEmpty ? l10n.docBookmarkDefaultName : name,
            color: draft.color,
            position: _index,
            fraction: _fraction,
            chapterTitle: label,
            createdAt: DateTime.now().millisecondsSinceEpoch,
          );
          setState(
            () => _bookmarks = <DocumentBookmark>[..._bookmarks, bookmark],
          );
          _saveState();
        }
        return _bookmarks;
      },
      onEdit: (DocumentBookmark bookmark) async {
        final draft = await showBookmarkEditorDialog(
          context,
          initialName: bookmark.name,
          initialColor: bookmark.color,
        );
        if (draft != null && mounted) {
          final name = draft.name.trim();
          setState(
            () => _bookmarks = _bookmarks
                .map(
                  (DocumentBookmark item) => item.id == bookmark.id
                      ? DocumentBookmark(
                          id: item.id,
                          name: name.isEmpty ? item.name : name,
                          color: draft.color,
                          position: item.position,
                          fraction: item.fraction,
                          chapterTitle: item.chapterTitle,
                          createdAt: item.createdAt,
                        )
                      : item,
                )
                .toList(),
          );
          _saveState();
        }
        return _bookmarks;
      },
    );
  }

  Future<void> _showAddNoteDialog(AppLocalizations l10n) async {
    if (_pages.isEmpty) return;
    final label = _pageLabel(l10n, _index);
    final draft = await showNoteEditorDialog(
      context,
      title: l10n.docNotePageTitle,
      initialQuote: l10n.docNoteThisPage,
      initialColor: kBookmarkColorAmber,
      allowEmptyText: false,
    );
    if (draft == null || !mounted) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final note = DocumentNote(
      id: newDocumentEntryId(),
      text: draft.text,
      color: draft.color,
      position: _index,
      quote: label,
      paragraphIndex: -1,
      fraction: _fraction,
      chapterTitle: label,
      createdAt: now,
      updatedAt: now,
    );
    setState(() => _notes = <DocumentNote>[..._notes, note]);
    _saveState();
    _snack(l10n, l10n.docNoteSaved);
  }

  String _noteSubtitle(AppLocalizations l10n, DocumentNote note) {
    if (note.chapterTitle.trim().isNotEmpty) {
      return '${note.chapterTitle} · ${l10n.docNoteText}';
    }
    return _pageLabel(l10n, note.position);
  }

  Future<void> _openNotesPanel(AppLocalizations l10n) async {
    await showNotesPanel(
      context,
      notes: _notes,
      subtitleOf: (DocumentNote note) => _noteSubtitle(l10n, note),
      onJump: (DocumentNote note) {
        if (note.position >= 0 && note.position < _pages.length) {
          _jumpToPage(note.position);
        }
      },
      onDelete: (DocumentNote note) async {
        if (!mounted) return _notes;
        setState(
          () => _notes = _notes
              .where((DocumentNote item) => item.id != note.id)
              .toList(),
        );
        _saveState();
        _snack(l10n, l10n.docNoteDeleted);
        return _notes;
      },
      onAdd: () async {
        await _showAddNoteDialog(l10n);
        return _notes;
      },
      onEdit: (DocumentNote note) async {
        final draft = await showNoteEditorDialog(
          context,
          title: l10n.docNoteEdit,
          initialQuote: note.quote,
          initialText: note.text,
          initialColor: note.color,
          allowEmptyText: false,
        );
        if (draft != null && mounted) {
          final now = DateTime.now().millisecondsSinceEpoch;
          setState(
            () => _notes = _notes
                .map(
                  (DocumentNote item) => item.id == note.id
                      ? item.copyWith(
                          text: draft.text,
                          color: draft.color,
                          updatedAt: now,
                        )
                      : item,
                )
                .toList(),
          );
          _saveState();
        }
        return _notes;
      },
    );
  }

  Future<void> _showLayoutSheet(AppLocalizations l10n) async {
    final selected = await showModalBottomSheet<CbzLayoutMode>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: BestSpace.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    l10n.docLayout,
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                ),
              ),
              for (final mode in CbzLayoutMode.values)
                ListTile(
                  key: ValueKey<String>('cbz-layout-${mode.name}'),
                  leading: Icon(_layoutIcon(mode)),
                  title: Text(_layoutLabel(l10n, mode)),
                  trailing: _layout == mode
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () => Navigator.of(ctx).pop(mode),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || selected == _layout || !mounted) return;
    setState(() => _layout = selected);
    _saveState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _jumpToPage(_index);
    });
  }

  Future<void> _openExport(AppLocalizations l10n) async {
    if (_pages.isEmpty) return;
    final request = await showDocumentExportSheet(
      context,
      supportsScope: false,
      hasNotes: _notes.isNotEmpty,
    );
    if (request == null || !mounted) return;
    final notes = List<DocumentNote>.of(_notes);
    final action = request.action;
    final notesOnly = action == DocExportAction.notesMarkdown ||
        action == DocExportAction.notesHtml ||
        action == DocExportAction.notesJson;
    if (notesOnly && notes.isEmpty) {
      _snack(l10n, l10n.docExportNotesEmpty);
      return;
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    await runDocumentExport(
      context,
      title: l10n.docExportTitle,
      task: () async {
        String noteLabel(DocumentNote note) => _pageLabel(l10n, note.position);
        switch (action) {
          case DocExportAction.notesMarkdown:
            final content = buildNotesMarkdown(
              bookTitle: _displayTitle(l10n),
              notes: notes,
              positionLabel: noteLabel,
            );
            final file = await writeExportedTextFile(
              title: _displayTitle(l10n),
              extension: 'md',
              content: content,
              kind: 'notes',
            );
            return ExportResult(path: file.path, pages: notes.length);
          case DocExportAction.notesHtml:
            final content = buildNotesHtml(
              bookTitle: _displayTitle(l10n),
              notes: notes,
              rtl: rtl,
              positionLabel: noteLabel,
            );
            final file = await writeExportedTextFile(
              title: _displayTitle(l10n),
              extension: 'html',
              content: content,
              kind: 'notes',
            );
            return ExportResult(path: file.path, pages: notes.length);
          case DocExportAction.notesJson:
            final content = buildNotesJson(
              bookTitle: _displayTitle(l10n),
              notes: notes,
              positionLabel: noteLabel,
            );
            final file = await writeExportedTextFile(
              title: _displayTitle(l10n),
              extension: 'json',
              content: content,
              kind: 'notes',
            );
            return ExportResult(path: file.path, pages: notes.length);
          case DocExportAction.pdf:
            return exportCbzArchive(
              archivePath: widget.filePath,
              title: _displayTitle(l10n),
              asPdf: true,
            );
          case DocExportAction.images:
            return exportCbzArchive(
              archivePath: widget.filePath,
              title: _displayTitle(l10n),
              asPdf: false,
            );
        }
        throw StateError('unhandled export action');
      },
    );
  }

  Future<void> _openTabs() async {
    var repo = _repo;
    if (repo == null) {
      await _loadDocumentState();
      repo = _repo;
    }
    if (repo == null || !mounted) return;
    final path = widget.filePath;
    LocalDocument? existing = repo.documentByPath(path);
    if (existing == null) {
      try {
        existing = await repo.touchDocument(
          path: path,
          kind: LocalDocKind.cbz,
          title: widget.title,
          totalUnits: _pages.length,
        );
      } catch (_) {
        return;
      }
    }
    final current = existing;
    if (!mounted) return;
    final docs = <LocalDocument>[
      current,
      ...repo.documents.where((LocalDocument doc) => doc.id != current.id),
    ];
    await openDocumentsInTabs(context, documents: docs, initialIndex: 0);
  }

  Future<void> _openBookshelf() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => const LocalBookshelfScreen(),
      ),
    );
  }

  Future<void> _repairArchive(AppLocalizations l10n) async {
    final report = repairArchiveSync(
      path: widget.filePath,
      kind: LocalDocKind.cbz,
    );
    if (!mounted) return;
    final output = report.outputPath;
    await showRepairReportDialog(
      context,
      report: report,
      onOpenRepaired: output == null
          ? null
          : () {
              unawaited(openLocalPath(context, output));
            },
    );
  }

  Future<void> _openLibraryBackup(AppLocalizations l10n) async {
    var repo = _repo;
    if (repo == null) {
      await _loadDocumentState();
      repo = _repo;
    }
    if (repo == null || !mounted) return;
    final choice = await showLibraryBackupMenu(context);
    if (choice == null || !mounted) return;
    if (choice == 'export') {
      await exportLibraryBackup(context, repo);
      return;
    }
    await showLibraryBackupImportDialog(
      context,
      repo: repo,
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
  }

  Future<void> _onMenuAction(String action, AppLocalizations l10n) async {
    switch (action) {
      case 'bookmark':
        await _promptBookmark(l10n);
        return;
      case 'bookmarks':
        await _openBookmarks(l10n);
        return;
      case 'note':
        await _showAddNoteDialog(l10n);
        return;
      case 'notes':
        await _openNotesPanel(l10n);
        return;
      case 'layout':
        await _showLayoutSheet(l10n);
        return;
      case 'export':
        await _openExport(l10n);
        return;
      case 'tabs':
        await _openTabs();
        return;
      case 'shelf':
        await _openBookshelf();
        return;
      case 'repair':
        await _repairArchive(l10n);
        return;
      case 'backup':
        await _openLibraryBackup(l10n);
        return;
    }
  }

  List<PopupMenuEntry<String>> _menuItems(AppLocalizations l10n) {
    final hasPages = _pages.isNotEmpty;
    return <PopupMenuEntry<String>>[
      if (hasPages) ...<PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          key: const ValueKey<String>('cbz-menu-add-bookmark'),
          value: 'bookmark',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.bookmark_add_outlined),
            title: Text(l10n.docBookmarkAtCurrent),
          ),
        ),
        PopupMenuItem<String>(
          key: const ValueKey<String>('cbz-menu-bookmarks'),
          value: 'bookmarks',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.bookmarks_outlined),
            title: Text(l10n.docBookmarks),
          ),
        ),
        PopupMenuItem<String>(
          key: const ValueKey<String>('cbz-menu-add-note'),
          value: 'note',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.sticky_note_2_outlined),
            title: Text(l10n.docNoteAdd),
          ),
        ),
        PopupMenuItem<String>(
          key: const ValueKey<String>('cbz-menu-notes'),
          value: 'notes',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.notes_rounded),
            title: Text(l10n.docNotes),
          ),
        ),
        PopupMenuItem<String>(
          key: const ValueKey<String>('cbz-menu-layout'),
          value: 'layout',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.view_quilt_outlined),
            title: Text(l10n.docLayout),
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(
          key: const ValueKey<String>('cbz-menu-export'),
          value: 'export',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.ios_share_rounded),
            title: Text(l10n.docExportTitle),
          ),
        ),
      ],
      PopupMenuItem<String>(
        key: const ValueKey<String>('cbz-menu-tabs'),
        value: 'tabs',
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.tab_rounded),
          title: Text(l10n.docTabsOpen),
        ),
      ),
      PopupMenuItem<String>(
        key: const ValueKey<String>('cbz-menu-shelf'),
        value: 'shelf',
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.library_books_outlined),
          title: Text(l10n.docLocalShelf),
        ),
      ),
      PopupMenuItem<String>(
        key: const ValueKey<String>('cbz-menu-repair'),
        value: 'repair',
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.build_outlined),
          title: Text(l10n.docRepair),
        ),
      ),
      PopupMenuItem<String>(
        key: const ValueKey<String>('cbz-menu-backup'),
        value: 'backup',
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.backup_outlined),
          title: Text(l10n.docBackup),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final title = _displayTitle(l10n);
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          PopupMenuButton<String>(
            key: const ValueKey<String>('cbz-more-menu'),
            tooltip: l10n.docMore,
            onSelected: (String value) =>
                unawaited(_onMenuAction(value, l10n)),
            itemBuilder: (BuildContext _) => _menuItems(l10n),
          ),
        ],
      ),
      body: _buildBody(l10n),
      bottomNavigationBar: _pages.isEmpty || _loading || _openError != null
          ? null
          : _buildBottomBar(l10n),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_openError != null || _archive == null) {
      return _buildOpenError(l10n);
    }
    switch (_layout) {
      case CbzLayoutMode.single:
        return PageView.builder(
          controller: _pageController,
          itemCount: _pages.length,
          onPageChanged: _onPageChanged,
          itemBuilder: (BuildContext _, int index) => _buildPage(l10n, index),
        );
      case CbzLayoutMode.widthFit:
        return PageView.builder(
          controller: _pageController,
          itemCount: _pages.length,
          onPageChanged: _onPageChanged,
          itemBuilder: (BuildContext _, int index) =>
              _buildPage(l10n, index, widthFit: true),
        );
      case CbzLayoutMode.twoPage:
        final spreadCount = (_pages.length + 1) ~/ 2;
        return PageView.builder(
          controller: _pageController,
          itemCount: spreadCount,
          onPageChanged: (int spread) => _onPageChanged(spread * 2),
          itemBuilder: (BuildContext _, int spread) =>
              _buildSpread(l10n, spread),
        );
      case CbzLayoutMode.continuous:
        return PageView.builder(
          controller: _continuousController,
          scrollDirection: Axis.vertical,
          pageSnapping: false,
          physics: const ClampingScrollPhysics(),
          itemCount: _pages.length,
          onPageChanged: _onPageChanged,
          itemBuilder: (BuildContext _, int index) => Padding(
            padding: const EdgeInsets.only(bottom: BestSpace.sm),
            child: _buildPage(l10n, index),
          ),
        );
    }
  }

  Widget _buildOpenError(AppLocalizations l10n) {
    final canPickAnother = widget.onPickAnother != null;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(BestSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined, size: 48),
            const SizedBox(height: BestSpace.md),
            Text(
              l10n.epubOpenFailed,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: BestSpace.sm),
            Text(
              l10n.sourceErrorBody,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: BestSpace.lg),
            Wrap(
              spacing: BestSpace.md,
              runSpacing: BestSpace.sm,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  key: const ValueKey('cbz-retry-open'),
                  onPressed: () => unawaited(_openArchive()),
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(l10n.retry),
                ),
                if (canPickAnother)
                  OutlinedButton.icon(
                    key: const ValueKey('cbz-select-another'),
                    onPressed: _selectAnother,
                    icon: const Icon(Icons.folder_zip_outlined),
                    label: Text(l10n.libraryOpenLocal),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpread(AppLocalizations l10n, int spread) {
    final first = spread * 2;
    final second = first + 1;
    return Row(
      children: <Widget>[
        Expanded(child: _buildPage(l10n, first)),
        if (second < _pages.length) Expanded(child: _buildPage(l10n, second)),
      ],
    );
  }

  Widget _buildPage(AppLocalizations l10n, int index, {bool widthFit = false}) {
    final cached = _bytes[index];
    if (cached != null) return _paintPage(l10n, index, cached, widthFit: widthFit);
    final future = _loadPage(index);
    return FutureBuilder<Uint8List>(
      key: ValueKey<String>('cbz-page-$index-${_attempts[index] ?? 0}'),
      future: future,
      builder: (BuildContext _, AsyncSnapshot<Uint8List> snapshot) {
        if (snapshot.hasError) {
          return _buildPageError(l10n, index);
        }
        final data = snapshot.data;
        if (snapshot.connectionState != ConnectionState.done || data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return _paintPage(l10n, index, data, widthFit: widthFit);
      },
    );
  }

  Widget _paintPage(
    AppLocalizations l10n,
    int index,
    Uint8List bytes, {
    bool widthFit = false,
  }) {
    final image = Image.memory(
      bytes,
      key: ValueKey<String>('cbz-image-$index-${_attempts[index] ?? 0}'),
      fit: widthFit ? BoxFit.fitWidth : BoxFit.contain,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (BuildContext _, Object _, StackTrace? _) =>
          _buildPageError(l10n, index),
    );
    return InteractiveViewer(
      minScale: 1,
      maxScale: 5,
      child: widthFit
          ? SingleChildScrollView(
              child: SizedBox(width: double.infinity, child: image),
            )
          : Center(child: image),
    );
  }

  Widget _buildPageError(AppLocalizations l10n, int index) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(BestSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined, size: 48),
            const SizedBox(height: BestSpace.md),
            Text(
              l10n.pageImageError,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: BestSpace.sm),
            Text(
              l10n.pageImageErrorBody,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: BestSpace.lg),
            FilledButton.icon(
              key: ValueKey<String>('cbz-page-retry-$index'),
              onPressed: () => _retryPage(index),
              icon: const Icon(Icons.refresh_rounded),
              label: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar(AppLocalizations l10n) {
    final total = _pages.length;
    final isRtlUi = Directionality.of(context) == TextDirection.rtl;
    final previousIcon =
        isRtlUi ? Icons.chevron_right_rounded : Icons.chevron_left_rounded;
    final nextIcon =
        isRtlUi ? Icons.chevron_left_rounded : Icons.chevron_right_rounded;
    final step = _layout == CbzLayoutMode.twoPage ? 2 : 1;
    final canPrevious = _index - step >= 0;
    final canNext = _layout == CbzLayoutMode.twoPage
        ? _index + step < total
        : _index < total - 1;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(
            value: total == 0
                ? 0.0
                : ((_index + 1) / total).clamp(0.0, 1.0).toDouble(),
            minHeight: 2,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: BestSpace.sm,
              vertical: BestSpace.xs,
            ),
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('cbz-prev-page'),
                  tooltip: l10n.readerPreviousChapter,
                  onPressed: canPrevious
                      ? () => _jumpToPage(_index - step)
                      : null,
                  icon: Icon(previousIcon),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      l10n.pageOf(_index + 1, total),
                      key: const ValueKey('cbz-page-counter'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('cbz-next-page'),
                  tooltip: l10n.readerNextChapter,
                  onPressed: canNext ? () => _jumpToPage(_index + step) : null,
                  icon: Icon(nextIcon),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
