/// Arabic translation polisher that cleans machine translation blunders,
/// enforces comic-appropriate phrasing, and formats punctuation for RTL Arabic.
/// Ported from HikariManga 1.4.2.
library;

class ArabicTranslationPolisher {
  ArabicTranslationPolisher._();
  static final ArabicTranslationPolisher instance = ArabicTranslationPolisher._();

  static const _bStart = r'(?:^|(?<=[\s"“\x27«(\[\r\n.!?…،,:]))';
  static const _bSentenceEnd = r'(?=$|\s*[.!?…،,؟])';

  static final List<MapEntry<RegExp, String>> arabicPostPolish = [
    MapEntry(RegExp('$_bStartأنت\\s+يمين$_bSentenceEnd'), 'أنت محق'),
    MapEntry(RegExp('$_bStartأنتِ\\s+يمين$_bSentenceEnd'), 'أنتِ محقة'),
    MapEntry(RegExp('$_bStartأنتم\\s+يمين$_bSentenceEnd'), 'أنتم محقون'),
    MapEntry(RegExp('$_bStart(هو|إنه)\\s+يمين$_bSentenceEnd'), '\$1 محق'),
    MapEntry(RegExp('$_bStart(هي|إنها)\\s+يمين$_bSentenceEnd'), '\$1 محقة'),
    MapEntry(RegExp('$_bStart(أنا|إنني)\\s+يمين$_bSentenceEnd'), '\$1 محق'),
    MapEntry(RegExp('$_bStart(كنت|كان)\\s+يمين$_bSentenceEnd'), '\$1 محقاً'),
    MapEntry(RegExp('$_bStartكانت\\s+يمين$_bSentenceEnd'), 'كانت محقة'),
    MapEntry(RegExp('$_bStart(هذا|ذلك)\\s+يمين$_bSentenceEnd'), '\$1 صحيح'),
    MapEntry(RegExp('$_bStartليس\\s+يمين$_bSentenceEnd'), 'ليس صحيحاً'),
    MapEntry(RegExp('$_bStartأليس\\s+(هذا\\s+)?يمين\\s*([؟?!]*)$_bSentenceEnd'), 'أليس هذا صحيحاً\$2'),
    MapEntry(RegExp('$_bStartألست\\s+يميناً\\s*([؟?!]*)$_bSentenceEnd'), 'ألست محقاً\$1'),
    MapEntry(RegExp('$_bStartكل\\s+يمين$_bSentenceEnd'), 'كل شيء على ما يرام'),
    MapEntry(RegExp('$_bStart(صحيح|حقاً|حسناً)[،,\\s]+يمين\\s*([؟?]+)'), '\$1، أليس كذلك\$2'),
    MapEntry(RegExp('$_bStartيعمل\\s+(شخص[اًًا]|أحد[اًًا]|نفسه)?\\s*حتى\\s+العظم$_bSentenceEnd'), 'ينهك \$1 بالعمل الشاق'),
    MapEntry(RegExp('$_bStartيعمل\\s+حتى\\s+العظم$_bSentenceEnd'), 'يكدح حتى الإنهاك'),
    MapEntry(RegExp('$_bStartنافذة\\s+الموقف$_bSentenceEnd'), 'نافذة الحالة'),
    MapEntry(RegExp('$_bStartلب\\s+المانا$_bSentenceEnd'), 'نواة المانا'),
    MapEntry(RegExp('$_bStartاستراحة\\s+الزنزانة$_bSentenceEnd'), 'اجتياح الدهليز'),
    MapEntry(RegExp('$_bStartعلم\\s+الموت$_bSentenceEnd'), 'نذير الهلاك'),
    MapEntry(RegExp('$_bStartتتودد\\s+إلى\\s+الموت$_bSentenceEnd'), 'تسعى لحتمك وهلاكك'),
    MapEntry(RegExp('$_bStartيتودد\\s+للموت$_bSentenceEnd'), 'يسعى لهلاكه'),
    MapEntry(RegExp('$_bStartملف(ات)?\\s+تعريف\\s+الارتباط$_bSentenceEnd'), 'بسكويت'),
    MapEntry(RegExp('$_bStartوهناك\\s+لديك$_bSentenceEnd'), 'ها هو ذا'),
    MapEntry(RegExp('$_bStartقبالة\\s+للنوم$_bSentenceEnd'), 'ذاهب للنوم'),
  ];

  static final Map<String, String> honorificsMap = {
    "-san": " سان",
    "-kun": " كون",
    "-chan": " تشان",
    "-sama": " ساما",
    "-senpai": " سينباي",
    "-sensei": " سينسي",
    " san": " سان",
    " kun": " كون",
    " chan": " تشان",
    " sama": " ساما",
    " senpai": " سينباي",
    " sensei": " سينسي",
  };

  String polishArabicTranslation(String arabicText) {
    String text = arabicText.trim();
    if (text.isEmpty) return text;

    for (final rule in arabicPostPolish) {
      text = text.replaceAllMapped(rule.key, (m) {
        String rep = rule.value;
        for (int i = 1; i <= m.groupCount; i++) {
          rep = rep.replaceAll('\$$i', m.group(i) ?? '');
        }
        return rep;
      });
    }

    // Replace Japanese honorifics without matching inside words.
    text = text.replaceAllMapped(
      RegExp(r'[- ](san|kun|chan|sama|senpai|sensei)(?![A-Za-z])',
          caseSensitive: false),
      (m) => ' ${honorificsMap['-${m[1]!.toLowerCase()}']!.trim()}',
    );

    // Fix RTL punctuation marks
    text = text
        .replaceAll('?', '؟')
        .replaceAll(',', '،')
        .replaceAll(';', '؛');

    // Clean duplicate punctuation
    text = text
        .replaceAll(RegExp(r'؟+'), '؟')
        .replaceAll(RegExp(r'!+'), '!')
        .replaceAll(RegExp(r'(\.){4,}'), '...');

    return text.trim();
  }
}
