import 'dart:math';

import 'package:flutter/material.dart';

import '../../app/l10n/app_localizations.dart';

/// Phase 7 Insights screen: Reading Heatmap, Token Telemetry, Release Calendar & Random Draw.
class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  final List<String> _pool = const <String>[
    'أميرة الظلال',
    'رحلة الشمال',
    'المدينة الصامتة',
    'أصداء السيف',
  ];
  final Set<String> _drawnThisRound = <String>{};
  List<String> _lastDraw = const <String>[];
  double _inputRatePer1M = 0.14;
  double _outputRatePer1M = 0.28;

  static const List<int> _heatmapLevels = <int>[
    0, 1, 2, 3, 1, 0, 2, //
    3, 4, 2, 1, 2, 3, 1, //
    0, 2, 4, 3, 2, 1, 2, //
    1, 3, 4, 2, 3, 4, 3,
  ];

  void _drawRandom(int count) {
    final Random rng = Random(42 + _drawnThisRound.length);
    final List<String> available = _pool
        .where((String t) => !_drawnThisRound.contains(t))
        .toList();
    if (available.isEmpty) {
      _drawnThisRound.clear();
      available.addAll(_pool);
    }
    available.shuffle(rng);
    final List<String> picked = available.take(count).toList(growable: false);
    setState(() {
      _drawnThisRound.addAll(picked);
      _lastDraw = picked;
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    const int promptTokens = 92000;
    const int completionTokens = 38000;
    final double estUsd =
        (promptTokens / 1000000.0) * _inputRatePer1M +
        (completionTokens / 1000000.0) * _outputRatePer1M;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.isArabic ? 'الإحصاءات وتقويم الإصدارات' : 'Insights & Calendar',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            l10n.isArabic
                ? 'خريطة نشاط القراءة (28 يومًا)'
                : '28-Day Reading Heatmap',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: GridView.builder(
                key: const ValueKey<String>('insights_heatmap_grid'),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _heatmapLevels.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                ),
                itemBuilder: (BuildContext context, int i) {
                  final int lvl = _heatmapLevels[i];
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      color: lvl == 0
                          ? scheme.surfaceContainerHigh
                          : scheme.primary.withValues(alpha: 0.22 * lvl),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.isArabic
                ? 'استهلاك رموز الترجمة (محلي بالكامل)'
                : 'Token Telemetry (100% Local)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l10n.isArabic
                        ? 'الرموز: 92k إدخال • 38k إخراج (التقدير حسب سعرك: \$${estUsd.toStringAsFixed(4)})'
                        : 'Tokens: 92k prompt • 38k completion (Your rate est: \$${estUsd.toStringAsFixed(4)})',
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Text(l10n.isArabic ? 'سعر المليون إدخال' : 'Input \$/1M'),
                      Expanded(
                        child: Slider(
                          min: 0.0,
                          max: 5.0,
                          value: _inputRatePer1M,
                          onChanged: (double v) =>
                              setState(() => _inputRatePer1M = v),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: <Widget>[
                      Text(
                        l10n.isArabic ? 'سعر المليون إخراج' : 'Output \$/1M',
                      ),
                      Expanded(
                        child: Slider(
                          min: 0.0,
                          max: 15.0,
                          value: _outputRatePer1M,
                          onChanged: (double v) =>
                              setState(() => _outputRatePer1M = v),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.isArabic
                ? 'تقويم الإصدارات المتوقعة'
                : 'Smart Release Calendar',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: const Icon(Icons.event_available_outlined),
                  title: const Text('أميرة الظلال'),
                  subtitle: Text(
                    l10n.isArabic
                        ? 'متوقع خلال 4 أيام • تنبيه فجوة فصول'
                        : 'Expected in 4 days • Chapter gap alert',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.event_outlined),
                  title: const Text('رحلة الشمال'),
                  subtitle: Text(
                    l10n.isArabic ? 'متوقع خلال 7 أيام' : 'Expected in 7 days',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.isArabic ? 'سحب عشوائي للمكتبة' : 'Random Comic Draw',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    children: <Widget>[
                      FilledButton.tonal(
                        key: const ValueKey<String>('random_draw_single'),
                        onPressed: () => _drawRandom(1),
                        child: Text(
                          l10n.isArabic ? 'اختر واحدًا' : 'Single Draw',
                        ),
                      ),
                      FilledButton.tonal(
                        key: const ValueKey<String>('random_draw_three'),
                        onPressed: () => _drawRandom(3),
                        child: Text(
                          l10n.isArabic ? 'اختر من 3' : 'Pick from 3',
                        ),
                      ),
                    ],
                  ),
                  if (_lastDraw.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: _lastDraw
                          .map((String title) => Chip(label: Text(title)))
                          .toList(growable: false),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
