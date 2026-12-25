import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../core/services/engine_interfaces.dart';
import 'arabic_polisher.dart';

/// Real Android ML Kit OCR client on `MethodChannel('app.best/ocr')`
/// (Latin / Japanese / Korean). Swappable with Rust `best_vision` later.
class MlKitOcrEngine implements OcrEngine {
  const MlKitOcrEngine();

  static const MethodChannel _channel = MethodChannel('app.best/ocr');

  @override
  Future<List<OcrTextRegion>> recognizeBlocks(
    File imageFile, {
    required String script,
  }) async {
    final List<dynamic>? raw = await _channel.invokeListMethod<dynamic>(
      'recognizePage',
      <String, Object?>{'filePath': imageFile.path, 'script': script},
    );
    if (raw == null || raw.isEmpty) return const <OcrTextRegion>[];

    final List<OcrTextRegion> regions = <OcrTextRegion>[];
    for (final dynamic item in raw) {
      if (item is! Map) continue;
      final String text = (item['text'] as String? ?? '').trim();
      if (text.isEmpty) continue;
      final double imgW = (item['imageWidth'] as num?)?.toDouble() ?? 1.0;
      final double imgH = (item['imageHeight'] as num?)?.toDouble() ?? 1.0;
      final double left = (item['left'] as num?)?.toDouble() ?? 0.0;
      final double top = (item['top'] as num?)?.toDouble() ?? 0.0;
      final double right = (item['right'] as num?)?.toDouble() ?? 0.0;
      final double bottom = (item['bottom'] as num?)?.toDouble() ?? 0.0;
      if (right <= left || bottom <= top || imgW <= 0 || imgH <= 0) continue;
      regions.add(
        OcrTextRegion(
          text: text,
          xNorm: (left / imgW).clamp(0.0, 0.98),
          yNorm: (top / imgH).clamp(0.0, 0.98),
          wNorm: ((right - left) / imgW).clamp(0.06, 1.0),
          hNorm: ((bottom - top) / imgH).clamp(0.04, 1.0),
        ),
      );
    }
    return regions;
  }
}

/// Real Dual-Path BYOK Translation Engine:
/// - **Path A (`ocrPlusTextLlm`):** On-device ML Kit OCR -> text-only cloud LLM (works with DeepSeek,
///   OpenAI, Gemini, OpenRouter, custom OpenAI-compatible).
/// - **Path B (`multimodalVision`):** Sends compressed page image to Gemini / OpenAI / OpenRouter
///   Vision and returns normalized `{x,y,w,h,source,translation}` bubbles.
///
/// Strictly enforces explicit cloud consent (Zero Silent Cloud Fallback).
class DualPathTranslationEngine implements TranslationEngine {
  DualPathTranslationEngine({
    required http.Client client,
    required OcrEngine ocrEngine,
  }) : _client = client,
       _ocrEngine = ocrEngine;

  final http.Client _client;
  final OcrEngine _ocrEngine;

  static String defaultBaseUrl(TranslationProviderKind kind) {
    return switch (kind) {
      TranslationProviderKind.deepseek => 'https://api.deepseek.com/v1',
      TranslationProviderKind.openai => 'https://api.openai.com/v1',
      TranslationProviderKind.openrouter => 'https://openrouter.ai/api/v1',
      TranslationProviderKind.gemini =>
        'https://generativelanguage.googleapis.com/v1beta',
      TranslationProviderKind.custom => '',
    };
  }

  static String defaultModel(TranslationProviderKind kind) {
    return switch (kind) {
      TranslationProviderKind.deepseek => 'deepseek-chat',
      TranslationProviderKind.openai => 'gpt-4o-mini',
      TranslationProviderKind.openrouter => 'openai/gpt-4o-mini',
      TranslationProviderKind.gemini => 'gemini-2.0-flash',
      TranslationProviderKind.custom => 'gpt-4o-mini',
    };
  }

  @override
  Future<TranslationPageResult> translatePage({
    required File? imageFile,
    required Uint8List? imageBytes,
    required String cacheKey,
    required TranslationConfig config,
  }) async {
    if (!config.cloudConsentGranted) {
      throw Exception(
        'Cloud translation is paused. Enable explicit consent in Settings → Translation & Privacy.',
      );
    }
    if (config.apiKey.trim().isEmpty) {
      throw Exception(
        'Missing API key. Add your key in Settings → Translation & Privacy.',
      );
    }

    if (config.pathMode == TranslationPathMode.ocrPlusTextLlm) {
      if (imageFile == null || !await imageFile.exists()) {
        throw Exception('Page image file is not ready on disk yet for OCR.');
      }
      final List<OcrTextRegion> regions = await _ocrEngine.recognizeBlocks(
        imageFile,
        script: config.ocrScript,
      );
      if (regions.isEmpty) {
        return TranslationPageResult(
          bubbles: const <TranslatedBubble>[],
          provider: config.provider.name,
          model: config.model,
          promptTokens: 0,
          completionTokens: 0,
        );
      }
      return _translateOcrRegionsTextOnly(regions, config);
    }

    // Path B: Multimodal Vision.
    if (config.provider == TranslationProviderKind.deepseek) {
      throw Exception(
        'DeepSeek is text-only. Switch to "OCR + Text LLM" in Translation Settings or pick Gemini / OpenAI / OpenRouter Vision.',
      );
    }
    final Uint8List? bytes =
        imageBytes ??
        (imageFile != null ? await imageFile.readAsBytes() : null);
    if (bytes == null || bytes.isEmpty) {
      throw Exception('Image bytes are unavailable for Vision translation.');
    }
    return _translateMultimodalVision(bytes, config);
  }

  Future<TranslationPageResult> _translateOcrRegionsTextOnly(
    List<OcrTextRegion> regions,
    TranslationConfig config,
  ) async {
    final List<Map<String, Object?>> payload = <Map<String, Object?>>[];
    for (int i = 0; i < regions.length; i++) {
      payload.add(<String, Object?>{'id': i, 'text': regions[i].text});
    }
    final String prompt =
        'You are a manga translator. Translate each dialogue block to natural, expressive ${config.targetLanguage == 'ar' ? 'Arabic (فصحى خفيفة مناسبة للمانغا)' : config.targetLanguage}. '
        'Return ONLY a JSON array of objects: [{"id":0,"translation":"..."}]. '
        'Input:\n${jsonEncode(payload)}';

    final ({String text, int promptTokens, int completionTokens}) reply =
        await _callTextLlm(prompt, config);
    final List<dynamic> decoded = _extractJsonArray(reply.text);
    final Map<int, String> translatedById = <int, String>{};
    for (final dynamic item in decoded) {
      if (item is Map<String, dynamic>) {
        final int? id = (item['id'] as num?)?.toInt();
        final String tr = (item['translation'] as String? ?? '').trim();
        if (id != null && tr.isNotEmpty) {
          translatedById[id] = config.targetLanguage == 'ar'
              ? ArabicTranslationPolisher.polish(tr)
              : tr;
        }
      }
    }

    final List<TranslatedBubble> bubbles = <TranslatedBubble>[];
    for (int i = 0; i < regions.length; i++) {
      final String? tr = translatedById[i];
      if (tr == null || tr.isEmpty) continue;
      final OcrTextRegion r = regions[i];
      bubbles.add(
        TranslatedBubble(
          id: 'ocr_$i',
          xNorm: r.xNorm,
          yNorm: r.yNorm,
          wNorm: r.wNorm,
          hNorm: r.hNorm,
          sourceText: r.text,
          translatedText: tr,
          isRtl: config.targetLanguage == 'ar',
        ),
      );
    }

    return TranslationPageResult(
      bubbles: bubbles,
      provider: config.provider.name,
      model: config.model,
      promptTokens: reply.promptTokens,
      completionTokens: reply.completionTokens,
    );
  }

  Future<TranslationPageResult> _translateMultimodalVision(
    Uint8List bytes,
    TranslationConfig config,
  ) async {
    final String b64 = base64Encode(bytes);
    final String prompt =
        'Detect every manga speech bubble/caption in this page image and translate each into natural ${config.targetLanguage == 'ar' ? 'Arabic (فصحى خفيفة مناسبة للمانغا)' : config.targetLanguage}. '
        'Return ONLY a JSON array of objects with normalized 0..1 bounding boxes: '
        '[{"x":0.1,"y":0.1,"w":0.3,"h":0.12,"source":"original","translation":"translated"}].';

    final ({String text, int promptTokens, int completionTokens}) reply =
        await _callVisionLlm(prompt, b64, config);
    final List<dynamic> decoded = _extractJsonArray(reply.text);

    final List<TranslatedBubble> bubbles = <TranslatedBubble>[];
    for (int i = 0; i < decoded.length; i++) {
      final dynamic item = decoded[i];
      if (item is! Map<String, dynamic>) continue;
      final String trRaw = (item['translation'] as String? ?? '').trim();
      if (trRaw.isEmpty) continue;
      final String tr = config.targetLanguage == 'ar'
          ? ArabicTranslationPolisher.polish(trRaw)
          : trRaw;
      bubbles.add(
        TranslatedBubble(
          id: 'vis_$i',
          xNorm: ((item['x'] as num?)?.toDouble() ?? 0.1).clamp(0.0, 0.95),
          yNorm: ((item['y'] as num?)?.toDouble() ?? 0.1).clamp(0.0, 0.95),
          wNorm: ((item['w'] as num?)?.toDouble() ?? 0.3).clamp(0.08, 1.0),
          hNorm: ((item['h'] as num?)?.toDouble() ?? 0.12).clamp(0.05, 1.0),
          sourceText: (item['source'] as String? ?? '').trim(),
          translatedText: tr,
          isRtl: config.targetLanguage == 'ar',
        ),
      );
    }

    return TranslationPageResult(
      bubbles: bubbles,
      provider: config.provider.name,
      model: config.model,
      promptTokens: reply.promptTokens,
      completionTokens: reply.completionTokens,
    );
  }

  Future<({String text, int promptTokens, int completionTokens})> _callTextLlm(
    String prompt,
    TranslationConfig config,
  ) async {
    if (config.provider == TranslationProviderKind.gemini) {
      final Uri uri = Uri.parse(
        '${defaultBaseUrl(TranslationProviderKind.gemini)}/models/${config.model}:generateContent?key=${config.apiKey.trim()}',
      );
      final http.Response res = await _client
          .post(
            uri,
            headers: const <String, String>{'Content-Type': 'application/json'},
            body: jsonEncode(<String, Object?>{
              'contents': <Object?>[
                <String, Object?>{
                  'parts': <Object?>[
                    <String, Object?>{'text': prompt},
                  ],
                },
              ],
            }),
          )
          .timeout(const Duration(seconds: 45));
      return _parseGeminiReply(res);
    }

    final String base = config.provider == TranslationProviderKind.custom
        ? config.customBaseUrl.trim()
        : defaultBaseUrl(config.provider);
    final String cleanBase = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    final Uri uri = Uri.parse('$cleanBase/chat/completions');
    final http.Response res = await _client
        .post(
          uri,
          headers: <String, String>{
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${config.apiKey.trim()}',
          },
          body: jsonEncode(<String, Object?>{
            'model': config.model,
            'temperature': 0.2,
            'messages': <Object?>[
              <String, Object?>{'role': 'user', 'content': prompt},
            ],
          }),
        )
        .timeout(const Duration(seconds: 45));
    return _parseOpenAiReply(res);
  }

  Future<({String text, int promptTokens, int completionTokens})>
  _callVisionLlm(
    String prompt,
    String base64Jpeg,
    TranslationConfig config,
  ) async {
    if (config.provider == TranslationProviderKind.gemini) {
      final Uri uri = Uri.parse(
        '${defaultBaseUrl(TranslationProviderKind.gemini)}/models/${config.model}:generateContent?key=${config.apiKey.trim()}',
      );
      final http.Response res = await _client
          .post(
            uri,
            headers: const <String, String>{'Content-Type': 'application/json'},
            body: jsonEncode(<String, Object?>{
              'contents': <Object?>[
                <String, Object?>{
                  'parts': <Object?>[
                    <String, Object?>{'text': prompt},
                    <String, Object?>{
                      'inline_data': <String, Object?>{
                        'mime_type': 'image/jpeg',
                        'data': base64Jpeg,
                      },
                    },
                  ],
                },
              ],
            }),
          )
          .timeout(const Duration(seconds: 60));
      return _parseGeminiReply(res);
    }

    final String base = config.provider == TranslationProviderKind.custom
        ? config.customBaseUrl.trim()
        : defaultBaseUrl(config.provider);
    final String cleanBase = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    final Uri uri = Uri.parse('$cleanBase/chat/completions');
    final http.Response res = await _client
        .post(
          uri,
          headers: <String, String>{
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${config.apiKey.trim()}',
          },
          body: jsonEncode(<String, Object?>{
            'model': config.model,
            'temperature': 0.2,
            'messages': <Object?>[
              <String, Object?>{
                'role': 'user',
                'content': <Object?>[
                  <String, Object?>{'type': 'text', 'text': prompt},
                  <String, Object?>{
                    'type': 'image_url',
                    'image_url': <String, Object?>{
                      'url': 'data:image/jpeg;base64,$base64Jpeg',
                    },
                  },
                ],
              },
            ],
          }),
        )
        .timeout(const Duration(seconds: 60));
    return _parseOpenAiReply(res);
  }

  ({String text, int promptTokens, int completionTokens}) _parseOpenAiReply(
    http.Response res,
  ) {
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Translation API HTTP ${res.statusCode}');
    }
    final Map<String, dynamic> body =
        jsonDecode(res.body) as Map<String, dynamic>;
    final List<dynamic> choices =
        body['choices'] as List<dynamic>? ?? <dynamic>[];
    String text = '[]';
    if (choices.isNotEmpty) {
      final Map<String, dynamic>? msg =
          (choices.first as Map<String, dynamic>)['message']
              as Map<String, dynamic>?;
      text = msg?['content']?.toString() ?? '[]';
    }
    final Map<String, dynamic> usage =
        body['usage'] as Map<String, dynamic>? ?? <String, dynamic>{};
    return (
      text: text,
      promptTokens: (usage['prompt_tokens'] as num?)?.toInt() ?? 0,
      completionTokens: (usage['completion_tokens'] as num?)?.toInt() ?? 0,
    );
  }

  ({String text, int promptTokens, int completionTokens}) _parseGeminiReply(
    http.Response res,
  ) {
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Gemini API HTTP ${res.statusCode}');
    }
    final Map<String, dynamic> body =
        jsonDecode(res.body) as Map<String, dynamic>;
    final List<dynamic> candidates =
        body['candidates'] as List<dynamic>? ?? <dynamic>[];
    String text = '[]';
    if (candidates.isNotEmpty) {
      final Map<String, dynamic>? content =
          (candidates.first as Map<String, dynamic>)['content']
              as Map<String, dynamic>?;
      final List<dynamic> parts =
          content?['parts'] as List<dynamic>? ?? <dynamic>[];
      if (parts.isNotEmpty) {
        text =
            (parts.first as Map<String, dynamic>)['text']?.toString() ?? '[]';
      }
    }
    final Map<String, dynamic> usage =
        body['usageMetadata'] as Map<String, dynamic>? ?? <String, dynamic>{};
    return (
      text: text,
      promptTokens: (usage['promptTokenCount'] as num?)?.toInt() ?? 0,
      completionTokens: (usage['candidatesTokenCount'] as num?)?.toInt() ?? 0,
    );
  }

  List<dynamic> _extractJsonArray(String raw) {
    final String cleaned = raw
        .replaceAll(RegExp(r'```json\s*'), '')
        .replaceAll(RegExp(r'```\s*'), '')
        .trim();
    final int start = cleaned.indexOf('[');
    final int end = cleaned.lastIndexOf(']');
    if (start < 0 || end <= start) return const <dynamic>[];
    try {
      final dynamic parsed = jsonDecode(cleaned.substring(start, end + 1));
      return parsed is List<dynamic> ? parsed : const <dynamic>[];
    } catch (_) {
      return const <dynamic>[];
    }
  }
}
