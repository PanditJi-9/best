import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter/foundation.dart';

typedef _FreeStrNative = ffi.Void Function(ffi.Pointer<ffi.Char>);
typedef _FreeStrDart = void Function(ffi.Pointer<ffi.Char>);
typedef _NoArgStrNative = ffi.Pointer<ffi.Char> Function();
typedef _NoArgStrDart = ffi.Pointer<ffi.Char> Function();
typedef _OneArgStrNative = ffi.Pointer<ffi.Char> Function(
  ffi.Pointer<ffi.Char>,
);
typedef _OneArgStrDart = ffi.Pointer<ffi.Char> Function(ffi.Pointer<ffi.Char>);

/// Decoded chapter gap report from Rust `best_ffi::diagnostics::analyze_chapter_gaps`.
@immutable
class RustGapReport {
  const RustGapReport({
    required this.missingRanges,
    required this.missingCount,
    required this.ignoredSpecials,
  });

  final List<(int, int)> missingRanges;
  final int missingCount;
  final int ignoredSpecials;
}

/// Decoded CBZ archive inspection result from Rust `best_downloads`.
@immutable
class RustCbzInfo {
  const RustCbzInfo({
    required this.pageCount,
    required this.pages,
    required this.skippedJunk,
    this.series,
    this.number,
    this.writer,
  });

  final int pageCount;
  final List<String> pages;
  final int skippedJunk;
  final String? series;
  final String? number;
  final String? writer;
}

/// Decoded EPUB chapter from Rust `best_novel`.
@immutable
class RustEpubChapter {
  const RustEpubChapter({
    required this.id,
    required this.title,
    required this.paragraphs,
  });

  final String id;
  final String title;
  final List<String> paragraphs;
}

/// Decoded EPUB volume from Rust `best_novel`.
@immutable
class RustEpubVolume {
  const RustEpubVolume({
    required this.title,
    required this.language,
    required this.isRtl,
    required this.chapters,
    this.author,
  });

  final String title;
  final String? author;
  final String language;
  final bool isRtl;
  final List<RustEpubChapter> chapters;
}

/// Genuine `dart:ffi` bridge to compiled Rust `libbest_ffi.so` (13-crate workspace).
/// Automatically falls back to pure-Dart logic on headless test hosts where `.so`
/// is not bundled, while running native Rust directly on Android.
class BestRustBridge {
  BestRustBridge._();

  static final BestRustBridge instance = BestRustBridge._();

  ffi.DynamicLibrary? _lib;
  bool _initialized = false;
  _FreeStrDart? _freeStr;
  _NoArgStrDart? _versionFn;
  _OneArgStrDart? _gapsFn;
  _OneArgStrDart? _scrubFn;
  _OneArgStrDart? _inspectCbzFn;
  _OneArgStrDart? _parseEpubFn;

  void _ensureLoaded() {
    if (_initialized) return;
    _initialized = true;
    if (!Platform.isAndroid) return;
    try {
      final lib = ffi.DynamicLibrary.open('libbest_ffi.so');
      _lib = lib;
      _freeStr = lib.lookupFunction<_FreeStrNative, _FreeStrDart>(
        'best_ffi_free_string',
      );
      _versionFn = lib.lookupFunction<_NoArgStrNative, _NoArgStrDart>(
        'best_ffi_version',
      );
      _gapsFn = lib.lookupFunction<_OneArgStrNative, _OneArgStrDart>(
        'best_ffi_analyze_gaps',
      );
      _scrubFn = lib.lookupFunction<_OneArgStrNative, _OneArgStrDart>(
        'best_ffi_scrub_secrets',
      );
      _inspectCbzFn = lib.lookupFunction<_OneArgStrNative, _OneArgStrDart>(
        'best_ffi_inspect_cbz',
      );
      _parseEpubFn = lib.lookupFunction<_OneArgStrNative, _OneArgStrDart>(
        'best_ffi_parse_epub',
      );
    } catch (_) {
      _lib = null;
    }
  }

  /// True when the native compiled `libbest_ffi.so` is loaded in this process.
  bool get isNativeLoaded {
    _ensureLoaded();
    return _lib != null;
  }

  /// Reads a NUL-terminated UTF-8 C string and immediately frees it via Rust.
  String _takeString(ffi.Pointer<ffi.Char> ptr) {
    if (ptr == ffi.nullptr) return '';
    try {
      return _readUtf8(ptr);
    } finally {
      _freeStr?.call(ptr);
    }
  }

  String _readUtf8(ffi.Pointer<ffi.Char> ptr) {
    final bytePtr = ptr.cast<ffi.Uint8>();
    var len = 0;
    while (bytePtr[len] != 0) {
      len++;
    }
    return utf8.decode(bytePtr.asTypedList(len), allowMalformed: true);
  }

  ffi.Pointer<ffi.Char> _allocUtf8(String value) {
    final bytes = utf8.encode(value);
    final ptr = _malloc(bytes.length + 1);
    final view = ptr.asTypedList(bytes.length + 1);
    view.setRange(0, bytes.length, bytes);
    view[bytes.length] = 0;
    return ptr.cast<ffi.Char>();
  }

  static final ffi.Pointer<ffi.Uint8> Function(int) _malloc = () {
    final lib = Platform.isAndroid
        ? ffi.DynamicLibrary.process()
        : ffi.DynamicLibrary.process();
    return lib.lookupFunction<
      ffi.Pointer<ffi.Uint8> Function(ffi.IntPtr),
      ffi.Pointer<ffi.Uint8> Function(int)
    >('malloc');
  }();

  static final void Function(ffi.Pointer<ffi.Void>) _free = () {
    final lib = ffi.DynamicLibrary.process();
    return lib.lookupFunction<
      ffi.Void Function(ffi.Pointer<ffi.Void>),
      void Function(ffi.Pointer<ffi.Void>)
    >('free');
  }();

  String _callOneArg(_OneArgStrDart fn, String arg) {
    final inPtr = _allocUtf8(arg);
    try {
      return _takeString(fn(inPtr));
    } finally {
      _free(inPtr.cast<ffi.Void>());
    }
  }

  /// Version string from native Rust `libbest_ffi.so`, or host fallback indicator.
  String get version {
    _ensureLoaded();
    final fn = _versionFn;
    if (fn != null) {
      try {
        return _takeString(fn());
      } catch (_) {}
    }
    return 'best_ffi/fallback (host)';
  }

  /// Analyzes chapter numbering gaps ignoring `.5` specials and `0` prologues.
  RustGapReport analyzeChapterGaps(List<String> chapterNumbers) {
    _ensureLoaded();
    final fn = _gapsFn;
    if (fn != null) {
      try {
        final raw = _callOneArg(fn, jsonEncode(chapterNumbers));
        final map = jsonDecode(raw) as Map<String, dynamic>;
        if (map['ok'] == true) {
          final rangesRaw = map['missing_ranges'] as List<dynamic>? ?? const [];
          final ranges = <(int, int)>[];
          for (final item in rangesRaw) {
            if (item is List && item.length == 2) {
              ranges.add(((item[0] as num).toInt(), (item[1] as num).toInt()));
            }
          }
          return RustGapReport(
            missingRanges: ranges,
            missingCount: (map['missing_count'] as num?)?.toInt() ?? 0,
            ignoredSpecials: (map['ignored_specials'] as num?)?.toInt() ?? 0,
          );
        }
      } catch (_) {}
    }
    // Pure-Dart fallback for headless widget tests.
    final ints = <int>{};
    var ignored = 0;
    for (final label in chapterNumbers) {
      final t = label.trim();
      if (t.isEmpty) continue;
      if (t.contains('.')) {
        ignored++;
        continue;
      }
      final n = int.tryParse(t);
      if (n == null) continue;
      if (n == 0) {
        ignored++;
      } else if (n > 0) {
        ints.add(n);
      }
    }
    if (ints.length < 2) {
      return RustGapReport(
        missingRanges: const [],
        missingCount: 0,
        ignoredSpecials: ignored,
      );
    }
    final sorted = ints.toList()..sort();
    final ranges = <(int, int)>[];
    var missing = 0;
    for (var i = 0; i < sorted.length - 1; i++) {
      final gapStart = sorted[i] + 1;
      final gapEnd = sorted[i + 1] - 1;
      if (gapStart <= gapEnd) {
        ranges.add((gapStart, gapEnd));
        missing += gapEnd - gapStart + 1;
      }
    }
    return RustGapReport(
      missingRanges: ranges,
      missingCount: missing,
      ignoredSpecials: ignored,
    );
  }

  /// Scrubs tokens/keys/emails from diagnostics text using Rust when loaded.
  String scrubSecrets(String input) {
    _ensureLoaded();
    final fn = _scrubFn;
    if (fn != null) {
      try {
        return _callOneArg(fn, input);
      } catch (_) {}
    }
    return input.replaceAll(
      RegExp(r'Bearer\s+\S+', caseSensitive: false),
      'Bearer [REDACTED]',
    );
  }

  /// Inspects a local CBZ/ZIP archive using Rust `best_downloads` (zip-slip safe + natural sort).
  RustCbzInfo? inspectCbz(String filePath) {
    _ensureLoaded();
    final fn = _inspectCbzFn;
    if (fn == null) return null;
    final raw = _callOneArg(fn, filePath);
    final map = jsonDecode(raw) as Map<String, dynamic>;
    if (map['ok'] != true) {
      throw Exception(map['error']?.toString() ?? 'CBZ inspect failed');
    }
    final pages = (map['pages'] as List<dynamic>? ?? const [])
        .map((dynamic e) => e.toString())
        .toList(growable: false);
    return RustCbzInfo(
      pageCount: (map['page_count'] as num?)?.toInt() ?? pages.length,
      pages: pages,
      skippedJunk: (map['skipped_junk'] as num?)?.toInt() ?? 0,
      series: map['series'] as String?,
      number: map['number'] as String?,
      writer: map['writer'] as String?,
    );
  }

  /// Parses a local EPUB archive using Rust `best_novel` (zip-slip safe + RTL detection).
  RustEpubVolume? parseEpub(String filePath) {
    _ensureLoaded();
    final fn = _parseEpubFn;
    if (fn == null) return null;
    final raw = _callOneArg(fn, filePath);
    final map = jsonDecode(raw) as Map<String, dynamic>;
    if (map['ok'] != true) {
      throw Exception(map['error']?.toString() ?? 'EPUB parse failed');
    }
    final rawChapters = map['chapters'] as List<dynamic>? ?? const [];
    final chapters = rawChapters
        .whereType<Map<String, dynamic>>()
        .map((m) {
          final paras = (m['paragraphs'] as List<dynamic>? ?? const [])
              .map((dynamic e) => e.toString())
              .toList(growable: false);
          return RustEpubChapter(
            id: m['id']?.toString() ?? '',
            title: m['title']?.toString() ?? '',
            paragraphs: paras,
          );
        })
        .toList(growable: false);

    return RustEpubVolume(
      title: map['title']?.toString() ?? 'EPUB',
      author: map['author'] as String?,
      language: map['language']?.toString() ?? 'en',
      isRtl: map['is_rtl'] == true,
      chapters: chapters,
    );
  }
}
