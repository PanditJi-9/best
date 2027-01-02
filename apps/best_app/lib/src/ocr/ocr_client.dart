import 'dart:async';
import 'package:best_domain/best_domain.dart';
import 'package:flutter/services.dart';

import '../native/best_rust_bridge.dart';
import '../neural/neural_engine_client.dart';

/// One vertical tile produced by the native webtoon decoder.
class WebtoonSlice {
  const WebtoonSlice({
    required this.index,
    required this.top,
    required this.width,
    required this.height,
    required this.filePath,
  });

  final int index;
  final int top;
  final int width;
  final int height;
  final String filePath;

  /// The source aspect ratio, kept from the decoder's original coordinates so
  /// the tile can reserve its space before the JPEG is decoded.
  double get aspectRatio => height > 0 ? width / height : 1;

  factory WebtoonSlice.fromMap(Map<String, dynamic> map) {
    return WebtoonSlice(
      index: (map['index'] as num?)?.toInt() ?? 0,
      top: (map['top'] as num?)?.toInt() ?? 0,
      width: (map['width'] as num?)?.toInt() ?? 0,
      height: (map['height'] as num?)?.toInt() ?? 0,
      filePath: map['filePath'] as String? ?? '',
    );
  }
}

/// Dart client for native OCR and translation services.
/// Uses local ONNX detector + line-splitting recognizer packs and local
/// `llama.cpp` GGUF translation (`HY-MT1.5` / `Qwen3.5`) when installed —
/// zero API keys, zero cloud quotas — falling back gracefully to ML Kit.
class OcrClient {
  OcrClient({
    LibraryRepository? repository,
    NeuralEngineClient? neuralClient,
    LocalLlmClient? localLlmClient,
  }) : _repository = repository,
       _neuralClient = neuralClient ?? const NeuralEngineClient(),
       _localLlm = localLlmClient ?? const LocalLlmClient();

  final LibraryRepository? _repository;
  final NeuralEngineClient _neuralClient;
  final LocalLlmClient _localLlm;
  static const MethodChannel _channel = MethodChannel('app.best/ocr');

  // Serializes ONNX + llama.cpp jobs across pages so parallel viewport mounts
  // (minCacheExtent) never thrash sessions, call unloadAll() mid-flight, or
  // pile up indefinitely behind LocalLlmHost's single Mutex.
  static Future<void> _serialTail = Future<void>.value();
  static int _activeDemandToken = 0;
  static final Map<String, Future<PageOcrResult>> _inFlightPages =
      <String, Future<PageOcrResult>>{};
  static const int _maxRegionsPerPage = 12;
  static const Duration _localLlmTimeout = Duration(seconds: 120);

  late final MangaTranslationPipeline pipeline = MangaTranslationPipeline(
    rawTranslator: translateText,
  );

  static String? _normalizeChapterLanguage(String? lang) {
    final normalized = lang?.toLowerCase().trim() ?? '';
    if (normalized.isEmpty) return null;
    if (normalized == 'ar' || normalized.startsWith('ar-') || normalized.startsWith('ar_')) {
      return 'ar';
    }
    if (normalized == 'en' || normalized.startsWith('en-') || normalized.startsWith('en_')) {
      return 'en';
    }
    if (normalized == 'ja' || normalized == 'jp' || normalized.startsWith('ja-')) {
      return 'ja';
    }
    if (normalized == 'ko' || normalized == 'kr' || normalized.startsWith('ko-')) {
      return 'ko';
    }
    if (normalized == 'zh' || normalized.startsWith('zh-') || normalized.startsWith('zh_')) {
      return 'zh';
    }
    return null;
  }

  static String? _scriptHintForOrigin(String? origin, {String? chapterLanguage}) {
    final fromChapter = _normalizeChapterLanguage(chapterLanguage);
    if (fromChapter != null) return fromChapter;
    final normalized = origin?.toLowerCase().trim() ?? '';
    if (normalized.contains('jp') ||
        normalized.contains('japan') ||
        normalized.contains('manga')) {
      return 'ja';
    }
    if (normalized.contains('kr') ||
        normalized.contains('korea') ||
        normalized.contains('manhwa') ||
        normalized.contains('webtoon')) {
      return 'ko';
    }
    if (normalized.contains('cn') ||
        normalized.contains('china') ||
        normalized.contains('manhua')) {
      return 'zh';
    }
    return null;
  }

  static String _detectScript(String text, {String? langHint}) {
    if (RegExp(r'[\u3040-\u30FF]').hasMatch(text)) return 'ja';
    if (RegExp(r'[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F]').hasMatch(text)) {
      return 'ko';
    }
    if (RegExp(r'[\u3400-\u4DBF\u4E00-\u9FFF]').hasMatch(text)) {
      return langHint == 'ja' ? 'ja' : 'zh';
    }
    return 'en';
  }

  Future<String> translateText(String text, {String? sourceLang}) async {
    try {
      final lang = sourceLang ?? _detectScript(text);
      final res = await _channel.invokeMethod<String>('translateText', {
        'text': text,
        'sourceLang': lang,
      });
      return res ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Source languages the reader can translate from. The model card checks
  /// and downloads every one so Japanese, Korean, and Chinese chapters work offline too.
  static const List<String> supportedModelLanguages = <String>[
    'en',
    'ja',
    'ko',
    'zh',
  ];

  Future<bool> isModelDownloaded({String sourceLang = 'en'}) async {
    try {
      final res = await _channel.invokeMethod<bool>('isModelDownloaded', {
        'sourceLang': sourceLang,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> downloadModel({
    bool force = false,
    String sourceLang = 'en',
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('downloadModel', {
        'force': force,
        'sourceLang': sourceLang,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Whether every supported source language has its offline model installed.
  Future<bool> isAllModelsDownloaded() async {
    final statuses = await modelStatuses();
    return supportedModelLanguages.every((lang) => statuses[lang] == true);
  }

  /// Per-language download state, for status copy that tells the reader what
  /// is still missing instead of a single opaque yes/no.
  Future<Map<String, bool>> modelStatuses() async {
    final statuses = <String, bool>{};
    for (final lang in supportedModelLanguages) {
      statuses[lang] = await isModelDownloaded(sourceLang: lang);
    }
    return statuses;
  }

  /// Downloads the English, Japanese and Korean packs (each pairs with Arabic).
  /// Returns true only when all three are ready; a partial failure leaves the
  /// remaining languages downloadable on the next tap.
  Future<bool> downloadAllModels({bool force = false}) async {
    var all = true;
    for (final lang in supportedModelLanguages) {
      final ok = await downloadModel(force: force, sourceLang: lang);
      if (!ok) all = false;
    }
    return all;
  }

  static String _readingDirectionForOrigin(String? origin) {
    final script = _scriptHintForOrigin(origin);
    if (script == 'ko') return 'vertical_scroll';
    if (script == 'ja') return 'right_to_left';
    return 'left_to_right';
  }

  Future<(int, int, List<Bubble>)?> _tryOnnxRecognizePage(
    Uint8List imageBytes,
    String? seriesOrigin,
    Set<String> installedIds, {
    String? chapterLanguage,
  }) async {
    try {
      final detectorModelId = installedIds.contains('ogkalu-detector-int8')
          ? 'ogkalu-detector-int8'
          : installedIds.contains('ogkalu-rtdetr-v4s-int8')
          ? 'ogkalu-rtdetr-v4s-int8'
          : null;
      if (detectorModelId == null) return null;

      final hint = _scriptHintForOrigin(
        seriesOrigin,
        chapterLanguage: chapterLanguage,
      );
      final recCandidates = switch (hint) {
        'ja' || 'zh' => const [
          'ppocr-v6-small-rec',
          'ppocr-v6-manga-rec-fp16',
          'ppocr-v5-en-rec',
          'ppocr-v5-ko-rec',
        ],
        'ko' => const [
          'ppocr-v5-ko-rec',
          'ppocr-v6-small-rec',
          'ppocr-v6-manga-rec-fp16',
          'ppocr-v5-en-rec',
        ],
        _ => const [
          'ppocr-v5-en-rec',
          'ppocr-v6-small-rec',
          'ppocr-v6-manga-rec-fp16',
          'ppocr-v5-ko-rec',
        ],
      };
      final availableRecs = recCandidates
          .where(installedIds.contains)
          .toList(growable: false);
      if (availableRecs.isEmpty) return null;
      final primaryRec = availableRecs.first;

      final detected = await _neuralClient.detectRegions(
        bytes: imageBytes,
        modelId: detectorModelId,
      );
      if (detected == null ||
          detected.width <= 0 ||
          detected.height <= 0 ||
          detected.regions.isEmpty) {
        return null;
      }

      final detectedText = detected.regions
          .where(
            (r) =>
                r.category == 'text_inside_bubble' ||
                r.category == 'text_outside_bubble',
          )
          .toList(growable: false);
      final uncoveredBubbles = detected.regions
          .where((b) {
            if (b.category != 'bubble') return false;
            final bLeft = b.left;
            final bTop = b.top;
            final bRight = b.left + b.width;
            final bBottom = b.top + b.height;
            final bArea = b.width * b.height;
            if (bArea <= 0) return false;
            for (final t in detectedText) {
              final ix1 = bLeft > t.left ? bLeft : t.left;
              final iy1 = bTop > t.top ? bTop : t.top;
              final ix2 = bRight < (t.left + t.width) ? bRight : (t.left + t.width);
              final iy2 = bBottom < (t.top + t.height) ? bBottom : (t.top + t.height);
              if (ix2 <= ix1 || iy2 <= iy1) continue;
              final inter = (ix2 - ix1) * (iy2 - iy1);
              final tArea = t.width * t.height;
              final denom = tArea < bArea ? tArea : bArea;
              if (denom > 0 && inter / denom >= 0.25) return false;
            }
            return true;
          })
          .toList(growable: false);
      final textRegions = <NeuralDetectedRegion>[
        ...detectedText,
        ...uncoveredBubbles,
      ];
      if (textRegions.isEmpty) return null;

      final byId = <String, NeuralDetectedRegion>{
        for (final r in textRegions) r.regionId: r,
      };
      final bubbleRegions = detected.regions
          .where((r) => r.category == 'bubble')
          .toList(growable: false);
      final filtered = textRegions
          .where((r) => r.width >= 16 && r.height >= 14)
          .toList(growable: false);
      final capped = filtered.length > _maxRegionsPerPage
          ? (List<NeuralDetectedRegion>.from(filtered)
              ..sort((a, b) => (b.width * b.height).compareTo(a.width * a.height)))
            .take(_maxRegionsPerPage)
            .toList(growable: false)
          : filtered;
      if (capped.isEmpty) return null;

      final sorted = BestRustBridge.instance.neuralSortOrder(
        regions: capped.map((r) => r.toSortMap()).toList(growable: false),
        direction: _readingDirectionForOrigin(seriesOrigin),
      );

      final bubbles = <Bubble>[];
      for (final entry in sorted) {
        final id = entry['region_id']?.toString() ?? '';
        final reg = byId[id];
        if (reg == null) continue;
        final crop = <String, int>{
          'left': reg.left.floor().clamp(0, detected.width),
          'top': reg.top.floor().clamp(0, detected.height),
          'width': reg.width.ceil().clamp(1, detected.width),
          'height': reg.height.ceil().clamp(1, detected.height),
        };
        final allowAutoRotate = hint == 'ja' || hint == 'ko';
        var bestRec = await _neuralClient.recognizeRegion(
          bytes: imageBytes,
          modelId: primaryRec,
          crop: crop,
          splitLines: true,
          script: hint,
          autoRotate: allowAutoRotate,
        );
        // Cross-script rescue: when title doesn't specify language (e.g. manhua/manhwa)
        // and the primary recognizer scores low, try the other installed recognizers.
        if ((bestRec == null ||
                bestRec.text.trim().isEmpty ||
                bestRec.confidence < 0.45) &&
            availableRecs.length > 1) {
          // Try at most one alternative recognizer so noisy pages never stall.
          for (final altRec in availableRecs.skip(1).take(1)) {
            final altScript = altRec.contains('manga')
                ? 'ja'
                : altRec.contains('-ko-')
                ? 'ko'
                : 'en';
            final cand = await _neuralClient.recognizeRegion(
              bytes: imageBytes,
              modelId: altRec,
              crop: crop,
              splitLines: true,
              script: altScript,
              autoRotate: altScript == 'ja' || altScript == 'ko',
            );
            if (cand != null &&
                cand.text.trim().isNotEmpty &&
                (bestRec == null ||
                    bestRec.text.trim().isEmpty ||
                    cand.confidence > bestRec.confidence)) {
              bestRec = cand;
            }
          }
        }
        final text = bestRec?.text.trim() ?? '';
        if (text.isEmpty) continue;
        // Drop single-character Latin/punctuation OCR hallucinations over artwork/hair.
        if (text.length == 1 && RegExp(r"^[A-Za-z0-9.,;:!?\-_~`'\x22]$").hasMatch(text)) {
          continue;
        }
        if ((bestRec?.confidence ?? 0.0) < 0.45) {
          continue;
        }
        // Expand narrow text boxes gently toward their enclosing speech bubble
        // when that bubble owns only this text region, giving Arabic clean room.
        var boxLeft = reg.left;
        var boxTop = reg.top;
        var boxWidth = reg.width;
        var boxHeight = reg.height;
        if (reg.category == 'text_inside_bubble' && bubbleRegions.isNotEmpty) {
          final rArea = reg.width * reg.height;
          for (final b in bubbleRegions) {
            final ix1 = b.left > reg.left ? b.left : reg.left;
            final iy1 = b.top > reg.top ? b.top : reg.top;
            final ix2 = (b.left + b.width) < (reg.left + reg.width)
                ? (b.left + b.width)
                : (reg.left + reg.width);
            final iy2 = (b.top + b.height) < (reg.top + reg.height)
                ? (b.top + b.height)
                : (reg.top + reg.height);
            if (ix2 <= ix1 || iy2 <= iy1 || rArea <= 0) continue;
            final containment = ((ix2 - ix1) * (iy2 - iy1)) / rArea;
            if (containment < 0.65) continue;
            // Ensure no second text region shares this bubble.
            var children = 0;
            for (final other in detectedText) {
              final ox1 = b.left > other.left ? b.left : other.left;
              final oy1 = b.top > other.top ? b.top : other.top;
              final ox2 = (b.left + b.width) < (other.left + other.width)
                  ? (b.left + b.width)
                  : (other.left + other.width);
              final oy2 = (b.top + b.height) < (other.top + other.height)
                  ? (b.top + b.height)
                  : (other.top + other.height);
              final oArea = other.width * other.height;
              if (ox2 > ox1 &&
                  oy2 > oy1 &&
                  oArea > 0 &&
                  ((ox2 - ox1) * (oy2 - oy1)) / oArea >= 0.5) {
                children++;
              }
            }
            if (children == 1) {
              final insetX = b.width * 0.10;
              final insetY = b.height * 0.10;
              final targetLeft = b.left + insetX;
              final targetTop = b.top + insetY;
              final targetRight = b.left + b.width - insetX;
              final targetBottom = b.top + b.height - insetY;
              final expLeft = (reg.left + targetLeft) / 2.0;
              final expTop = (reg.top + targetTop) / 2.0;
              final expRight = ((reg.left + reg.width) + targetRight) / 2.0;
              final expBottom = ((reg.top + reg.height) + targetBottom) / 2.0;
              if (expRight > expLeft && expBottom > expTop) {
                boxLeft = expLeft < reg.left ? expLeft : reg.left;
                boxTop = expTop < reg.top ? expTop : reg.top;
                final finalRight =
                    expRight > (reg.left + reg.width) ? expRight : (reg.left + reg.width);
                final finalBottom =
                    expBottom > (reg.top + reg.height) ? expBottom : (reg.top + reg.height);
                boxWidth = finalRight - boxLeft;
                boxHeight = finalBottom - boxTop;
              }
              break;
            }
          }
        }
        bubbles.add(
          Bubble(
            text: text,
            box: BoundingBox(
              left: boxLeft,
              top: boxTop,
              width: boxWidth,
              height: boxHeight,
            ),
            bgColorHex: reg.bgColorHex,
            textColorHex: reg.textColorHex,
          ),
        );
      }
      if (bubbles.isEmpty) return null;
      return (detected.width, detected.height, bubbles);
    } catch (_) {
      return null;
    }
  }

  /// Translates all translatable bubbles on a page via the installed local GGUF
  /// model (`llama.cpp`, zero API keys). Unmatched bubbles return untouched so
  /// the caller can fall back to ML Kit without ever dropping dialogue.
  Future<List<Bubble>> _tryLocalLlmTranslateBubbles({
    required List<Bubble> rawBubbles,
    required Set<String> installedIds,
    String? seriesOrigin,
    String? seriesId,
    String? dbPath,
  }) async {
    final model = LocalLlmClient.pickInstalledModel(installedIds);
    if (model == null) return rawBubbles;
    final supported = await _localLlm.isSupported();
    if (!supported) return rawBubbles;

    // Sequential memory budget (Vision -> Free -> LLM): release ONNX Runtime
    // sessions before loading a GGUF translator on devices under 7.2 GB RAM.
    final info = await _localLlm.runtimeInfo();
    if (info.totalRamMb > 0 && info.totalRamMb < 10240) {
      await _neuralClient.unloadAll();
    }

    final pendingIndices = <int>[];
    final requestRegions = <Map<String, String>>[];
    for (var i = 0; i < rawBubbles.length; i++) {
      final b = rawBubbles[i];
      if (b.rawEnglishText != null) continue;
      if (!_hasTranslatableText(b)) continue;
      if (pipeline.isWatermarkOrUrl(b.text)) continue;
      pendingIndices.add(i);
      requestRegions.add(<String, String>{
        'region_id': 'r$i',
        'text': ComicOcrPreprocessor.joinLines(b.text.trim()),
      });
    }
    if (requestRegions.isEmpty) return rawBubbles;

    var glossary = const <String, String>{};
    var storyContext = '';
    if (seriesId != null &&
        seriesId.isNotEmpty &&
        dbPath != null &&
        dbPath.isNotEmpty) {
      final ctx = BestRustBridge.instance.neuralContextQuery(
        dbPath: dbPath,
        seriesId: seriesId,
        maxChars: 800,
      );
      final rawGlossary = ctx['glossary'];
      if (rawGlossary is Map) {
        glossary = <String, String>{
          for (final e in rawGlossary.entries)
            e.key.toString(): e.value.toString(),
        };
      }
      storyContext = ctx['summary']?.toString() ?? '';
    }
    if (storyContext.isEmpty &&
        seriesOrigin != null &&
        seriesOrigin.trim().isNotEmpty) {
      storyContext = 'Series: ${seriesOrigin.trim()}';
    }

    final joinedSample = requestRegions.map((r) => r['text'] ?? '').join(' ');
    final detectedScript = _detectScript(joinedSample);
    // For Latin scripts, pass 'auto' so multilingual local LLMs (Index-Translate-2B,
    // Hy-MT) properly translate Indonesian/Spanish/French/Portuguese instead of
    // forcing English-only rules.
    final sourceLang = detectedScript == 'en' ? 'auto' : detectedScript;

    final translatedMap = await _localLlm
        .translateBatch(
          model: model,
          regions: requestRegions,
          sourceLang: sourceLang,
          targetLang: 'ar',
          glossary: glossary,
          storyContext: storyContext,
          style: 'simplified_arabic',
        )
        .timeout(
          _localLlmTimeout,
          onTimeout: () => const <String, String>{},
        );
    if (translatedMap.isEmpty) return rawBubbles;

    final updated = List<Bubble>.from(rawBubbles);
    for (final idx in pendingIndices) {
      final key = 'r$idx';
      final rawTranslated = translatedMap[key]?.trim() ?? '';
      if (rawTranslated.isEmpty) continue;
      // Reject responses with no Arabic letters so untranslated LLM echoes
      // never replace the original bubble or get cached as Arabic.
      if (!RegExp(r'[\u0621-\u064A]').hasMatch(rawTranslated)) continue;
      final polished = ArabicTranslationPolisher.instance
          .polishArabicTranslation(rawTranslated);
      final original = updated[idx];
      updated[idx] = Bubble(
        text: polished.isNotEmpty ? polished : rawTranslated,
        rawEnglishText: original.text,
        box: original.box,
        bgColorHex: original.bgColorHex,
        textColorHex: original.textColorHex,
      );
    }
    return updated;
  }

  /// Scripts whose bubbles must be translated to Arabic. Latin, Japanese
  /// (kana + CJK) and Korean (hangul + CJK); Arabic itself is not listed, so a
  /// translated bubble always passes the completeness check.
  static final RegExp _translatableScript = RegExp(
    r'[A-Za-z\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af]',
  );

  static bool _hasTranslatableText(Bubble bubble) =>
      _translatableScript.hasMatch(bubble.text);

  /// Whether a page result is final enough to display and cache from storage.
  /// A zero-size result is the failure sentinel. Every bubble must either carry
  /// its translated original (`rawEnglishText`) or have no letters at all — an
  /// untranslated Japanese/Korean bubble left as-is is an incomplete page that
  /// must be retried, never frozen in the cache. An empty bubble list is a
  /// legitimately silent page (cover art, spreads) and is complete.
  static bool isCompletePageOcr(PageOcrResult result) {
    if (result.imageWidth <= 0 || result.imageHeight <= 0) return false;
    return result.bubbles.every(
      (bubble) =>
          bubble.rawEnglishText != null || !_hasTranslatableText(bubble),
    );
  }

  /// Recognizes speech bubbles on a manga page and translates them to Arabic.
  /// Checks local SQLite cache first, then local ONNX detector+recognizer packs
  /// if installed, falling back gracefully to native ML Kit OCR.
  Future<PageOcrResult> processAndTranslatePage({
    required String unitId,
    required int pageIndex,
    required Uint8List imageBytes,
    String? seriesOrigin,
    String? chapterLanguage,
    String? seriesId,
    String? dbPath,
    bool isPrefetch = false,
    bool forceRefresh = false,
  }) async {
    // Skip chapters already in Arabic — never overlay OCR on Arabic scans.
    if (_normalizeChapterLanguage(chapterLanguage) == 'ar') {
      return PageOcrResult(
        pageIndex: pageIndex,
        imageWidth: 1,
        imageHeight: 1,
        bubbles: const [],
      );
    }

    // 1. Check cache unless explicitly force-refreshing (e.g. "Re-translate page").
    if (!forceRefresh && _repository != null) {
      final cached = await _repository.getPageOcr(unitId, pageIndex);
      if (cached != null && isCompletePageOcr(cached)) return cached;
    }

    // Deduplicate concurrent visible + prefetch requests for the exact same page.
    final pageKey = '$unitId:$pageIndex';
    if (!forceRefresh) {
      final existing = _inFlightPages[pageKey];
      if (existing != null) return existing;
    }

    // Active visible pages preempt stale queued background prefetches.
    final myToken = isPrefetch ? _activeDemandToken : ++_activeDemandToken;
    final previous = _serialTail;
    final done = Completer<void>();
    _serialTail = done.future;

    Future<PageOcrResult> run() async {
      await previous.catchError((_) {});
      try {
        if (isPrefetch) {
          if (myToken != _activeDemandToken) {
            return PageOcrResult(
              pageIndex: pageIndex,
              imageWidth: 0,
              imageHeight: 0,
              bubbles: const [],
            );
          }
          final lastTps = LocalLlmClient.lastTokensPerSecond;
          if (lastTps != null && lastTps < 6.0) {
            return PageOcrResult(
              pageIndex: pageIndex,
              imageWidth: 0,
              imageHeight: 0,
              bubbles: const [],
            );
          }
          final runtime = await _localLlm.runtimeInfo();
          if (!runtime.canPrefetch) {
            return PageOcrResult(
              pageIndex: pageIndex,
              imageWidth: 0,
              imageHeight: 0,
              bubbles: const [],
            );
          }
        }
        return await _processAndTranslatePageSerial(
          unitId: unitId,
          pageIndex: pageIndex,
          imageBytes: imageBytes,
          seriesOrigin: seriesOrigin,
          chapterLanguage: chapterLanguage,
          seriesId: seriesId,
          dbPath: dbPath,
        );
      } finally {
        if (!done.isCompleted) done.complete();
      }
    }

    late final Future<PageOcrResult> future;
    future = run().whenComplete(() {
      if (identical(_inFlightPages[pageKey], future)) {
        _inFlightPages.remove(pageKey);
      }
    });
    _inFlightPages[pageKey] = future;
    return future;
  }

  Future<PageOcrResult> _processAndTranslatePageSerial({
    required String unitId,
    required int pageIndex,
    required Uint8List imageBytes,
    String? seriesOrigin,
    String? chapterLanguage,
    String? seriesId,
    String? dbPath,
  }) async {
    int width = 0;
    int height = 0;
    List<Bubble> rawBubbles = const <Bubble>[];

    // Query installed neural packs once for both OCR and local llama.cpp translation.
    final installed = await _neuralClient.listInstalledModels();
    final installedIds = installed
        .map((m) => m['id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet();

    // 2a. Prefer local ONNX detector + recognizer when a local GGUF LLM is
    // installed (high-accuracy pipeline) or for explicit JA/KO/ZH raw chapters.
    final scriptHintForRouting = _scriptHintForOrigin(
      seriesOrigin,
      chapterLanguage: chapterLanguage,
    );
    final hasLocalLlmForRouting =
        LocalLlmClient.pickInstalledModel(installedIds) != null;
    final useOnnxOcr =
        hasLocalLlmForRouting ||
        scriptHintForRouting == 'ja' ||
        scriptHintForRouting == 'ko' ||
        scriptHintForRouting == 'zh';
    final onnxResult = useOnnxOcr
        ? await _tryOnnxRecognizePage(
            imageBytes,
            seriesOrigin,
            installedIds,
            chapterLanguage: chapterLanguage,
          )
        : null;
    if (onnxResult != null) {
      width = onnxResult.$1;
      height = onnxResult.$2;
      rawBubbles = onnxResult.$3;
    } else {
      // 2b. Fallback to native ML Kit OCR (with optional script hint for EN/JA/KO/ZH).
      final scriptHint = _scriptHintForOrigin(
        seriesOrigin,
        chapterLanguage: chapterLanguage,
      );
      Map<Object?, Object?>? ocrData;
      try {
        ocrData = await _channel.invokeMethod<Map<Object?, Object?>>(
          'recognizeBubbles',
          {'bytes': imageBytes, if (scriptHint != null) 'script': scriptHint},
        );
      } catch (_) {
        ocrData = null;
      }

      if (ocrData == null) {
        return PageOcrResult(
          pageIndex: pageIndex,
          imageWidth: 0,
          imageHeight: 0,
          bubbles: const [],
        );
      }

      // Native reports whether recognition actually ran. A zero-size result
      // is the failure sentinel: callers keep the original page, show Retry,
      // and never persist it as "this page has no dialogue".
      final ok = ocrData['ok'] as bool? ?? true;
      if (!ok) {
        return PageOcrResult(
          pageIndex: pageIndex,
          imageWidth: 0,
          imageHeight: 0,
          bubbles: const [],
        );
      }

      width = (ocrData['width'] as num?)?.toInt() ?? 0;
      height = (ocrData['height'] as num?)?.toInt() ?? 0;
      final rawBubblesList =
          (ocrData['bubbles'] as List<Object?>? ?? const <Object?>[]);

      rawBubbles = rawBubblesList.whereType<Map<Object?, Object?>>().map((
        Map<Object?, Object?> map,
      ) {
        final m = Map<String, dynamic>.from(map);
        return Bubble.fromJson(m);
      }).toList();
    }

    // Drop scanlator watermarks / URLs before translation so they never pollute
    // LLM prompts or prevent the page from caching as complete.
    rawBubbles = rawBubbles
        .where((b) => !pipeline.isWatermarkOrUrl(b.text))
        .toList(growable: false);

    // 3a. Translate page offline in one context-aware llama.cpp batch when a GGUF pack is installed.
    final llmBubbles = await _tryLocalLlmTranslateBubbles(
      rawBubbles: rawBubbles,
      installedIds: installedIds,
      seriesOrigin: seriesOrigin,
      seriesId: seriesId,
      dbPath: dbPath,
    );

    // 3b. Only run ML Kit fallback when NO local GGUF translator is installed.
    // Otherwise ML Kit en->ar silently transliterates non-English Latin (e.g.
    // Indonesian) into unreadable Arabic gibberish and freezes it in SQLite!
    final hasLocalLlm = LocalLlmClient.pickInstalledModel(installedIds) != null;
    final needsFallback =
        !hasLocalLlm &&
        llmBubbles.any(
          (b) => b.rawEnglishText == null && _hasTranslatableText(b),
        );
    List<Bubble> translatedBubbles;
    if (!needsFallback) {
      translatedBubbles = llmBubbles;
    } else {
      final fallbackTargets = <Bubble>[];
      final fallbackIdx = <int>[];
      for (var i = 0; i < llmBubbles.length; i++) {
        final b = llmBubbles[i];
        if (b.rawEnglishText == null && _hasTranslatableText(b)) {
          fallbackTargets.add(b);
          fallbackIdx.add(i);
        }
      }
      final fallbackOut = await pipeline.translatePageBubbles(
        fallbackTargets,
        seriesOrigin: seriesOrigin,
      );
      translatedBubbles = List<Bubble>.from(llmBubbles);
      for (var j = 0; j < fallbackIdx.length && j < fallbackOut.length; j++) {
        translatedBubbles[fallbackIdx[j]] = fallbackOut[j];
      }
    }

    final result = PageOcrResult(
      pageIndex: pageIndex,
      imageWidth: width,
      imageHeight: height,
      bubbles: translatedBubbles,
    );

    // 4. Save to SQLite cache only when every translatable bubble was handled.
    // A page translated while the model was still downloading (or offline) must
    // be retried later, not frozen as its source language for every future
    // open. That applies to Japanese and Korean too, not just Latin text.
    final complete = translatedBubbles.every(
      (bubble) =>
          bubble.rawEnglishText != null || !_hasTranslatableText(bubble),
    );
    if (complete) {
      if (_repository != null) {
        await _repository.savePageOcr(unitId, result);
      }
      return result;
    }

    // Partial or failed translation: drop the untranslated bubbles so the
    // original artwork shows through underneath, and do not cache the page.
    final translatedOnly = translatedBubbles
        .where((bubble) => bubble.rawEnglishText != null)
        .toList(growable: false);
    if (translatedOnly.isEmpty && rawBubbles.any(_hasTranslatableText)) {
      // Nothing could be translated at all: report the failure sentinel so the
      // overlay offers Retry instead of silently staying quiet.
      return PageOcrResult(
        pageIndex: pageIndex,
        imageWidth: 0,
        imageHeight: 0,
        bubbles: const [],
      );
    }
    return PageOcrResult(
      pageIndex: pageIndex,
      imageWidth: width,
      imageHeight: height,
      bubbles: translatedOnly,
    );
  }

  /// Checks if an image is an excessively tall webtoon strip requiring slicing.
  Future<bool> shouldSliceWebtoon(Uint8List bytes) async {
    try {
      final res = await _channel.invokeMethod<bool>('shouldSliceWebtoon', {
        'bytes': bytes,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Slices an oversized webtoon strip into 2048px vertical tiles using native BitmapRegionDecoder.
  Future<List<WebtoonSlice>> sliceWebtoon({
    required Uint8List bytes,
    required String pageId,
  }) async {
    try {
      final res = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'sliceWebtoon',
        {'bytes': bytes, 'pageId': pageId},
      );
      if (res == null) return const <WebtoonSlice>[];
      return res
          .map(
            (Map<Object?, Object?> m) =>
                WebtoonSlice.fromMap(Map<String, dynamic>.from(m)),
          )
          .where((slice) => slice.filePath.isNotEmpty && slice.height > 0)
          .toList();
    } catch (_) {
      return const <WebtoonSlice>[];
    }
  }
}
