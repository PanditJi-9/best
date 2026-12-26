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
/// Uses local ONNX detector + recognizer packs when installed on device,
/// falling back gracefully to ML Kit OCR otherwise.
class OcrClient {
  OcrClient({LibraryRepository? repository, NeuralEngineClient? neuralClient})
    : _repository = repository,
      _neuralClient = neuralClient ?? const NeuralEngineClient();

  final LibraryRepository? _repository;
  final NeuralEngineClient _neuralClient;
  static const MethodChannel _channel = MethodChannel('app.best/ocr');

  late final MangaTranslationPipeline pipeline = MangaTranslationPipeline(
    rawTranslator: translateText,
  );

  static String? _scriptHintForOrigin(String? origin) {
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
    return null;
  }

  static String _detectScript(String text) {
    if (RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF]').hasMatch(text)) return 'ja';
    if (RegExp(r'[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F]').hasMatch(text)) {
      return 'ko';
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
  /// and downloads every one so Japanese and Korean chapters work offline too.
  static const List<String> supportedModelLanguages = <String>['en', 'ja', 'ko'];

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
  ) async {
    try {
      final installed = await _neuralClient.listInstalledModels();
      final ids = installed.map((m) => m['id']?.toString() ?? '').toSet();
      if (!ids.contains('ogkalu-rtdetr-v4s-int8')) return null;

      final hint = _scriptHintForOrigin(seriesOrigin);
      final recCandidates = switch (hint) {
        'ja' => const [
          'ppocr-v6-manga-rec-fp16',
          'ppocr-v5-en-rec',
          'ppocr-v5-ko-rec',
        ],
        'ko' => const [
          'ppocr-v5-ko-rec',
          'ppocr-v6-manga-rec-fp16',
          'ppocr-v5-en-rec',
        ],
        _ => const [
          'ppocr-v5-en-rec',
          'ppocr-v6-manga-rec-fp16',
          'ppocr-v5-ko-rec',
        ],
      };
      String? recModelId;
      for (final cand in recCandidates) {
        if (ids.contains(cand)) {
          recModelId = cand;
          break;
        }
      }
      if (recModelId == null) return null;

      final detected = await _neuralClient.detectRegions(bytes: imageBytes);
      if (detected == null ||
          detected.width <= 0 ||
          detected.height <= 0 ||
          detected.regions.isEmpty) {
        return null;
      }

      var textRegions = detected.regions
          .where(
            (r) =>
                r.category == 'text_inside_bubble' ||
                r.category == 'text_outside_bubble',
          )
          .toList(growable: false);
      if (textRegions.isEmpty) {
        textRegions = detected.regions
            .where((r) => r.category == 'bubble')
            .toList(growable: false);
      }
      if (textRegions.isEmpty) return null;

      final byId = <String, NeuralDetectedRegion>{
        for (final r in textRegions) r.regionId: r,
      };
      final sorted = BestRustBridge.instance.neuralSortOrder(
        regions: textRegions.map((r) => r.toSortMap()).toList(growable: false),
        direction: _readingDirectionForOrigin(seriesOrigin),
      );

      final bubbles = <Bubble>[];
      for (final entry in sorted) {
        final id = entry['region_id']?.toString() ?? '';
        final reg = byId[id];
        if (reg == null) continue;
        final rec = await _neuralClient.recognizeRegion(
          bytes: imageBytes,
          modelId: recModelId,
          crop: <String, int>{
            'left': reg.left.floor().clamp(0, detected.width),
            'top': reg.top.floor().clamp(0, detected.height),
            'width': reg.width.ceil().clamp(1, detected.width),
            'height': reg.height.ceil().clamp(1, detected.height),
          },
        );
        final text = rec?.text.trim() ?? '';
        if (text.isEmpty) continue;
        bubbles.add(
          Bubble(
            text: text,
            box: BoundingBox(
              left: reg.left,
              top: reg.top,
              width: reg.width,
              height: reg.height,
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
      (bubble) => bubble.rawEnglishText != null || !_hasTranslatableText(bubble),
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
  }) async {
    // 1. Check cache. Older builds cached partially translated pages whose
    // Japanese/Korean bubbles were left untranslated; those are ignored and
    // regenerated instead of being shown forever.
    if (_repository != null) {
      final cached = await _repository.getPageOcr(unitId, pageIndex);
      // A page can legitimately contain no speech bubbles. Caching that empty
      // result is what keeps cover art and silent spreads from being sent
      // through OCR again on every rebuild.
      if (cached != null && isCompletePageOcr(cached)) return cached;
    }

    int width = 0;
    int height = 0;
    List<Bubble> rawBubbles = const <Bubble>[];

    // 2a. Prefer local ONNX detector + recognizer when installed on device.
    final onnxResult = await _tryOnnxRecognizePage(imageBytes, seriesOrigin);
    if (onnxResult != null) {
      width = onnxResult.$1;
      height = onnxResult.$2;
      rawBubbles = onnxResult.$3;
    } else {
      // 2b. Fallback to native ML Kit OCR (with optional script hint for JA/KO/EN).
      final scriptHint = _scriptHintForOrigin(seriesOrigin);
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

    // 3. Run through translation pipeline (dictionaries, name transliteration, translation, polish)
    final translatedBubbles = await pipeline.translatePageBubbles(
      rawBubbles,
      seriesOrigin: seriesOrigin,
    );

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
