import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';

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
    final file = await File(path).open(mode: FileMode.read);
    try {
      final length = await file.length();
      if (length < 22) {
        throw const FormatException('zip: file too small');
      }
      final tailLength = length < 22 + 65535 ? length : 22 + 65535;
      await file.setPosition(length - tailLength);
      final tail = await file.read(tailLength);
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
      await file.setPosition(directoryOffset);
      final directory = await file.read(directorySize);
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
      await file.close();
      rethrow;
    }
  }

  /// Reads and inflates the bytes of [entry], one file operation at a time so
  /// parallel page preloads never race on the shared random-access handle.
  Future<Uint8List> readEntry(CbzZipEntry entry) {
    final completer = Completer<Uint8List>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await _readEntry(entry));
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _file.close();
  }

  Future<Uint8List> _readEntry(CbzZipEntry entry) async {
    if (_closed) {
      throw const FileSystemException('archive closed');
    }
    if ((entry.flags & 0x1) != 0) {
      throw const FormatException('zip: encrypted entry');
    }
    if (entry.uncompressedSize > _maxEntryBytes) {
      throw const FormatException('zip: entry too large');
    }
    await _file.setPosition(entry.localHeaderOffset);
    final header = await _file.read(30);
    if (header.length < 30 || _u32(header, 0) != 0x04034b50) {
      throw const FormatException('zip: bad local header');
    }
    final nameLength = _u16(header, 26);
    final extraLength = _u16(header, 28);
    final dataStart = entry.localHeaderOffset + 30 + nameLength + extraLength;
    await _file.setPosition(dataStart);
    final compressed = await _file.read(entry.compressedSize);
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
  });

  final String filePath;
  final String title;

  /// Lets the error state send the reader back to the local file picker.
  final VoidCallback? onPickAnother;

  @override
  State<CbzReaderScreen> createState() => _CbzReaderScreenState();
}

class _CbzReaderScreenState extends State<CbzReaderScreen> {
  static const int _maxCachedPages = 5;

  final PageController _pageController = PageController();
  final Map<int, Future<Uint8List>> _loads = <int, Future<Uint8List>>{};
  final Map<int, Uint8List> _bytes = <int, Uint8List>{};
  final Map<int, int> _attempts = <int, int>{};
  CbzArchive? _archive;
  List<CbzZipEntry> _pages = const <CbzZipEntry>[];
  bool _loading = true;
  Object? _openError;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_openArchive());
  }

  @override
  void dispose() {
    _pageController.dispose();
    final archive = _archive;
    _archive = null;
    if (archive != null) {
      unawaited(archive.close());
    }
    super.dispose();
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
      final CbzArchive? archive = handle;
      if (archive == null) return;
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
    if (index < 0 || index >= _pages.length) return;
    if (_pageController.hasClients) {
      unawaited(
        _pageController.animateToPage(
          index,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        ),
      );
      return;
    }
    setState(() => _index = index);
    _prime(index);
  }

  void _selectAnother() {
    final pick = widget.onPickAnother;
    Navigator.of(context).pop();
    pick?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final title = widget.title.trim().isEmpty
        ? l10n.archiveVerifiedTitle
        : widget.title.trim();
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: _buildBody(l10n),
      bottomNavigationBar: _pages.isEmpty ? null : _buildBottomBar(l10n),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_openError != null || _archive == null) {
      return _buildOpenError(l10n);
    }
    return PageView.builder(
      controller: _pageController,
      itemCount: _pages.length,
      onPageChanged: (int index) {
        setState(() => _index = index);
        _prime(index);
      },
      itemBuilder: (BuildContext _, int index) => _buildPage(l10n, index),
    );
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

  Widget _buildPage(AppLocalizations l10n, int index) {
    final cached = _bytes[index];
    if (cached != null) return _paintPage(l10n, index, cached);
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
        return _paintPage(l10n, index, data);
      },
    );
  }

  Widget _paintPage(AppLocalizations l10n, int index, Uint8List bytes) {
    return InteractiveViewer(
      minScale: 1,
      maxScale: 5,
      child: Center(
        child: Image.memory(
          bytes,
          key: ValueKey<String>('cbz-image-$index-${_attempts[index] ?? 0}'),
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (BuildContext _, Object _, StackTrace? _) =>
              _buildPageError(l10n, index),
        ),
      ),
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
                  onPressed: _index > 0 ? () => _jumpToPage(_index - 1) : null,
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
                  onPressed: _index < total - 1
                      ? () => _jumpToPage(_index + 1)
                      : null,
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
