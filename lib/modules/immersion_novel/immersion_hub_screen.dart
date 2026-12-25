import 'package:flutter/material.dart';

import '../../app/l10n/app_localizations.dart';

/// Sample offline dictionary entry mirrored from `best_immersion::DictionaryEntry`.
@immutable
class OfflineDictHit {
  const OfflineDictHit({
    required this.expression,
    required this.reading,
    required this.meaningAr,
    required this.meaningEn,
    required this.pitchDownstep,
    required this.frequencyRank,
  });

  final String expression;
  final String reading;
  final String meaningAr;
  final String meaningEn;
  final int pitchDownstep;
  final int frequencyRank;
}

/// Phase 11 Optional Language-Immersion (Zero-WebView Dict + Anki + `.mokuro`)
/// & Multi-Volume Light Novel EPUB Mode.
class ImmersionNovelScreen extends StatefulWidget {
  const ImmersionNovelScreen({super.key});

  @override
  State<ImmersionNovelScreen> createState() => _ImmersionNovelScreenState();
}

class _ImmersionNovelScreenState extends State<ImmersionNovelScreen> {
  late final TextEditingController _searchController;
  String _query = '待つ';
  bool _showSourceText = true;
  bool _ankiNoteTypeConsent = false;
  bool _sepiaNovelTheme = true;
  double _novelFontSize = 18.0;
  String? _ankiStatus;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: _query);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  static const List<OfflineDictHit> _entries = <OfflineDictHit>[
    OfflineDictHit(
      expression: '待つ',
      reading: 'まつ',
      meaningAr: 'ينتظر، يترقّب',
      meaningEn: 'to wait, to await',
      pitchDownstep: 1,
      frequencyRank: 120,
    ),
    OfflineDictHit(
      expression: '時間',
      reading: 'じかん',
      meaningAr: 'وقت، زمن',
      meaningEn: 'time, hours',
      pitchDownstep: 0,
      frequencyRank: 95,
    ),
  ];

  static const List<String> _orderedVolumes = <String>[
    'الرواية ٢ — فصل الفجر.epub',
    'الرواية ١٠ — بوابة الشمال.epub',
    '異世界 上.epub',
    '異世界 中.epub',
    '異世界 下.epub',
  ];

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final List<OfflineDictHit> hits = _entries
        .where(
          (OfflineDictHit e) =>
              _query.trim().isEmpty ||
              e.expression.contains(_query.trim()) ||
              e.reading.contains(_query.trim()) ||
              e.meaningAr.contains(_query.trim()),
        )
        .toList(growable: false);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            l10n.isArabic
                ? 'التعلّم اللغوي والروايات (EPUB)'
                : 'Immersion & Light Novels',
          ),
          bottom: TabBar(
            tabs: <Widget>[
              Tab(
                icon: const Icon(Icons.book_outlined),
                text: l10n.isArabic ? 'القاموس و Anki' : 'Dictionary & Anki',
              ),
              Tab(
                icon: const Icon(Icons.auto_stories_outlined),
                text: l10n.isArabic ? 'الروايات الخفيفة' : 'Light Novels',
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: <Widget>[
            _buildImmersionTab(context, l10n, hits),
            _buildNovelTab(context, l10n),
          ],
        ),
      ),
    );
  }

  Widget _buildImmersionTab(
    BuildContext context,
    AppLocalizations l10n,
    List<OfflineDictHit> hits,
  ) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        l10n.isArabic
                            ? 'تبديل نص الفقاعة الحيّة (المصدر ↔ الترجمة)'
                            : 'Live Block Toggle (Source <-> Translated)',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    Switch(
                      key: const ValueKey<String>('immersion_source_toggle'),
                      value: _showSourceText,
                      onChanged: (bool v) =>
                          setState(() => _showSourceText = v),
                    ),
                  ],
                ),
                Text(
                  _showSourceText ? '待って！時間がない。' : 'انتظر لحظة! ليس لدينا وقت.',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey<String>('immersion_dict_search'),
          controller: _searchController,
          onChanged: (String v) => setState(() => _query = v),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            labelText: l10n.isArabic
                ? 'قاموس محلي فوري بدون WebView (Yomitan/Hoshidicts)'
                : 'Native Zero-WebView Dictionary Lookup',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        ...hits.map(
          (OfflineDictHit hit) => Card(
            child: ListTile(
              title: Text('${hit.expression}  【${hit.reading}】'),
              subtitle: Text('${hit.meaningAr} • ${hit.meaningEn}'),
              trailing: Chip(
                visualDensity: VisualDensity.compact,
                label: Text('#${hit.frequencyRank} • ↓${hit.pitchDownstep}'),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          key: const ValueKey<String>('anki_bridge_card'),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.isArabic
                      ? 'جسر Anki متعدد المنصات + .mokuro v0.2.0'
                      : 'Cross-Platform Anki Bridge + .mokuro v0.2.0',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                CheckboxListTile(
                  key: const ValueKey<String>('anki_consent_checkbox'),
                  contentPadding: EdgeInsets.zero,
                  value: _ankiNoteTypeConsent,
                  onChanged: (bool? v) =>
                      setState(() => _ankiNoteTypeConsent = v ?? false),
                  title: Text(
                    l10n.isArabic
                        ? 'أوافق صراحةً على إنشاء نوع بطاقة BestSentenceCard إن لم يكن موجودًا'
                        : 'Explicitly allow creating missing BestSentenceCard note type',
                  ),
                ),
                if (_ankiStatus != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _ankiStatus!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                FilledButton.icon(
                  key: const ValueKey<String>('anki_export_btn'),
                  onPressed: () {
                    setState(() {
                      if (!_ankiNoteTypeConsent) {
                        _ankiStatus = l10n.isArabic
                            ? 'تتطلب السياسة موافقتك الصريحة قبل إنشاء نوع البطاقة.'
                            : 'Explicit consent required before creating a new note type.';
                      } else {
                        _ankiStatus = l10n.isArabic
                            ? 'تم تجهيز بطاقة Anki بنجاح (AnkiDroid / AnkiMobile / AnkiConnect).'
                            : 'Anki card payload ready (AnkiDroid / AnkiMobile / AnkiConnect).';
                      }
                    });
                  },
                  icon: const Icon(Icons.style_outlined),
                  label: Text(
                    l10n.isArabic ? 'تصدير إلى Anki' : 'Export to Anki',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNovelTab(BuildContext context, AppLocalizations l10n) {
    final Color bg = _sepiaNovelTheme
        ? const Color(0xFFF3E9D2)
        : const Color(0xFF0E1014);
    final Color fg = _sepiaNovelTheme
        ? const Color(0xFF282015)
        : const Color(0xFFEAE8E1);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                l10n.isArabic
                    ? 'ترتيب المجلدات الطبيعي (EPUB)'
                    : 'Multi-Volume Natural EPUB Ordering',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ChoiceChip(
              label: Text(l10n.isArabic ? 'سيبيا' : 'Sepia'),
              selected: _sepiaNovelTheme,
              onSelected: (bool _) => setState(() => _sepiaNovelTheme = true),
            ),
            const SizedBox(width: 6),
            ChoiceChip(
              label: const Text('AMOLED'),
              selected: !_sepiaNovelTheme,
              onSelected: (bool _) => setState(() => _sepiaNovelTheme = false),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ..._orderedVolumes.map(
          (String vol) => Card(
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.menu_book_outlined),
              title: Text(vol),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Text(l10n.isArabic ? 'حجم الخط' : 'Font size'),
            Expanded(
              child: Slider(
                min: 14,
                max: 26,
                value: _novelFontSize,
                onChanged: (double v) => setState(() => _novelFontSize = v),
              ),
            ),
          ],
        ),
        Container(
          key: const ValueKey<String>('epub_reader_preview'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Text(
              'بدأت الرحلة عند الفجر، وكانت الرياح الهادئة تحمل أصداء المدينة الصامتة عبر الوادي.',
              style: TextStyle(
                color: fg,
                fontSize: _novelFontSize,
                height: 1.6,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
