import 'dart:async';
import 'dart:convert';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// One saved bubble-typography setup for translated reader text.
class ReaderTypoProfile {
  const ReaderTypoProfile({
    this.fontScale = 1.0,
    this.lineHeight = 1.35,
    this.opacity = 0.9,
    this.padding = 10.0,
    this.radius = 12.0,
    this.outline = true,
    this.weight = weightRegular,
    this.align = alignStart,
    this.scriptMode = scriptAuto,
    this.bubbleFill = fillAuto,
  });

  static const int schemaVersion = 1;

  static const double minFontScale = 0.8;
  static const double maxFontScale = 1.6;
  static const double minLineHeight = 1.1;
  static const double maxLineHeight = 2.0;
  static const double minOpacity = 0.4;
  static const double maxOpacity = 1.0;
  static const double minPadding = 4.0;
  static const double maxPadding = 20.0;
  static const double minRadius = 4.0;
  static const double maxRadius = 24.0;

  static const String weightRegular = 'regular';
  static const String weightMedium = 'medium';
  static const String weightBold = 'bold';
  static const List<String> weightOptions = [
    weightRegular,
    weightMedium,
    weightBold,
  ];

  static const String alignStart = 'start';
  static const String alignCenter = 'center';
  static const String alignEnd = 'end';
  static const List<String> alignOptions = [alignStart, alignCenter, alignEnd];

  static const String scriptAuto = 'auto';
  static const String scriptRtl = 'rtl';
  static const String scriptCjk = 'cjk';
  static const String scriptLatin = 'latin';
  static const List<String> scriptOptions = [
    scriptAuto,
    scriptRtl,
    scriptCjk,
    scriptLatin,
  ];

  static const String fillAuto = 'auto';
  static const String fillPaper = 'paper';
  static const String fillInk = 'ink';
  static const String fillNight = 'night';
  static const List<String> fillOptions = [
    fillAuto,
    fillPaper,
    fillInk,
    fillNight,
  ];

  static const ReaderTypoProfile defaults = ReaderTypoProfile();

  final double fontScale;
  final double lineHeight;
  final double opacity;
  final double padding;
  final double radius;
  final bool outline;
  final String weight;
  final String align;
  final String scriptMode;
  final String bubbleFill;

  ReaderTypoProfile copyWith({
    double? fontScale,
    double? lineHeight,
    double? opacity,
    double? padding,
    double? radius,
    bool? outline,
    String? weight,
    String? align,
    String? scriptMode,
    String? bubbleFill,
  }) {
    return ReaderTypoProfile(
      fontScale: fontScale ?? this.fontScale,
      lineHeight: lineHeight ?? this.lineHeight,
      opacity: opacity ?? this.opacity,
      padding: padding ?? this.padding,
      radius: radius ?? this.radius,
      outline: outline ?? this.outline,
      weight: weight ?? this.weight,
      align: align ?? this.align,
      scriptMode: scriptMode ?? this.scriptMode,
      bubbleFill: bubbleFill ?? this.bubbleFill,
    );
  }

  Map<String, Object> toJson() => <String, Object>{
    'version': schemaVersion,
    'fontScale': fontScale,
    'lineHeight': lineHeight,
    'opacity': opacity,
    'padding': padding,
    'radius': radius,
    'outline': outline,
    'weight': weight,
    'align': align,
    'scriptMode': scriptMode,
    'bubbleFill': bubbleFill,
  };

  static ReaderTypoProfile? fromJson(Object? value) {
    if (value is! Map) return null;
    final map = Map<String, dynamic>.from(value);

    double decimal(String key, double fallback) {
      final raw = map[key];
      if (raw is! num) return fallback;
      final parsed = raw.toDouble();
      return parsed.isFinite ? parsed : fallback;
    }

    bool flag(String key, bool fallback) {
      final raw = map[key];
      return raw is bool ? raw : fallback;
    }

    String choice(String key, List<String> options, String fallback) {
      final raw = map[key];
      if (raw is! String || !options.contains(raw)) return fallback;
      return raw;
    }

    return ReaderTypoProfile(
      fontScale: decimal(
        'fontScale',
        1.0,
      ).clamp(minFontScale, maxFontScale).toDouble(),
      lineHeight: decimal(
        'lineHeight',
        1.35,
      ).clamp(minLineHeight, maxLineHeight).toDouble(),
      opacity: decimal('opacity', 0.9).clamp(minOpacity, maxOpacity).toDouble(),
      padding: decimal(
        'padding',
        10.0,
      ).clamp(minPadding, maxPadding).toDouble(),
      radius: decimal('radius', 12.0).clamp(minRadius, maxRadius).toDouble(),
      outline: flag('outline', true),
      weight: choice('weight', weightOptions, weightRegular),
      align: choice('align', alignOptions, alignStart),
      scriptMode: choice('scriptMode', scriptOptions, scriptAuto),
      bubbleFill: choice('bubbleFill', fillOptions, fillAuto),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ReaderTypoProfile &&
        other.fontScale == fontScale &&
        other.lineHeight == lineHeight &&
        other.opacity == opacity &&
        other.padding == padding &&
        other.radius == radius &&
        other.outline == outline &&
        other.weight == weight &&
        other.align == align &&
        other.scriptMode == scriptMode &&
        other.bubbleFill == bubbleFill;
  }

  @override
  int get hashCode => Object.hash(
    fontScale,
    lineHeight,
    opacity,
    padding,
    radius,
    outline,
    weight,
    align,
    scriptMode,
    bubbleFill,
  );
}

/// Built-in typography presets offered by the typography lab.
enum ReaderTypoPreset { balanced, largePrint, tallLines, highContrast }

/// SharedPreferences-backed store for bubble typography profiles and slots.
abstract final class ReaderTypographyStore {
  static const String keyPrefix = 'reader_typo_';
  static const String profileKey = 'reader_typo_profile_v1';
  static const String slotsKey = 'reader_typo_slots_v1';
  static const int slotCount = 2;

  static const ReaderTypoProfile balanced = ReaderTypoProfile();

  static const ReaderTypoProfile largePrint = ReaderTypoProfile(
    fontScale: 1.35,
    lineHeight: 1.5,
    opacity: 0.95,
    padding: 14,
    radius: 14,
    outline: true,
    weight: 'medium',
    align: 'center',
    scriptMode: 'auto',
    bubbleFill: 'paper',
  );

  static const ReaderTypoProfile tallLines = ReaderTypoProfile(
    fontScale: 1.0,
    lineHeight: 1.8,
    opacity: 0.9,
    padding: 12,
    radius: 10,
    outline: true,
    weight: 'regular',
    align: 'start',
    scriptMode: 'auto',
    bubbleFill: 'auto',
  );

  static const ReaderTypoProfile highContrast = ReaderTypoProfile(
    fontScale: 1.1,
    lineHeight: 1.4,
    opacity: 1.0,
    padding: 12,
    radius: 8,
    outline: true,
    weight: 'bold',
    align: 'center',
    scriptMode: 'auto',
    bubbleFill: 'ink',
  );

  static ReaderTypoProfile presetFor(ReaderTypoPreset preset) {
    return switch (preset) {
      ReaderTypoPreset.balanced => balanced,
      ReaderTypoPreset.largePrint => largePrint,
      ReaderTypoPreset.tallLines => tallLines,
      ReaderTypoPreset.highContrast => highContrast,
    };
  }

  static String presetLabelKey(ReaderTypoPreset preset) {
    return switch (preset) {
      ReaderTypoPreset.balanced => 'readerTypoLabPresetBalanced',
      ReaderTypoPreset.largePrint => 'readerTypoLabPresetLarge',
      ReaderTypoPreset.tallLines => 'readerTypoLabPresetTall',
      ReaderTypoPreset.highContrast => 'readerTypoLabPresetContrast',
    };
  }

  static Future<void> applyPreset(
    SharedPreferences? prefs,
    ReaderTypoPreset preset,
  ) async {
    await saveProfile(prefs, presetFor(preset));
  }

  static ReaderTypoProfile loadProfile(SharedPreferences? prefs) {
    final raw = prefs?.getString(profileKey);
    if (raw == null || raw.isEmpty) return const ReaderTypoProfile();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const ReaderTypoProfile();
      return ReaderTypoProfile.fromJson(decoded) ?? const ReaderTypoProfile();
    } catch (_) {
      return const ReaderTypoProfile();
    }
  }

  static Future<void> saveProfile(
    SharedPreferences? prefs,
    ReaderTypoProfile profile,
  ) async {
    if (prefs == null) return;
    await prefs.setString(profileKey, jsonEncode(profile.toJson()));
  }

  static Map<int, ReaderTypoProfile> loadSlots(SharedPreferences? prefs) {
    final raw = prefs?.getString(slotsKey);
    if (raw == null || raw.isEmpty) return const <int, ReaderTypoProfile>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <int, ReaderTypoProfile>{};
      final result = <int, ReaderTypoProfile>{};
      decoded.forEach((dynamic key, dynamic value) {
        final slot = int.tryParse('$key');
        final profile = ReaderTypoProfile.fromJson(value);
        if (slot == null || slot < 0 || slot >= slotCount || profile == null) {
          return;
        }
        result[slot] = profile;
      });
      return result;
    } catch (_) {
      return const <int, ReaderTypoProfile>{};
    }
  }

  static Future<void> saveSlot(
    SharedPreferences? prefs,
    int slot,
    ReaderTypoProfile profile,
  ) async {
    if (prefs == null || slot < 0 || slot >= slotCount) return;
    final current = Map<int, ReaderTypoProfile>.from(loadSlots(prefs));
    current[slot] = profile;
    await prefs.setString(
      slotsKey,
      jsonEncode({
        for (final entry in current.entries)
          '${entry.key}': entry.value.toJson(),
      }),
    );
  }

  static Future<void> clearSlot(SharedPreferences? prefs, int slot) async {
    if (prefs == null || slot < 0 || slot >= slotCount) return;
    final current = Map<int, ReaderTypoProfile>.from(loadSlots(prefs));
    current.remove(slot);
    if (current.isEmpty) {
      await prefs.remove(slotsKey);
      return;
    }
    await prefs.setString(
      slotsKey,
      jsonEncode({
        for (final entry in current.entries)
          '${entry.key}': entry.value.toJson(),
      }),
    );
  }

  static Future<void> resetAll(SharedPreferences? prefs) async {
    if (prefs == null) return;
    await prefs.remove(profileKey);
    await prefs.remove(slotsKey);
  }

  static String exportSummary(ReaderTypoProfile profile) {
    return [
      'Bubble typography',
      'Font scale: ${profile.fontScale.toStringAsFixed(2)}x',
      'Line height: ${profile.lineHeight.toStringAsFixed(2)}',
      'Opacity: ${(profile.opacity * 100).round()}%',
      'Padding: ${profile.padding.toStringAsFixed(0)}',
      'Radius: ${profile.radius.toStringAsFixed(0)}',
      'Outline: ${profile.outline ? 'on' : 'off'}',
      'Weight: ${profile.weight}',
      'Align: ${profile.align}',
      'Script: ${profile.scriptMode}',
      'Fill: ${profile.bubbleFill}',
    ].join('\n');
  }
}

TextDirection _directionFor(String scriptMode, String sample) {
  switch (scriptMode) {
    case ReaderTypoProfile.scriptRtl:
      return TextDirection.rtl;
    case ReaderTypoProfile.scriptLatin:
    case ReaderTypoProfile.scriptCjk:
      return TextDirection.ltr;
    default:
      final rtl = sample.runes.any(
        (rune) => rune >= 0x0600 && rune <= 0x06FF,
      );
      return rtl ? TextDirection.rtl : TextDirection.ltr;
  }
}

TextAlign _alignFor(String align) {
  return switch (align) {
    ReaderTypoProfile.alignCenter => TextAlign.center,
    ReaderTypoProfile.alignEnd => TextAlign.end,
    _ => TextAlign.start,
  };
}

FontWeight _weightFor(String weight) {
  return switch (weight) {
    ReaderTypoProfile.weightMedium => FontWeight.w600,
    ReaderTypoProfile.weightBold => FontWeight.w800,
    _ => FontWeight.w400,
  };
}

Color _fillFor(String fill, ColorScheme scheme) {
  return switch (fill) {
    ReaderTypoProfile.fillPaper => const Color(0xFFFFF8EC),
    ReaderTypoProfile.fillInk => const Color(0xFF141821),
    ReaderTypoProfile.fillNight => const Color(0xFF0A1020),
    _ => scheme.surfaceContainerHigh,
  };
}

Color _textFor(String fill, ColorScheme scheme) {
  return switch (fill) {
    ReaderTypoProfile.fillPaper => const Color(0xFF1A1714),
    ReaderTypoProfile.fillInk || ReaderTypoProfile.fillNight =>
      const Color(0xFFF7F3EA),
    _ => scheme.onSurface,
  };
}

Color _outlineFor(String fill, ColorScheme scheme) {
  return switch (fill) {
    ReaderTypoProfile.fillPaper => Colors.white,
    ReaderTypoProfile.fillInk || ReaderTypoProfile.fillNight => Colors.black,
    _ =>
      scheme.brightness == Brightness.dark ? Colors.black : Colors.white,
  };
}

/// Live preview of a translated reader bubble drawn with [profile].
class ReaderTypoPreview extends StatelessWidget {
  const ReaderTypoPreview({
    super.key,
    required this.profile,
    this.sampleText = 'مرحبًا بك في القارئ',
  });

  final ReaderTypoProfile profile;
  final String sampleText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fontScale = profile.fontScale
        .clamp(ReaderTypoProfile.minFontScale, ReaderTypoProfile.maxFontScale)
        .toDouble();
    final lineHeight = profile.lineHeight
        .clamp(
          ReaderTypoProfile.minLineHeight,
          ReaderTypoProfile.maxLineHeight,
        )
        .toDouble();
    final opacity = profile.opacity
        .clamp(ReaderTypoProfile.minOpacity, ReaderTypoProfile.maxOpacity)
        .toDouble();
    final padding = profile.padding
        .clamp(ReaderTypoProfile.minPadding, ReaderTypoProfile.maxPadding)
        .toDouble();
    final radius = profile.radius
        .clamp(ReaderTypoProfile.minRadius, ReaderTypoProfile.maxRadius)
        .toDouble();
    final direction = _directionFor(profile.scriptMode, sampleText);
    final textAlign = _alignFor(profile.align);
    final fill = _fillFor(profile.bubbleFill, scheme);
    final base = TextStyle(
      fontFamily: BestFonts.text,
      fontSize: 14 * fontScale,
      height: lineHeight,
      fontWeight: _weightFor(profile.weight),
      letterSpacing: 0,
    );
    final fillStyle = base.copyWith(color: _textFor(profile.bubbleFill, scheme));
    final strokeStyle = base.copyWith(
      foreground: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round
        ..color = _outlineFor(profile.bubbleFill, scheme),
    );

    return Directionality(
      textDirection: direction,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Opacity(
            opacity: opacity,
            child: Container(
              padding: EdgeInsets.all(padding),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Stack(
                fit: StackFit.loose,
                children: [
                  if (profile.outline)
                    ExcludeSemantics(
                      child: Text(
                        sampleText,
                        textAlign: textAlign,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: strokeStyle,
                      ),
                    ),
                  Text(
                    sampleText,
                    textAlign: textAlign,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: fillStyle,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reader-only lab for tuning translated-bubble typography.
class ReaderTypographyLabSheet extends ConsumerStatefulWidget {
  const ReaderTypographyLabSheet({
    super.key,
    required this.media,
    this.onChanged,
  });

  final Media media;
  final VoidCallback? onChanged;

  @override
  ConsumerState<ReaderTypographyLabSheet> createState() =>
      _ReaderTypographyLabSheetState();
}

class _ReaderTypographyLabSheetState
    extends ConsumerState<ReaderTypographyLabSheet> {
  late ReaderTypoProfile _profile;
  late Map<int, ReaderTypoProfile> _slots;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(preferencesProvider);
    _profile = ReaderTypographyStore.loadProfile(prefs);
    _slots = ReaderTypographyStore.loadSlots(prefs);
  }

  SharedPreferences? get _prefs => ref.read(preferencesProvider);

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    widget.onChanged?.call();
  }

  void _setProfile(ReaderTypoProfile next) {
    _profile = next;
    unawaited(ReaderTypographyStore.saveProfile(_prefs, next));
    _refresh();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  static double _stepValue(num value, double min, double max) {
    final clamped = value.clamp(min, max).toDouble();
    return (clamped * 100).round() / 100;
  }

  void _applyPreset(ReaderTypoPreset preset) {
    _setProfile(ReaderTypographyStore.presetFor(preset));
    _snack(AppLocalizations.of(context).readerTypoLabPresetApplied);
  }

  void _saveSlot(int slot) {
    final profile = _profile;
    _slots = <int, ReaderTypoProfile>{..._slots, slot: profile};
    unawaited(ReaderTypographyStore.saveSlot(_prefs, slot, profile));
    _refresh();
    _snack(AppLocalizations.of(context).readerTypoLabSlotSaved);
  }

  void _applySlot(int slot) {
    final profile = _slots[slot];
    if (profile == null) return;
    _setProfile(profile);
    _snack(AppLocalizations.of(context).readerTypoLabSlotApplied);
  }

  void _clearSlot(int slot) {
    _slots = Map<int, ReaderTypoProfile>.from(_slots)..remove(slot);
    unawaited(ReaderTypographyStore.clearSlot(_prefs, slot));
    _refresh();
    _snack(AppLocalizations.of(context).readerTypoLabSlotCleared);
  }

  Future<void> _resetAll() async {
    final l10n = AppLocalizations.of(context);
    await ReaderTypographyStore.resetAll(_prefs);
    if (!mounted) return;
    _profile = const ReaderTypoProfile();
    _slots = const <int, ReaderTypoProfile>{};
    _refresh();
    _snack(l10n.readerTypoLabResetDone);
  }

  Future<void> _copySummary() async {
    final l10n = AppLocalizations.of(context);
    final summary = ReaderTypographyStore.exportSummary(_profile);
    await Clipboard.setData(ClipboardData(text: summary));
    if (!mounted) return;
    _snack(l10n.readerTypoLabCopied);
  }

  String _presetLabel(AppLocalizations l10n, ReaderTypoPreset preset) {
    return switch (preset) {
      ReaderTypoPreset.balanced => l10n.readerTypoLabPresetBalanced,
      ReaderTypoPreset.largePrint => l10n.readerTypoLabPresetLarge,
      ReaderTypoPreset.tallLines => l10n.readerTypoLabPresetTall,
      ReaderTypoPreset.highContrast => l10n.readerTypoLabPresetContrast,
    };
  }

  Key _presetKey(ReaderTypoPreset preset) {
    return switch (preset) {
      ReaderTypoPreset.balanced => const ValueKey('reader-typo-preset-balanced'),
      ReaderTypoPreset.largePrint => const ValueKey(
        'reader-typo-preset-large',
      ),
      ReaderTypoPreset.tallLines => const ValueKey('reader-typo-preset-tall'),
      ReaderTypoPreset.highContrast => const ValueKey(
        'reader-typo-preset-contrast',
      ),
    };
  }

  String _weightLabel(AppLocalizations l10n, String weight) {
    return switch (weight) {
      ReaderTypoProfile.weightMedium => l10n.readerTypoLabWeightMedium,
      ReaderTypoProfile.weightBold => l10n.readerTypoLabWeightBold,
      _ => l10n.readerTypoLabWeightRegular,
    };
  }

  String _alignLabel(AppLocalizations l10n, String align) {
    return switch (align) {
      ReaderTypoProfile.alignCenter => l10n.readerTypoLabAlignCenter,
      ReaderTypoProfile.alignEnd => l10n.readerTypoLabAlignEnd,
      _ => l10n.readerTypoLabAlignStart,
    };
  }

  String _scriptLabel(AppLocalizations l10n, String script) {
    return switch (script) {
      ReaderTypoProfile.scriptRtl => l10n.readerTypoLabScriptRtl,
      ReaderTypoProfile.scriptCjk => l10n.readerTypoLabScriptCjk,
      ReaderTypoProfile.scriptLatin => l10n.readerTypoLabScriptLatin,
      _ => l10n.readerTypoLabScriptAuto,
    };
  }

  String _fillLabel(AppLocalizations l10n, String fill) {
    return switch (fill) {
      ReaderTypoProfile.fillPaper => l10n.readerTypoLabFillPaper,
      ReaderTypoProfile.fillInk => l10n.readerTypoLabFillInk,
      ReaderTypoProfile.fillNight => l10n.readerTypoLabFillNight,
      _ => l10n.readerTypoLabFillAuto,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final height = (MediaQuery.sizeOf(context).height * 0.86)
        .clamp(320.0, 780.0)
        .toDouble();
    final profile = _profile;

    final preview = <Widget>[
      _section(theme, l10n.readerTypoLabPreview),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(BestSpace.md),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(BestRadius.md),
        ),
        child: ReaderTypoPreview(
          key: const ValueKey('reader-typo-preview'),
          profile: profile,
          sampleText: l10n.readerTypoLabSample,
        ),
      ),
    ];

    final presets = <Widget>[
      _section(theme, l10n.readerTypoLabPresets),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final preset in ReaderTypoPreset.values)
            _choice(
              key: _presetKey(preset),
              label: _presetLabel(l10n, preset),
              selected: false,
              onSelected: () => _applyPreset(preset),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerTypoLabMyPresets),
      for (var slot = 0; slot < ReaderTypographyStore.slotCount; slot++)
        Container(
          margin: const EdgeInsets.only(bottom: BestSpace.xs),
          padding: const EdgeInsets.fromLTRB(
            BestSpace.md,
            BestSpace.xs,
            BestSpace.md,
            BestSpace.xs,
          ),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(BestRadius.md),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(
                  top: BestSpace.xs,
                  bottom: BestSpace.xs,
                ),
                child: Text(
                  '${l10n.readerTypoLabSlot} ${slot + 1} · '
                  '${_slots.containsKey(slot) ? '✓' : l10n.readerTypoLabEmpty}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Wrap(
                spacing: BestSpace.xs,
                runSpacing: BestSpace.xs,
                children: [
                  _actionButton(
                    key: ValueKey('reader-typo-save-$slot'),
                    icon: Icons.save_outlined,
                    label: l10n.readerTypoLabSaveSlot,
                    onPressed: () => _saveSlot(slot),
                  ),
                  _actionButton(
                    key: ValueKey('reader-typo-apply-$slot'),
                    icon: Icons.play_arrow_rounded,
                    label: l10n.readerTypoLabApplySlot,
                    onPressed: _slots.containsKey(slot)
                        ? () => _applySlot(slot)
                        : null,
                  ),
                  _actionButton(
                    key: ValueKey('reader-typo-clear-$slot'),
                    icon: Icons.delete_outline_rounded,
                    label: l10n.readerTypoLabClearSlot,
                    onPressed: _slots.containsKey(slot)
                        ? () => _clearSlot(slot)
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: BestSpace.xs),
            ],
          ),
        ),
    ];

    final text = <Widget>[
      _section(theme, l10n.readerTypoLabText),
      _valueLabel(
        theme,
        '${l10n.readerTypoLabFontScale} · '
        '${profile.fontScale.toStringAsFixed(2)}×',
      ),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _stepButton(
            key: const ValueKey('reader-typo-font-dec'),
            icon: Icons.remove_rounded,
            onPressed: () => _setProfile(
              profile.copyWith(
                fontScale: _stepValue(
                  profile.fontScale - 0.1,
                  ReaderTypoProfile.minFontScale,
                  ReaderTypoProfile.maxFontScale,
                ),
              ),
            ),
          ),
          _stepButton(
            key: const ValueKey('reader-typo-font-inc'),
            icon: Icons.add_rounded,
            onPressed: () => _setProfile(
              profile.copyWith(
                fontScale: _stepValue(
                  profile.fontScale + 0.1,
                  ReaderTypoProfile.minFontScale,
                  ReaderTypoProfile.maxFontScale,
                ),
              ),
            ),
          ),
        ],
      ),
      _valueLabel(
        theme,
        '${l10n.readerTypoLabLineHeight} · '
        '${profile.lineHeight.toStringAsFixed(2)}',
      ),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _stepButton(
            key: const ValueKey('reader-typo-line-dec'),
            icon: Icons.remove_rounded,
            onPressed: () => _setProfile(
              profile.copyWith(
                lineHeight: _stepValue(
                  profile.lineHeight - 0.1,
                  ReaderTypoProfile.minLineHeight,
                  ReaderTypoProfile.maxLineHeight,
                ),
              ),
            ),
          ),
          _stepButton(
            key: const ValueKey('reader-typo-line-inc'),
            icon: Icons.add_rounded,
            onPressed: () => _setProfile(
              profile.copyWith(
                lineHeight: _stepValue(
                  profile.lineHeight + 0.1,
                  ReaderTypoProfile.minLineHeight,
                  ReaderTypoProfile.maxLineHeight,
                ),
              ),
            ),
          ),
        ],
      ),
      _subLabel(theme, l10n.readerTypoLabOpacity),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-typo-opacity-low'),
            label: l10n.readerTypoLabLow,
            selected: (profile.opacity - 0.6).abs() < 0.02,
            onSelected: () =>
                _setProfile(profile.copyWith(opacity: 0.6)),
          ),
          _choice(
            key: const ValueKey('reader-typo-opacity-mid'),
            label: l10n.readerTypoLabMedium,
            selected: (profile.opacity - 0.8).abs() < 0.02,
            onSelected: () =>
                _setProfile(profile.copyWith(opacity: 0.8)),
          ),
          _choice(
            key: const ValueKey('reader-typo-opacity-high'),
            label: l10n.readerTypoLabHigh,
            selected: (profile.opacity - 1.0).abs() < 0.02,
            onSelected: () =>
                _setProfile(profile.copyWith(opacity: 1.0)),
          ),
        ],
      ),
    ];

    final shape = <Widget>[
      _section(theme, l10n.readerTypoLabShape),
      _valueLabel(
        theme,
        '${l10n.readerTypoLabPadding} · '
        '${profile.padding.toStringAsFixed(0)}',
      ),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _stepButton(
            key: const ValueKey('reader-typo-padding-dec'),
            icon: Icons.remove_rounded,
            onPressed: () => _setProfile(
              profile.copyWith(
                padding: _stepValue(
                  profile.padding - 2,
                  ReaderTypoProfile.minPadding,
                  ReaderTypoProfile.maxPadding,
                ),
              ),
            ),
          ),
          _stepButton(
            key: const ValueKey('reader-typo-padding-inc'),
            icon: Icons.add_rounded,
            onPressed: () => _setProfile(
              profile.copyWith(
                padding: _stepValue(
                  profile.padding + 2,
                  ReaderTypoProfile.minPadding,
                  ReaderTypoProfile.maxPadding,
                ),
              ),
            ),
          ),
        ],
      ),
      _valueLabel(
        theme,
        '${l10n.readerTypoLabRadius} · '
        '${profile.radius.toStringAsFixed(0)}',
      ),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _stepButton(
            key: const ValueKey('reader-typo-radius-dec'),
            icon: Icons.remove_rounded,
            onPressed: () => _setProfile(
              profile.copyWith(
                radius: _stepValue(
                  profile.radius - 2,
                  ReaderTypoProfile.minRadius,
                  ReaderTypoProfile.maxRadius,
                ),
              ),
            ),
          ),
          _stepButton(
            key: const ValueKey('reader-typo-radius-inc'),
            icon: Icons.add_rounded,
            onPressed: () => _setProfile(
              profile.copyWith(
                radius: _stepValue(
                  profile.radius + 2,
                  ReaderTypoProfile.minRadius,
                  ReaderTypoProfile.maxRadius,
                ),
              ),
            ),
          ),
        ],
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              child: Text(
                l10n.readerTypoLabOutline,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Switch.adaptive(
              key: const ValueKey('reader-typo-outline'),
              value: profile.outline,
              onChanged: (value) => _setProfile(profile.copyWith(outline: value)),
            ),
          ],
        ),
      ),
      _subLabel(theme, l10n.readerTypoLabWeight),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final weight in ReaderTypoProfile.weightOptions)
            _choice(
              key: ValueKey('reader-typo-weight-$weight'),
              label: _weightLabel(l10n, weight),
              selected: profile.weight == weight,
              onSelected: () =>
                  _setProfile(profile.copyWith(weight: weight)),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerTypoLabAlign),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final align in ReaderTypoProfile.alignOptions)
            _choice(
              key: ValueKey('reader-typo-align-$align'),
              label: _alignLabel(l10n, align),
              selected: profile.align == align,
              onSelected: () => _setProfile(profile.copyWith(align: align)),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerTypoLabScript),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final script in ReaderTypoProfile.scriptOptions)
            _choice(
              key: ValueKey('reader-typo-script-$script'),
              label: _scriptLabel(l10n, script),
              selected: profile.scriptMode == script,
              onSelected: () =>
                  _setProfile(profile.copyWith(scriptMode: script)),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerTypoLabFill),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final fill in ReaderTypoProfile.fillOptions)
            _choice(
              key: ValueKey('reader-typo-fill-$fill'),
              label: _fillLabel(l10n, fill),
              selected: profile.bubbleFill == fill,
              onSelected: () =>
                  _setProfile(profile.copyWith(bubbleFill: fill)),
            ),
        ],
      ),
    ];

    final actions = <Widget>[
      _section(theme, l10n.readerTypoLabActions),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-typo-copy'),
          icon: Icons.copy_rounded,
          label: l10n.readerTypoLabCopy,
          onPressed: () => unawaited(_copySummary()),
        ),
        _actionButton(
          key: const ValueKey('reader-typo-reset'),
          icon: Icons.restart_alt_rounded,
          label: l10n.readerTypoLabReset,
          onPressed: () => unawaited(_resetAll()),
        ),
      ]),
    ];

    return SafeArea(
      key: const ValueKey('reader-typo-sheet'),
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                BestSpace.xl,
                BestSpace.sm,
                BestSpace.sm,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.readerTypoLabTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.media.displayTitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('reader-typo-close'),
                    tooltip: l10n.readerTypoLabClose,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  BestSpace.xl,
                  BestSpace.xs,
                  BestSpace.xl,
                  BestSpace.xl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(
                        top: BestSpace.sm,
                        bottom: BestSpace.xs,
                      ),
                      child: Text(
                        l10n.readerTypoLabSubtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    ...preview,
                    ...presets,
                    ...text,
                    ...shape,
                    ...actions,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.lg, bottom: BestSpace.sm),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _subLabel(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.xs, bottom: BestSpace.xs),
      child: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _valueLabel(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.sm, bottom: BestSpace.xs),
      child: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _stepButton({
    required Key key,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      child: Icon(icon, size: 20),
    );
  }

  Widget _actionButton({
    Key? key,
    IconData? icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16),
            const SizedBox(width: BestSpace.xs),
          ],
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Widget _buttonGrid(List<Widget> buttons) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = BestSpace.sm;
        final width = ((constraints.maxWidth - gap) / 2).clamp(120.0, 360.0);
        return Wrap(
          spacing: gap,
          runSpacing: BestSpace.xs,
          children: [
            for (final button in buttons) SizedBox(width: width, child: button),
          ],
        );
      },
    );
  }

  Widget _choice({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    return ConstrainedBox(
      key: key,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: ChoiceChip(
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => onSelected(),
        ),
      ),
    );
  }
}
