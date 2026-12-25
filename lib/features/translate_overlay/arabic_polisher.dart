/// Unicode-aware Arabic post-processing polisher adapted from `legacy-prototype`.
/// Uses Unicode boundaries (never ASCII `\b`) to fix common machine-translation errors,
/// RTL punctuation, and comic dialogue tone.
class ArabicTranslationPolisher {
  const ArabicTranslationPolisher._();

  static const String _bStart = r'(?:^|(?<=[\s"“\x27«(\[\r\n.!?…،,:]))';
  static const String _bEnd = r'(?:$|(?=[\s"“\x27«)\]\r\n.!?…،,:؟?]))';

  static final List<MapEntry<RegExp, String>>
  _rules = <MapEntry<RegExp, String>>[
    MapEntry<RegExp, String>(RegExp('$_bStartأنت\\s+يمين$_bEnd'), 'أنت محق'),
    MapEntry<RegExp, String>(RegExp('$_bStartأنتِ\\s+يمين$_bEnd'), 'أنتِ محقة'),
    MapEntry<RegExp, String>(
      RegExp('$_bStartأنتم\\s+يمين$_bEnd'),
      'أنتم محقون',
    ),
    MapEntry<RegExp, String>(
      RegExp('$_bStart(هو|إنه)\\s+يمين$_bEnd'),
      r'$1 محق',
    ),
    MapEntry<RegExp, String>(
      RegExp('$_bStart(هي|إنها)\\s+يمين$_bEnd'),
      r'$1 محقة',
    ),
    MapEntry<RegExp, String>(
      RegExp('$_bStart(هذا|ذلك)\\s+يمين$_bEnd'),
      r'$1 صحيح',
    ),
    MapEntry<RegExp, String>(RegExp('$_bStartليس\\s+يمين$_bEnd'), 'ليس صحيحاً'),
    MapEntry<RegExp, String>(
      RegExp('$_bStartكل\\s+يمين$_bEnd'),
      'كل شيء على ما يرام',
    ),
    MapEntry<RegExp, String>(
      RegExp('$_bStartيمين\\s+الآن$_bEnd'),
      'الآن فوراً',
    ),
    MapEntry<RegExp, String>(
      RegExp(r'(?<=^|[\r\n.!?…،,:\s])(?:إلهي|الهي)\s*([.!?…،,]+)'),
      r'يا إلهي$1',
    ),
    MapEntry<RegExp, String>(
      RegExp(r'(?<=^|[\s"“\x27«(\[\r\n.!?…،,])لا\s+تتصل\s+بي\s+'),
      'لا تنادني ',
    ),
  ];

  static String polish(String input) {
    String text = input.trim();
    if (text.isEmpty) return text;
    for (final MapEntry<RegExp, String> rule in _rules) {
      text = text.replaceAllMapped(rule.key, (Match m) {
        String rep = rule.value;
        for (int i = 1; i <= m.groupCount; i++) {
          rep = rep.replaceAll('\$$i', m.group(i) ?? '');
        }
        return rep;
      });
    }
    // Convert ASCII question/comma to Arabic punctuation when Arabic letters exist.
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(text)) {
      text = text.replaceAll('?', '؟').replaceAll(RegExp(r',\s*'), '، ');
    }
    return text.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }
}
