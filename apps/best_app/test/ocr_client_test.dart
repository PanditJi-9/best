import 'package:best_app/src/neural/neural_engine_client.dart';
import 'package:best_app/src/ocr/ocr_client.dart';
import 'package:best_data/best_data.dart';
import 'package:best_domain/best_domain.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.best/ocr');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late MemoryLibraryRepository repository;
  late OcrClient client;

  setUp(() {
    repository = MemoryLibraryRepository();
    client = OcrClient(repository: repository);
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Map<String, Object?> bubbleJson(String text) => <String, Object?>{
    'text': text,
    'box': <String, Object?>{'left': 10, 'top': 20, 'width': 100, 'height': 60},
  };

  Map<String, Object?> pageJson(
    List<Map<String, Object?>> bubbles, {
    bool ok = true,
  }) => <String, Object?>{
    'ok': ok,
    'width': 800,
    'height': 1200,
    'bubbles': bubbles,
  };

  final bytes = Uint8List.fromList(<int>[1, 2, 3, 4]);

  test('native OCR failure reports sentinel and is never cached', () async {
    var recognizeCalls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'recognizeBubbles') {
        recognizeCalls++;
        return pageJson(const <Map<String, Object?>>[], ok: false);
      }
      return null;
    });

    final result = await client.processAndTranslatePage(
      unitId: 'u-fail',
      pageIndex: 0,
      imageBytes: bytes,
    );

    expect(recognizeCalls, 1);
    expect(result.imageWidth, 0);
    expect(result.imageHeight, 0);
    expect(result.bubbles, isEmpty);
    expect(await repository.getPageOcr('u-fail', 0), isNull);
  });

  test(
    'untranslated short Japanese bubble does not count as translated',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'recognizeBubbles') {
          return pageJson(<Map<String, Object?>>[bubbleJson('猫が窓辺で眠っている')]);
        }
        if (call.method == 'translateText') return '';
        return null;
      });

      final result = await client.processAndTranslatePage(
        unitId: 'u-ja',
        pageIndex: 0,
        imageBytes: bytes,
      );

      expect(result.imageWidth, 0);
      expect(result.imageHeight, 0);
      expect(result.bubbles, isEmpty);
      expect(await repository.getPageOcr('u-ja', 0), isNull);
    },
  );

  test(
    'partial translation shows translated bubbles and is not cached',
    () async {
      const japanese = '猫が窓辺で眠っている';
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'recognizeBubbles') {
          return pageJson(<Map<String, Object?>>[
            bubbleJson('The train leaves at dawn today'),
            bubbleJson(japanese),
          ]);
        }
        if (call.method == 'translateText') {
          final args = call.arguments as Map<Object?, Object?>?;
          final text = args?['text'] as String? ?? '';
          return RegExp(r'[\u3040-\u30ff]').hasMatch(text)
              ? ''
              : 'القطار يغادر عند الفجر اليوم';
        }
        return null;
      });

      final result = await client.processAndTranslatePage(
        unitId: 'u-partial',
        pageIndex: 3,
        imageBytes: bytes,
      );

      expect(result.imageWidth, 800);
      expect(result.imageHeight, 1200);
      expect(result.bubbles, hasLength(1));
      expect(
        result.bubbles.single.rawEnglishText,
        'The train leaves at dawn today',
      );
      expect(result.bubbles.single.text, contains('القطار'));
      // The failed Japanese bubble stays off the overlay (original page shows
      // through) and the page is not frozen in the cache.
      expect(await repository.getPageOcr('u-partial', 3), isNull);
    },
  );

  test(
    'complete translation is cached and reused without another OCR call',
    () async {
      var recognizeCalls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'recognizeBubbles') {
          recognizeCalls++;
          return pageJson(<Map<String, Object?>>[
            bubbleJson('Rin opens the letter by the gate'),
          ]);
        }
        if (call.method == 'translateText') {
          return 'تفتح رين الرسالة عند البوابة';
        }
        return null;
      });

      final first = await client.processAndTranslatePage(
        unitId: 'u-full',
        pageIndex: 1,
        imageBytes: bytes,
      );
      expect(first.imageWidth, 800);
      expect(first.bubbles, hasLength(1));
      expect(
        first.bubbles.single.rawEnglishText,
        'Rin opens the letter by the gate',
      );
      expect(await repository.getPageOcr('u-full', 1), isNotNull);

      // Second read must come from the repository, not from OCR or translation.
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'recognizeBubbles') recognizeCalls++;
        if (call.method == 'translateText') return '';
        return null;
      });
      final second = await client.processAndTranslatePage(
        unitId: 'u-full',
        pageIndex: 1,
        imageBytes: bytes,
      );
      expect(recognizeCalls, 1);
      expect(second.bubbles.single.text, first.bubbles.single.text);
    },
  );

  test(
    'silent page with no bubbles is cached as a valid complete result',
    () async {
      var recognizeCalls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'recognizeBubbles') {
          recognizeCalls++;
          return pageJson(const <Map<String, Object?>>[]);
        }
        return null;
      });

      final first = await client.processAndTranslatePage(
        unitId: 'u-silent',
        pageIndex: 0,
        imageBytes: bytes,
      );
      expect(first.imageWidth, 800);
      expect(first.bubbles, isEmpty);
      expect(await repository.getPageOcr('u-silent', 0), isNotNull);

      await client.processAndTranslatePage(
        unitId: 'u-silent',
        pageIndex: 0,
        imageBytes: bytes,
      );
      expect(recognizeCalls, 1);
    },
  );

  test(
    'legacy cache that froze untranslated Japanese is ignored and rebuilt',
    () async {
      await repository.savePageOcr(
        'u-legacy',
        const PageOcrResult(
          pageIndex: 0,
          imageWidth: 800,
          imageHeight: 1200,
          bubbles: <Bubble>[
            Bubble(
              text: '猫が窓辺で眠っている',
              box: BoundingBox(left: 10, top: 20, width: 100, height: 60),
            ),
          ],
        ),
      );
      var recognizeCalls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'recognizeBubbles') {
          recognizeCalls++;
          return pageJson(<Map<String, Object?>>[bubbleJson('龍が空を飛ぶ')]);
        }
        if (call.method == 'translateText') return 'تنين يطير في السماء';
        return null;
      });

      final result = await client.processAndTranslatePage(
        unitId: 'u-legacy',
        pageIndex: 0,
        imageBytes: bytes,
      );

      expect(recognizeCalls, 1);
      expect(result.bubbles, hasLength(1));
      expect(result.bubbles.single.rawEnglishText, '龍が空を飛ぶ');
      expect(result.bubbles.single.text, contains('تنين'));
      final cached = await repository.getPageOcr('u-legacy', 0);
      expect(cached?.bubbles.single.rawEnglishText, '龍が空を飛ぶ');
    },
  );

  test('isCompletePageOcr accepts translated and letterless bubbles, rejects source text', () {
    const box = BoundingBox(left: 0, top: 0, width: 10, height: 10);
    PageOcrResult page(List<Bubble> bubbles, {int width = 800}) =>
        PageOcrResult(
          pageIndex: 0,
          imageWidth: width,
          imageHeight: 1200,
          bubbles: bubbles,
        );

    expect(OcrClient.isCompletePageOcr(page(const <Bubble>[])), isTrue);
    expect(
      OcrClient.isCompletePageOcr(
        page(const <Bubble>[Bubble(text: '?!', box: box)]),
      ),
      isTrue,
    );
    expect(
      OcrClient.isCompletePageOcr(
        page(const <Bubble>[
          Bubble(text: 'مرحبا', box: box, rawEnglishText: 'Hello'),
        ]),
      ),
      isTrue,
    );
    expect(
      OcrClient.isCompletePageOcr(
        page(const <Bubble>[Bubble(text: 'こんにちは', box: box)]),
      ),
      isFalse,
    );
    expect(
      OcrClient.isCompletePageOcr(page(const <Bubble>[], width: 0)),
      isFalse,
    );
  });

  test('downloadAllModels covers English, Japanese, Korean and Chinese', () async {
    final requested = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'downloadModel') {
        final args = call.arguments as Map<Object?, Object?>;
        requested.add(args['sourceLang'] as String);
        return true;
      }
      return null;
    });

    expect(await client.downloadAllModels(), isTrue);
    expect(requested, <String>['en', 'ja', 'ko', 'zh']);
  });

  test('model status requires every supported language', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isModelDownloaded') {
        final args = call.arguments as Map<Object?, Object?>;
        return args['sourceLang'] != 'ko';
      }
      return null;
    });

    final statuses = await client.modelStatuses();
    expect(statuses, <String, bool>{
      'en': true,
      'ja': true,
      'ko': false,
      'zh': true,
    });
    expect(await client.isAllModelsDownloaded(), isFalse);

    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isModelDownloaded') return true;
      return null;
    });
    expect(await client.isAllModelsDownloaded(), isTrue);
  });

  test(
    'prefers local llama.cpp GGUF translation over ML Kit when installed',
    () async {
      const neuralChannel = MethodChannel('app.best/neural');
      const llmChannel = MethodChannel('app.best/local_llm');
      var mlKitTranslateCalls = 0;
      var llmBatchCalls = 0;
      addTearDown(() {
        messenger.setMockMethodCallHandler(neuralChannel, null);
        messenger.setMockMethodCallHandler(llmChannel, null);
      });

      messenger.setMockMethodCallHandler(neuralChannel, (call) async {
        if (call.method == 'listInstalledModels') {
          return <Map<Object?, Object?>>[
            <Object?, Object?>{'id': 'index-translate-2b-q4km-gguf'},
          ];
        }
        return null;
      });
      messenger.setMockMethodCallHandler(llmChannel, (call) async {
        if (call.method == 'isSupported') return true;
        if (call.method == 'translateBatch') {
          llmBatchCalls++;
          final args = call.arguments as Map<Object?, Object?>;
          expect(args['modelId'], 'index-translate-2b-q4km-gguf');
          return <Object?, Object?>{
            'translations': <Object?, Object?>{'r0': 'انتظر, أين تذهب?'},
          };
        }
        return null;
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'recognizeBubbles') {
          return pageJson(<Map<String, Object?>>[
            bubbleJson('Wait, where are you going?'),
          ]);
        }
        if (call.method == 'translateText') {
          mlKitTranslateCalls++;
          return 'ML KIT FALLBACK';
        }
        return null;
      });

      final localClient = OcrClient(
        repository: repository,
        neuralClient: const NeuralEngineClient(channel: neuralChannel),
        localLlmClient: const LocalLlmClient(channel: llmChannel),
      );
      final res = await localClient.processAndTranslatePage(
        unitId: 'u-llm',
        pageIndex: 0,
        imageBytes: bytes,
      );

      expect(llmBatchCalls, 1);
      expect(mlKitTranslateCalls, 0);
      expect(res.bubbles, hasLength(1));
      expect(res.bubbles.single.rawEnglishText, 'Wait, where are you going?');
      expect(res.bubbles.single.text, contains('انتظر، أين تذهب؟'));
    },
  );

  test('Arabic chapters skip OCR and translation completely', () async {
    var recognizeCalls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      recognizeCalls++;
      return null;
    });

    final result = await client.processAndTranslatePage(
      unitId: 'u-ar',
      pageIndex: 0,
      imageBytes: bytes,
      chapterLanguage: 'ar',
    );

    expect(recognizeCalls, 0);
    expect(result.imageWidth, 1);
    expect(result.imageHeight, 1);
    expect(result.bubbles, isEmpty);
  });

  test('watermark bubbles are dropped before translation so pages cache cleanly',
      () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'recognizeBubbles') {
        return pageJson(<Map<String, Object?>>[
          bubbleJson('Read first at example.com'),
          bubbleJson('The train leaves at dawn'),
        ]);
      }
      if (call.method == 'translateText') {
        return 'القطار يغادر عند الفجر';
      }
      return null;
    });

    final result = await client.processAndTranslatePage(
      unitId: 'u-wm',
      pageIndex: 0,
      imageBytes: bytes,
    );

    expect(result.bubbles, hasLength(1));
    expect(result.bubbles.single.text, contains('القطار'));
    expect(await repository.getPageOcr('u-wm', 0), isNotNull);

    await repository.deletePageOcr('u-wm', 0);
    expect(await repository.getPageOcr('u-wm', 0), isNull);
  });
}
