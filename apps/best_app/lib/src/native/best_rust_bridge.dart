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
  _OneArgStrDart? _neuralPlanTilesFn;
  _OneArgStrDart? _neuralSortOrderFn;
  _OneArgStrDart? _neuralResolveScriptFn;
  _OneArgStrDart? _neuralValidateTranslationFn;
  _OneArgStrDart? _neuralBuildPromptFn;
  _OneArgStrDart? _neuralContextUpsertFn;
  _OneArgStrDart? _neuralContextQueryFn;

  _OneArgStrDart? _tryLookupOneArg(ffi.DynamicLibrary lib, String symbol) {
    try {
      return lib.lookupFunction<_OneArgStrNative, _OneArgStrDart>(symbol);
    } catch (_) {
      return null;
    }
  }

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
      _gapsFn = _tryLookupOneArg(lib, 'best_ffi_analyze_gaps');
      _scrubFn = _tryLookupOneArg(lib, 'best_ffi_scrub_secrets');
      _inspectCbzFn = _tryLookupOneArg(lib, 'best_ffi_inspect_cbz');
      _parseEpubFn = _tryLookupOneArg(lib, 'best_ffi_parse_epub');
      _neuralPlanTilesFn = _tryLookupOneArg(lib, 'best_ffi_neural_plan_tiles');
      _neuralSortOrderFn = _tryLookupOneArg(lib, 'best_ffi_neural_sort_order');
      _neuralResolveScriptFn = _tryLookupOneArg(
        lib,
        'best_ffi_neural_resolve_script',
      );
      _neuralValidateTranslationFn = _tryLookupOneArg(
        lib,
        'best_ffi_neural_validate_translation',
      );
      _neuralBuildPromptFn = _tryLookupOneArg(
        lib,
        'best_ffi_neural_build_prompt',
      );
      _neuralContextUpsertFn = _tryLookupOneArg(
        lib,
        'best_ffi_neural_context_upsert',
      );
      _neuralContextQueryFn = _tryLookupOneArg(
        lib,
        'best_ffi_neural_context_query',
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

  /// Plans adaptive overlapping tiles for standard manga, double spreads, or tall webtoons.
  Map<String, dynamic> neuralPlanTiles({
    required int width,
    required int height,
    Map<String, dynamic>? config,
  }) {
    _ensureLoaded();
    final fn = _neuralPlanTilesFn;
    if (fn != null) {
      try {
        final payload = <String, dynamic>{
          'width': width,
          'height': height,
          if (config != null) 'config': config,
        };
        final map = jsonDecode(
          _callOneArg(fn, jsonEncode(payload)),
        ) as Map<String, dynamic>;
        if (map['ok'] == true) return map;
      } catch (_) {}
    }

    if (width <= 0 || height <= 0) {
      return <String, dynamic>{
        'ok': true,
        'layout': 'StandardManga',
        'tiles': <Map<String, dynamic>>[],
      };
    }
    final overlapRaw = (config?['overlap_ratio'] as num?)?.toDouble() ?? 0.25;
    final overlap = overlapRaw.clamp(0.05, 0.45);
    final maxTileH = ((config?['max_tile_height'] as num?)?.toInt() ?? 1600)
        .clamp(512, 8192);
    final ratio = height / width;

    if (ratio > 2.2) {
      final targetH = (width * 1.55).round().clamp(512, maxTileH);
      final stride = (targetH * (1.0 - overlap)).round().clamp(128, targetH);
      final tiles = <Map<String, dynamic>>[];
      var y = 0;
      var idx = 0;
      while (y < height) {
        final h = (height - y < targetH) ? height - y : targetH;
        tiles.add(<String, dynamic>{
          'index': idx,
          'x': 0,
          'y': y,
          'width': width,
          'height': h,
          'visible_priority': idx == 0,
        });
        if (y + h >= height) break;
        y += stride;
        idx++;
      }
      return <String, dynamic>{
        'ok': true,
        'layout': 'TallWebtoon',
        'tiles': tiles,
      };
    }
    if (width > height * 1.15) {
      final halfW = (width * (0.5 + overlap * 0.5)).round().clamp(1, width);
      final rightX = width - halfW;
      return <String, dynamic>{
        'ok': true,
        'layout': 'DoubleSpread',
        'tiles': <Map<String, dynamic>>[
          <String, dynamic>{
            'index': 0,
            'x': rightX,
            'y': 0,
            'width': halfW,
            'height': height,
            'visible_priority': true,
          },
          <String, dynamic>{
            'index': 1,
            'x': 0,
            'y': 0,
            'width': halfW,
            'height': height,
            'visible_priority': false,
          },
        ],
      };
    }
    return <String, dynamic>{
      'ok': true,
      'layout': 'StandardManga',
      'tiles': <Map<String, dynamic>>[
        <String, dynamic>{
          'index': 0,
          'x': 0,
          'y': 0,
          'width': width,
          'height': height,
          'visible_priority': true,
        },
      ],
    };
  }

  /// Deterministically sorts regions by source reading direction (never coupled to target RTL).
  List<Map<String, dynamic>> neuralSortOrder({
    required List<Map<String, dynamic>> regions,
    String direction = 'right_to_left',
  }) {
    _ensureLoaded();
    final fn = _neuralSortOrderFn;
    if (fn != null) {
      try {
        final raw = _callOneArg(
          fn,
          jsonEncode(<String, dynamic>{
            'regions': regions,
            'direction': direction,
          }),
        );
        final map = jsonDecode(raw) as Map<String, dynamic>;
        if (map['ok'] == true && map['regions'] is List) {
          return (map['regions'] as List<dynamic>)
              .whereType<Map<dynamic, dynamic>>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(growable: false);
        }
      } catch (_) {}
    }

    final copied = regions
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: true);
    if (copied.isEmpty) return copied;
    if (copied.length == 1) {
      copied[0]['reading_order'] = 0;
      return copied;
    }

    double rectVal(Map<String, dynamic> r, String key) {
      final rect = r['rect'] as Map<dynamic, dynamic>?;
      return (rect?[key] as num?)?.toDouble() ?? 0.0;
    }

    final heights = copied.map((r) => rectVal(r, 'h').clamp(1.0, 1e9)).toList()
      ..sort();
    final medianH = heights[heights.length ~/ 2];
    final bandTol = direction == 'vertical_scroll'
        ? medianH * 0.45
        : medianH * 0.75;

    copied.sort((a, b) {
      final ax = rectVal(a, 'x') + rectVal(a, 'w') * 0.5;
      final ay = rectVal(a, 'y') + rectVal(a, 'h') * 0.5;
      final bx = rectVal(b, 'x') + rectVal(b, 'w') * 0.5;
      final by = rectVal(b, 'y') + rectVal(b, 'h') * 0.5;
      if ((ay - by).abs() > bandTol) {
        return ay.compareTo(by);
      }
      if (direction == 'right_to_left') {
        return bx.compareTo(ax);
      }
      return ax.compareTo(bx);
    });

    for (var i = 0; i < copied.length; i++) {
      copied[i]['reading_order'] = i;
    }
    return copied;
  }

  /// Resolves Unicode script counts and source language code without misclassifying lone Han glyphs.
  Map<String, dynamic> neuralResolveScript({
    required String text,
    String? hint,
  }) {
    _ensureLoaded();
    final fn = _neuralResolveScriptFn;
    if (fn != null) {
      try {
        final raw = _callOneArg(
          fn,
          jsonEncode(<String, dynamic>{
            'text': text,
            if (hint != null) 'hint': hint,
          }),
        );
        final map = jsonDecode(raw) as Map<String, dynamic>;
        if (map['ok'] == true) return map;
      } catch (_) {}
    }

    var hangul = 0;
    var kana = 0;
    var han = 0;
    var latin = 0;
    var arabic = 0;
    for (final rune in text.runes) {
      if ((rune >= 0xAC00 && rune <= 0xD7AF) ||
          (rune >= 0x1100 && rune <= 0x11FF) ||
          (rune >= 0x3130 && rune <= 0x318F)) {
        hangul++;
      } else if ((rune >= 0x3040 && rune <= 0x30FF) ||
          (rune >= 0x31F0 && rune <= 0x31FF)) {
        kana++;
      } else if ((rune >= 0x4E00 && rune <= 0x9FFF) ||
          (rune >= 0x3400 && rune <= 0x4DBF)) {
        han++;
      } else if ((rune >= 0x0600 && rune <= 0x06FF) ||
          (rune >= 0x0750 && rune <= 0x077F) ||
          (rune >= 0x08A0 && rune <= 0x08FF)) {
        arabic++;
      } else if ((rune >= 0x41 && rune <= 0x5A) ||
          (rune >= 0x61 && rune <= 0x7A)) {
        latin++;
      }
    }

    final normHint = switch (hint?.trim().toLowerCase()) {
      'ja' || 'jp' || 'jpn' || 'japanese' => 'ja',
      'ko' || 'kr' || 'kor' || 'korean' => 'ko',
      'zh' ||
      'cn' ||
      'zho' ||
      'zh-cn' ||
      'zh-tw' ||
      'chinese' ||
      'manhua' => 'zh',
      'en' || 'eng' || 'english' => 'en',
      'ar' || 'ara' || 'arabic' => 'ar',
      _ => 'und',
    };

    String resolved;
    if (hangul > 0 && hangul >= kana) {
      resolved = 'ko';
    } else if (kana > 0) {
      resolved = 'ja';
    } else if (arabic > 0 && arabic >= latin) {
      resolved = 'ar';
    } else if (han > 0) {
      resolved = (normHint == 'ja' || normHint == 'zh')
          ? normHint
          : (han >= 2 ? 'zh' : 'und');
    } else if (latin > 0) {
      resolved = 'en';
    } else {
      resolved = normHint;
    }

    return <String, dynamic>{
      'ok': true,
      'evidence': <String, int>{
        'hangul_count': hangul,
        'kana_count': kana,
        'han_count': han,
        'latin_count': latin,
        'arabic_count': arabic,
      },
      'resolved_language': resolved,
      'resolved_code': resolved == 'und' ? 'unknown' : resolved,
    };
  }

  /// Validates strict region_id preservation on a translation response map.
  Map<String, dynamic> neuralValidateTranslation({
    required List<Map<String, dynamic>> inputRegions,
    required Map<String, String> outputMap,
  }) {
    _ensureLoaded();
    final fn = _neuralValidateTranslationFn;
    if (fn != null) {
      try {
        final raw = _callOneArg(
          fn,
          jsonEncode(<String, dynamic>{
            'input_regions': inputRegions,
            'output_map': outputMap,
          }),
        );
        return jsonDecode(raw) as Map<String, dynamic>;
      } catch (_) {}
    }

    final expected = inputRegions
        .map((r) => r['region_id']?.toString() ?? '')
        .toSet();
    for (final outId in outputMap.keys) {
      if (!expected.contains(outId)) {
        return <String, dynamic>{
          'ok': false,
          'error': 'model invented unknown region_id `$outId`',
        };
      }
    }
    final out = <Map<String, dynamic>>[];
    for (final reg in inputRegions) {
      final id = reg['region_id']?.toString() ?? '';
      final src = reg['source_text']?.toString() ?? '';
      if (!outputMap.containsKey(id)) {
        return <String, dynamic>{
          'ok': false,
          'error': 'missing translation for region_id `$id`',
        };
      }
      final trimmed = outputMap[id]!.trim();
      out.add(<String, dynamic>{
        'region_id': id,
        'source_text': src,
        'translated_text': trimmed,
        'confidence': null,
        'uncertain': trimmed.isEmpty && src.trim().isNotEmpty,
      });
    }
    return <String, dynamic>{'ok': true, 'regions': out};
  }

  /// Builds deterministic system and user prompts for manga translation requests.
  Map<String, dynamic> neuralBuildPrompt(Map<String, dynamic> request) {
    _ensureLoaded();
    final fn = _neuralBuildPromptFn;
    if (fn != null) {
      try {
        final raw = _callOneArg(fn, jsonEncode(request));
        final map = jsonDecode(raw) as Map<String, dynamic>;
        if (map['ok'] == true) return map;
      } catch (_) {}
    }

    final targetLang = request['target_lang']?.toString() ?? 'ar';
    final sourceLang = request['source_lang']?.toString() ?? 'en';
    final style = request['style']?.toString() ?? 'simplified_arabic';
    final honorific = request['honorific_policy']?.toString() ?? 'preserve';
    final sfx = request['sfx_policy']?.toString() ?? 'translate_inline';
    final maxChars = ((request['max_context_chars'] as num?)?.toInt() ?? 1200)
        .clamp(256, 32768);

    final styleRule = switch (style) {
      'literal' => 'Translate closely and literally.',
      'balanced' => 'Balance fidelity and natural target-language phrasing.',
      'natural' => 'Produce natural, idiomatic dialogue that sounds spoken.',
      'literary' => 'Use expressive literary phrasing matching dramatic tone.',
      'formal_arabic' => 'Use clean Formal Modern Standard Arabic (الفصحى).',
      _ => 'Use crisp, accessible simplified Arabic suited for speech bubbles.',
    };
    final honorificRule = honorific == 'adapt'
        ? 'Adapt honorifics naturally into target-language respectful phrasing.'
        : 'Preserve source honorifics (san/kun/chan/sama/oppa/hyung) accurately.';
    final sfxRule = switch (sfx) {
      'keep_with_note' => 'Keep SFX short and preserve its emotional sound.',
      'skip' => 'Leave SFX regions unchanged.',
      _ => 'Translate SFX concisely.',
    };

    final systemPrompt =
        'You are a professional comic translator translating into $targetLang. '
        'Rules: $styleRule $honorificRule $sfxRule '
        'Preserve character identity, emotional tone, and dialogue order. '
        'Do NOT explain translations, do NOT invent missing dialogue, do NOT merge unrelated speakers, '
        'do NOT add Markdown fences, and do NOT invent, rename, or drop any region_id. '
        'Return ONLY a valid JSON object mapping each exact input region_id to its translated string.';

    final buf = StringBuffer();
    final glossary = request['glossary'];
    if (glossary is Map && glossary.isNotEmpty) {
      buf.writeln('Glossary:');
      for (final entry in glossary.entries) {
        final line = '- ${entry.key} => ${entry.value}\n';
        if (buf.length + line.length > maxChars ~/ 2) break;
        buf.write(line);
      }
    }
    final characters = request['characters'];
    if (characters is List &&
        characters.isNotEmpty &&
        buf.length < (maxChars * 3) ~/ 4) {
      buf.writeln('Characters:');
      for (final item in characters) {
        if (item is! Map) continue;
        final gender = item['gender_hint']?.toString() ?? 'unspecified';
        final line =
            '- ${item['name']} -> ${item['arabic_name']} '
            '(style: ${item['speaking_style']}, gender: $gender)\n';
        if (buf.length + line.length > (maxChars * 3) ~/ 4) break;
        buf.write(line);
      }
    }
    final storyContext = request['story_context']?.toString() ?? '';
    if (storyContext.trim().isNotEmpty && buf.length < (maxChars * 7) ~/ 8) {
      final remaining = (maxChars * 7) ~/ 8 - buf.length;
      final end = storyContext.length < remaining
          ? storyContext.length
          : remaining;
      buf.writeln('Context:');
      buf.writeln(storyContext.substring(0, end));
    }
    buf.writeln('Input JSON:');
    buf.write(
      jsonEncode(<String, dynamic>{
        'source_lang': sourceLang,
        'target_lang': targetLang,
        'regions': request['regions'] ?? const <dynamic>[],
      }),
    );
    return <String, dynamic>{
      'ok': true,
      'system_prompt': systemPrompt,
      'user_prompt': buf.toString(),
    };
  }

  /// Upserts a user-locked glossary entry into Rust SQLite+FTS5 `StoryContextStore`.
  bool neuralContextUpsert({
    required String dbPath,
    required String seriesId,
    required String sourceTerm,
    required String targetTerm,
    String category = 'term',
    required int nowSec,
  }) {
    _ensureLoaded();
    final fn = _neuralContextUpsertFn;
    if (fn == null || dbPath.trim().isEmpty) return false;
    try {
      final raw = _callOneArg(
        fn,
        jsonEncode(<String, dynamic>{
          'db_path': dbPath,
          'series_id': seriesId,
          'source_term': sourceTerm,
          'target_term': targetTerm,
          'category': category,
          'now_sec': nowSec,
        }),
      );
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Queries bounded series context from Rust SQLite+FTS5 `StoryContextStore`.
  Map<String, dynamic> neuralContextQuery({
    required String dbPath,
    required String seriesId,
    String? query,
    int maxChars = 1200,
  }) {
    _ensureLoaded();
    final fn = _neuralContextQueryFn;
    if (fn != null && dbPath.trim().isNotEmpty) {
      try {
        final raw = _callOneArg(
          fn,
          jsonEncode(<String, dynamic>{
            'db_path': dbPath,
            'series_id': seriesId,
            if (query != null) 'query': query,
            'max_chars': maxChars,
          }),
        );
        final map = jsonDecode(raw) as Map<String, dynamic>;
        if (map['ok'] == true) return map;
      } catch (_) {}
    }
    return <String, dynamic>{
      'ok': true,
      'context': <String, dynamic>{
        'glossary': <String, String>{},
        'approved_memory': <List<String>>[],
        'character_lines': <String>[],
        'summary_snippet': '',
        'used_chars': 0,
      },
    };
  }
}
