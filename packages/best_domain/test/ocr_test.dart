import 'package:best_domain/best_domain.dart';
import 'package:test/test.dart';

void main() {
  group('Manga Translation Pipeline & Dictionaries', () {
    test('Direct idiom translation works', () {
      final idiom1 = MangaIdiomsDictionary.instance.getDirectIdiomTranslation("give me a break");
      expect(idiom1, contains('كفاك هراءً'));

      final idiom2 = MangaIdiomsDictionary.instance.getDirectIdiomTranslation("over my dead body");
      expect(idiom2, contains('على جثتي'));

      final idiom3 = MangaIdiomsDictionary.instance.getDirectIdiomTranslation("level up");
      expect(idiom3, contains('ارتقاء في المستوى'));
    });

    test('Name transliteration works for known anime/manhwa names', () {
      final res1 = ArabicNameTransliteration.instance.transliterateArabicName("Naruto");
      expect(res1.arabic, 'ناروتو');

      final res2 = ArabicNameTransliteration.instance.transliterateArabicName("Jin-Woo");
      expect(res2.arabic, 'جين وو');

      final res3 = ArabicNameTransliteration.instance.transliterateArabicName("Gojo");
      expect(res3.arabic, 'غوجو');
    });

    test('Comic OCR preprocessor cleans typos and homoglyphs', () {
      final cleaned =
          ComicOcrPreprocessor.instance.cleanComicOcrText('clead clown modem');
      expect(cleaned, 'dead clown modem');

      final pieCleaned = ComicOcrPreprocessor.instance.cleanComicOcrText('pie!');
      expect(pieCleaned, 'pie!');
    });

    test('Arabic translation polisher cleans mistranslations', () {
      final polished1 =
          ArabicTranslationPolisher.instance.polishArabicTranslation('أنت يمين؟');
      expect(polished1, 'أنت محق؟');

      final polished2 = ArabicTranslationPolisher.instance
          .polishArabicTranslation('Naruto-kun, انتظر!');
      expect(polished2, contains('كون'));
    });

    test('cleanup keeps ranks, numbers, and sentence boundaries', () {
      final p = ComicOcrPreprocessor.instance;
      String run(String s) => p.cleanStutters(p.cleanComicOcrText(s));
      expect(run('HE IS AN S-RANK HUNTER.'), 'HE IS AN S-RANK HUNTER.');
      expect(run('HE IS AN E-RANK HUNTER.'), 'HE IS AN E-RANK HUNTER.');
      expect(run('DO NOT GO. STAY.'), 'DO NOT GO. STAY.');
      expect(run('IM-\nPOSSIBLE!'), 'IMPOSSIBLE!');
      expect(run('W-WHAT?'), 'WHAT?');
      expect(run('ONLY 1 GUN LEFT.'), 'ONLY 1 GUN LEFT.');
      expect(run('WE RE-ENTERED THE DUNGEON.'), 'WE RE-ENTERED THE DUNGEON.');
      expect(ComicOcrPreprocessor.sentenceCase('HE IS AN S-RANK HUNTER.'),
          'He is an S-rank hunter.');
    });

    test('polisher leaves valid Arabic alone', () {
      final p = ArabicTranslationPolisher.instance;
      for (final s in [
        'يا إلهي!',
        'أنا أعيش في بلدي!',
        'المريض قد يموت!',
        'أحتاج إلى عون من الله',
        'حاول كسر البوابة',
      ]) {
        expect(p.polishArabicTranslation(s), s);
      }
    });

    test('idioms preserve punctuation and skip non-ASCII bubbles', () {
      final dict = MangaIdiomsDictionary.instance;
      expect(dict.getDirectIdiomTranslation('Sランク冒険者だ'), isNull);
      expect(dict.getDirectIdiomTranslation('GODの力を手に入れた'), isNull);
      expect(dict.getDirectIdiomTranslation('DIE.'), 'مُت.');
      expect(dict.getDirectIdiomTranslation('GOD?'), contains('؟'));
    });

    test('Full pipeline coordinates end-to-end', () async {
      final pipeline = MangaTranslationPipeline(
        rawTranslator: (en) async {
          if (en.toLowerCase() == 'die!') return 'مُت!';
          if (en.toLowerCase() == 'hello') return 'مرحبا';
          if (en.toLowerCase() == 'stop!') return 'توقف!';
          if (en.toLowerCase() == 'king!') return 'ملك!';
          return 'ترجمة $en';
        },
      );

      final result1 = await pipeline.translateBubbleText('die!');
      expect(result1, 'مُت!');

      final result2 = await pipeline.translateBubbleText('give me a break');
      expect(result2, contains('كفاك هراءً'));

      final result3 = await pipeline.translateBubbleText('Naruto');
      expect(result3, 'ناروتو');

      expect(await pipeline.translateBubbleText('STOP!'), 'توقف!');
      expect(await pipeline.translateBubbleText('KING!'), 'ملك!');
      expect(
        pipeline.isWatermarkOrUrl('MY MIND WAS UPLOADED TO THE GAME.'),
        isFalse,
      );
    });

    test('capitalized sentences translate instead of transliterating', () async {
      final pipeline = MangaTranslationPipeline(
        rawTranslator: (en) async =>
            en.contains('train') ? 'القطار يغادر عند الفجر' : '',
      );
      final sentence = await pipeline.translateBubbleText(
        'The train leaves at dawn today',
      );
      expect(sentence, contains('القطار'));
      final shortJapanese =
          await pipeline.translateBubbleText('猫が窓辺で眠っている');
      expect(shortJapanese, isEmpty);
    });
  });
}
