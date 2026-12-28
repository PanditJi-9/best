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
import '../widgets/reader_color_filter.dart';
import '../widgets/reader_settings_sheet.dart';
import 'filter_profiles.dart';
import 'reader_extras.dart';

/// One saved comfort setup: page layout plus the active optical profile.
class ReaderComfortSnapshot {
  const ReaderComfortSnapshot({
    required this.mode,
    required this.direction,
    required this.fit,
    required this.background,
    required this.tapZones,
    required this.tapZoneSize,
    required this.webtoonGap,
    required this.filterMode,
    required this.brightness,
    required this.spreadMode,
    required this.coverAlone,
    required this.intensity,
    required this.contrast,
    required this.warmth,
  });

  final String mode;
  final String direction;
  final String fit;
  final String background;
  final bool tapZones;
  final String tapZoneSize;
  final int webtoonGap;
  final String filterMode;
  final int brightness;
  final String spreadMode;
  final bool coverAlone;
  final double intensity;
  final double contrast;
  final double warmth;

  Map<String, Object> toJson() => {
    'mode': mode,
    'direction': direction,
    'fit': fit,
    'background': background,
    'tapZones': tapZones,
    'tapZoneSize': tapZoneSize,
    'webtoonGap': webtoonGap,
    'filterMode': filterMode,
    'brightness': brightness,
    'spreadMode': spreadMode,
    'coverAlone': coverAlone,
    'intensity': intensity,
    'contrast': contrast,
    'warmth': warmth,
  };

  static ReaderComfortSnapshot? fromJson(Object? value) {
    if (value is! Map) return null;
    final map = Map<String, dynamic>.from(value);
    String text(String key, String fallback) {
      final raw = map[key];
      return raw is String ? raw : fallback;
    }

    bool flag(String key, bool fallback) {
      final raw = map[key];
      return raw is bool ? raw : fallback;
    }

    int number(String key, int fallback) {
      final raw = map[key];
      return raw is num ? raw.toInt() : fallback;
    }

    double decimal(String key, double fallback) {
      final raw = map[key];
      return raw is num ? raw.toDouble() : fallback;
    }

    final filter = text('filterMode', ReaderColorFilterMode.none.name);
    final validFilters = ReaderColorFilterMode.values
        .map((mode) => mode.name)
        .toSet();
    return ReaderComfortSnapshot(
      mode: text('mode', ReaderMode.paged.name),
      direction: text('direction', ReaderDirection.ltr.name),
      fit: text('fit', ReaderFit.screen.name),
      background: text('background', ReaderBackground.black.name),
      tapZones: flag('tapZones', true),
      tapZoneSize: text('tapZoneSize', ReaderTapZoneSize.medium.name),
      webtoonGap: number('webtoonGap', 0).clamp(0, 32).toInt(),
      filterMode: validFilters.contains(filter)
          ? filter
          : ReaderColorFilterMode.none.name,
      brightness: number('brightness', 0).clamp(-75, 0).toInt(),
      spreadMode: text('spreadMode', ReaderSpreadMode.single.name),
      coverAlone: flag('coverAlone', true),
      intensity: decimal('intensity', 0.35).clamp(0.10, 0.85).toDouble(),
      contrast: decimal('contrast', 1.0).clamp(0.6, 1.6).toDouble(),
      warmth: decimal('warmth', 0.0).clamp(-1.0, 1.0).toDouble(),
    );
  }
}

/// Local storage for custom comfort presets and a shared reset helper.
abstract final class ReaderComfortStore {
  static const String presetsKey = 'reader_comfort_presets_v1';
  static const int slotCount = 3;

  static Map<int, ReaderComfortSnapshot> loadPresets(
    SharedPreferences? prefs,
  ) {
    final raw = prefs?.getString(presetsKey);
    if (raw == null || raw.isEmpty) return const <int, ReaderComfortSnapshot>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <int, ReaderComfortSnapshot>{};
      final result = <int, ReaderComfortSnapshot>{};
      decoded.forEach((dynamic key, dynamic value) {
        final slot = int.tryParse('$key');
        final snapshot = ReaderComfortSnapshot.fromJson(value);
        if (slot == null || slot < 0 || slot >= slotCount || snapshot == null) {
          return;
        }
        result[slot] = snapshot;
      });
      return result;
    } catch (_) {
      return const <int, ReaderComfortSnapshot>{};
    }
  }

  static Future<void> savePreset(
    SharedPreferences? prefs,
    int slot,
    ReaderComfortSnapshot snapshot,
  ) async {
    if (prefs == null || slot < 0 || slot >= slotCount) return;
    final current = Map<int, ReaderComfortSnapshot>.from(loadPresets(prefs));
    current[slot] = snapshot;
    await prefs.setString(
      presetsKey,
      jsonEncode({
        for (final entry in current.entries)
          '${entry.key}': entry.value.toJson(),
      }),
    );
  }

  static Future<void> clearPreset(SharedPreferences? prefs, int slot) async {
    if (prefs == null || slot < 0 || slot >= slotCount) return;
    final current = Map<int, ReaderComfortSnapshot>.from(loadPresets(prefs));
    current.remove(slot);
    if (current.isEmpty) {
      await prefs.remove(presetsKey);
      return;
    }
    await prefs.setString(
      presetsKey,
      jsonEncode({
        for (final entry in current.entries)
          '${entry.key}': entry.value.toJson(),
      }),
    );
  }

  static Future<void> clearAllPresets(SharedPreferences? prefs) async {
    if (prefs == null) return;
    await prefs.remove(presetsKey);
  }
}

enum _ComfortPreset { day, night, paper, longRead, dimRed }

/// Reader-only comfort lab: optical filter profiles, brightness, page layout,
/// translated-bubble legibility, reading aids and saveable comfort presets.
class ReaderComfortSheet extends ConsumerStatefulWidget {
  const ReaderComfortSheet({
    super.key,
    required this.media,
    this.onChanged,
    this.onOpenColorFilter,
  });

  final Media media;
  final VoidCallback? onChanged;
  final VoidCallback? onOpenColorFilter;

  @override
  ConsumerState<ReaderComfortSheet> createState() => _ReaderComfortSheetState();
}

class _ReaderComfortSheetState extends ConsumerState<ReaderComfortSheet> {
  late Map<String, ReaderFilterProfile> _profiles;
  late Map<int, ReaderComfortSnapshot> _presets;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(preferencesProvider);
    _profiles = ReaderFilterProfiles.load(prefs);
    _presets = ReaderComfortStore.loadPresets(prefs);
  }

  SharedPreferences? get _prefs => ref.read(preferencesProvider);

  ReaderSettingsController get _controller =>
      ref.read(readerSettingsControllerProvider(widget.media.id));

  bool _boolPref(String key, bool fallback) =>
      _prefs?.getBool(key) ?? fallback;

  double _doublePref(String key, double fallback) =>
      _prefs?.getDouble(key) ?? fallback;

  void _putBool(String key, bool value) {
    unawaited(_prefs?.setBool(key, value));
  }

  void _putString(String key, String value) {
    unawaited(_prefs?.setString(key, value));
  }

  void _putDouble(String key, double value) {
    unawaited(_prefs?.setDouble(key, value));
  }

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

  ReaderColorFilterMode _modeFromName(String name) {
    for (final mode in ReaderColorFilterMode.values) {
      if (mode.name == name) return mode;
    }
    return ReaderColorFilterMode.none;
  }

  ReaderColorFilterMode get _currentMode => _modeFromName(
    ref.read(readerSettingsForProvider(widget.media.id)).readerFilterMode,
  );

  ReaderFilterProfile _profileFor(ReaderColorFilterMode mode) =>
      _profiles[mode.name] ?? const ReaderFilterProfile();

  void _togglePref(String key, bool value) {
    _putBool(key, value);
    _refresh();
  }

  void _saveProfile(ReaderColorFilterMode mode, ReaderFilterProfile profile) {
    _profiles = <String, ReaderFilterProfile>{
      ..._profiles,
      mode.name: profile,
    };
    unawaited(ReaderFilterProfiles.save(_prefs, mode.name, profile));
    _controller.setReaderFilter(mode: mode.name, brightness: profile.brightness);
    _refresh();
  }

  void _selectFilter(ReaderColorFilterMode mode) {
    final profile = _profileFor(mode);
    _controller.setReaderFilter(mode: mode.name, brightness: profile.brightness);
    _refresh();
  }

  void _setBrightness(int value) {
    final mode = _currentMode;
    final profile = _profileFor(
      mode,
    ).copyWith(brightness: value.clamp(-75, 0).toInt());
    _saveProfile(mode, profile);
  }

  void _setIntensity(double value) {
    final mode = _currentMode;
    final profile = _profileFor(
      mode,
    ).copyWith(intensity: value.clamp(0.10, 0.85).toDouble());
    _saveProfile(mode, profile);
  }

  void _setContrast(double value) {
    final mode = _currentMode;
    final profile = _profileFor(
      mode,
    ).copyWith(contrast: value.clamp(0.6, 1.6).toDouble());
    _saveProfile(mode, profile);
  }

  void _setWarmth(double value) {
    final mode = _currentMode;
    final profile = _profileFor(
      mode,
    ).copyWith(warmth: value.clamp(-1.0, 1.0).toDouble());
    _saveProfile(mode, profile);
  }

  ReaderComfortSnapshot _presetFor(_ComfortPreset preset) {
    final direction = ref
        .read(readerSettingsForProvider(widget.media.id))
        .readerDirection
        .name;
    return switch (preset) {
      _ComfortPreset.day => ReaderComfortSnapshot(
        mode: ReaderMode.paged.name,
        direction: direction,
        fit: ReaderFit.screen.name,
        background: ReaderBackground.white.name,
        tapZones: true,
        tapZoneSize: ReaderTapZoneSize.medium.name,
        webtoonGap: 0,
        filterMode: ReaderColorFilterMode.none.name,
        brightness: 0,
        spreadMode: ReaderSpreadMode.single.name,
        coverAlone: true,
        intensity: 0.35,
        contrast: 1.0,
        warmth: 0.08,
      ),
      _ComfortPreset.night => ReaderComfortSnapshot(
        mode: ReaderMode.paged.name,
        direction: direction,
        fit: ReaderFit.screen.name,
        background: ReaderBackground.black.name,
        tapZones: true,
        tapZoneSize: ReaderTapZoneSize.medium.name,
        webtoonGap: 0,
        filterMode: ReaderColorFilterMode.amoledNight.name,
        brightness: -35,
        spreadMode: ReaderSpreadMode.single.name,
        coverAlone: true,
        intensity: 0.50,
        contrast: 1.04,
        warmth: 0.0,
      ),
      _ComfortPreset.paper => ReaderComfortSnapshot(
        mode: ReaderMode.paged.name,
        direction: direction,
        fit: ReaderFit.screen.name,
        background: ReaderBackground.sepia.name,
        tapZones: true,
        tapZoneSize: ReaderTapZoneSize.medium.name,
        webtoonGap: 0,
        filterMode: ReaderColorFilterMode.none.name,
        brightness: -5,
        spreadMode: ReaderSpreadMode.single.name,
        coverAlone: true,
        intensity: 0.35,
        contrast: 1.02,
        warmth: 0.25,
      ),
      _ComfortPreset.longRead => ReaderComfortSnapshot(
        mode: ReaderMode.vertical.name,
        direction: direction,
        fit: ReaderFit.width.name,
        background: ReaderBackground.charcoal.name,
        tapZones: true,
        tapZoneSize: ReaderTapZoneSize.medium.name,
        webtoonGap: 8,
        filterMode: ReaderColorFilterMode.custom.name,
        brightness: -20,
        spreadMode: ReaderSpreadMode.single.name,
        coverAlone: true,
        intensity: 0.35,
        contrast: 1.0,
        warmth: 0.30,
      ),
      _ComfortPreset.dimRed => ReaderComfortSnapshot(
        mode: ReaderMode.paged.name,
        direction: direction,
        fit: ReaderFit.screen.name,
        background: ReaderBackground.black.name,
        tapZones: true,
        tapZoneSize: ReaderTapZoneSize.medium.name,
        webtoonGap: 0,
        filterMode: ReaderColorFilterMode.dimRed.name,
        brightness: -40,
        spreadMode: ReaderSpreadMode.single.name,
        coverAlone: true,
        intensity: 0.55,
        contrast: 1.0,
        warmth: 0.10,
      ),
    };
  }

  void _applySnapshot(ReaderComfortSnapshot snapshot) {
    final mode = _modeFromName(snapshot.filterMode);
    final profile = ReaderFilterProfile(
      intensity: snapshot.intensity,
      contrast: snapshot.contrast,
      warmth: snapshot.warmth,
      brightness: snapshot.brightness,
    );
    _profiles = <String, ReaderFilterProfile>{
      ..._profiles,
      mode.name: profile,
    };
    unawaited(ReaderFilterProfiles.save(_prefs, mode.name, profile));
    final c = _controller;
    c.setReaderMode(ReaderMode.fromName(snapshot.mode));
    c.setReaderDirection(ReaderDirection.fromName(snapshot.direction));
    c.setReaderFit(ReaderFit.fromName(snapshot.fit));
    c.setReaderBackground(ReaderBackground.fromName(snapshot.background));
    c.setReaderTapZones(snapshot.tapZones);
    c.setReaderTapZoneSize(ReaderTapZoneSize.fromName(snapshot.tapZoneSize));
    c.setReaderWebtoonGap(snapshot.webtoonGap);
    c.setReaderSpreadMode(ReaderSpreadMode.fromName(snapshot.spreadMode));
    c.setReaderCoverAlone(snapshot.coverAlone);
    c.setReaderFilter(mode: mode.name, brightness: profile.brightness);
    _refresh();
  }

  void _applyBuiltInPreset(_ComfortPreset preset) {
    _applySnapshot(_presetFor(preset));
    _snack(AppLocalizations.of(context).readerComfortPresetApplied);
  }

  ReaderComfortSnapshot _captureSnapshot() {
    final settings = ref.read(readerSettingsForProvider(widget.media.id));
    final mode = _modeFromName(settings.readerFilterMode);
    final profile = _profileFor(mode);
    return ReaderComfortSnapshot(
      mode: settings.readerMode.name,
      direction: settings.readerDirection.name,
      fit: settings.readerFit.name,
      background: settings.readerBackground.name,
      tapZones: settings.readerTapZones,
      tapZoneSize: settings.readerTapZoneSize.name,
      webtoonGap: settings.readerWebtoonGap,
      filterMode: mode.name,
      brightness: profile.brightness,
      spreadMode: settings.readerSpreadMode.name,
      coverAlone: settings.readerCoverAlone,
      intensity: profile.intensity,
      contrast: profile.contrast,
      warmth: profile.warmth,
    );
  }

  void _saveSlot(int slot) {
    final snapshot = _captureSnapshot();
    _presets = <int, ReaderComfortSnapshot>{..._presets, slot: snapshot};
    unawaited(ReaderComfortStore.savePreset(_prefs, slot, snapshot));
    _refresh();
    _snack(AppLocalizations.of(context).readerComfortSaved);
  }

  void _applySlot(int slot) {
    final snapshot = _presets[slot];
    if (snapshot == null) return;
    _applySnapshot(snapshot);
    _snack(AppLocalizations.of(context).readerComfortPresetApplied);
  }

  void _clearSlot(int slot) {
    _presets = Map<int, ReaderComfortSnapshot>.from(_presets)..remove(slot);
    unawaited(ReaderComfortStore.clearPreset(_prefs, slot));
    _refresh();
    _snack(AppLocalizations.of(context).readerComfortCleared);
  }

  Future<void> _resetComfort() async {
    final prefs = _prefs;
    await ReaderComfortStore.clearAllPresets(prefs);
    if (prefs != null) await prefs.remove(ReaderFilterProfiles.key);
    if (!mounted) return;
    _putBool(ReaderPrefKeys.hudVisible, true);
    _putBool(ReaderPrefKeys.hudProgress, true);
    _putBool(ReaderPrefKeys.immersiveProgress, true);
    _putBool(ReaderPrefKeys.zoomIndicator, true);
    _putDouble(
      ReaderPrefKeys.bubbleTextScale,
      ReaderPrefKeys.bubbleScaleMedium,
    );
    _putDouble(ReaderPrefKeys.bubbleOpacity, ReaderPrefKeys.bubbleOpacityHigh);
    final c = _controller;
    c.setReaderMode(ReaderMode.paged);
    c.setReaderDirection(ReaderDirection.ltr);
    c.setReaderFit(ReaderFit.screen);
    c.setReaderBackground(ReaderBackground.black);
    c.setReaderTapZones(true);
    c.setReaderTapZoneSize(ReaderTapZoneSize.medium);
    c.setReaderWebtoonGap(0);
    c.setReaderSpreadMode(ReaderSpreadMode.single);
    c.setReaderCoverAlone(true);
    c.setReaderFilter(mode: ReaderColorFilterMode.none.name, brightness: 0);
    _profiles = const {};
    _presets = const {};
    _refresh();
    if (!mounted) return;
    _snack(AppLocalizations.of(context).readerComfortResetDone);
  }

  String _modeLabel(AppLocalizations l10n, ReaderMode mode) =>
      mode == ReaderMode.vertical
      ? l10n.readerModeVertical
      : l10n.readerModePaged;

  String _directionLabel(AppLocalizations l10n, ReaderDirection direction) =>
      direction.isRtl ? l10n.readerDirectionRtl : l10n.readerDirectionLtr;

  String _fitLabel(AppLocalizations l10n, ReaderFit fit) => switch (fit) {
    ReaderFit.width => l10n.readerFitWidth,
    ReaderFit.height => l10n.readerFitHeight,
    ReaderFit.original => l10n.readerFitOriginal,
    ReaderFit.screen => l10n.readerFitScreen,
  };

  String _backgroundLabel(
    AppLocalizations l10n,
    ReaderBackground background,
  ) => switch (background) {
    ReaderBackground.charcoal => l10n.readerBackgroundCharcoal,
    ReaderBackground.sepia => l10n.readerBackgroundSepia,
    ReaderBackground.white => l10n.readerBackgroundWhite,
    ReaderBackground.black => l10n.readerBackgroundBlack,
  };

  String _spreadLabel(AppLocalizations l10n, ReaderSpreadMode spread) =>
      switch (spread) {
        ReaderSpreadMode.adaptive => l10n.readerSpreadAdaptive,
        ReaderSpreadMode.doublePage => l10n.readerSpreadDouble,
        ReaderSpreadMode.single => l10n.readerSpreadSingle,
      };

  String _filterLabel(AppLocalizations l10n, ReaderColorFilterMode mode) =>
      switch (mode) {
        ReaderColorFilterMode.greyscale => l10n.readerFilterGreyscale,
        ReaderColorFilterMode.invert => l10n.readerFilterInvert,
        ReaderColorFilterMode.custom => l10n.readerFilterWarm,
        ReaderColorFilterMode.sepia => l10n.readerFilterSepia,
        ReaderColorFilterMode.amoledNight => l10n.readerFilterAmoled,
        ReaderColorFilterMode.dimRed => l10n.readerFilterDimRed,
        ReaderColorFilterMode.eInk => l10n.readerFilterEInk,
        ReaderColorFilterMode.none => l10n.readerFilterNone,
      };

  String _presetLabel(AppLocalizations l10n, _ComfortPreset preset) =>
      switch (preset) {
        _ComfortPreset.day => l10n.readerComfortPresetDay,
        _ComfortPreset.night => l10n.readerComfortPresetNight,
        _ComfortPreset.paper => l10n.readerComfortPresetPaper,
        _ComfortPreset.longRead => l10n.readerComfortPresetLong,
        _ComfortPreset.dimRed => l10n.readerComfortPresetDim,
      };

  String _gapLabel(AppLocalizations l10n, int gap) {
    if (gap == 0) return l10n.readerGapNone;
    if (gap == 8) return l10n.readerGapSmall;
    if (gap == 16) return l10n.readerGapLarge;
    return '$gap';
  }

  String _onOff(AppLocalizations l10n, bool value) =>
      value ? l10n.readerControlOn : l10n.readerControlOff;

  String _summary(AppLocalizations l10n) {
    final settings = ref.read(readerSettingsForProvider(widget.media.id));
    final mode = _modeFromName(settings.readerFilterMode);
    final profile = _profileFor(mode);
    return [
      l10n.readerComfortTitle,
      '${l10n.readerModeTitle}: ${_modeLabel(l10n, settings.readerMode)}',
      '${l10n.readerDirection}: '
          '${_directionLabel(l10n, settings.readerDirection)}',
      '${l10n.readerFit}: ${_fitLabel(l10n, settings.readerFit)}',
      '${l10n.readerBackground}: '
          '${_backgroundLabel(l10n, settings.readerBackground)}',
      '${l10n.readerSpread}: '
          '${_spreadLabel(l10n, settings.readerSpreadMode)}',
      '${l10n.readerTapZones}: ${_onOff(l10n, settings.readerTapZones)}',
      '${l10n.readerWebtoonGap}: '
          '${_gapLabel(l10n, settings.readerWebtoonGap)}',
      '${l10n.readerCoverAlone}: '
          '${_onOff(l10n, settings.readerCoverAlone)}',
      '${l10n.readerColorFilter}: ${_filterLabel(l10n, mode)}',
      '${l10n.readerBrightness}: ${profile.brightness}%',
      '${l10n.readerFilterIntensity}: '
          '${(profile.intensity * 100).round()}%',
      '${l10n.readerFilterContrast}: '
          '${profile.contrast.toStringAsFixed(2)}×',
      '${l10n.readerFilterWarmth}: '
          '${profile.warmth.toStringAsFixed(2)}',
    ].join('\n');
  }

  Future<void> _copySummary() async {
    final l10n = AppLocalizations.of(context);
    await Clipboard.setData(ClipboardData(text: _summary(l10n)));
    if (!mounted) return;
    _snack(l10n.readerComfortCopied);
  }

  void _closeThen(VoidCallback action) {
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) => action());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = ref.watch(readerSettingsForProvider(widget.media.id));
    final prefs = _prefs;
    final height = (MediaQuery.sizeOf(context).height * 0.86)
        .clamp(320.0, 780.0)
        .toDouble();
    final mode = _modeFromName(settings.readerFilterMode);
    final profile = _profileFor(mode);
    final currentFilter = ReaderColorFilter(
      mode: mode,
      customBrightnessOffset: profile.brightness,
      tintIntensity: profile.intensity,
      contrast: profile.contrast,
      warmth: profile.warmth,
    );
    final bubbleScale = _doublePref(
      ReaderPrefKeys.bubbleTextScale,
      ReaderPrefKeys.bubbleScaleMedium,
    );
    final bubbleOpacity = _doublePref(
      ReaderPrefKeys.bubbleOpacity,
      ReaderPrefKeys.bubbleOpacityHigh,
    );
    final hudVisible = _boolPref(ReaderPrefKeys.hudVisible, true);
    final hudProgress = _boolPref(ReaderPrefKeys.hudProgress, true);
    final immersiveProgress = _boolPref(
      ReaderPrefKeys.immersiveProgress,
      true,
    );
    final zoomIndicator = _boolPref(ReaderPrefKeys.zoomIndicator, true);
    final dataSaver = _boolPref(ReaderPrefKeys.dataSaver, false);
    final pageImmediate = _boolPref(
      ReaderPrefKeys.pageTurnImmediate,
      false,
    );
    final pageHaptic = _boolPref(ReaderPrefKeys.pageTurnHaptic, true);
    final volumeKeys = _boolPref(ReaderPrefKeys.volumeKeys, false);
    final smartWebtoon = ReaderExtrasStore.prefBool(
      prefs,
      ReaderExtrasStore.smartWebtoonKey,
      fallback: false,
    );
    final cropEnabled = ReaderExtrasStore.prefBool(
      prefs,
      ReaderExtrasStore.cropEnabledKey,
      fallback: false,
    );
    final autoCrop = ReaderExtrasStore.prefBool(
      prefs,
      ReaderExtrasStore.autoCropKey,
      fallback: false,
    );
    final currentTitle = widget.media.displayTitle;

    final preview = <Widget>[
      _section(theme, l10n.readerComfortPreview),
      ClipRRect(
        borderRadius: BorderRadius.circular(BestRadius.md),
        child: SizedBox(
          key: const ValueKey('reader-comfort-preview'),
          height: 96,
          width: double.infinity,
          child: ReaderColorFilterOverlay(
            filter: currentFilter,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: switch (settings.readerBackground) {
                    ReaderBackground.white => const Color(0xFFF7F3EA),
                    ReaderBackground.sepia => const Color(0xFFE8D9BF),
                    ReaderBackground.charcoal => const Color(0xFF20242B),
                    ReaderBackground.black => const Color(0xFF0B0E14),
                  },
                ),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      l10n.readerComfortPreviewText,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: settings.readerBackground ==
                                    ReaderBackground.white ||
                                settings.readerBackground ==
                                    ReaderBackground.sepia
                            ? const Color(0xFF1A1714)
                            : Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ];

    final presets = <Widget>[
      _section(theme, l10n.readerComfortPresets),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final preset in _ComfortPreset.values)
            _choice(
              key: ValueKey('reader-comfort-preset-${preset.name}'),
              label: _presetLabel(l10n, preset),
              selected: false,
              onSelected: () => _applyBuiltInPreset(preset),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerComfortMyPresets),
      for (var slot = 0; slot < ReaderComfortStore.slotCount; slot++)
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
                  '${l10n.readerComfortSlot} ${slot + 1} · '
                  '${_presets.containsKey(slot) ? '✓' : l10n.readerComfortEmpty}',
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
                    key: ValueKey('reader-comfort-save-$slot'),
                    icon: Icons.save_outlined,
                    label: l10n.readerComfortSaveSlot,
                    onPressed: () => _saveSlot(slot),
                  ),
                  _actionButton(
                    key: ValueKey('reader-comfort-apply-$slot'),
                    icon: Icons.play_arrow_rounded,
                    label: l10n.readerComfortApplySlot,
                    onPressed: _presets.containsKey(slot)
                        ? () => _applySlot(slot)
                        : null,
                  ),
                  _actionButton(
                    key: ValueKey('reader-comfort-clear-$slot'),
                    icon: Icons.delete_outline_rounded,
                    label: l10n.readerComfortClearSlot,
                    onPressed: _presets.containsKey(slot)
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

    final filters = <Widget>[
      _section(theme, l10n.readerColorFilter),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderColorFilterMode.values)
            _choice(
              key: ValueKey('reader-comfort-filter-${option.name}'),
              label: _filterLabel(l10n, option),
              selected: mode == option,
              onSelected: () => _selectFilter(option),
            ),
        ],
      ),
      _subLabel(theme, l10n.readerComfortTone),
      _valueLabel(theme, '${l10n.readerBrightness} · ${profile.brightness}%'),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [0, -10, -20, -35, -50, -75])
            _choice(
              key: ValueKey('reader-comfort-brightness-$option'),
              label: '$option%',
              selected: profile.brightness == option,
              onSelected: () => _setBrightness(option),
            ),
          _stepButton(
            key: const ValueKey('reader-comfort-brightness-minus'),
            label: '-5',
            onPressed: () => _setBrightness(profile.brightness - 5),
          ),
          _stepButton(
            key: const ValueKey('reader-comfort-brightness-plus'),
            label: '+5',
            onPressed: () => _setBrightness(profile.brightness + 5),
          ),
        ],
      ),
      _valueLabel(
        theme,
        '${l10n.readerFilterIntensity} · '
        '${(profile.intensity * 100).round()}%',
      ),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [0.20, 0.35, 0.50, 0.65, 0.80])
            _choice(
              key: ValueKey(
                'reader-comfort-intensity-${(option * 100).round()}',
              ),
              label: '${(option * 100).round()}%',
              selected: (profile.intensity - option).abs() < 0.02,
              onSelected: () => _setIntensity(option),
            ),
          _stepButton(
            key: const ValueKey('reader-comfort-intensity-minus'),
            label: '-5',
            onPressed: () => _setIntensity(profile.intensity - 0.05),
          ),
          _stepButton(
            key: const ValueKey('reader-comfort-intensity-plus'),
            label: '+5',
            onPressed: () => _setIntensity(profile.intensity + 0.05),
          ),
        ],
      ),
      _valueLabel(
        theme,
        '${l10n.readerFilterContrast} · '
        '${profile.contrast.toStringAsFixed(2)}×',
      ),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [0.75, 0.90, 1.00, 1.15, 1.30, 1.45])
            _choice(
              key: ValueKey('reader-comfort-contrast-${option.toStringAsFixed(2)}'),
              label: '${option.toStringAsFixed(2)}×',
              selected: (profile.contrast - option).abs() < 0.02,
              onSelected: () => _setContrast(option),
            ),
          _stepButton(
            key: const ValueKey('reader-comfort-contrast-minus'),
            label: '-0.05',
            onPressed: () => _setContrast(profile.contrast - 0.05),
          ),
          _stepButton(
            key: const ValueKey('reader-comfort-contrast-plus'),
            label: '+0.05',
            onPressed: () => _setContrast(profile.contrast + 0.05),
          ),
        ],
      ),
      _valueLabel(
        theme,
        '${l10n.readerFilterWarmth} · '
        '${profile.warmth.toStringAsFixed(2)}',
      ),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [-0.6, -0.3, 0.0, 0.3, 0.6])
            _choice(
              key: ValueKey('reader-comfort-warmth-${option.toStringAsFixed(1)}'),
              label: option > 0
                  ? '+${option.toStringAsFixed(1)}'
                  : option.toStringAsFixed(1),
              selected: (profile.warmth - option).abs() < 0.02,
              onSelected: () => _setWarmth(option),
            ),
          _stepButton(
            key: const ValueKey('reader-comfort-warmth-minus'),
            label: '-0.1',
            onPressed: () => _setWarmth(profile.warmth - 0.1),
          ),
          _stepButton(
            key: const ValueKey('reader-comfort-warmth-plus'),
            label: '+0.1',
            onPressed: () => _setWarmth(profile.warmth + 0.1),
          ),
        ],
      ),
    ];

    final layout = <Widget>[
      _section(theme, l10n.readerComfortLayout),
      _subLabel(theme, l10n.readerModeTitle),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [ReaderMode.paged, ReaderMode.vertical])
            _choice(
              key: ValueKey('reader-comfort-mode-${option.name}'),
              label: _modeLabel(l10n, option),
              selected: settings.readerMode == option,
              onSelected: () {
                _controller.setReaderMode(option);
                _refresh();
              },
            ),
        ],
      ),
      _subLabel(theme, l10n.readerDirection),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [
            ReaderDirection.ltr,
            ReaderDirection.rtl,
          ])
            _choice(
              key: ValueKey('reader-comfort-direction-${option.name}'),
              label: _directionLabel(l10n, option),
              selected: settings.readerDirection == option,
              onSelected: () {
                _controller.setReaderDirection(option);
                _refresh();
              },
            ),
        ],
      ),
      _subLabel(theme, l10n.readerFit),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderFit.values)
            _choice(
              key: ValueKey('reader-comfort-fit-${option.name}'),
              label: _fitLabel(l10n, option),
              selected: settings.readerFit == option,
              onSelected: () {
                _controller.setReaderFit(option);
                _refresh();
              },
            ),
        ],
      ),
      _subLabel(theme, l10n.readerBackground),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderBackground.values)
            _choice(
              key: ValueKey('reader-comfort-background-${option.name}'),
              label: _backgroundLabel(l10n, option),
              selected: settings.readerBackground == option,
              onSelected: () {
                _controller.setReaderBackground(option);
                _refresh();
              },
            ),
        ],
      ),
      _subLabel(theme, l10n.readerSpread),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderSpreadMode.values)
            _choice(
              key: ValueKey('reader-comfort-spread-${option.name}'),
              label: _spreadLabel(l10n, option),
              selected: settings.readerSpreadMode == option,
              onSelected: () {
                _controller.setReaderSpreadMode(option);
                _refresh();
              },
            ),
        ],
      ),
      _subLabel(theme, l10n.readerWebtoonGap),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in const [0, 4, 8, 16, 24])
            _choice(
              key: ValueKey('reader-comfort-gap-$option'),
              label: _gapLabel(l10n, option),
              selected: settings.readerWebtoonGap == option,
              onSelected: () {
                _controller.setReaderWebtoonGap(option);
                _refresh();
              },
            ),
        ],
      ),
      _subLabel(theme, l10n.readerTapZoneSize),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderTapZoneSize.values)
            _choice(
              key: ValueKey('reader-comfort-tap-size-${option.name}'),
              label: switch (option) {
                ReaderTapZoneSize.small => l10n.readerControlSmall,
                ReaderTapZoneSize.large => l10n.readerControlLarge,
                ReaderTapZoneSize.medium => l10n.readerControlMedium,
              },
              selected: settings.readerTapZoneSize == option,
              onSelected: () {
                _controller.setReaderTapZoneSize(option);
                _refresh();
              },
            ),
        ],
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-tap-zones'),
        title: l10n.readerTapZones,
        value: settings.readerTapZones,
        onChanged: (value) {
          _controller.setReaderTapZones(value);
          _refresh();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-cover-alone'),
        title: l10n.readerCoverAlone,
        value: settings.readerCoverAlone,
        onChanged: (value) {
          _controller.setReaderCoverAlone(value);
          _refresh();
        },
      ),
    ];

    final bubbles = <Widget>[
      _section(theme, l10n.readerBubbleTextSize),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-comfort-bubble-small'),
            label: l10n.readerControlSmall,
            selected:
                (bubbleScale - ReaderPrefKeys.bubbleScaleSmall).abs() < 0.02,
            onSelected: () {
              _putDouble(
                ReaderPrefKeys.bubbleTextScale,
                ReaderPrefKeys.bubbleScaleSmall,
              );
              _refresh();
            },
          ),
          _choice(
            key: const ValueKey('reader-comfort-bubble-medium'),
            label: l10n.readerControlMedium,
            selected:
                (bubbleScale - ReaderPrefKeys.bubbleScaleMedium).abs() < 0.02,
            onSelected: () {
              _putDouble(
                ReaderPrefKeys.bubbleTextScale,
                ReaderPrefKeys.bubbleScaleMedium,
              );
              _refresh();
            },
          ),
          _choice(
            key: const ValueKey('reader-comfort-bubble-large'),
            label: l10n.readerControlLarge,
            selected:
                (bubbleScale - ReaderPrefKeys.bubbleScaleLarge).abs() < 0.02,
            onSelected: () {
              _putDouble(
                ReaderPrefKeys.bubbleTextScale,
                ReaderPrefKeys.bubbleScaleLarge,
              );
              _refresh();
            },
          ),
        ],
      ),
      _subLabel(theme, l10n.readerBubbleOpacity),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          _choice(
            key: const ValueKey('reader-comfort-bubble-opacity-low'),
            label: l10n.readerControlLow,
            selected:
                (bubbleOpacity - ReaderPrefKeys.bubbleOpacityLow).abs() < 0.02,
            onSelected: () {
              _putDouble(
                ReaderPrefKeys.bubbleOpacity,
                ReaderPrefKeys.bubbleOpacityLow,
              );
              _refresh();
            },
          ),
          _choice(
            key: const ValueKey('reader-comfort-bubble-opacity-medium'),
            label: l10n.readerControlMedium,
            selected:
                (bubbleOpacity - ReaderPrefKeys.bubbleOpacityMedium).abs() <
                0.02,
            onSelected: () {
              _putDouble(
                ReaderPrefKeys.bubbleOpacity,
                ReaderPrefKeys.bubbleOpacityMedium,
              );
              _refresh();
            },
          ),
          _choice(
            key: const ValueKey('reader-comfort-bubble-opacity-high'),
            label: l10n.readerA11yHigh,
            selected:
                (bubbleOpacity - ReaderPrefKeys.bubbleOpacityHigh).abs() < 0.02,
            onSelected: () {
              _putDouble(
                ReaderPrefKeys.bubbleOpacity,
                ReaderPrefKeys.bubbleOpacityHigh,
              );
              _refresh();
            },
          ),
        ],
      ),
    ];

    final aids = <Widget>[
      _section(theme, l10n.readerComfortAids),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-hud-visible'),
        title: l10n.readerControlHudVisible,
        value: hudVisible,
        onChanged: (value) => _togglePref(ReaderPrefKeys.hudVisible, value),
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-hud-progress'),
        title: l10n.readerControlHudProgress,
        value: hudProgress,
        onChanged: (value) => _togglePref(ReaderPrefKeys.hudProgress, value),
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-immersive-progress'),
        title: l10n.readerControlImmersiveProgress,
        value: immersiveProgress,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.immersiveProgress, value),
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-zoom-indicator'),
        title: l10n.readerControlZoomIndicator,
        value: zoomIndicator,
        onChanged: (value) => _togglePref(ReaderPrefKeys.zoomIndicator, value),
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-data-saver'),
        title: l10n.readerDataSaver,
        value: dataSaver,
        onChanged: (value) => _togglePref(ReaderPrefKeys.dataSaver, value),
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-page-haptic'),
        title: l10n.readerPageTurnHaptic,
        value: pageHaptic,
        onChanged: (value) => _togglePref(ReaderPrefKeys.pageTurnHaptic, value),
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-page-immediate'),
        title: l10n.readerPageTurnImmediate,
        value: pageImmediate,
        onChanged: (value) =>
            _togglePref(ReaderPrefKeys.pageTurnImmediate, value),
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-volume-keys'),
        title: l10n.readerVolumeKeys,
        value: volumeKeys,
        onChanged: (value) => _togglePref(ReaderPrefKeys.volumeKeys, value),
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-keep-awake'),
        title: l10n.readerKeepAwake,
        value: settings.readerKeepAwake,
        onChanged: (value) {
          _controller.setReaderKeepAwake(value);
          _refresh();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-auto-advance'),
        title: l10n.readerAutoAdvance,
        value: settings.readerAutoAdvance,
        onChanged: (value) {
          ref.read(settingsProvider.notifier).setReaderAutoAdvance(value);
          _refresh();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-preload'),
        title: l10n.readerPreload,
        value: settings.readerPreload,
        onChanged: (value) {
          _controller.setReaderPreload(value);
          _refresh();
        },
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-smart-webtoon'),
        title: l10n.readerSmartWebtoon,
        value: smartWebtoon,
        onChanged: (value) =>
            _togglePref(ReaderExtrasStore.smartWebtoonKey, value),
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-crop'),
        title: l10n.readerCropEnable,
        value: cropEnabled,
        onChanged: (value) =>
            _togglePref(ReaderExtrasStore.cropEnabledKey, value),
      ),
      _switchTile(
        key: const ValueKey('reader-comfort-toggle-auto-crop'),
        title: l10n.readerCropAuto,
        value: autoCrop,
        onChanged: (value) =>
            _togglePref(ReaderExtrasStore.autoCropKey, value),
      ),
    ];

    final actions = <Widget>[
      _section(theme, l10n.readerComfortActions),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-comfort-copy'),
          icon: Icons.copy_rounded,
          label: l10n.readerComfortCopy,
          onPressed: () => unawaited(_copySummary()),
        ),
        _actionButton(
          key: const ValueKey('reader-comfort-reset'),
          icon: Icons.restart_alt_rounded,
          label: l10n.readerComfortReset,
          onPressed: () => unawaited(_resetComfort()),
        ),
        if (widget.onOpenColorFilter != null)
          _actionButton(
            key: const ValueKey('reader-comfort-open-filter'),
            icon: Icons.filter_vintage_outlined,
            label: l10n.readerColorFilter,
            onPressed: () => _closeThen(widget.onOpenColorFilter!),
          ),
      ]),
    ];

    return SafeArea(
      key: const ValueKey('reader-comfort-sheet'),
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
                          l10n.readerComfortTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          currentTitle,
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
                    key: const ValueKey('reader-comfort-close'),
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
                        l10n.readerComfortSubtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    ...preview,
                    ...presets,
                    ...filters,
                    ...layout,
                    ...bubbles,
                    ...aids,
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
    required String label,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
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
