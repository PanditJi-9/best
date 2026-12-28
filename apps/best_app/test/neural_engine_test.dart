import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/native/best_rust_bridge.dart';
import 'package:best_app/src/neural/model_manager_screen.dart';
import 'package:best_app/src/neural/neural_engine_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('BestRustBridge neural fallbacks', () {
    final bridge = BestRustBridge.instance;

    test('neuralPlanTiles classifies standard, spread, and tall webtoon', () {
      final standard = bridge.neuralPlanTiles(width: 800, height: 1200);
      expect(standard['ok'], isTrue);
      expect(standard['layout'], 'StandardManga');
      expect((standard['tiles'] as List<dynamic>).length, 1);

      final spread = bridge.neuralPlanTiles(width: 1800, height: 1200);
      expect(spread['ok'], isTrue);
      expect(spread['layout'], 'DoubleSpread');
      final spreadTiles = spread['tiles'] as List<dynamic>;
      expect(spreadTiles.length, 2);
      final firstX = (spreadTiles[0] as Map<String, dynamic>)['x'] as int;
      final secondX = (spreadTiles[1] as Map<String, dynamic>)['x'] as int;
      expect(firstX, greaterThan(secondX));

      final webtoon = bridge.neuralPlanTiles(width: 800, height: 4000);
      expect(webtoon['ok'], isTrue);
      expect(webtoon['layout'], 'TallWebtoon');
      final wtTiles = webtoon['tiles'] as List<dynamic>;
      expect(wtTiles.length, greaterThanOrEqualTo(4));
      final t0 = wtTiles[0] as Map<String, dynamic>;
      final t1 = wtTiles[1] as Map<String, dynamic>;
      expect(
        t1['y'] as int,
        lessThan((t0['y'] as int) + (t0['height'] as int)),
      );
    });

    test('neuralSortOrder sorts RTL and LTR independently of target UI', () {
      final regions = <Map<String, dynamic>>[
        <String, dynamic>{
          'region_id': 'left',
          'rect': <String, double>{'x': 40, 'y': 100, 'w': 100, 'h': 80},
        },
        <String, dynamic>{
          'region_id': 'right',
          'rect': <String, double>{'x': 500, 'y': 105, 'w': 100, 'h': 80},
        },
      ];

      final rtl = bridge.neuralSortOrder(
        regions: regions,
        direction: 'right_to_left',
      );
      expect(rtl.first['region_id'], 'right');
      expect(rtl.first['reading_order'], 0);
      expect(rtl.last['region_id'], 'left');
      expect(rtl.last['reading_order'], 1);

      final ltr = bridge.neuralSortOrder(
        regions: regions,
        direction: 'left_to_right',
      );
      expect(ltr.first['region_id'], 'left');
      expect(ltr.last['region_id'], 'right');
    });

    test('neuralResolveScript detects ja, ko, ar, en, and guards lone Han', () {
      final loneHan = bridge.neuralResolveScript(text: '人');
      expect(loneHan['ok'], isTrue);
      expect(loneHan['resolved_language'], 'und');

      final loneHanJa = bridge.neuralResolveScript(text: '人', hint: 'ja');
      expect(loneHanJa['resolved_language'], 'ja');

      expect(
        bridge.neuralResolveScript(text: 'こんにちは')['resolved_language'],
        'ja',
      );
      expect(
        bridge.neuralResolveScript(text: '안녕하세요')['resolved_language'],
        'ko',
      );
      expect(
        bridge.neuralResolveScript(text: 'مرحباً بالعالم')['resolved_language'],
        'ar',
      );
      expect(
        bridge.neuralResolveScript(text: 'Hello world')['resolved_language'],
        'en',
      );
    });

    test('neuralValidateTranslation rejects invented or missing region_id', () {
      final inputs = <Map<String, dynamic>>[
        <String, dynamic>{'region_id': 'r0', 'source_text': 'Hello'},
        <String, dynamic>{'region_id': 'r1', 'source_text': 'Wait!'},
      ];

      final fabricated = bridge.neuralValidateTranslation(
        inputRegions: inputs,
        outputMap: <String, String>{
          'r0': 'مرحباً',
          'r1': 'انتظر!',
          'r99': 'مختلق',
        },
      );
      expect(fabricated['ok'], isFalse);

      final missing = bridge.neuralValidateTranslation(
        inputRegions: inputs,
        outputMap: <String, String>{'r0': 'مرحباً'},
      );
      expect(missing['ok'], isFalse);

      final valid = bridge.neuralValidateTranslation(
        inputRegions: inputs,
        outputMap: <String, String>{'r0': 'مرحباً', 'r1': 'انتظر!'},
      );
      expect(valid['ok'], isTrue);
      final outRegions = valid['regions'] as List<dynamic>;
      expect(outRegions.length, 2);
      expect(
        (outRegions[0] as Map<String, dynamic>)['translated_text'],
        'مرحباً',
      );
    });

    test('neuralBuildPrompt includes glossary, characters, and JSON input', () {
      final prompt = bridge.neuralBuildPrompt(<String, dynamic>{
        'source_lang': 'ja',
        'target_lang': 'ar',
        'style': 'simplified_arabic',
        'honorific_policy': 'preserve',
        'sfx_policy': 'translate_inline',
        'max_context_chars': 1200,
        'glossary': <String, String>{'Akira': 'أكيرا'},
        'characters': <Map<String, dynamic>>[
          <String, dynamic>{
            'name': 'Akira',
            'arabic_name': 'أكيرا',
            'speaking_style': 'calm',
            'gender_hint': 'male',
          },
        ],
        'story_context': 'Rooftop confrontation under rain.',
        'regions': <Map<String, dynamic>>[
          <String, dynamic>{'region_id': 'r0', 'source_text': '待て'},
        ],
      });
      expect(prompt['ok'], isTrue);
      final sys = prompt['system_prompt'] as String;
      final usr = prompt['user_prompt'] as String;
      expect(sys, contains('region_id'));
      expect(sys, contains('ar'));
      expect(usr, contains('Akira => أكيرا'));
      expect(usr, contains('Rooftop confrontation'));
      expect(usr, contains('"region_id":"r0"'));
    });
  });

  group('NeuralModelCatalog license & pin invariants', () {
    final sha256Re = RegExp(r'^[0-9a-f]{64}$');

    test('downloadable models have valid 64-hex SHA-256 pins', () {
      for (final spec in NeuralModelCatalog.all) {
        if (spec.downloadable) {
          expect(
            sha256Re.hasMatch(spec.sha256),
            isTrue,
            reason: '${spec.id} must have a 64-char hex sha256',
          );
          expect(spec.downloadUrl, startsWith('https://'));
        }
        if (spec.dictSha256 != null) {
          expect(
            sha256Re.hasMatch(spec.dictSha256!),
            isTrue,
            reason: '${spec.id} dictSha256 must be 64-char hex',
          );
        }
      }
    });

    test('catalog contains zero GPL or CC-BY-SA licenses', () {
      for (final spec in NeuralModelCatalog.all) {
        final spdxUpper = spec.licenseSpdx.toUpperCase();
        expect(
          spdxUpper,
          isNot(contains('GPL')),
          reason: '${spec.id} must not use GPL',
        );
        expect(
          spdxUpper,
          isNot(contains('CC-BY-SA')),
          reason: '${spec.id} must not use CC-BY-SA',
        );
      }
    });

    test('all CHECK_MODEL_LICENSE models require explicit consent', () {
      final gated = NeuralModelCatalog.all
          .where((m) => m.licenseTag == 'CHECK_MODEL_LICENSE')
          .toList(growable: false);
      expect(gated, isNotEmpty);
      for (final spec in gated) {
        expect(
          spec.requiresConsent,
          isTrue,
          reason: '${spec.id} must require consent',
        );
      }
    });

    test('manifest-aligned entries are present with pinned revisions', () {
      final ori = NeuralModelCatalog.byId('pplcnet-textline-ori');
      expect(ori, isNotNull);
      expect(
        ori!.sha256,
        '34ec07c0bcd591da2ae6651924a1d8fb85f7ca60ac9a58ac417ecf12a5fc1e1a',
      );
      expect(ori.byteSize, 6774157);

      final arRec = NeuralModelCatalog.byId('ppocr-v5-ar-rec');
      expect(arRec, isNotNull);
      expect(
        arRec!.sha256,
        '7982d371612785238fd99080cff36354deaec84fdc6ff7da9c82af4243fa0c9a',
      );
      expect(arRec.byteSize, 8978664);

      final detFp32 = NeuralModelCatalog.byId('ppocr-v6-manga-det-fp32');
      expect(detFp32, isNotNull);
      expect(
        detFp32!.sha256,
        '97c434ae8deaad83513fb132b605d5085a3af8ffac2cb15e2aa096815c206172',
      );
      expect(detFp32.licenseTag, 'CHECK_MODEL_LICENSE');
      expect(detFp32.requiresConsent, isTrue);

      final recFp16 = NeuralModelCatalog.byId('ppocr-v6-manga-rec-fp16');
      expect(
        recFp16!.licenseSpdx,
        'Apache-2.0 (Manga109-s training dataset caveat)',
      );

      final tiny = NeuralModelCatalog.byId('tiny-manga-ocr-small-int8');
      expect(
        tiny!.licenseSpdx,
        'Apache-2.0 (Manga109-s training dataset caveat)',
      );

      final gemma = NeuralModelCatalog.byId('translategemma-4b-it');
      expect(gemma!.revision, '10042cb0e6e7fdce748996a71dc3dc432a4e0c89');

      final qwen = NeuralModelCatalog.byId('qwen3.5-2b-q4km-gguf');
      expect(qwen, isNotNull);
      expect(qwen!.downloadable, isTrue);
      expect(qwen.licenseTag, 'SAFE_COMMERCIAL');
      expect(qwen.requiresConsent, isFalse);
      expect(
        qwen.sha256,
        '57a1085840f497d764a7fc5d346922dbde961efb54cc792ea81d694fd846a1d8',
      );

      final hyMt = NeuralModelCatalog.byId('hy-mt1.5-1.8b-q4km-gguf');
      expect(hyMt, isNotNull);
      expect(hyMt!.downloadable, isTrue);
      expect(hyMt.licenseTag, 'CHECK_MODEL_LICENSE');
      expect(hyMt.requiresConsent, isTrue);
      expect(
        hyMt.sha256,
        '4383ac0c3c8e476de98ff979c2a3f069f8c4fb385e7860cf2d28da896cc477c7',
      );
      expect(
        LocalLlmClient.pickInstalledModel(<String>{
          'qwen3.5-2b-q4km-gguf',
          'hy-mt1.5-1.8b-q4km-gguf',
        })?.id,
        'qwen3.5-2b-q4km-gguf',
      );
      expect(
        LocalLlmClient.pickInstalledModel(<String>{
          'qwen3.5-2b-q4km-gguf',
          'hy-mt3-1.8b-q4km-gguf',
          'index-translate-2b-q4km-gguf',
        })?.id,
        'index-translate-2b-q4km-gguf',
      );
      expect(
        NeuralModelCatalog.proOfflinePackIds(totalRamMb: 4096),
        contains('qwen3.5-0.8b-q4km-gguf'),
      );
      expect(
        NeuralModelCatalog.proOfflinePackIds(totalRamMb: 6144),
        contains('index-translate-2b-q4km-gguf'),
      );
      expect(
        NeuralModelCatalog.proOfflinePackIds(totalRamMb: 8192),
        contains('bubble-pop-fp16'),
      );
    });
  });

  group('CloudTranslationClient safety gates', () {
    test('refuses unconsented text-upload calls', () async {
      final client = CloudTranslationClient(
        client: MockClient((_) async => http.Response('{}', 200)),
      );
      await expectLater(
        client.translateRegions(
          userConsentedText: false,
          endpointUrl: 'https://api.example.com/v1/chat/completions',
          model: 'gpt-4o-mini',
          apiKey: 'secret-key',
          sourceLang: 'en',
          inputRegions: const <Map<String, dynamic>>[
            <String, dynamic>{'region_id': 'r0', 'source_text': 'Hi'},
          ],
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('refuses insecure remote HTTP endpoints', () async {
      final client = CloudTranslationClient(
        client: MockClient((_) async => http.Response('{}', 200)),
      );
      await expectLater(
        client.translateRegions(
          userConsentedText: true,
          endpointUrl: 'http://remote.example.com/v1/chat/completions',
          model: 'gpt-4o-mini',
          apiKey: 'secret-key',
          sourceLang: 'en',
          inputRegions: const <Map<String, dynamic>>[
            <String, dynamic>{'region_id': 'r0', 'source_text': 'Hi'},
          ],
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('ModelManagerScreen widget tests', () {
    const channel = MethodChannel('app.best/neural');
    const llmChannel = MethodChannel('app.best/local_llm');

    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            if (call.method == 'runtimeInfo') {
              return <Object?, Object?>{
                'available': true,
                'ortVersion': '1.32.0',
                'loadedSessions': <String>[],
                'modelsDir': '/tmp/models',
                'freeBytes': 2 * 1024 * 1024 * 1024,
                'installedCount': 0,
              };
            }
            if (call.method == 'listInstalledModels') {
              return <Map<Object?, Object?>>[];
            }
            return null;
          });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(llmChannel, (MethodCall call) async {
            if (call.method == 'runtimeInfo') {
              return <Object?, Object?>{
                'supported': true,
                'loaded': false,
                'modelId': '',
                'availRamMb': 4096,
                'totalRamMb': 8192,
                'minRamMb': 1100,
                'systemInfo': 'ARM64 NEON',
              };
            }
            if (call.method == 'isSupported') return true;
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(llmChannel, null);
    });

    Future<void> pumpScreen(
      WidgetTester tester, {
      Locale locale = const Locale('en'),
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ModelManagerScreen(
            client: NeuralEngineClient(channel: channel),
            localLlmClient: LocalLlmClient(channel: llmChannel),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('renders cleanly in English and shows consent AlertDialog', (
      tester,
    ) async {
      await pumpScreen(tester);

      expect(find.text('Neural Engine & Models'), findsOneWidget);
      expect(find.text('Local Translation Engine'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('pro-offline-pack-banner')),
        findsOneWidget,
      );

      final gatedTitle = find.text('PP-OCRv6 Manga Detector (FP32 — CPU-safe)');
      await tester.scrollUntilVisible(
        gatedTitle,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(gatedTitle, findsOneWidget);

      final hyMtTitle = find.text(
        'HY-MT1.5 1.8B Translation Specialist (Q4_K_M GGUF)',
      );
      await tester.scrollUntilVisible(
        hyMtTitle,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(hyMtTitle);
      await tester.pumpAndSettle();

      final downloadBtn = find.widgetWithText(FilledButton, 'Download').last;
      await tester.ensureVisible(downloadBtn);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -140));
      await tester.pumpAndSettle();
      await tester.tap(downloadBtn);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Confirm Model License'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders cleanly in Arabic RTL', (tester) async {
      await pumpScreen(tester, locale: const Locale('ar'));

      final title = find.text('محرك الذكاء الاصطناعي والنماذج');
      expect(title, findsOneWidget);
      expect(Directionality.of(tester.element(title)), TextDirection.rtl);
      expect(tester.takeException(), isNull);
    });
  });
}
