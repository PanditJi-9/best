import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// Device-local gesture tuning preferences for the reader surface.
///
/// Every value is validated and clamped on read, so stale or hand-edited
/// preferences fall back to safe defaults instead of breaking gestures.
abstract final class ReaderGestureLabStore {
  static const String sensitivityKey = 'reader_gesture_lab_sensitivity_v1';
  static const String invertHKey = 'reader_gesture_lab_invert_h_v1';
  static const String invertVKey = 'reader_gesture_lab_invert_v_v1';
  static const String tapZonesKey = 'reader_gesture_lab_tap_zones_v1';
  static const String tapZoneSizeKey = 'reader_gesture_lab_tap_zone_size_v1';
  static const String mirrorTapKey = 'reader_gesture_lab_mirror_tap_v1';
  static const String doubleTapZoomKey =
      'reader_gesture_lab_double_tap_zoom_v1';
  static const String zoomStepKey = 'reader_gesture_lab_zoom_step_v1';
  static const String longPressKey = 'reader_gesture_lab_long_press_v1';
  static const String edgeGuardKey = 'reader_gesture_lab_edge_guard_v1';
  static const String hapticKey = 'reader_gesture_lab_haptic_v1';
  static const String oneHandKey = 'reader_gesture_lab_one_hand_v1';

  static const List<String> allKeys = [
    sensitivityKey,
    invertHKey,
    invertVKey,
    tapZonesKey,
    tapZoneSizeKey,
    mirrorTapKey,
    doubleTapZoomKey,
    zoomStepKey,
    longPressKey,
    edgeGuardKey,
    hapticKey,
    oneHandKey,
  ];

  static const String sensLow = 'low';
  static const String sensMedium = 'medium';
  static const String sensHigh = 'high';
  static const List<String> sensitivities = [sensLow, sensMedium, sensHigh];

  static const String tapNarrow = 'narrow';
  static const String tapStandard = 'standard';
  static const String tapWide = 'wide';
  static const List<String> tapZoneSizes = [tapNarrow, tapStandard, tapWide];

  static const String longMenu = 'menu';
  static const String longBookmark = 'bookmark';
  static const String longOcr = 'ocr';
  static const String longOff = 'off';
  static const List<String> longPressActions = [
    longMenu,
    longBookmark,
    longOcr,
    longOff,
  ];

  static const double defaultZoomStep = 2.0;
  static const List<double> zoomSteps = [1.5, 2.0, 2.5];

  static String clampSensitivity(String value) =>
      sensitivities.contains(value) ? value : sensMedium;

  static String clampTapZoneSize(String value) =>
      tapZoneSizes.contains(value) ? value : tapStandard;

  static String clampLongPressAction(String value) =>
      longPressActions.contains(value) ? value : longMenu;

  static double clampZoomStep(double value) {
    final clamped = value.clamp(1.5, 2.5).toDouble();
    var best = defaultZoomStep;
    var distance = (clamped - defaultZoomStep).abs();
    for (final step in zoomSteps) {
      final candidate = (clamped - step).abs();
      if (candidate < distance) {
        distance = candidate;
        best = step;
      }
    }
    return best;
  }

  static String sensitivityName(SharedPreferences? prefs) {
    final raw = prefs?.getString(sensitivityKey);
    return raw == null ? sensMedium : clampSensitivity(raw);
  }

  static bool invertHorizontal(SharedPreferences? prefs) =>
      prefs?.getBool(invertHKey) ?? false;

  static bool invertVertical(SharedPreferences? prefs) =>
      prefs?.getBool(invertVKey) ?? false;

  static bool tapZonesEnabled(SharedPreferences? prefs) =>
      prefs?.getBool(tapZonesKey) ?? true;

  static String tapZoneSizeName(SharedPreferences? prefs) {
    final raw = prefs?.getString(tapZoneSizeKey);
    return raw == null ? tapStandard : clampTapZoneSize(raw);
  }

  static bool mirrorTapEnabled(SharedPreferences? prefs) =>
      prefs?.getBool(mirrorTapKey) ?? false;

  static bool doubleTapZoomEnabled(SharedPreferences? prefs) =>
      prefs?.getBool(doubleTapZoomKey) ?? true;

  static double zoomStep(SharedPreferences? prefs) {
    final raw = prefs?.getDouble(zoomStepKey) ?? defaultZoomStep;
    return clampZoomStep(raw);
  }

  static String longPressActionName(SharedPreferences? prefs) {
    final raw = prefs?.getString(longPressKey);
    return raw == null ? longMenu : clampLongPressAction(raw);
  }

  static bool edgeGuardEnabled(SharedPreferences? prefs) =>
      prefs?.getBool(edgeGuardKey) ?? true;

  static bool hapticEnabled(SharedPreferences? prefs) =>
      prefs?.getBool(hapticKey) ?? true;

  static bool oneHandEnabled(SharedPreferences? prefs) =>
      prefs?.getBool(oneHandKey) ?? false;

  static Future<void> setSensitivity(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(sensitivityKey, clampSensitivity(value));
  }

  static Future<void> setInvertHorizontal(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(invertHKey, value);
  }

  static Future<void> setInvertVertical(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(invertVKey, value);
  }

  static Future<void> setTapZones(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(tapZonesKey, value);
  }

  static Future<void> setTapZoneSize(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(tapZoneSizeKey, clampTapZoneSize(value));
  }

  static Future<void> setMirrorTap(SharedPreferences? prefs, bool value) async {
    if (prefs == null) return;
    await prefs.setBool(mirrorTapKey, value);
  }

  static Future<void> setDoubleTapZoom(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(doubleTapZoomKey, value);
  }

  static Future<void> setZoomStep(
    SharedPreferences? prefs,
    double value,
  ) async {
    if (prefs == null) return;
    await prefs.setDouble(zoomStepKey, clampZoomStep(value));
  }

  static Future<void> setLongPressAction(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null) return;
    await prefs.setString(longPressKey, clampLongPressAction(value));
  }

  static Future<void> setEdgeGuard(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(edgeGuardKey, value);
  }

  static Future<void> setHaptic(SharedPreferences? prefs, bool value) async {
    if (prefs == null) return;
    await prefs.setBool(hapticKey, value);
  }

  static Future<void> setOneHand(SharedPreferences? prefs, bool value) async {
    if (prefs == null) return;
    await prefs.setBool(oneHandKey, value);
  }

  static Future<void> clearKey(SharedPreferences? prefs, String key) async {
    if (prefs == null) return;
    await prefs.remove(key);
  }

  static Future<void> resetAll(SharedPreferences? prefs) async {
    if (prefs == null) return;
    for (final key in allKeys) {
      await prefs.remove(key);
    }
  }

  static String sensitivityLabel(AppLocalizations l10n, String value) =>
      switch (clampSensitivity(value)) {
        sensLow => l10n.readerGestureLabSensLow,
        sensHigh => l10n.readerGestureLabSensHigh,
        _ => l10n.readerGestureLabSensMedium,
      };

  static String tapZoneSizeLabel(AppLocalizations l10n, String value) =>
      switch (clampTapZoneSize(value)) {
        tapNarrow => l10n.readerGestureLabTapNarrow,
        tapWide => l10n.readerGestureLabTapWide,
        _ => l10n.readerGestureLabTapStandard,
      };

  static String longPressLabel(AppLocalizations l10n, String value) =>
      switch (clampLongPressAction(value)) {
        longBookmark => l10n.readerGestureLabLongBookmark,
        longOcr => l10n.readerGestureLabLongOcr,
        longOff => l10n.readerGestureLabLongOff,
        _ => l10n.readerGestureLabLongMenu,
      };

  static String onOff(AppLocalizations l10n, bool value) =>
      value ? l10n.readerControlOn : l10n.readerControlOff;

  /// Clipboard-friendly plain-text summary of every gesture choice.
  static String exportSummary(AppLocalizations l10n, SharedPreferences? prefs) {
    final zoom = zoomStep(prefs);
    return [
      l10n.readerGestureLabTitle,
      '${l10n.readerGestureLabSensitivity}: '
          '${sensitivityLabel(l10n, sensitivityName(prefs))}',
      '${l10n.readerGestureLabZoomToggle}: '
          '${onOff(l10n, doubleTapZoomEnabled(prefs))}',
      '${l10n.readerGestureLabZoomStep}: ${zoom.toStringAsFixed(1)}×',
      '${l10n.readerGestureLabTapToggle}: '
          '${onOff(l10n, tapZonesEnabled(prefs))}',
      '${l10n.readerGestureLabTapSize}: '
          '${tapZoneSizeLabel(l10n, tapZoneSizeName(prefs))}',
      '${l10n.readerGestureLabMirror}: '
          '${onOff(l10n, mirrorTapEnabled(prefs))}',
      '${l10n.readerGestureLabInvertH}: '
          '${onOff(l10n, invertHorizontal(prefs))}',
      '${l10n.readerGestureLabInvertV}: '
          '${onOff(l10n, invertVertical(prefs))}',
      '${l10n.readerGestureLabLongPress}: '
          '${longPressLabel(l10n, longPressActionName(prefs))}',
      '${l10n.readerGestureLabEdgeGuard}: '
          '${onOff(l10n, edgeGuardEnabled(prefs))}',
      '${l10n.readerGestureLabHaptic}: ${onOff(l10n, hapticEnabled(prefs))}',
      '${l10n.readerGestureLabOneHand}: '
          '${onOff(l10n, oneHandEnabled(prefs))}',
    ].join('\n');
  }
}

/// Reader-only gesture tuning lab: visual tap-zone preview, sensitivity, zoom
/// step, tap zones, direction, long-press action and safety feedback.
class ReaderGestureSheet extends ConsumerStatefulWidget {
  const ReaderGestureSheet({super.key, required this.media, this.onChanged});

  final Media media;
  final VoidCallback? onChanged;

  @override
  ConsumerState<ReaderGestureSheet> createState() => _ReaderGestureSheetState();
}

class _ReaderGestureSheetState extends ConsumerState<ReaderGestureSheet> {
  SharedPreferences? get _prefs => ref.read(preferencesProvider);

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    widget.onChanged?.call();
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

  void _setSensitivity(String value) {
    unawaited(ReaderGestureLabStore.setSensitivity(_prefs, value));
    _refresh();
  }

  void _setZoomStep(double value) {
    unawaited(ReaderGestureLabStore.setZoomStep(_prefs, value));
    _refresh();
  }

  void _setTapZoneSize(String value) {
    unawaited(ReaderGestureLabStore.setTapZoneSize(_prefs, value));
    _refresh();
  }

  void _setLongPressAction(String value) {
    unawaited(ReaderGestureLabStore.setLongPressAction(_prefs, value));
    _refresh();
  }

  void _setDoubleTapZoom(bool value) {
    unawaited(ReaderGestureLabStore.setDoubleTapZoom(_prefs, value));
    _refresh();
  }

  void _setTapZones(bool value) {
    unawaited(ReaderGestureLabStore.setTapZones(_prefs, value));
    _refresh();
  }

  void _setMirrorTap(bool value) {
    unawaited(ReaderGestureLabStore.setMirrorTap(_prefs, value));
    _refresh();
  }

  void _setInvertHorizontal(bool value) {
    unawaited(ReaderGestureLabStore.setInvertHorizontal(_prefs, value));
    _refresh();
  }

  void _setInvertVertical(bool value) {
    unawaited(ReaderGestureLabStore.setInvertVertical(_prefs, value));
    _refresh();
  }

  void _setEdgeGuard(bool value) {
    unawaited(ReaderGestureLabStore.setEdgeGuard(_prefs, value));
    _refresh();
  }

  void _setHaptic(bool value) {
    unawaited(ReaderGestureLabStore.setHaptic(_prefs, value));
    _refresh();
  }

  void _setOneHand(bool value) {
    unawaited(ReaderGestureLabStore.setOneHand(_prefs, value));
    _refresh();
  }

  Future<void> _copySummary() async {
    final l10n = AppLocalizations.of(context);
    final text = ReaderGestureLabStore.exportSummary(l10n, _prefs);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _snack(l10n.readerGestureLabCopied);
  }

  Future<void> _reset() async {
    await ReaderGestureLabStore.resetAll(_prefs);
    _refresh();
    if (!mounted) return;
    _snack(AppLocalizations.of(context).readerGestureLabResetDone);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = _prefs;
    final height = (MediaQuery.sizeOf(context).height * 0.86)
        .clamp(320.0, 780.0)
        .toDouble();

    final sensitivity = ReaderGestureLabStore.sensitivityName(prefs);
    final invertH = ReaderGestureLabStore.invertHorizontal(prefs);
    final invertV = ReaderGestureLabStore.invertVertical(prefs);
    final tapZones = ReaderGestureLabStore.tapZonesEnabled(prefs);
    final tapSize = ReaderGestureLabStore.tapZoneSizeName(prefs);
    final mirror = ReaderGestureLabStore.mirrorTapEnabled(prefs);
    final doubleTapZoom = ReaderGestureLabStore.doubleTapZoomEnabled(prefs);
    final zoomStep = ReaderGestureLabStore.zoomStep(prefs);
    final longPress = ReaderGestureLabStore.longPressActionName(prefs);
    final edgeGuard = ReaderGestureLabStore.edgeGuardEnabled(prefs);
    final haptic = ReaderGestureLabStore.hapticEnabled(prefs);
    final oneHand = ReaderGestureLabStore.oneHandEnabled(prefs);

    final previewSection = <Widget>[
      _section(theme, l10n.readerGestureLabPreview),
      _subLabel(theme, l10n.readerGestureLabPreviewText),
      _preview(
        l10n,
        theme,
        sensitivity: sensitivity,
        tapZones: tapZones,
        tapSize: tapSize,
        mirror: mirror,
        invertH: invertH,
        invertV: invertV,
        doubleTapZoom: doubleTapZoom,
        zoomStep: zoomStep,
        oneHand: oneHand,
      ),
    ];

    final sensitivitySection = <Widget>[
      _section(theme, l10n.readerGestureLabSensitivity),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderGestureLabStore.sensitivities)
            _choice(
              key: ValueKey('reader-gesture-sens-$option'),
              label: ReaderGestureLabStore.sensitivityLabel(l10n, option),
              selected: sensitivity == option,
              onSelected: () => _setSensitivity(option),
            ),
        ],
      ),
    ];

    final zoomSection = <Widget>[
      _section(theme, l10n.readerGestureLabZoom),
      _switchTile(
        key: const ValueKey('reader-gesture-zoom-toggle'),
        title: l10n.readerGestureLabZoomToggle,
        value: doubleTapZoom,
        onChanged: _setDoubleTapZoom,
      ),
      _subLabel(theme, l10n.readerGestureLabZoomStep),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderGestureLabStore.zoomSteps)
            _choice(
              key: ValueKey('reader-gesture-zoom-${option.toStringAsFixed(1)}'),
              label: '${option.toStringAsFixed(1)}×',
              selected: (zoomStep - option).abs() < 0.01,
              onSelected: () => _setZoomStep(option),
            ),
        ],
      ),
    ];

    final tapSection = <Widget>[
      _section(theme, l10n.readerGestureLabTapZones),
      _switchTile(
        key: const ValueKey('reader-gesture-tap-toggle'),
        title: l10n.readerGestureLabTapToggle,
        value: tapZones,
        onChanged: _setTapZones,
      ),
      _subLabel(theme, l10n.readerGestureLabTapSize),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderGestureLabStore.tapZoneSizes)
            _choice(
              key: ValueKey('reader-gesture-tap-$option'),
              label: ReaderGestureLabStore.tapZoneSizeLabel(l10n, option),
              selected: tapSize == option,
              onSelected: () => _setTapZoneSize(option),
            ),
        ],
      ),
      _switchTile(
        key: const ValueKey('reader-gesture-mirror'),
        title: l10n.readerGestureLabMirror,
        value: mirror,
        onChanged: _setMirrorTap,
      ),
    ];

    final directionSection = <Widget>[
      _section(theme, l10n.readerGestureLabDirection),
      _switchTile(
        key: const ValueKey('reader-gesture-invert-h'),
        title: l10n.readerGestureLabInvertH,
        value: invertH,
        onChanged: _setInvertHorizontal,
      ),
      _switchTile(
        key: const ValueKey('reader-gesture-invert-v'),
        title: l10n.readerGestureLabInvertV,
        value: invertV,
        onChanged: _setInvertVertical,
      ),
    ];

    final longPressSection = <Widget>[
      _section(theme, l10n.readerGestureLabLongPress),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderGestureLabStore.longPressActions)
            _choice(
              key: ValueKey('reader-gesture-long-$option'),
              label: ReaderGestureLabStore.longPressLabel(l10n, option),
              selected: longPress == option,
              onSelected: () => _setLongPressAction(option),
            ),
        ],
      ),
    ];

    final safetySection = <Widget>[
      _section(theme, l10n.readerGestureLabSafety),
      _switchTile(
        key: const ValueKey('reader-gesture-edge-guard'),
        title: l10n.readerGestureLabEdgeGuard,
        value: edgeGuard,
        onChanged: _setEdgeGuard,
      ),
      _switchTile(
        key: const ValueKey('reader-gesture-haptic'),
        title: l10n.readerGestureLabHaptic,
        value: haptic,
        onChanged: _setHaptic,
      ),
      _switchTile(
        key: const ValueKey('reader-gesture-one-hand'),
        title: l10n.readerGestureLabOneHand,
        value: oneHand,
        onChanged: _setOneHand,
      ),
    ];

    final actionsSection = <Widget>[
      _section(theme, l10n.readerGestureLabActions),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-gesture-copy'),
          icon: Icons.copy_rounded,
          label: l10n.readerGestureLabCopy,
          onPressed: () => unawaited(_copySummary()),
        ),
        _actionButton(
          key: const ValueKey('reader-gesture-reset'),
          icon: Icons.restart_alt_rounded,
          label: l10n.readerGestureLabReset,
          onPressed: () => unawaited(_reset()),
        ),
      ]),
    ];

    return SafeArea(
      key: const ValueKey('reader-gesture-sheet'),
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
                          l10n.readerGestureLabTitle,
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
                    key: const ValueKey('reader-gesture-close'),
                    tooltip: l10n.readerControlClose,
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
                        l10n.readerGestureLabSubtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    ...previewSection,
                    ...sensitivitySection,
                    ...zoomSection,
                    ...tapSection,
                    ...directionSection,
                    ...longPressSection,
                    ...safetySection,
                    ...actionsSection,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _preview(
    AppLocalizations l10n,
    ThemeData theme, {
    required String sensitivity,
    required bool tapZones,
    required String tapSize,
    required bool mirror,
    required bool invertH,
    required bool invertV,
    required bool doubleTapZoom,
    required double zoomStep,
    required bool oneHand,
  }) {
    final strength = switch (sensitivity) {
      ReaderGestureLabStore.sensLow => 0.16,
      ReaderGestureLabStore.sensHigh => 0.46,
      _ => 0.30,
    };
    final edgeFlex = switch (tapSize) {
      ReaderGestureLabStore.tapNarrow => 20,
      ReaderGestureLabStore.tapWide => 34,
      _ => 27,
    };
    final centerFlex = 100 - edgeFlex * 2;
    final prevOnLeft = !mirror;
    final prevIcon = invertH
        ? Icons.arrow_forward_rounded
        : Icons.arrow_back_rounded;
    final nextIcon = invertH
        ? Icons.arrow_back_rounded
        : Icons.arrow_forward_rounded;

    final prevZone = _zone(
      key: const ValueKey('reader-gesture-preview-zone-prev'),
      flex: edgeFlex,
      label: l10n.readerGestureLabPrev,
      icon: prevIcon,
      color: theme.colorScheme.primary.withValues(alpha: strength),
      theme: theme,
    );
    final nextZone = _zone(
      key: const ValueKey('reader-gesture-preview-zone-next'),
      flex: edgeFlex,
      label: l10n.readerGestureLabNext,
      icon: nextIcon,
      color: theme.colorScheme.primary.withValues(alpha: strength),
      theme: theme,
    );
    final centerZone = Expanded(
      flex: centerFlex,
      child: Container(
        key: const ValueKey('reader-gesture-preview-zone-menu'),
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(BestRadius.sm),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (doubleTapZoom)
              Container(
                key: const ValueKey('reader-gesture-preview-zoom'),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(BestRadius.pill),
                ),
                child: Text(
                  '${zoomStep.toStringAsFixed(1)}×',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                l10n.readerGestureLabLongMenu,
                maxLines: 1,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final zones = prevOnLeft
        ? <Widget>[prevZone, centerZone, nextZone]
        : <Widget>[nextZone, centerZone, prevZone];

    return ClipRRect(
      borderRadius: BorderRadius.circular(BestRadius.md),
      child: SizedBox(
        key: const ValueKey('reader-gesture-preview'),
        height: 128,
        width: double.infinity,
        child: ColoredBox(
          color: theme.colorScheme.surfaceContainerHigh,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (!tapZones)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: BestSpace.md,
                    ),
                    child: Text(
                      l10n.readerGestureLabTapOff,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    BestSpace.xs,
                    oneHand ? 26.0 : BestSpace.xs,
                    BestSpace.xs,
                    oneHand ? 26.0 : BestSpace.xs,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: zones,
                  ),
                ),
              if (invertV)
                Positioned(
                  top: 4,
                  right: 4,
                  child: Container(
                    key: const ValueKey('reader-gesture-preview-vertical'),
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(BestRadius.sm),
                    ),
                    child: Icon(
                      Icons.swap_vert_rounded,
                      size: 12,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              if (oneHand)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 22,
                  child: Container(
                    key: const ValueKey('reader-gesture-preview-onehand'),
                    alignment: Alignment.center,
                    color: theme.colorScheme.surfaceContainerLowest.withValues(
                      alpha: 0.6,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.pan_tool_alt_rounded,
                            size: 12,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              l10n.readerGestureLabOneHand,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _zone({
    required Key key,
    required int flex,
    required String label,
    required IconData icon,
    required Color color,
    required ThemeData theme,
  }) {
    return Expanded(
      flex: flex,
      child: Container(
        key: key,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(BestRadius.sm),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: theme.colorScheme.onSurface),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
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
        minimumSize: const Size(0, 48),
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
    return ChoiceChip(
      key: key,
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onSelected(),
    );
  }

  Widget _switchTile({
    required Key key,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile.adaptive(
      key: key,
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: onChanged,
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}
