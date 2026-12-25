import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/l10n/app_localizations.dart';

enum CompareViewMode { original, cleaned, finalRender }

@immutable
class StudioEditableBlock {
  const StudioEditableBlock({
    required this.keyId,
    required this.order,
    required this.source,
    required this.translation,
    this.locked = false,
    this.dismissedNotText = false,
  });

  final String keyId;
  final int order;
  final String source;
  final String translation;
  final bool locked;
  final bool dismissedNotText;

  StudioEditableBlock copyWith({
    String? translation,
    bool? locked,
    bool? dismissedNotText,
  }) {
    return StudioEditableBlock(
      keyId: keyId,
      order: order,
      source: source,
      translation: translation ?? this.translation,
      locked: locked ?? this.locked,
      dismissedNotText: dismissedNotText ?? this.dismissedNotText,
    );
  }
}

/// Phase 8 Interactive Proofread Studio: Story Panel with 400 ms autosave,
/// project-wide refit slider, Original/Cleaned/Final switcher, and CSV/CBZ actions.
class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  CompareViewMode _compare = CompareViewMode.finalRender;
  double _projectRefitScale = 1.0;
  DateTime? _lastAutosave;
  Timer? _autosaveTimer;

  List<StudioEditableBlock> _blocks = const <StudioEditableBlock>[
    StudioEditableBlock(
      keyId: 'p1_b1',
      order: 1,
      source: '待って！',
      translation: 'انتظر لحظة!',
    ),
    StudioEditableBlock(
      keyId: 'p1_b2',
      order: 2,
      source: '行こう、時間がない。',
      translation: 'هيا بنا، ليس لدينا وقت.',
    ),
  ];

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    super.dispose();
  }

  void _updateTranslation(String keyId, String next) {
    setState(() {
      _blocks = _blocks
          .map(
            (StudioEditableBlock b) =>
                b.keyId == keyId ? b.copyWith(translation: next) : b,
          )
          .toList(growable: false);
    });
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) {
        setState(() => _lastAutosave = DateTime.now());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.isArabic ? 'استوديو المراجعة والتدقيق' : 'Proofread Studio',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          SegmentedButton<CompareViewMode>(
            key: const ValueKey<String>('studio_compare_selector'),
            segments: <ButtonSegment<CompareViewMode>>[
              ButtonSegment<CompareViewMode>(
                value: CompareViewMode.original,
                label: Text(l10n.isArabic ? 'الأصل' : 'Original'),
              ),
              ButtonSegment<CompareViewMode>(
                value: CompareViewMode.cleaned,
                label: Text(l10n.isArabic ? 'منظّف' : 'Cleaned'),
              ),
              ButtonSegment<CompareViewMode>(
                value: CompareViewMode.finalRender,
                label: Text(l10n.isArabic ? 'النهائي' : 'Final'),
              ),
            ],
            selected: <CompareViewMode>{_compare},
            onSelectionChanged: (Set<CompareViewMode> s) =>
                setState(() => _compare = s.first),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l10n.isArabic
                        ? 'إعادة ملاءمة المشروع بدون إعادة كشف (${(_projectRefitScale * 100).round()}%)'
                        : 'Project-Wide Refit (${(_projectRefitScale * 100).round()}%)',
                  ),
                  Slider(
                    min: 0.75,
                    max: 1.5,
                    value: _projectRefitScale,
                    onChanged: (double v) =>
                        setState(() => _projectRefitScale = v),
                  ),
                  if (_lastAutosave != null)
                    Text(
                      l10n.isArabic
                          ? 'تم الحفظ التلقائي (400ms)'
                          : 'Autosaved (400 ms)',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          ..._blocks.map((StudioEditableBlock b) {
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        CircleAvatar(radius: 12, child: Text('${b.order}')),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            b.source,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.isArabic ? 'قفل' : 'Lock',
                          onPressed: () {
                            setState(() {
                              _blocks = _blocks
                                  .map(
                                    (StudioEditableBlock item) =>
                                        item.keyId == b.keyId
                                        ? item.copyWith(locked: !item.locked)
                                        : item,
                                  )
                                  .toList(growable: false);
                            });
                          },
                          icon: Icon(
                            b.locked ? Icons.lock : Icons.lock_open_outlined,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: ValueKey<String>('studio_field_${b.keyId}'),
                      initialValue: b.translation,
                      enabled: !b.locked && !b.dismissedNotText,
                      textDirection: TextDirection.rtl,
                      onChanged: (String v) => _updateTranslation(b.keyId, v),
                      decoration: InputDecoration(
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.table_chart_outlined),
                label: Text(
                  l10n.isArabic ? 'تصدير / استيراد CSV' : 'CSV Round-Trip',
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: () {},
                icon: const Icon(Icons.archive_outlined),
                label: Text(
                  l10n.isArabic
                      ? 'تصدير CBZ نظيف / مترجم'
                      : 'Export Clean / Translated CBZ',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
