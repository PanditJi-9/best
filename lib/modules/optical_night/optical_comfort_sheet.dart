import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../core/providers/app_providers.dart';

/// Tier-1 zero-ML optical tint modes mirrored from `best_night::TintMode`.
enum OpticalTintMode { none, warm, sepia, amoled, dimRed }

/// Adaptive vector ink colors for live translated Arabic/global bubbles.
@immutable
class VectorInkStyle {
  const VectorInkStyle({
    required this.bubbleBg,
    required this.textInk,
    required this.outline,
  });

  final Color bubbleBg;
  final Color textInk;
  final Color outline;
}

VectorInkStyle adaptVectorInk(OpticalTintMode tint, {bool eInkMode = false}) {
  if (eInkMode) {
    return const VectorInkStyle(
      bubbleBg: Color(0xFFFFFFFF),
      textInk: Color(0xFF000000),
      outline: Color(0xFF000000),
    );
  }
  return switch (tint) {
    OpticalTintMode.none => const VectorInkStyle(
      bubbleBg: Color(0xF5FFFFFF),
      textInk: Color(0xFF111114),
      outline: Color(0x26000000),
    ),
    OpticalTintMode.warm => const VectorInkStyle(
      bubbleBg: Color(0xF5F8EFE0),
      textInk: Color(0xFF1E1810),
      outline: Color(0x2E4A3820),
    ),
    OpticalTintMode.sepia => const VectorInkStyle(
      bubbleBg: Color(0xF5EFE2C8),
      textInk: Color(0xFF2B2014),
      outline: Color(0x33594228),
    ),
    OpticalTintMode.amoled => const VectorInkStyle(
      bubbleBg: Color(0xF00F1115),
      textInk: Color(0xFFEFECE6),
      outline: Color(0x38FFFFFF),
    ),
    OpticalTintMode.dimRed => const VectorInkStyle(
      bubbleBg: Color(0xF01A0D0D),
      textInk: Color(0xFFF4D6CF),
      outline: Color(0x38E57373),
    ),
  };
}

/// Phase 9 Optical Comfort & Optional BYOM Night-Read screen:
/// - Tier 1: Live draggable Before/After split preview, Unsharp/Clarity/Contrast,
///   Warm/Sepia/AMOLED/Dim-Red tint (0.10–0.85), Smart Edge Matting, and Vector Ink Adaptation.
/// - Tier 2: Honest BYOM Night-Read governance card (disabled until valid user model imported;
///   zero Manga109/AGPL weights bundled; yields 3->1 workers during translation).
class OpticalComfortScreen extends ConsumerStatefulWidget {
  const OpticalComfortScreen({super.key});

  @override
  ConsumerState<OpticalComfortScreen> createState() =>
      _OpticalComfortScreenState();
}

class _OpticalComfortScreenState extends ConsumerState<OpticalComfortScreen> {
  OpticalTintMode _tint = OpticalTintMode.warm;
  double _tintIntensity = 0.35;
  double _unsharp = 0.20;
  double _clarity = 0.15;
  double _contrast = 1.05;
  double _splitFraction = 0.50;
  bool _smartEdgeMatting = true;
  bool _eInkMode = false;

  @override
  void initState() {
    super.initState();
    final OpticalSettingsState cur = ref.read(opticalSettingsProvider);
    _tint = cur.tint;
    _tintIntensity = cur.tintIntensity;
    _contrast = cur.contrast;
    _eInkMode = cur.eInkMode;
  }

  void _syncLive() {
    ref.read(opticalSettingsProvider.notifier).state = OpticalSettingsState(
      tint: _tint,
      tintIntensity: _tintIntensity,
      contrast: _contrast,
      eInkMode: _eInkMode,
    );
  }

  Color _tintColor() {
    return switch (_tint) {
      OpticalTintMode.none => Colors.transparent,
      OpticalTintMode.warm => const Color(0xFFFFB74D),
      OpticalTintMode.sepia => const Color(0xFF8D6E63),
      OpticalTintMode.amoled => const Color(0xFF000000),
      OpticalTintMode.dimRed => const Color(0xFF6A1B1A),
    };
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final VectorInkStyle ink = adaptVectorInk(_tint, eInkMode: _eInkMode);
    final Color matteBg = _smartEdgeMatting
        ? (_tint == OpticalTintMode.amoled
              ? const Color(0xFF08090C)
              : const Color(0xFF1D1A16))
        : Colors.black;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.isArabic ? 'الراحة البصرية والوضع الليلي' : 'Optical Comfort',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            l10n.isArabic
                ? 'معاينة قبل / بعد (اسحب الفاصل)'
                : 'Live Before / After Split Preview',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Container(
            key: const ValueKey<String>('optical_split_preview'),
            height: 170,
            decoration: BoxDecoration(
              color: matteBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints box) {
                  final double splitX = box.maxWidth * _splitFraction;
                  return GestureDetector(
                    onHorizontalDragUpdate: (DragUpdateDetails d) {
                      setState(() {
                        _splitFraction = (d.localPosition.dx / box.maxWidth)
                            .clamp(0.10, 0.90);
                      });
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        // Original left/base half.
                        _PreviewPageMock(
                          label: l10n.isArabic ? 'الأصل' : 'Original',
                          bubbleText: 'انتظر لحظة! الطريق مغلق.',
                          ink: adaptVectorInk(OpticalTintMode.none),
                          tintOverlay: Colors.transparent,
                          tintAlpha: 0.0,
                          eInk: false,
                        ),
                        // Enhanced right half clipped by draggable split.
                        ClipRect(
                          clipper: _RightSplitClipper(_splitFraction),
                          child: _PreviewPageMock(
                            label: l10n.isArabic ? 'محسّن' : 'Enhanced',
                            bubbleText: 'انتظر لحظة! الطريق مغلق.',
                            ink: ink,
                            tintOverlay: _tintColor(),
                            tintAlpha: _tint == OpticalTintMode.none
                                ? 0.0
                                : _tintIntensity.clamp(0.10, 0.85),
                            eInk: _eInkMode,
                          ),
                        ),
                        Positioned(
                          left: splitX - 1.5,
                          top: 0,
                          bottom: 0,
                          child: Container(width: 3, color: Colors.amberAccent),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.isArabic ? 'درجة التظليل (الطبقة 1 — بدون ML)' : 'Tier-1 Tint',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: OpticalTintMode.values
                .map(
                  (OpticalTintMode mode) => ChoiceChip(
                    key: ValueKey<String>('tint_${mode.name}'),
                    label: Text(_tintLabel(mode, l10n.isArabic)),
                    selected: _tint == mode,
                    onSelected: (bool _) {
                      setState(() => _tint = mode);
                      _syncLive();
                    },
                  ),
                )
                .toList(growable: false),
          ),
          if (_tint != OpticalTintMode.none)
            _SliderRow(
              label: l10n.isArabic ? 'كثافة التظليل' : 'Tint intensity',
              value: _tintIntensity,
              min: 0.10,
              max: 0.85,
              onChanged: (double v) {
                setState(() => _tintIntensity = v);
                _syncLive();
              },
            ),
          _SliderRow(
            label: l10n.isArabic ? 'الحدة (Unsharp)' : 'Unsharp',
            value: _unsharp,
            min: 0.0,
            max: 1.0,
            onChanged: (double v) => setState(() => _unsharp = v),
          ),
          _SliderRow(
            label: l10n.isArabic ? 'الوضوح (Clarity)' : 'Clarity',
            value: _clarity,
            min: 0.0,
            max: 1.0,
            onChanged: (double v) => setState(() => _clarity = v),
          ),
          _SliderRow(
            label: l10n.isArabic ? 'التباين (Contrast)' : 'Contrast',
            value: _contrast,
            min: 0.5,
            max: 1.5,
            onChanged: (double v) {
              setState(() => _contrast = v);
              _syncLive();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              l10n.isArabic
                  ? 'توحيد لون الحواف الذكي'
                  : 'Smart Edge-Color Matting',
            ),
            value: _smartEdgeMatting,
            onChanged: (bool v) => setState(() => _smartEdgeMatting = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              l10n.isArabic
                  ? 'وضع الحبر الإلكتروني (E-Ink)'
                  : 'E-Ink High-Contrast Mode',
            ),
            value: _eInkMode,
            onChanged: (bool v) {
              setState(() => _eInkMode = v);
              _syncLive();
            },
          ),
          const SizedBox(height: 12),
          Card(
            key: const ValueKey<String>('tier2_byom_night_card'),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.nights_stay_outlined),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.isArabic
                              ? 'الطبقة 2 — الوضع الليلي المحمي للشخصيات (BYOM)'
                              : 'Tier-2 Character-Protected Night-Read (BYOM)',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.isArabic
                        ? 'الحالة: معطّل حتى استيراد نموذج BYOM متوافق تجاريًا. لا توجد أي أوزان Manga109 أو AGPL مدمجة. سقف المعالجة 3.5 MPx وتخفيض العمال تلقائيًا (3←1) أثناء الترجمة.'
                        : 'Status: Disabled until you import a commercially compliant BYOM model. Zero Manga109/AGPL weights are bundled. 3.5 MPx cap with automatic 3->1 worker yielding during translation.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _tintLabel(OpticalTintMode mode, bool isArabic) {
    return switch (mode) {
      OpticalTintMode.none => isArabic ? 'بدون' : 'None',
      OpticalTintMode.warm => isArabic ? 'دافئ' : 'Warm',
      OpticalTintMode.sepia => isArabic ? 'سيبيا' : 'Sepia',
      OpticalTintMode.amoled => 'AMOLED',
      OpticalTintMode.dimRed => isArabic ? 'أحمر خافت' : 'Dim Red',
    };
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        SizedBox(width: 120, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 42,
          child: Text(
            value.toStringAsFixed(2),
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

class _PreviewPageMock extends StatelessWidget {
  const _PreviewPageMock({
    required this.label,
    required this.bubbleText,
    required this.ink,
    required this.tintOverlay,
    required this.tintAlpha,
    required this.eInk,
  });

  final String label;
  final String bubbleText;
  final VectorInkStyle ink;
  final Color tintOverlay;
  final double tintAlpha;
  final bool eInk;

  @override
  Widget build(BuildContext context) {
    final Color pageBg = eInk ? Colors.white : const Color(0xFFECEAE4);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: pageBg),
        if (tintAlpha > 0)
          ColoredBox(color: tintOverlay.withValues(alpha: tintAlpha)),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: ink.bubbleBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ink.outline),
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                bubbleText,
                style: TextStyle(
                  color: ink.textInk,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 8,
          left: 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 11),
            ),
          ),
        ),
      ],
    );
  }
}

class _RightSplitClipper extends CustomClipper<Rect> {
  const _RightSplitClipper(this.splitFraction);

  final double splitFraction;

  @override
  Rect getClip(Size size) {
    final double x = size.width * splitFraction;
    return Rect.fromLTRB(x, 0, size.width, size.height);
  }

  @override
  bool shouldReclip(_RightSplitClipper oldClipper) {
    return oldClipper.splitFraction != splitFraction;
  }
}
