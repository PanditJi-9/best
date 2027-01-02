import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import 'reader_download_tile.dart';
import 'translation_model_card.dart';

/// SharedPreferences keys for reader options that are device-wide refinements
/// rather than part of a work profile. Kept outside [ReaderPreferences] so
/// existing saved profiles and backups stay untouched.
abstract final class ReaderPrefKeys {
  static const String volumeKeys = 'reader_volume_keys';
  static const String pageTurnImmediate = 'reader_page_turn_immediate';
  static const String pageTurnHaptic = 'reader_page_turn_haptic';
  static const String bubbleTextScale = 'reader_bubble_text_scale';
  static const String bubbleOpacity = 'reader_bubble_opacity';
  static const String spreadOverride = 'reader_spread_override';
  static const String dataSaver = 'reader_data_saver';
  static const String hudVisible = 'reader_hud_visible';
  static const String hudProgress = 'reader_hud_progress';
  static const String immersiveProgress = 'reader_immersive_progress';
  static const String zoomIndicator = 'reader_zoom_indicator';
  static const String ocrPrefetch = 'reader_ocr_prefetch';
  static const String prefetchDepth = 'reader_prefetch_depth';
  static const String decodeQuality = 'reader_decode_quality';
  static const String saveDebounce = 'reader_save_debounce';
  static const String sessionGoalPages = 'reader_session_goal_pages';
  static const String depthNear = 'near';
  static const String depthBalanced = 'balanced';
  static const String depthWide = 'wide';
  static const String decodeBalanced = 'balanced';
  static const String decodeSharp = 'sharp';
  static const String debounceFast = 'fast';
  static const String debounceBalanced = 'balanced';
  static const String debounceRelaxed = 'relaxed';
  static const String spreadAuto = 'auto';
  static const String spreadSingle = 'single';
  static const String spreadDouble = 'double';

  static const double bubbleScaleSmall = 0.85;
  static const double bubbleScaleMedium = 1.0;
  static const double bubbleScaleLarge = 1.2;
  static const double bubbleOpacityLow = 0.6;
  static const double bubbleOpacityMedium = 0.8;
  static const double bubbleOpacityHigh = 1.0;
}

void _writeReaderDevicePrefs(SharedPreferences? preferences) {
  if (preferences == null) return;
  unawaited(preferences.setBool(ReaderPrefKeys.volumeKeys, false));
  unawaited(preferences.setBool(ReaderPrefKeys.pageTurnImmediate, false));
  unawaited(preferences.setBool(ReaderPrefKeys.pageTurnHaptic, true));
  unawaited(
    preferences.setDouble(
      ReaderPrefKeys.bubbleTextScale,
      ReaderPrefKeys.bubbleScaleMedium,
    ),
  );
  unawaited(
    preferences.setDouble(
      ReaderPrefKeys.bubbleOpacity,
      ReaderPrefKeys.bubbleOpacityHigh,
    ),
  );
  unawaited(
    preferences.setString(
      ReaderPrefKeys.spreadOverride,
      ReaderPrefKeys.spreadAuto,
    ),
  );
  unawaited(preferences.setBool(ReaderPrefKeys.dataSaver, false));
  unawaited(preferences.setBool(ReaderPrefKeys.hudVisible, true));
  unawaited(preferences.setBool(ReaderPrefKeys.hudProgress, true));
  unawaited(preferences.setBool(ReaderPrefKeys.immersiveProgress, true));
  unawaited(preferences.setBool(ReaderPrefKeys.zoomIndicator, true));
  unawaited(preferences.setBool(ReaderPrefKeys.ocrPrefetch, true));
  unawaited(
    preferences.setString(
      ReaderPrefKeys.prefetchDepth,
      ReaderPrefKeys.depthBalanced,
    ),
  );
  unawaited(
    preferences.setString(
      ReaderPrefKeys.decodeQuality,
      ReaderPrefKeys.decodeBalanced,
    ),
  );
  unawaited(
    preferences.setString(
      ReaderPrefKeys.saveDebounce,
      ReaderPrefKeys.debounceBalanced,
    ),
  );
  unawaited(preferences.setInt(ReaderPrefKeys.sessionGoalPages, 0));
}

void _restoreReaderDevicePrefs(
  SharedPreferences? preferences, {
  required bool volumeKeys,
  required bool pageTurnImmediate,
  required bool pageTurnHaptic,
  required double bubbleScale,
  required double bubbleOpacity,
  required String spreadOverride,
  required bool dataSaver,
  bool hudVisible = true,
  bool hudProgress = true,
  bool immersiveProgress = true,
  bool zoomIndicator = true,
  bool ocrPrefetch = true,
  String prefetchDepth = ReaderPrefKeys.depthBalanced,
  String decodeQuality = ReaderPrefKeys.decodeBalanced,
  String saveDebounce = ReaderPrefKeys.debounceBalanced,
  int sessionGoalPages = 0,
}) {
  if (preferences == null) return;
  unawaited(preferences.setBool(ReaderPrefKeys.volumeKeys, volumeKeys));
  unawaited(
    preferences.setBool(ReaderPrefKeys.pageTurnImmediate, pageTurnImmediate),
  );
  unawaited(preferences.setBool(ReaderPrefKeys.pageTurnHaptic, pageTurnHaptic));
  unawaited(preferences.setDouble(ReaderPrefKeys.bubbleTextScale, bubbleScale));
  unawaited(preferences.setDouble(ReaderPrefKeys.bubbleOpacity, bubbleOpacity));
  unawaited(
    preferences.setString(ReaderPrefKeys.spreadOverride, spreadOverride),
  );
  unawaited(preferences.setBool(ReaderPrefKeys.dataSaver, dataSaver));
  unawaited(preferences.setBool(ReaderPrefKeys.hudVisible, hudVisible));
  unawaited(preferences.setBool(ReaderPrefKeys.hudProgress, hudProgress));
  unawaited(
    preferences.setBool(ReaderPrefKeys.immersiveProgress, immersiveProgress),
  );
  unawaited(preferences.setBool(ReaderPrefKeys.zoomIndicator, zoomIndicator));
  unawaited(preferences.setBool(ReaderPrefKeys.ocrPrefetch, ocrPrefetch));
  unawaited(
    preferences.setString(ReaderPrefKeys.prefetchDepth, prefetchDepth),
  );
  unawaited(
    preferences.setString(ReaderPrefKeys.decodeQuality, decodeQuality),
  );
  unawaited(preferences.setString(ReaderPrefKeys.saveDebounce, saveDebounce));
  unawaited(
    preferences.setInt(ReaderPrefKeys.sessionGoalPages, sessionGoalPages),
  );
}

/// Everything that changes how a chapter is read, in one place.
///
/// It is also the reader's toolkit: the page grid, bookmarks, chapter download,
/// chapter search and colour filter all start here, so the reading surface
/// itself stays free of a second toolbar.
class ReaderSettingsSheet extends ConsumerStatefulWidget {
  const ReaderSettingsSheet({
    super.key,
    required this.media,
    required this.unit,
    required this.onOpenChapters,
    required this.onOpenColorFilter,
    required this.onOpenPageGrid,
    required this.onOpenBookmarks,
    this.onOpenShortcuts,
    this.onOpenControlCenter,
    this.onRetranslatePage,
    this.onChanged,
  });

  final Media media;
  final MediaUnit unit;
  final VoidCallback onOpenChapters;
  final VoidCallback onOpenColorFilter;
  final VoidCallback onOpenPageGrid;
  final VoidCallback onOpenBookmarks;
  final VoidCallback? onOpenShortcuts;

  /// Opens the reader-only control center for jumps, presets and tuning.
  final VoidCallback? onOpenControlCenter;

  /// Clears cached OCR/translation results for the current page and re-runs it.
  final VoidCallback? onRetranslatePage;

  /// Called after a device-wide preference changes so the reader behind the
  /// sheet can repaint its controls and overlays without waiting for a close.
  final VoidCallback? onChanged;

  @override
  ConsumerState<ReaderSettingsSheet> createState() =>
      _ReaderSettingsSheetState();
}

class _ReaderSettingsSheetState extends ConsumerState<ReaderSettingsSheet> {
  late bool _volumeKeys;
  late bool _pageTurnImmediate;
  late bool _pageTurnHaptic;
  late double _bubbleScale;
  late double _bubbleOpacity;
  late String _spreadOverride;
  late bool _dataSaver;
  late bool _hudVisible;
  late bool _hudProgress;
  late bool _immersiveProgress;
  late bool _zoomIndicator;
  late bool _ocrPrefetch;
  late String _prefetchDepth;
  late String _decodeQuality;
  late String _saveDebounce;
  late int _sessionGoalPages;

  @override
  void initState() {
    super.initState();
    final preferences = ref.read(preferencesProvider);
    _volumeKeys = preferences?.getBool(ReaderPrefKeys.volumeKeys) ?? false;
    _pageTurnImmediate =
        preferences?.getBool(ReaderPrefKeys.pageTurnImmediate) ?? false;
    _pageTurnHaptic =
        preferences?.getBool(ReaderPrefKeys.pageTurnHaptic) ?? true;
    _bubbleScale =
        (preferences?.getDouble(ReaderPrefKeys.bubbleTextScale) ??
                ReaderPrefKeys.bubbleScaleMedium)
            .clamp(0.75, 1.4)
            .toDouble();
    _bubbleOpacity =
        (preferences?.getDouble(ReaderPrefKeys.bubbleOpacity) ??
                ReaderPrefKeys.bubbleOpacityHigh)
            .clamp(0.4, 1.0)
            .toDouble();
    final storedOverride =
        preferences?.getString(ReaderPrefKeys.spreadOverride) ??
        ReaderPrefKeys.spreadAuto;
    _spreadOverride =
        const [
          ReaderPrefKeys.spreadAuto,
          ReaderPrefKeys.spreadSingle,
          ReaderPrefKeys.spreadDouble,
        ].contains(storedOverride)
        ? storedOverride
        : ReaderPrefKeys.spreadAuto;
    _dataSaver = preferences?.getBool(ReaderPrefKeys.dataSaver) ?? false;
    _hudVisible = preferences?.getBool(ReaderPrefKeys.hudVisible) ?? true;
    _hudProgress = preferences?.getBool(ReaderPrefKeys.hudProgress) ?? true;
    _immersiveProgress =
        preferences?.getBool(ReaderPrefKeys.immersiveProgress) ?? true;
    _zoomIndicator =
        preferences?.getBool(ReaderPrefKeys.zoomIndicator) ?? true;
    _ocrPrefetch = preferences?.getBool(ReaderPrefKeys.ocrPrefetch) ?? true;
    _prefetchDepth =
        preferences?.getString(ReaderPrefKeys.prefetchDepth) ??
        ReaderPrefKeys.depthBalanced;
    _decodeQuality =
        preferences?.getString(ReaderPrefKeys.decodeQuality) ??
        ReaderPrefKeys.decodeBalanced;
    _saveDebounce =
        preferences?.getString(ReaderPrefKeys.saveDebounce) ??
        ReaderPrefKeys.debounceBalanced;
    _sessionGoalPages =
        preferences?.getInt(ReaderPrefKeys.sessionGoalPages) ?? 0;
  }

  void _setBool(String key, bool value) {
    unawaited(ref.read(preferencesProvider)?.setBool(key, value));
    widget.onChanged?.call();
  }

  void _toggleVolumeKeys(bool value) {
    setState(() => _volumeKeys = value);
    _setBool(ReaderPrefKeys.volumeKeys, value);
  }

  void _togglePageTurnImmediate(bool immediate) {
    setState(() => _pageTurnImmediate = immediate);
    _setBool(ReaderPrefKeys.pageTurnImmediate, immediate);
  }

  void _togglePageTurnHaptic(bool value) {
    setState(() => _pageTurnHaptic = value);
    _setBool(ReaderPrefKeys.pageTurnHaptic, value);
  }

  void _toggleDataSaver(bool value) {
    setState(() => _dataSaver = value);
    _setBool(ReaderPrefKeys.dataSaver, value);
  }

  void _setBubbleScale(double value) {
    setState(() => _bubbleScale = value);
    unawaited(
      ref
          .read(preferencesProvider)
          ?.setDouble(ReaderPrefKeys.bubbleTextScale, value),
    );
    widget.onChanged?.call();
  }

  void _setBubbleOpacity(double value) {
    setState(() => _bubbleOpacity = value);
    unawaited(
      ref
          .read(preferencesProvider)
          ?.setDouble(ReaderPrefKeys.bubbleOpacity, value),
    );
    widget.onChanged?.call();
  }

  void _setSpreadOverride(String value) {
    if (_spreadOverride == value) return;
    setState(() => _spreadOverride = value);
    unawaited(
      ref
          .read(preferencesProvider)
          ?.setString(ReaderPrefKeys.spreadOverride, value),
    );
    widget.onChanged?.call();
  }

  Future<void> _confirmReset(AppLocalizations l10n, Media media) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.readerResetConfirmTitle),
        content: Text(l10n.readerResetConfirmBody),
        actions: [
          TextButton(
            key: const ValueKey('reader-reset-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('reader-reset-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.settingsResetConfirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final preferences = ref.read(preferencesProvider);
    final profilesNotifier = ref.read(readerProfilesProvider.notifier);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final remembersWork = ref
        .read(readerProfilesProvider)
        .containsKey(media.id);
    final previousReader = ref
        .read(readerSettingsForProvider(media.id))
        .readerPreferences;
    final previousDevice = (
      volume: _volumeKeys,
      immediate: _pageTurnImmediate,
      haptic: _pageTurnHaptic,
      bubbleScale: _bubbleScale,
      bubbleOpacity: _bubbleOpacity,
      spreadOverride: _spreadOverride,
      dataSaver: _dataSaver,
      hudVisible: _hudVisible,
      hudProgress: _hudProgress,
      immersiveProgress: _immersiveProgress,
      zoomIndicator: _zoomIndicator,
      ocrPrefetch: _ocrPrefetch,
      prefetchDepth: _prefetchDepth,
      decodeQuality: _decodeQuality,
      saveDebounce: _saveDebounce,
      sessionGoalPages: _sessionGoalPages,
    );

    if (remembersWork) {
      profilesNotifier.reset(media.id);
    } else {
      settingsNotifier.setReaderPreferences(const ReaderPreferences());
    }
    _writeReaderDevicePrefs(preferences);

    setState(() {
      _volumeKeys = false;
      _pageTurnImmediate = false;
      _pageTurnHaptic = true;
      _bubbleScale = ReaderPrefKeys.bubbleScaleMedium;
      _bubbleOpacity = ReaderPrefKeys.bubbleOpacityHigh;
      _spreadOverride = ReaderPrefKeys.spreadAuto;
      _dataSaver = false;
      _hudVisible = true;
      _hudProgress = true;
      _immersiveProgress = true;
      _zoomIndicator = true;
      _ocrPrefetch = true;
      _prefetchDepth = ReaderPrefKeys.depthBalanced;
      _decodeQuality = ReaderPrefKeys.decodeBalanced;
      _saveDebounce = ReaderPrefKeys.debounceBalanced;
      _sessionGoalPages = 0;
    });
    widget.onChanged?.call();

    final onChanged = widget.onChanged;
    final messenger = ScaffoldMessenger.of(context);
    // Return to the page so the undo action is visible and tappable instead
    // of hiding behind this modal sheet.
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(l10n.readerResetDone),
          action: SnackBarAction(
            label: l10n.undo,
            onPressed: () {
              if (remembersWork) {
                profilesNotifier.save(media.id, previousReader);
              } else {
                settingsNotifier.setReaderPreferences(previousReader);
              }
              _restoreReaderDevicePrefs(
                preferences,
                volumeKeys: previousDevice.volume,
                pageTurnImmediate: previousDevice.immediate,
                pageTurnHaptic: previousDevice.haptic,
                bubbleScale: previousDevice.bubbleScale,
                bubbleOpacity: previousDevice.bubbleOpacity,
                spreadOverride: previousDevice.spreadOverride,
                dataSaver: previousDevice.dataSaver,
                hudVisible: previousDevice.hudVisible,
                hudProgress: previousDevice.hudProgress,
                immersiveProgress: previousDevice.immersiveProgress,
                zoomIndicator: previousDevice.zoomIndicator,
                ocrPrefetch: previousDevice.ocrPrefetch,
                prefetchDepth: previousDevice.prefetchDepth,
                decodeQuality: previousDevice.decodeQuality,
                saveDebounce: previousDevice.saveDebounce,
                sessionGoalPages: previousDevice.sessionGoalPages,
              );
              onChanged?.call();
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = ref.watch(readerSettingsForProvider(widget.media.id));
    final notifier = ref.read(
      readerSettingsControllerProvider(widget.media.id),
    );
    final remembersWork = ref.watch(
      readerProfilesProvider.select(
        (profiles) => profiles.containsKey(widget.media.id),
      ),
    );
    final bookmarks =
        ref.watch(readerBookmarksProvider)[widget.unit.id] ?? const <int>[];

    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final platform = theme.platform;
    final isDesktop =
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.linux ||
        platform == TargetPlatform.windows ||
        MediaQuery.sizeOf(context).width >= 840;

    final readingTab = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        BestSpace.xl,
        BestSpace.sm,
        BestSpace.xl,
        BestSpace.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _section(theme, l10n.readerTools),
          Row(
            children: [
              Expanded(
                child: _toolButton(
                  icon: Icons.grid_view_rounded,
                  label: l10n.readerPageGrid,
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onOpenPageGrid();
                  },
                ),
              ),
              const SizedBox(width: BestSpace.sm),
              Expanded(
                child: _toolButton(
                  icon: Icons.bookmark_border_rounded,
                  label: bookmarks.isEmpty
                      ? l10n.readerBookmarks
                      : '${l10n.readerBookmarks} · ${bookmarks.length}',
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onOpenBookmarks();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: BestSpace.sm),
          Row(
            children: [
              Expanded(
                child: _toolButton(
                  icon: Icons.list_rounded,
                  label: l10n.chapters,
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onOpenChapters();
                  },
                ),
              ),
              const SizedBox(width: BestSpace.sm),
              Expanded(
                child: _toolButton(
                  icon: Icons.tune_rounded,
                  label: l10n.readerColorFilter,
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onOpenColorFilter();
                  },
                ),
              ),
            ],
          ),
          if (isDesktop && widget.onOpenShortcuts != null) ...[
            const SizedBox(height: BestSpace.sm),
            SizedBox(
              width: double.infinity,
              child: _toolButton(
                key: const ValueKey('reader-shortcuts-open'),
                icon: Icons.keyboard_alt_outlined,
                label: l10n.readerShortcuts,
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onOpenShortcuts?.call();
                },
              ),
            ),
          ],
          if (widget.onOpenControlCenter != null) ...[
            const SizedBox(height: BestSpace.sm),
            SizedBox(
              width: double.infinity,
              child: _toolButton(
                key: const ValueKey('reader-control-center-open'),
                icon: Icons.dashboard_customize_rounded,
                label: l10n.readerControlCenter,
                onPressed: () {
                  Navigator.of(context).pop();
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    widget.onOpenControlCenter?.call();
                  });
                },
              ),
            ),
          ],
          const SizedBox(height: BestSpace.sm),
          ReaderDownloadTile(media: widget.media, unit: widget.unit),
          _section(theme, l10n.readerProfileTitle),
          Wrap(
            spacing: BestSpace.sm,
            runSpacing: BestSpace.sm,
            children: [
              _chip(
                context,
                label: l10n.readerProfileGlobal,
                icon: Icons.public_rounded,
                selected: !remembersWork,
                onSelected: () => notifier.rememberForWork(false),
              ),
              _chip(
                context,
                label: l10n.readerProfileWork,
                icon: Icons.auto_stories_outlined,
                selected: remembersWork,
                onSelected: () => notifier.rememberForWork(true),
              ),
            ],
          ),
          _hint(
            theme,
            remembersWork
                ? l10n.readerProfileWorkBody
                : l10n.readerProfileGlobalBody,
          ),
          if (remembersWork)
            Text(
              widget.media.displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium,
            ),
          _section(theme, l10n.readerModeTitle),
          Wrap(
            spacing: BestSpace.sm,
            runSpacing: BestSpace.sm,
            children: [
              _chip(
                context,
                label: l10n.readerModePaged,
                icon: Icons.auto_stories_outlined,
                selected: settings.readerMode == ReaderMode.paged,
                onSelected: () => notifier.setReaderMode(ReaderMode.paged),
              ),
              _chip(
                context,
                label: l10n.readerModeVertical,
                icon: Icons.view_stream_outlined,
                selected: settings.readerMode == ReaderMode.vertical,
                onSelected: () => notifier.setReaderMode(ReaderMode.vertical),
              ),
            ],
          ),
          if (settings.readerMode == ReaderMode.paged) ...[
            _section(theme, l10n.readerDirection),
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.sm,
              children: [
                _chip(
                  context,
                  label: l10n.readerDirectionLtr,
                  icon: Icons.arrow_forward_rounded,
                  selected: settings.readerDirection == ReaderDirection.ltr,
                  onSelected: () =>
                      notifier.setReaderDirection(ReaderDirection.ltr),
                ),
                _chip(
                  context,
                  label: l10n.readerDirectionRtl,
                  icon: Icons.arrow_back_rounded,
                  selected: settings.readerDirection == ReaderDirection.rtl,
                  onSelected: () =>
                      notifier.setReaderDirection(ReaderDirection.rtl),
                ),
              ],
            ),
            _hint(theme, l10n.readerDirectionBody),
            _section(theme, l10n.readerFit),
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.sm,
              children: [
                _chip(
                  context,
                  label: l10n.readerFitScreen,
                  icon: Icons.fit_screen_rounded,
                  selected: settings.readerFit == ReaderFit.screen,
                  onSelected: () => notifier.setReaderFit(ReaderFit.screen),
                ),
                _chip(
                  context,
                  label: l10n.readerFitWidth,
                  icon: Icons.width_full_rounded,
                  selected: settings.readerFit == ReaderFit.width,
                  onSelected: () => notifier.setReaderFit(ReaderFit.width),
                ),
                _chip(
                  context,
                  label: l10n.readerFitHeight,
                  icon: Icons.height_rounded,
                  selected: settings.readerFit == ReaderFit.height,
                  onSelected: () => notifier.setReaderFit(ReaderFit.height),
                ),
                _chip(
                  context,
                  label: l10n.readerFitOriginal,
                  icon: Icons.zoom_out_map_rounded,
                  selected: settings.readerFit == ReaderFit.original,
                  onSelected: () => notifier.setReaderFit(ReaderFit.original),
                ),
              ],
            ),
            _hint(theme, l10n.readerFitBody),
            _section(theme, l10n.readerSpread),
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.sm,
              children: [
                _chip(
                  context,
                  label: l10n.readerSpreadSingle,
                  icon: Icons.crop_portrait_rounded,
                  selected:
                      settings.readerSpreadMode == ReaderSpreadMode.single,
                  onSelected: () =>
                      notifier.setReaderSpreadMode(ReaderSpreadMode.single),
                ),
                _chip(
                  context,
                  label: l10n.readerSpreadAdaptive,
                  icon: Icons.screen_rotation_rounded,
                  selected:
                      settings.readerSpreadMode == ReaderSpreadMode.adaptive,
                  onSelected: () =>
                      notifier.setReaderSpreadMode(ReaderSpreadMode.adaptive),
                ),
                _chip(
                  context,
                  label: l10n.readerSpreadDouble,
                  icon: Icons.menu_book_rounded,
                  selected:
                      settings.readerSpreadMode == ReaderSpreadMode.doublePage,
                  onSelected: () =>
                      notifier.setReaderSpreadMode(ReaderSpreadMode.doublePage),
                ),
              ],
            ),
            _hint(theme, l10n.readerSpreadBody),
            if (settings.readerSpreadMode != ReaderSpreadMode.single)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: settings.readerCoverAlone,
                onChanged: notifier.setReaderCoverAlone,
                title: Text(l10n.readerCoverAlone),
                subtitle: Text(l10n.readerCoverAloneBody),
              ),
            _section(theme, l10n.readerSpreadOverride),
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.sm,
              children: [
                _chip(
                  context,
                  key: const ValueKey('reader-spread-override-auto'),
                  label: l10n.readerSpreadOverrideAuto,
                  icon: Icons.auto_awesome_rounded,
                  selected: _spreadOverride == ReaderPrefKeys.spreadAuto,
                  onSelected: () =>
                      _setSpreadOverride(ReaderPrefKeys.spreadAuto),
                ),
                _chip(
                  context,
                  key: const ValueKey('reader-spread-override-single'),
                  label: l10n.readerSpreadOverrideSingle,
                  icon: Icons.crop_portrait_rounded,
                  selected: _spreadOverride == ReaderPrefKeys.spreadSingle,
                  onSelected: () =>
                      _setSpreadOverride(ReaderPrefKeys.spreadSingle),
                ),
                _chip(
                  context,
                  key: const ValueKey('reader-spread-override-double'),
                  label: l10n.readerSpreadOverrideDouble,
                  icon: Icons.menu_book_rounded,
                  selected: _spreadOverride == ReaderPrefKeys.spreadDouble,
                  onSelected: () =>
                      _setSpreadOverride(ReaderPrefKeys.spreadDouble),
                ),
              ],
            ),
            _hint(theme, l10n.readerSpreadOverrideBody),
            _section(theme, l10n.readerPageTurnStyle),
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.sm,
              children: [
                _chip(
                  context,
                  key: const ValueKey('reader-page-turn-smooth'),
                  label: l10n.readerPageTurnSmooth,
                  icon: Icons.animation_rounded,
                  selected: !_pageTurnImmediate,
                  onSelected: () => _togglePageTurnImmediate(false),
                ),
                _chip(
                  context,
                  key: const ValueKey('reader-page-turn-immediate'),
                  label: l10n.readerPageTurnImmediate,
                  icon: Icons.flash_on_rounded,
                  selected: _pageTurnImmediate,
                  onSelected: () => _togglePageTurnImmediate(true),
                ),
              ],
            ),
            _hint(theme, l10n.readerPageTurnBody),
          ],
          if (settings.readerMode == ReaderMode.vertical) ...[
            _section(theme, l10n.readerWebtoonGap),
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.sm,
              children: [
                _chip(
                  context,
                  label: l10n.readerGapNone,
                  icon: Icons.compress_rounded,
                  selected: settings.readerWebtoonGap == 0,
                  onSelected: () => notifier.setReaderWebtoonGap(0),
                ),
                _chip(
                  context,
                  label: l10n.readerGapSmall,
                  icon: Icons.unfold_more_rounded,
                  selected: settings.readerWebtoonGap == 8,
                  onSelected: () => notifier.setReaderWebtoonGap(8),
                ),
                _chip(
                  context,
                  label: l10n.readerGapLarge,
                  icon: Icons.unfold_more_rounded,
                  selected: settings.readerWebtoonGap == 16,
                  onSelected: () => notifier.setReaderWebtoonGap(16),
                ),
              ],
            ),
          ],
          const SizedBox(height: BestSpace.md),
          if (settings.readerMode == ReaderMode.paged)
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: settings.readerTapZones,
              onChanged: notifier.setReaderTapZones,
              secondary: const Icon(Icons.touch_app_outlined, size: 20),
              title: Text(
                l10n.readerTapZones,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                l10n.readerTapZonesBody,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ),
          if (settings.readerMode == ReaderMode.paged &&
              settings.readerTapZones) ...[
            _section(theme, l10n.readerTapZoneSize),
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.sm,
              children: [
                for (final size in ReaderTapZoneSize.values)
                  _chip(
                    context,
                    label: switch (size) {
                      ReaderTapZoneSize.small => l10n.readerTapZoneSmall,
                      ReaderTapZoneSize.medium => l10n.readerTapZoneMedium,
                      ReaderTapZoneSize.large => l10n.readerTapZoneLarge,
                    },
                    icon: switch (size) {
                      ReaderTapZoneSize.small => Icons.compress_rounded,
                      ReaderTapZoneSize.medium => Icons.touch_app_outlined,
                      ReaderTapZoneSize.large => Icons.open_in_full_rounded,
                    },
                    selected: settings.readerTapZoneSize == size,
                    onSelected: () => notifier.setReaderTapZoneSize(size),
                  ),
              ],
            ),
            _hint(theme, l10n.readerTapZoneSizeBody),
          ],
          const SizedBox(height: BestSpace.lg),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const ValueKey('reader-reset-profile'),
              onPressed: () => _confirmReset(l10n, widget.media),
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: Text(l10n.readerResetProfile),
            ),
          ),
        ],
      ),
    );

    final translationTab = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        BestSpace.xl,
        BestSpace.sm,
        BestSpace.xl,
        BestSpace.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: settings.ocrTranslationEnabled,
            onChanged: notifier.setOcrTranslationEnabled,
            secondary: const Icon(Icons.translate_rounded, size: 20),
            title: Text(l10n.readerOcrTitle),
            subtitle: Text(l10n.readerOcrBody),
          ),
          const SizedBox(height: BestSpace.sm),
          const TranslationModelCard(compact: true),
          if (settings.ocrTranslationEnabled) ...[
            const SizedBox(height: BestSpace.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('reader-clear-ocr-cache'),
                icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                label: Text(
                  Localizations.localeOf(context).languageCode == 'ar'
                      ? 'مسح كاش الترجمات المحفوظة'
                      : 'Clear cached translations',
                ),
                onPressed: () async {
                  await ref.read(repositoryProvider).clearAllOcrCache();
                  MangaTranslationPipeline.clearMemoryCache();
                  if (!context.mounted) return;
                  final isAr =
                      Localizations.localeOf(context).languageCode == 'ar';
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 2),
                        content: Text(
                          isAr
                              ? 'تم مسح كاش الترجمات — ستُعاد الترجمة عند الفتح'
                              : 'Translation cache cleared',
                        ),
                      ),
                    );
                },
              ),
            ),
            _section(theme, l10n.readerBubbleTitle),
            _hint(theme, l10n.readerBubbleBody),
            const SizedBox(height: BestSpace.sm),
            Text(
              l10n.readerBubbleTextSize,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: BestSpace.sm),
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.sm,
              children: [
                _chip(
                  context,
                  key: const ValueKey('reader-bubble-size-small'),
                  label: l10n.readerTapZoneSmall,
                  icon: Icons.text_decrease_rounded,
                  selected: _bubbleScale == ReaderPrefKeys.bubbleScaleSmall,
                  onSelected: () =>
                      _setBubbleScale(ReaderPrefKeys.bubbleScaleSmall),
                ),
                _chip(
                  context,
                  key: const ValueKey('reader-bubble-size-medium'),
                  label: l10n.readerTapZoneMedium,
                  icon: Icons.text_fields_rounded,
                  selected: _bubbleScale == ReaderPrefKeys.bubbleScaleMedium,
                  onSelected: () =>
                      _setBubbleScale(ReaderPrefKeys.bubbleScaleMedium),
                ),
                _chip(
                  context,
                  key: const ValueKey('reader-bubble-size-large'),
                  label: l10n.readerTapZoneLarge,
                  icon: Icons.text_increase_rounded,
                  selected: _bubbleScale == ReaderPrefKeys.bubbleScaleLarge,
                  onSelected: () =>
                      _setBubbleScale(ReaderPrefKeys.bubbleScaleLarge),
                ),
              ],
            ),
            const SizedBox(height: BestSpace.sm),
            Row(
              children: [
                Text(
                  '${(_bubbleScale * 100).round()}%',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontFamily: BestFontFamily.mono,
                    fontFeatures: BestType.tabularFigures,
                    color: theme.colorScheme.primary,
                  ),
                ),
                Expanded(
                  child: Slider(
                    key: const ValueKey('reader-bubble-scale-slider'),
                    value: _bubbleScale.clamp(0.75, 1.4),
                    min: 0.75,
                    max: 1.4,
                    divisions: 13,
                    onChanged: _setBubbleScale,
                  ),
                ),
              ],
            ),
            const SizedBox(height: BestSpace.md),
            Text(
              l10n.readerBubbleOpacity,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: BestSpace.sm),
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.sm,
              children: [
                for (final opacity in const [
                  ReaderPrefKeys.bubbleOpacityLow,
                  ReaderPrefKeys.bubbleOpacityMedium,
                  ReaderPrefKeys.bubbleOpacityHigh,
                ])
                  _chip(
                    context,
                    key: ValueKey(
                      'reader-bubble-opacity-${(opacity * 100).round()}',
                    ),
                    label: '${(opacity * 100).round()}%',
                    icon: Icons.opacity_rounded,
                    selected: (_bubbleOpacity - opacity).abs() < 0.01,
                    onSelected: () => _setBubbleOpacity(opacity),
                  ),
              ],
            ),
            const SizedBox(height: BestSpace.xs),
            Row(
              children: [
                Text(
                  '${(_bubbleOpacity * 100).round()}%',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontFamily: BestFontFamily.mono,
                    fontFeatures: BestType.tabularFigures,
                    color: theme.colorScheme.primary,
                  ),
                ),
                Expanded(
                  child: Slider(
                    key: const ValueKey('reader-bubble-opacity-slider'),
                    value: _bubbleOpacity.clamp(0.4, 1.0),
                    min: 0.4,
                    max: 1.0,
                    divisions: 12,
                    onChanged: _setBubbleOpacity,
                  ),
                ),
              ],
            ),
            if (widget.onRetranslatePage != null) ...[
              const SizedBox(height: BestSpace.md),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  key: const ValueKey('reader-retranslate-page'),
                  onPressed: () {
                    BestHaptics.action();
                    Navigator.of(context).pop();
                    widget.onRetranslatePage?.call();
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(
                    isAr
                        ? 'إعادة ترجمة الصفحة الحالية'
                        : 'Re-translate current page',
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );

    final comfortTab = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        BestSpace.xl,
        BestSpace.sm,
        BestSpace.xl,
        BestSpace.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _section(theme, l10n.readerBackground),
          Wrap(
            spacing: BestSpace.sm,
            runSpacing: BestSpace.sm,
            children: [
              for (final background in ReaderBackground.values)
                _backgroundChip(
                  context,
                  label: _backgroundLabel(l10n, background),
                  color: _backgroundColor(background),
                  selected: settings.readerBackground == background,
                  onSelected: () => notifier.setReaderBackground(background),
                ),
            ],
          ),
          const SizedBox(height: BestSpace.md),
          SizedBox(
            width: double.infinity,
            child: _toolButton(
              icon: Icons.tune_rounded,
              label: l10n.readerColorFilter,
              onPressed: () {
                Navigator.of(context).pop();
                widget.onOpenColorFilter();
              },
            ),
          ),
          _section(theme, l10n.readerDeviceSettings),
          _hint(theme, l10n.readerDeviceSettingsBody),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: settings.readerKeepAwake,
            onChanged: notifier.setReaderKeepAwake,
            secondary: const Icon(Icons.light_mode_outlined, size: 20),
            title: Text(
              l10n.readerKeepAwake,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              l10n.readerKeepAwakeBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
          SwitchListTile.adaptive(
            key: const ValueKey('reader-page-turn-haptic'),
            contentPadding: EdgeInsets.zero,
            value: _pageTurnHaptic,
            onChanged: _togglePageTurnHaptic,
            secondary: const Icon(Icons.vibration_rounded, size: 20),
            title: Text(
              l10n.readerPageTurnHaptic,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          SwitchListTile.adaptive(
            key: const ValueKey('reader-volume-keys'),
            contentPadding: EdgeInsets.zero,
            value: _volumeKeys,
            onChanged: _toggleVolumeKeys,
            secondary: const Icon(Icons.volume_up_outlined, size: 20),
            title: Text(
              l10n.readerVolumeKeys,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              l10n.readerVolumeKeysBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: settings.readerPreload,
            onChanged: notifier.setReaderPreload,
            secondary: const Icon(Icons.bolt_outlined, size: 20),
            title: Text(
              l10n.readerPreload,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              l10n.readerPreloadBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
          SwitchListTile.adaptive(
            key: const ValueKey('reader-data-saver'),
            contentPadding: EdgeInsets.zero,
            value: _dataSaver,
            onChanged: _toggleDataSaver,
            secondary: const Icon(Icons.data_saver_on, size: 20),
            title: Text(
              l10n.readerDataSaver,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              l10n.readerDataSaverBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: BestSpace.sm),
          Material(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(BestRadius.md),
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              tilePadding: const EdgeInsets.symmetric(horizontal: BestSpace.md),
              childrenPadding: const EdgeInsets.fromLTRB(
                BestSpace.md,
                0,
                BestSpace.md,
                BestSpace.md,
              ),
              leading: const Icon(Icons.tips_and_updates_outlined, size: 20),
              title: Text(
                l10n.readerTips,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              children: [
                _tip(theme, Icons.touch_app_outlined, l10n.readerTipTap),
                _tip(theme, Icons.view_stream_outlined, l10n.readerTipWebtoon),
                _tip(theme, Icons.zoom_out_map_rounded, l10n.readerTipOriginal),
                _tip(theme, Icons.grid_view_rounded, l10n.readerTipGrid),
                if (isDesktop)
                  _tip(theme, Icons.keyboard_outlined, l10n.readerTipKeyboard),
                _tip(
                  theme,
                  Icons.download_for_offline_outlined,
                  l10n.readerTipDownload,
                ),
                _tip(
                  theme,
                  Icons.skip_next_rounded,
                  l10n.readerTipChapterEdges,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return DefaultTabController(
      length: 3,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                BestSpace.xl,
                BestSpace.sm,
                BestSpace.xl,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.readerSettings,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFamily: BestFontFamily.heading,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('reader-tools-close'),
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            TabBar(
              labelStyle: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0,
              ),
              tabs: [
                Tab(text: isAr ? 'القراءة' : 'Reading'),
                Tab(text: isAr ? 'الترجمة والنماذج' : 'Translation'),
                Tab(text: isAr ? 'راحة العين' : 'Eye Comfort'),
              ],
            ),
            const BestHairlineRule(),
            Flexible(
              child: SizedBox(
                height: (MediaQuery.sizeOf(context).height * 0.62).clamp(
                  320.0,
                  560.0,
                ),
                child: TabBarView(
                  children: [readingTab, translationTab, comfortTab],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolButton({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton.icon(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 60),
        padding: const EdgeInsets.symmetric(
          horizontal: BestSpace.sm,
          vertical: 12,
        ),
      ),
      icon: Icon(icon, size: 18),
      label: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
    );
  }

  Widget _tip(ThemeData theme, IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: BestSpace.sm),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ),
        ],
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

  Widget _hint(ThemeData theme, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.sm),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _chip(
    BuildContext context, {
    Key? key,
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ChoiceChip(
      key: key,
      avatar: Icon(icon, size: 16),
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      selectedColor: scheme.primary.withValues(alpha: 0.16),
      side: BorderSide(
        color: selected
            ? scheme.primary.withValues(alpha: BestAlpha.borderStrong)
            : scheme.outlineVariant,
      ),
      onSelected: (_) => onSelected(),
    );
  }

  Widget _backgroundChip(
    BuildContext context, {
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ChoiceChip(
      avatar: Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: scheme.outlineVariant),
        ),
      ),
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      selectedColor: scheme.primary.withValues(alpha: 0.16),
      side: BorderSide(
        color: selected
            ? scheme.primary.withValues(alpha: BestAlpha.borderStrong)
            : scheme.outlineVariant,
      ),
      onSelected: (_) => onSelected(),
    );
  }

  static String _backgroundLabel(
    AppLocalizations l10n,
    ReaderBackground background,
  ) {
    return switch (background) {
      ReaderBackground.black => l10n.readerBackgroundBlack,
      ReaderBackground.charcoal => l10n.readerBackgroundCharcoal,
      ReaderBackground.sepia => l10n.readerBackgroundSepia,
      ReaderBackground.white => l10n.readerBackgroundWhite,
    };
  }

  static Color _backgroundColor(ReaderBackground background) {
    return switch (background) {
      ReaderBackground.black => Colors.black,
      ReaderBackground.charcoal => const Color(0xFF1C1C1E),
      ReaderBackground.sepia => const Color(0xFFF2E6D0),
      ReaderBackground.white => Colors.white,
    };
  }
}

/// A compact key map for the reader shortcuts: arrows, page keys, letter keys
/// and the optional volume keys, in one sheet.
class ReaderShortcutsSheet extends StatelessWidget {
  const ReaderShortcutsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final rows = <({String keys, String action})>[
      (
        keys: '←  →  ↑  ↓  PgUp  PgDn  Space',
        action: l10n.readerShortcutTurnPages,
      ),
      (keys: 'B', action: l10n.readerBookmarks),
      (keys: 'G', action: l10n.readerPageGrid),
      (keys: 'M', action: l10n.readerShortcutSwitchMode),
      (keys: 'S', action: l10n.readerSettings),
      (keys: 'F', action: l10n.readerShortcutToggleChrome),
      (keys: 'Vol + / Vol −', action: l10n.readerShortcutVolume),
    ];
    return SafeArea(
      key: const ValueKey('reader-shortcuts-sheet'),
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          BestSpace.xl,
          BestSpace.sm,
          BestSpace.xl,
          BestSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.readerShortcuts,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFamily: BestFontFamily.heading,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('reader-shortcuts-close'),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
            Text(
              l10n.readerTipKeyboard,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: BestSpace.md),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 5,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(BestRadius.sm),
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant,
                            ),
                          ),
                          child: Text(
                            row.keys,
                            style: TextStyle(
                              fontFamily: BestFontFamily.mono,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: BestSpace.sm),
                    Expanded(
                      flex: 4,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          row.action,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
