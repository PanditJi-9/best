import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../native/best_rust_bridge.dart';

/// How translated Arabic dialogue is composited over a manga/webtoon page.
enum NeuralLayoutMode {
  /// Organic luminance-matched speech bubble overlays (default, reversible).
  overlay,

  /// Bubble-mask assisted cleanup mode (requires optional BubblePop pack).
  bubbleClean,

  /// Full-page cleanup reserved for future local inpainting packs.
  fullClean,

  /// Original untouched scan without translation overlays.
  original;

  String label({required bool arabic}) => switch (this) {
    NeuralLayoutMode.overlay => arabic ? 'طبقة فوق الفقاعة' : 'Overlay',
    NeuralLayoutMode.bubbleClean => arabic ? 'تنظيف الفقاعة' : 'Bubble Clean',
    NeuralLayoutMode.fullClean => arabic ? 'تنظيف كامل' : 'Full Clean',
    NeuralLayoutMode.original => arabic ? 'الأصل' : 'Original',
  };
}

/// Immutable specification for an on-demand neural artifact (never bundled in APK).
@immutable
class NeuralModelSpec {
  const NeuralModelSpec({
    required this.id,
    required this.name,
    required this.nameAr,
    required this.role,
    required this.artifactFilename,
    required this.downloadUrl,
    required this.revision,
    required this.sha256,
    required this.byteSize,
    required this.quantization,
    required this.licenseSpdx,
    required this.licenseTag,
    required this.requiresConsent,
    required this.minRamMb,
    this.dictFilename,
    this.dictUrl,
    this.dictSha256,
    this.dictByteSize = 0,
    this.downloadable = true,
    this.notes,
    this.notesAr,
  });

  final String id;
  final String name;
  final String nameAr;
  final String role;
  final String artifactFilename;
  final String downloadUrl;
  final String revision;
  final String sha256;
  final int byteSize;
  final String quantization;
  final String licenseSpdx;
  final String licenseTag;
  final bool requiresConsent;
  final int minRamMb;
  final String? dictFilename;
  final String? dictUrl;
  final String? dictSha256;
  final int dictByteSize;
  final bool downloadable;
  final String? notes;
  final String? notesAr;

  int get totalBytes => byteSize + dictByteSize;

  String get formattedSize {
    final mb = totalBytes / (1024 * 1024);
    if (mb >= 1024) {
      return '${(mb / 1024).toStringAsFixed(1)} GB';
    }
    return '${mb.toStringAsFixed(1)} MB';
  }
}

/// Verified on-demand model catalog pinned to immutable upstream commit SHAs.
abstract final class NeuralModelCatalog {
  /// Default `SAFE_COMMERCIAL` packs (zero APK bloat, SHA-256 verified at install).
  static const List<NeuralModelSpec> defaultModels = <NeuralModelSpec>[
    NeuralModelSpec(
      id: 'ogkalu-rtdetr-v4s-int8',
      name: 'Comic Text & Bubble Detector (RT-DETR v4-S INT8)',
      nameAr: 'كاشف الفقاعات والنصوص (RT-DETR v4-S INT8)',
      role: 'detector',
      artifactFilename: 'detector-v4-s_int8.onnx',
      downloadUrl: 'https://huggingface.co/ogkalu/comic-text-and-bubble-detector/resolve/43838e758e4a097f7dc42f001ac8c8b79ed6ebe5/detector-v4-s_int8.onnx',
      revision: '43838e758e4a097f7dc42f001ac8c8b79ed6ebe5',
      sha256:
          '39c71e6c7ba356ae14cbfe8033c104d093230cc427b50e6f72f4623f78f2975b',
      byteSize: 11119359,
      quantization: 'INT8',
      licenseSpdx: 'Apache-2.0',
      licenseTag: 'SAFE_COMMERCIAL',
      requiresConsent: false,
      minRamMb: 2048,
      notes: 'Detects bubbles, inside-bubble dialogue, and outside narration/SFX at 640x640.',
      notesAr: 'يكتشف الفقاعات والحوار الداخلي والنصوص الخارجية بدقة 640×640.',
    ),
    NeuralModelSpec(
      id: 'bubble-pop-fp16',
      name: 'BubblePop Segmentation Mask (FP16)',
      nameAr: 'أقنعة تنظيف الفقاعات BubblePop (FP16)',
      role: 'segmenter',
      artifactFilename: 'model_fp16.onnx',
      downloadUrl: 'https://raw.githubusercontent.com/letmutex/bubble-pop/4d061822eb75994f8d9cc9c610d518654a8e4df0/model_fp16.onnx',
      revision: '4d061822eb75994f8d9cc9c610d518654a8e4df0',
      sha256:
          '2c1a2cec608ba68ed1e2326570d47622db5920127bf53a80e713d393c74192d7',
      byteSize: 1904999,
      quantization: 'FP16',
      licenseSpdx: 'Apache-2.0',
      licenseTag: 'SAFE_COMMERCIAL',
      requiresConsent: false,
      minRamMb: 2048,
      notes: 'Outputs independent mask, boundary, and confidence sigmoid channels at 768x1024.',
      notesAr: 'ينتج قنوات القناع والحدود والثقة لتنظيف فقاعات الحوار محلياً.',
    ),
    NeuralModelSpec(
      id: 'pplcnet-textline-ori',
      name: 'PP-LCNet x1.0 Textline Orientation Classifier',
      nameAr: 'مصنف اتجاه سطور النص (PP-LCNet x1.0)',
      role: 'orientation',
      artifactFilename: 'PP-LCNet_x1_0_textline_ori.onnx',
      downloadUrl: 'https://huggingface.co/monkt/paddleocr-onnx/resolve/7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65/preprocessing/textline-orientation/PP-LCNet_x1_0_textline_ori.onnx',
      revision: '7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65',
      sha256:
          '34ec07c0bcd591da2ae6651924a1d8fb85f7ca60ac9a58ac417ecf12a5fc1e1a',
      byteSize: 6774157,
      quantization: 'FP32',
      licenseSpdx: 'Apache-2.0',
      licenseTag: 'SAFE_COMMERCIAL',
      requiresConsent: false,
      minRamMb: 2048,
      notes: 'Classifies horizontal/vertical/rotated textline orientation prior to OCR.',
      notesAr: 'يصنف اتجاه سطور النص أفقياً أو عمودياً أو مقلوباً قبل القراءة.',
    ),
    NeuralModelSpec(
      id: 'ppocr-v5-en-rec',
      name: 'PP-OCRv5 English Recognizer',
      nameAr: 'قارئ النصوص الإنجليزية (PP-OCRv5)',
      role: 'ocr_en',
      artifactFilename: 'rec.onnx',
      downloadUrl: 'https://huggingface.co/monkt/paddleocr-onnx/resolve/7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65/languages/english/rec.onnx',
      revision: '7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65',
      sha256:
          '4e16deb22c4da6468bdca539b2cd3c8687825538b67109177c47d359ab994cd7',
      byteSize: 7830888,
      quantization: 'FP32',
      licenseSpdx: 'Apache-2.0',
      licenseTag: 'SAFE_COMMERCIAL',
      requiresConsent: false,
      minRamMb: 2048,
      dictFilename: 'dict.txt',
      dictUrl: 'https://huggingface.co/monkt/paddleocr-onnx/resolve/7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65/languages/english/dict.txt',
      dictSha256:
          'e025a66d31f327ba0c232e03f407ae8d105e1e709e7ccb3f408aa778c24e70d6',
      dictByteSize: 1416,
      notes: '438-token CTC vocabulary for Latin/English comic lettering.',
      notesAr: 'قاموس CTC من 438 رمزاً لقراءة الحوار الإنجليزي محلياً.',
    ),
    NeuralModelSpec(
      id: 'ppocr-v5-ko-rec',
      name: 'PP-OCRv5 Korean Recognizer',
      nameAr: 'قارئ النصوص الكورية (PP-OCRv5)',
      role: 'ocr_ko',
      artifactFilename: 'rec.onnx',
      downloadUrl: 'https://huggingface.co/monkt/paddleocr-onnx/resolve/7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65/languages/korean/rec.onnx',
      revision: '7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65',
      sha256:
          '322f140154c820fcb83c3d24cfe42c9ec70dd1a1834163306a7338136e4f1eaa',
      byteSize: 13401252,
      quantization: 'FP32',
      licenseSpdx: 'Apache-2.0',
      licenseTag: 'SAFE_COMMERCIAL',
      requiresConsent: false,
      minRamMb: 2048,
      dictFilename: 'dict.txt',
      dictUrl: 'https://huggingface.co/monkt/paddleocr-onnx/resolve/7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65/languages/korean/dict.txt',
      dictSha256:
          'a88071c68c01707489baa79ebe0405b7beb5cca229f4fc94cc3ef992328802d7',
      dictByteSize: 47451,
      notes: '11,947-token CTC vocabulary tuned for Korean Hangul manhwa.',
      notesAr: 'قاموس CTC من 11,947 رمزاً لقراءة المانهوا الكورية.',
    ),
    NeuralModelSpec(
      id: 'ppocr-v5-ar-rec',
      name: 'PP-OCRv5 Arabic Mobile Recognizer',
      nameAr: 'قارئ النصوص العربية (PP-OCRv5)',
      role: 'ocr_rec_ar',
      artifactFilename: 'rec.onnx',
      downloadUrl: 'https://huggingface.co/monkt/paddleocr-onnx/resolve/7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65/languages/arabic/rec.onnx',
      revision: '7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65',
      sha256:
          '7982d371612785238fd99080cff36354deaec84fdc6ff7da9c82af4243fa0c9a',
      byteSize: 8978664,
      quantization: 'FP32',
      licenseSpdx: 'Apache-2.0',
      licenseTag: 'SAFE_COMMERCIAL',
      requiresConsent: false,
      minRamMb: 2048,
      dictFilename: 'dict.txt',
      dictUrl: 'https://huggingface.co/monkt/paddleocr-onnx/resolve/7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65/languages/arabic/dict.txt',
      dictSha256:
          '637c27c88512c22089bef927b34ada08f748dc132ac70facd68d8202384c2726',
      dictByteSize: 405,
      notes: '161-line Arabic CTC vocabulary for verifying and reading Arabic lettering.',
      notesAr: 'قاموس CTC عربي من 161 سطراً لقراءة النصوص العربية محلياً.',
    ),
    NeuralModelSpec(
      id: 'qwen3.5-2b-q4km-gguf',
      name: 'Qwen 3.5 2B Local Translator (Q4_K_M GGUF)',
      nameAr: 'مترجم الذكاء الاصطناعي المحلي Qwen 3.5 2B',
      role: 'llm_local_q4',
      artifactFilename: 'Qwen_Qwen3.5-2B-Q4_K_M.gguf',
      downloadUrl: 'https://huggingface.co/bartowski/Qwen_Qwen3.5-2B-GGUF/resolve/7d26695454df6de5fbcce2e58681e62dae06ce43/Qwen_Qwen3.5-2B-Q4_K_M.gguf',
      revision: '7d26695454df6de5fbcce2e58681e62dae06ce43',
      sha256:
          '57a1085840f497d764a7fc5d346922dbde961efb54cc792ea81d694fd846a1d8',
      byteSize: 1396198496,
      quantization: 'Q4_K_M',
      licenseSpdx: 'Apache-2.0',
      licenseTag: 'SAFE_COMMERCIAL',
      requiresConsent: false,
      minRamMb: 4096,
      notes: '100% offline, zero API key, unlimited context-aware comic translation via llama.cpp (arm64-v8a).',
      notesAr: 'ترجمة مانجا ومانهوا احترافية بدون API أو حدود استهلاك، 100% على جهازك عبر llama.cpp.',
    ),
    NeuralModelSpec(
      id: 'qwen3-1.7b-q8_0-gguf',
      name: 'Qwen 3 1.7B Local Translator (Q8_0 GGUF)',
      nameAr: 'مترجم محلي عالي الدقة Qwen 3 1.7B (Q8_0)',
      role: 'llm_local_q8',
      artifactFilename: 'Qwen3-1.7B-Q8_0.gguf',
      downloadUrl: 'https://huggingface.co/Qwen/Qwen3-1.7B-GGUF/resolve/90862c4b9d2787eaed51d12237eafdfe7c5f6077/Qwen3-1.7B-Q8_0.gguf',
      revision: '90862c4b9d2787eaed51d12237eafdfe7c5f6077',
      sha256:
          '061b54daade076b5d3362dac252678d17da8c68f07560be70818cace6590cb1a',
      byteSize: 1834426016,
      quantization: 'Q8_0',
      licenseSpdx: 'Apache-2.0',
      licenseTag: 'SAFE_COMMERCIAL',
      requiresConsent: false,
      minRamMb: 6144,
      notes: 'Higher-precision 8-bit local translator for 6GB+ RAM arm64 devices. Zero API keys.',
      notesAr: 'نسخة 8-bit بدقة أعلى للأجهزة بذاكرة 6 جيجابايت فأكثر. بدون أي مفاتيح API.',
    ),
  ];

  /// Optional `CHECK_MODEL_LICENSE` packs shown in a separate consent-gated section.
  static const List<NeuralModelSpec> consentGatedModels = <NeuralModelSpec>[
    NeuralModelSpec(
      id: 'ppocr-v6-manga-det-fp32',
      name: 'PP-OCRv6 Manga Detector (FP32 — CPU-safe)',
      nameAr: 'كاشف المانجا PP-OCRv6 (FP32 — آمن للمعالج)',
      role: 'detector_pass2_manga_fp32',
      artifactFilename: 'manga_det.onnx',
      downloadUrl: 'https://huggingface.co/Kellenok/PP-OCRv6_manga/resolve/d65838996a00ef6b1c73ca3a700d7a8c5fbbef8a/det/manga_det.onnx',
      revision: 'd65838996a00ef6b1c73ca3a700d7a8c5fbbef8a',
      sha256:
          '97c434ae8deaad83513fb132b605d5085a3af8ffac2cb15e2aa096815c206172',
      byteSize: 1816958,
      quantization: 'FP32',
      licenseSpdx: 'Apache-2.0 (Manga109-s training dataset caveat)',
      licenseTag: 'CHECK_MODEL_LICENSE',
      requiresConsent: true,
      minRamMb: 2048,
      notes: 'Trained on hal-utokyo/Manga109-s (academic/non-commercial dataset terms). FP32 CPU-safe alternative avoiding FP16 overflow on ARM64.',
      notesAr: 'مُدرّب على بيانات Manga109-s (شروط أكاديمية/غير تجارية). نسخة FP32 آمنة لمعالجات ARM64 لتفادي أخطاء FP16.',
    ),
    NeuralModelSpec(
      id: 'ppocr-v6-manga-rec-fp16',
      name: 'PP-OCRv6 Manga Japanese Recognizer (FP16)',
      nameAr: 'قارئ المانجا اليابانية PP-OCRv6 (FP16)',
      role: 'ocr_ja',
      artifactFilename: 'manga_rec_fp16.onnx',
      downloadUrl: 'https://huggingface.co/Kellenok/PP-OCRv6_manga/resolve/d65838996a00ef6b1c73ca3a700d7a8c5fbbef8a/rec/manga_rec_fp16.onnx',
      revision: 'd65838996a00ef6b1c73ca3a700d7a8c5fbbef8a',
      sha256:
          'ecf4156045b2e87d45158768852afeb210c5f2e8fc4dbfdb4bb4e5836b136c8d',
      byteSize: 10715828,
      quantization: 'FP16',
      licenseSpdx: 'Apache-2.0 (Manga109-s training dataset caveat)',
      licenseTag: 'CHECK_MODEL_LICENSE',
      requiresConsent: true,
      minRamMb: 2048,
      dictFilename: 'ppocrv6_dict.txt',
      dictUrl: 'https://huggingface.co/Kellenok/PP-OCRv6_manga/resolve/d65838996a00ef6b1c73ca3a700d7a8c5fbbef8a/ppocrv6_dict.txt',
      dictSha256:
          '4f0f8971ecb95e3a4d278985d6eaac154413e81fda0b4c941db17389580e9e9b',
      dictByteSize: 76327,
      notes: 'Community fine-tune on manga lettering (19,055 tokens). Verify upstream dataset and license terms before commercial redistribution.',
      notesAr: 'نموذج مجتمعي مخصص للمانجا اليابانية (19,055 رمزاً). يُرجى مراجعة شروط الترخيص وبيانات التدريب قبل التثبيت.',
    ),
    NeuralModelSpec(
      id: 'tiny-manga-ocr-small-int8',
      name: 'Tiny Manga OCR Small (INT8 Encoder/Decoder)',
      nameAr: 'قارئ المانجا الخفيف Tiny Manga OCR (INT8)',
      role: 'ocr_ja_fallback',
      artifactFilename: 'encoder_quantized.onnx',
      downloadUrl: '',
      revision: '623e12e62883fc7be1e4ec223ffec170b1ce7844',
      sha256: '',
      byteSize: 11131957,
      quantization: 'INT8',
      licenseSpdx: 'Apache-2.0 (Manga109-s training dataset caveat)',
      licenseTag: 'CHECK_MODEL_LICENSE',
      requiresConsent: true,
      minRamMb: 3072,
      downloadable: false,
      notes: 'Uses paired encoder/decoder ONNX weights plus vocab.json. Requires explicit license/dataset review and paired-pack runner support.',
      notesAr: 'يتكون من ملفّي تشفير وفك تشفير مع ملف مفردات. يتطلب مراجعة الترخيص ودعم الحزم المتعددة.',
    ),
    NeuralModelSpec(
      id: 'hy-mt1.5-1.8b-q4km-gguf',
      name: 'HY-MT1.5 1.8B Translation Specialist (Q4_K_M GGUF)',
      nameAr: 'متخصص الترجمة الاحترافي HY-MT1.5 1.8B',
      role: 'llm_local_translation',
      artifactFilename: 'HY-MT1.5-1.8B-Q4_K_M.gguf',
      downloadUrl: 'https://huggingface.co/tencent/HY-MT1.5-1.8B-GGUF/resolve/265b2e615a7dc9b06c435dc878829ad99a512ba2/HY-MT1.5-1.8B-Q4_K_M.gguf',
      revision: '265b2e615a7dc9b06c435dc878829ad99a512ba2',
      sha256:
          '4383ac0c3c8e476de98ff979c2a3f069f8c4fb385e7860cf2d28da896cc477c7',
      byteSize: 1133080512,
      quantization: 'Q4_K_M',
      licenseSpdx: 'Tencent-Hunyuan-Community-License',
      licenseTag: 'CHECK_MODEL_LICENSE',
      requiresConsent: true,
      minRamMb: 4096,
      notes: 'Dedicated 33-language translator with glossary & context support (ar/ja/ko/zh/en). Territory exclusions apply (EU/UK/KR). 100% offline via llama.cpp.',
      notesAr: 'نموذج متخصص للترجمة بـ 33 لغة مع دعم المسرد والسياق (عربي/ياباني/كوري/صيني/إنجليزي). يخضع لرخصة Tencent Hunyuan (قيود إقليمية: EU/UK/KR). محلي بالكامل بدون API.',
    ),
    NeuralModelSpec(
      id: 'translategemma-4b-it',
      name: 'TranslateGemma 4B IT (Optional Local LLM)',
      nameAr: 'نموذج الترجمة المحلي TranslateGemma 4B',
      role: 'llm_local',
      artifactFilename: 'translategemma-4b-it.gguf',
      downloadUrl: '',
      revision: '10042cb0e6e7fdce748996a71dc3dc432a4e0c89',
      sha256: '',
      byteSize: 2555505213,
      quantization: 'Q4_K_M',
      licenseSpdx: 'Gemma-Terms-of-Use',
      licenseTag: 'CHECK_MODEL_LICENSE',
      requiresConsent: true,
      minRamMb: 8192,
      downloadable: false,
      notes: 'Governed by Google Gemma Terms of Use (prohibited-use policy applies). Not bundled; gated to >=8 GB RAM devices once local GGUF runtime lands.',
      notesAr: 'يخضع لشروط استخدام Google Gemma. غير مدمج ويتطلب ذاكرة 8 جيجابايت فأكثر عند تفعيل محرك GGUF.',
    ),
  ];

  static List<NeuralModelSpec> get all => <NeuralModelSpec>[
    ...defaultModels,
    ...consentGatedModels,
  ];

  /// Preferred order for local `llama.cpp` GGUF translation models (offline, zero API).
  static const List<String> localLlmPriority = <String>[
    'hy-mt1.5-1.8b-q4km-gguf',
    'qwen3.5-2b-q4km-gguf',
    'qwen3-1.7b-q8_0-gguf',
  ];

  /// Recommended 1-tap `SAFE_COMMERCIAL` offline pack IDs for pro OCR + translation.
  static List<String> proOfflinePackIds({bool includeKorean = true}) =>
      <String>[
        'ogkalu-rtdetr-v4s-int8',
        'pplcnet-textline-ori',
        'ppocr-v5-en-rec',
        if (includeKorean) 'ppocr-v5-ko-rec',
        'qwen3.5-2b-q4km-gguf',
      ];

  static NeuralModelSpec? byId(String id) {
    for (final spec in all) {
      if (spec.id == id) return spec;
    }
    return null;
  }
}

/// Snapshot of the native ONNX Runtime host state.
@immutable
class NeuralRuntimeInfo {
  const NeuralRuntimeInfo({
    required this.available,
    required this.ortVersion,
    required this.loadedSessions,
    required this.modelsDir,
    required this.freeBytes,
    required this.installedCount,
  });

  final bool available;
  final String ortVersion;
  final List<String> loadedSessions;
  final String modelsDir;
  final int freeBytes;
  final int installedCount;

  String get formattedFreeSpace {
    final mb = freeBytes / (1024 * 1024);
    if (mb >= 1024) {
      return '${(mb / 1024).toStringAsFixed(1)} GB';
    }
    return '${mb.toStringAsFixed(0)} MB';
  }

  factory NeuralRuntimeInfo.unavailable() => const NeuralRuntimeInfo(
    available: false,
    ortVersion: 'unavailable',
    loadedSessions: <String>[],
    modelsDir: '',
    freeBytes: 0,
    installedCount: 0,
  );

  factory NeuralRuntimeInfo.fromMap(Map<Object?, Object?> map) =>
      NeuralRuntimeInfo(
        available: map['available'] == true,
        ortVersion: map['ortVersion']?.toString() ?? 'unknown',
        loadedSessions: (map['loadedSessions'] as List<Object?>? ?? const [])
            .map((Object? e) => e.toString())
            .toList(growable: false),
        modelsDir: map['modelsDir']?.toString() ?? '',
        freeBytes: (map['freeBytes'] as num?)?.toInt() ?? 0,
        installedCount: (map['installedCount'] as num?)?.toInt() ?? 0,
      );
}

/// One detected comic text/bubble region returned by native RT-DETR v4-S INT8.
@immutable
class NeuralDetectedRegion {
  const NeuralDetectedRegion({
    required this.regionId,
    required this.category,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.confidence,
    this.text = '',
    this.bgColorHex,
    this.textColorHex,
  });

  final String regionId;
  final String category;
  final double left;
  final double top;
  final double width;
  final double height;
  final double confidence;
  final String text;
  final String? bgColorHex;
  final String? textColorHex;

  Map<String, dynamic> toSortMap() => <String, dynamic>{
    'region_id': regionId,
    'category': category,
    'rect': <String, double>{'x': left, 'y': top, 'w': width, 'h': height},
    'confidence': confidence,
    'is_vertical': height > width * 1.25,
  };

  factory NeuralDetectedRegion.fromMap(Map<Object?, Object?> map) {
    final box = map['box'] as Map<Object?, Object?>? ?? const {};
    return NeuralDetectedRegion(
      regionId: map['regionId']?.toString() ?? '',
      category: map['category']?.toString() ?? 'text_inside_bubble',
      left: (box['left'] as num?)?.toDouble() ?? 0.0,
      top: (box['top'] as num?)?.toDouble() ?? 0.0,
      width: (box['width'] as num?)?.toDouble() ?? 0.0,
      height: (box['height'] as num?)?.toDouble() ?? 0.0,
      confidence: (map['confidence'] as num?)?.toDouble() ?? 0.0,
      text: map['text']?.toString() ?? '',
      bgColorHex: map['bgColorHex'] as String?,
      textColorHex: map['textColorHex'] as String?,
    );
  }
}

/// Detection result from `detectRegions`.
@immutable
class NeuralDetectionResult {
  const NeuralDetectionResult({
    required this.width,
    required this.height,
    required this.timeMs,
    required this.regions,
  });

  final int width;
  final int height;
  final int timeMs;
  final List<NeuralDetectedRegion> regions;
}

/// Recognition result from `recognizeRegion`.
@immutable
class NeuralRecognitionResult {
  const NeuralRecognitionResult({
    required this.text,
    required this.confidence,
    required this.timeMs,
    required this.modelId,
  });

  final String text;
  final double confidence;
  final int timeMs;
  final String modelId;
}

/// Progress event emitted while downloading an on-demand model artifact.
@immutable
class NeuralDownloadProgress {
  const NeuralDownloadProgress({
    required this.id,
    required this.filename,
    required this.downloadedBytes,
    required this.totalBytes,
    required this.percent,
    required this.bytesPerSec,
  });

  final String id;
  final String filename;
  final int downloadedBytes;
  final int totalBytes;
  final double percent;
  final int bytesPerSec;

  double get downloadedMb => downloadedBytes / (1024 * 1024);
  double get totalMb => totalBytes / (1024 * 1024);
  double get speedMbPerSec => bytesPerSec / (1024 * 1024);

  factory NeuralDownloadProgress.fromMap(Map<Object?, Object?> map) =>
      NeuralDownloadProgress(
        id: map['id']?.toString() ?? '',
        filename: map['filename']?.toString() ?? '',
        downloadedBytes: (map['downloadedBytes'] as num?)?.toInt() ?? 0,
        totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
        percent: (map['percent'] as num?)?.toDouble() ?? -1.0,
        bytesPerSec: (map['bytesPerSec'] as num?)?.toInt() ?? 0,
      );
}

/// Dart client wrapping native `MethodChannel('app.best/neural')`.
class NeuralEngineClient {
  const NeuralEngineClient({MethodChannel? channel})
    : _channel = channel ?? _defaultChannel;

  static const MethodChannel _defaultChannel = MethodChannel('app.best/neural');
  static const EventChannel _progressChannel = EventChannel(
    'app.best/neural/progress',
  );
  final MethodChannel _channel;

  /// Broadcast stream of live byte-level download progress for model packs.
  Stream<NeuralDownloadProgress> downloadProgress() => _progressChannel
      .receiveBroadcastStream()
      .where((event) => event is Map)
      .map(
        (event) =>
            NeuralDownloadProgress.fromMap(event as Map<Object?, Object?>),
      );

  Future<NeuralRuntimeInfo> runtimeInfo() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'runtimeInfo',
      );
      if (raw == null) return NeuralRuntimeInfo.unavailable();
      return NeuralRuntimeInfo.fromMap(raw);
    } catch (_) {
      return NeuralRuntimeInfo.unavailable();
    }
  }

  /// Downloads and SHA-256 verifies a model pack (plus its companion CTC dict if any).
  Future<Map<String, dynamic>> downloadModel(NeuralModelSpec spec) async {
    if (!spec.downloadable || spec.downloadUrl.isEmpty || spec.sha256.isEmpty) {
      throw StateError('Model `${spec.id}` is not downloadable yet.');
    }
    final mainRes = await _channel.invokeMethod<Map<Object?, Object?>>(
      'downloadModel',
      <String, Object>{
        'id': spec.id,
        'url': spec.downloadUrl,
        'sha256': spec.sha256,
        'filename': spec.artifactFilename,
      },
    );
    if (spec.dictUrl != null &&
        spec.dictSha256 != null &&
        spec.dictFilename != null) {
      try {
        await _channel.invokeMethod<Map<Object?, Object?>>(
          'downloadModel',
          <String, Object>{
            'id': spec.id,
            'url': spec.dictUrl!,
            'sha256': spec.dictSha256!,
            'filename': spec.dictFilename!,
          },
        );
      } catch (_) {
        await deleteModel(spec.id);
        rethrow;
      }
    }
    return Map<String, dynamic>.from(mainRes ?? const <Object?, Object?>{});
  }

  /// Verifies an installed model file (and companion dict if present) against SHA-256.
  Future<Map<String, dynamic>> verifyModel(NeuralModelSpec spec) async {
    final mainRaw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'verifyModel',
      <String, Object>{
        'id': spec.id,
        'filename': spec.artifactFilename,
        'sha256': spec.sha256,
      },
    );
    final result = Map<String, dynamic>.from(
      mainRaw ?? const <Object?, Object?>{},
    );
    if (result['valid'] == true &&
        spec.dictFilename != null &&
        spec.dictSha256 != null) {
      final dictRaw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'verifyModel',
        <String, Object>{
          'id': spec.id,
          'filename': spec.dictFilename!,
          'sha256': spec.dictSha256!,
        },
      );
      if (dictRaw == null || dictRaw['valid'] != true) {
        result['valid'] = false;
        result['dictValid'] = false;
      } else {
        result['dictValid'] = true;
      }
    }
    return result;
  }

  Future<bool> deleteModel(String modelId) async {
    try {
      return await _channel.invokeMethod<bool>('deleteModel', <String, Object>{
            'id': modelId,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> listInstalledModels() async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'listInstalledModels',
      );
      if (raw == null) return const <Map<String, dynamic>>[];
      return raw
          .map((Map<Object?, Object?> m) => Map<String, dynamic>.from(m))
          .toList(growable: false);
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  Future<bool> isInstalled(String modelId) async {
    final installed = await listInstalledModels();
    return installed.any((m) => m['id'] == modelId);
  }

  Future<bool> unloadAll() async {
    try {
      return await _channel.invokeMethod<bool>('unloadAll') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<NeuralDetectionResult?> detectRegions({
    required Uint8List bytes,
    String modelId = 'ogkalu-rtdetr-v4s-int8',
    double confThreshold = 0.35,
  }) async {
    final spec = NeuralModelCatalog.byId(modelId);
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'detectRegions',
      <String, Object>{
        'bytes': bytes,
        'modelId': modelId,
        if (spec != null) 'filename': spec.artifactFilename,
        'confThreshold': confThreshold,
      },
    );
    if (raw == null) return null;
    final list = raw['regions'] as List<Object?>? ?? const <Object?>[];
    return NeuralDetectionResult(
      width: (raw['width'] as num?)?.toInt() ?? 0,
      height: (raw['height'] as num?)?.toInt() ?? 0,
      timeMs: (raw['timeMs'] as num?)?.toInt() ?? 0,
      regions: list
          .whereType<Map<Object?, Object?>>()
          .map(NeuralDetectedRegion.fromMap)
          .toList(growable: false),
    );
  }

  Future<NeuralRecognitionResult?> recognizeRegion({
    required Uint8List bytes,
    required String modelId,
    String? dictPath,
    Map<String, int>? crop,
    bool splitLines = true,
    String? script,
    bool autoRotate = true,
  }) async {
    final spec = NeuralModelCatalog.byId(modelId);
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'recognizeRegion',
      <String, Object>{
        'bytes': bytes,
        'modelId': modelId,
        if (spec != null) 'filename': spec.artifactFilename,
        if (dictPath != null && dictPath.isNotEmpty) 'dictPath': dictPath,
        if (spec?.dictFilename != null &&
            (dictPath == null || dictPath.isEmpty))
          'dictPath': spec!.dictFilename!,
        if (crop != null) 'crop': crop,
        'splitLines': splitLines,
        if (script != null && script.isNotEmpty) 'script': script,
        'autoRotate': autoRotate,
      },
    );
    if (raw == null) return null;
    return NeuralRecognitionResult(
      text: raw['text']?.toString() ?? '',
      confidence: (raw['confidence'] as num?)?.toDouble() ?? 0.0,
      timeMs: (raw['timeMs'] as num?)?.toInt() ?? 0,
      modelId: raw['modelId']?.toString() ?? modelId,
    );
  }

  Future<Map<String, dynamic>?> segmentBubble({
    required Uint8List bytes,
    String modelId = 'bubble-pop-fp16',
  }) async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'segmentBubble',
      <String, Object>{'bytes': bytes, 'modelId': modelId},
    );
    if (raw == null) return null;
    return Map<String, dynamic>.from(raw);
  }
}

/// Explicit BYOK OpenAI-compatible translation client.
/// Never silently uploads text, never logs API keys, and enforces strict
/// region_id preservation via `BestRustBridge.neuralValidateTranslation`.
class CloudTranslationClient {
  CloudTranslationClient({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;

  static bool _isAllowedEndpoint(Uri uri) {
    if (uri.scheme == 'https' && uri.host.isNotEmpty) return true;
    if (uri.scheme == 'http' &&
        (uri.host == '127.0.0.1' || uri.host == 'localhost')) {
      return true;
    }
    return false;
  }

  static String _stripCodeFences(String raw) {
    var trimmed = raw.trim();
    if (trimmed.startsWith('```')) {
      final firstNewline = trimmed.indexOf('\n');
      if (firstNewline >= 0) {
        trimmed = trimmed.substring(firstNewline + 1);
      }
      if (trimmed.endsWith('```')) {
        trimmed = trimmed.substring(0, trimmed.length - 3);
      }
    }
    return trimmed.trim();
  }

  String _sanitizeError(Object error, String apiKey) {
    var msg = BestRustBridge.instance.scrubSecrets(error.toString());
    if (apiKey.isNotEmpty) {
      msg = msg.replaceAll(apiKey, '[REDACTED]');
    }
    return msg;
  }

  /// Translates ordered regions into Arabic (or `targetLang`) using a user-supplied
  /// OpenAI-compatible `/v1/chat/completions` endpoint.
  Future<List<Map<String, dynamic>>> translateRegions({
    required bool userConsentedText,
    required String endpointUrl,
    required String model,
    required String apiKey,
    required String sourceLang,
    required List<Map<String, dynamic>> inputRegions,
    String targetLang = 'ar',
    String storyContext = '',
    Map<String, String> glossary = const <String, String>{},
    List<Map<String, dynamic>> characters = const <Map<String, dynamic>>[],
    String style = 'simplified_arabic',
    String honorificPolicy = 'preserve',
    String sfxPolicy = 'translate_inline',
    int maxContextChars = 1200,
  }) async {
    if (!userConsentedText) {
      throw StateError(
        'Cloud translation blocked: explicit user text-upload consent is required.',
      );
    }
    final trimmedEndpoint = endpointUrl.trim();
    final trimmedModel = model.trim();
    final trimmedKey = apiKey.trim();
    if (trimmedEndpoint.isEmpty || trimmedModel.isEmpty) {
      throw ArgumentError('endpointUrl and model are required.');
    }
    final uri = Uri.tryParse(trimmedEndpoint);
    if (uri == null || !_isAllowedEndpoint(uri)) {
      throw ArgumentError(
        'Cloud endpoint must use HTTPS (or loopback localhost HTTP).',
      );
    }
    if (inputRegions.isEmpty) return const <Map<String, dynamic>>[];

    final prompt = BestRustBridge.instance.neuralBuildPrompt(<String, dynamic>{
      'source_lang': sourceLang,
      'target_lang': targetLang,
      'regions': inputRegions,
      'story_context': storyContext,
      'glossary': glossary,
      'characters': characters,
      'previous_dialogue': const <String>[],
      'style': style,
      'honorific_policy': honorificPolicy,
      'sfx_policy': sfxPolicy,
      'max_context_chars': maxContextChars,
    });

    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (trimmedKey.isNotEmpty) 'Authorization': 'Bearer $trimmedKey',
    };
    final body = jsonEncode(<String, dynamic>{
      'model': trimmedModel,
      'temperature': 0.2,
      'messages': <Map<String, String>>[
        <String, String>{
          'role': 'system',
          'content': prompt['system_prompt']?.toString() ?? '',
        },
        <String, String>{
          'role': 'user',
          'content': prompt['user_prompt']?.toString() ?? '',
        },
      ],
    });

    try {
      final response = await _client
          .post(uri, headers: headers, body: body)
          .timeout(const Duration(seconds: 45));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('Translation provider HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final choices = decoded['choices'] as List<dynamic>? ?? const <dynamic>[];
      if (choices.isEmpty || choices.first is! Map) {
        throw StateError('Translation provider returned no choices.');
      }
      final msg = (choices.first as Map)['message'] as Map<dynamic, dynamic>?;
      final content = msg?['content']?.toString() ?? '';
      final parsed = jsonDecode(_stripCodeFences(content));
      if (parsed is! Map) {
        throw StateError('Translation output is not a JSON object.');
      }
      final outputMap = <String, String>{};
      for (final entry in parsed.entries) {
        outputMap[entry.key.toString()] = entry.value?.toString() ?? '';
      }

      final validated = BestRustBridge.instance.neuralValidateTranslation(
        inputRegions: inputRegions,
        outputMap: outputMap,
      );
      if (validated['ok'] != true) {
        throw StateError(
          validated['error']?.toString() ?? 'Invalid region_id mapping.',
        );
      }
      final regions = validated['regions'] as List<dynamic>? ?? const [];
      return regions
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);
    } catch (e) {
      throw StateError(_sanitizeError(e, trimmedKey));
    }
  }
}

/// Snapshot of the native `llama.cpp` offline GGUF runtime.
@immutable
class LocalLlmRuntimeInfo {
  const LocalLlmRuntimeInfo({
    required this.supported,
    required this.loaded,
    required this.modelId,
    required this.availRamMb,
    required this.totalRamMb,
    required this.minRamMb,
    required this.systemInfo,
  });

  final bool supported;
  final bool loaded;
  final String modelId;
  final int availRamMb;
  final int totalRamMb;
  final int minRamMb;
  final String systemInfo;

  factory LocalLlmRuntimeInfo.unavailable() => const LocalLlmRuntimeInfo(
    supported: false,
    loaded: false,
    modelId: '',
    availRamMb: 0,
    totalRamMb: 0,
    minRamMb: 1100,
    systemInfo: 'unavailable',
  );

  factory LocalLlmRuntimeInfo.fromMap(Map<Object?, Object?> map) =>
      LocalLlmRuntimeInfo(
        supported: map['supported'] == true,
        loaded: map['loaded'] == true,
        modelId: map['modelId']?.toString() ?? '',
        availRamMb: (map['availRamMb'] as num?)?.toInt() ?? 0,
        totalRamMb: (map['totalRamMb'] as num?)?.toInt() ?? 0,
        minRamMb: (map['minRamMb'] as num?)?.toInt() ?? 1100,
        systemInfo: map['systemInfo']?.toString() ?? '',
      );
}

/// Dart client wrapping native `MethodChannel('app.best/local_llm')`.
/// 100% offline, zero API keys, zero per-user cloud quotas.
class LocalLlmClient {
  const LocalLlmClient({MethodChannel? channel})
    : _channel = channel ?? _defaultChannel;

  static const MethodChannel _defaultChannel = MethodChannel(
    'app.best/local_llm',
  );
  final MethodChannel _channel;

  Future<bool> isSupported() async {
    try {
      return await _channel.invokeMethod<bool>('isSupported') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<LocalLlmRuntimeInfo> runtimeInfo() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'runtimeInfo',
      );
      if (raw == null) return LocalLlmRuntimeInfo.unavailable();
      return LocalLlmRuntimeInfo.fromMap(raw);
    } catch (_) {
      return LocalLlmRuntimeInfo.unavailable();
    }
  }

  Future<bool> unload() async {
    try {
      return await _channel.invokeMethod<bool>('unload') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Selects the best installed local GGUF translator model from `installedIds`.
  static NeuralModelSpec? pickInstalledModel(Set<String> installedIds) {
    for (final id in NeuralModelCatalog.localLlmPriority) {
      if (installedIds.contains(id)) {
        final spec = NeuralModelCatalog.byId(id);
        if (spec != null) return spec;
      }
    }
    return null;
  }

  /// Translates ordered page bubbles in one context-aware local `llama.cpp` batch.
  /// Returns a map of `region_id -> translatedText` (empty map if unavailable/failed).
  Future<Map<String, String>> translateBatch({
    required NeuralModelSpec model,
    required List<Map<String, String>> regions,
    String sourceLang = 'auto',
    String targetLang = 'ar',
    Map<String, String> glossary = const <String, String>{},
    String storyContext = '',
    String style = 'simplified_arabic',
  }) async {
    if (regions.isEmpty) return const <String, String>{};
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'translateBatch',
        <String, Object>{
          'modelId': model.id,
          'filename': model.artifactFilename,
          'sourceLang': sourceLang,
          'targetLang': targetLang,
          'regions': regions,
          'glossary': glossary,
          'storyContext': storyContext,
          'style': style,
        },
      );
      if (raw == null) return const <String, String>{};
      final map = raw['translations'];
      if (map is! Map) return const <String, String>{};
      final out = <String, String>{};
      map.forEach((Object? k, Object? v) {
        final key = k?.toString().trim() ?? '';
        final val = v?.toString().trim() ?? '';
        if (key.isNotEmpty && val.isNotEmpty) {
          out[key] = val;
        }
      });
      return out;
    } catch (_) {
      return const <String, String>{};
    }
  }
}
