import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// Device-local preferences for page transition motion and reading comfort.
abstract final class ReaderPageLabStore {
  static const String transitionKey = 'reader_page_lab_transition_v1';
  static const String speedKey = 'reader_page_lab_speed_v1';
  static const String autoScrollKey = 'reader_page_lab_autoscroll_v1';
  static const String turnAnimationKey =
      'reader_page_lab_turn_animation_v1';
  static const String reduceMotionKey = 'reader_page_lab_reduce_motion_v1';
  static const String parallaxKey = 'reader_page_lab_parallax_v1';
  static const String snapKey = 'reader_page_lab_snap_v1';
  static const String keepAwakeKey = 'reader_page_lab_keep_awake_v1';

  static const String transitionFade = 'fade';
  static const String transitionSlide = 'slide';
  static const String transitionNone = 'none';
  static const List<String> transitions = [
    transitionFade,
    transitionSlide,
    transitionNone,
  ];

  static const String speedInstant = 'instant';
  static const String speedFast = 'fast';
  static const String speedBalanced = 'balanced';
  static const String speedRelaxed = 'relaxed';
  static const List<String> speeds = [
    speedInstant,
    speedFast,
    speedBalanced,
    speedRelaxed,
  ];

  static const double autoScrollSlow = 0.5;
  static const double autoScrollNormal = 1.0;
  static const double autoScrollFast = 2.0;
  static const double autoScrollTurbo = 3.0;
  static const List<double> autoScrollSpeeds = [
    1.0,
    2.0,
    3.0,
    0.5,
  ];

  static const String defaultTransition = transitionSlide;
  static const String defaultSpeed = speedBalanced;
  static const double defaultAutoScrollSpeed = autoScrollNormal;

  static const List<String> allKeys = [
    transitionKey,
    speedKey,
    autoScrollKey,
    turnAnimationKey,
    reduceMotionKey,
    parallaxKey,
    snapKey,
    keepAwakeKey,
  ];

  static String transition(SharedPreferences? prefs) {
    final raw = prefs?.getString(transitionKey);
    if (raw != null && transitions.contains(raw)) return raw;
    return defaultTransition;
  }

  static String speed(SharedPreferences? prefs) {
    final raw = prefs?.getString(speedKey);
    if (raw != null && speeds.contains(raw)) return raw;
    return defaultSpeed;
  }

  static double clampAutoScroll(double value) {
    if (value.isNaN || value.isInfinite) return defaultAutoScrollSpeed;
    final clamped = value
        .clamp(autoScrollSlow, autoScrollTurbo)
        .toDouble();
    var best = autoScrollSpeeds.first;
    var bestDelta = (clamped - best).abs();
    for (final option in autoScrollSpeeds) {
      final delta = (clamped - option).abs();
      if (delta < bestDelta) {
        best = option;
        bestDelta = delta;
      }
    }
    return best;
  }

  static double autoScrollSpeed(SharedPreferences? prefs) {
    final raw = prefs?.getDouble(autoScrollKey);
    if (raw == null) return defaultAutoScrollSpeed;
    return clampAutoScroll(raw);
  }

  static bool turnAnimation(SharedPreferences? prefs) =>
      prefs?.getBool(turnAnimationKey) ?? true;

  static bool reduceMotion(SharedPreferences? prefs) =>
      prefs?.getBool(reduceMotionKey) ?? false;

  static bool parallax(SharedPreferences? prefs) =>
      prefs?.getBool(parallaxKey) ?? true;

  static bool snapToPage(SharedPreferences? prefs) =>
      prefs?.getBool(snapKey) ?? true;

  static bool keepScreenAwake(SharedPreferences? prefs) =>
      prefs?.getBool(keepAwakeKey) ?? false;

  static Future<void> setTransition(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null || !transitions.contains(value)) return;
    await prefs.setString(transitionKey, value);
  }

  static Future<void> setSpeed(
    SharedPreferences? prefs,
    String value,
  ) async {
    if (prefs == null || !speeds.contains(value)) return;
    await prefs.setString(speedKey, value);
  }

  static Future<void> setAutoScrollSpeed(
    SharedPreferences? prefs,
    double value,
  ) async {
    if (prefs == null) return;
    await prefs.setDouble(autoScrollKey, clampAutoScroll(value));
  }

  static Future<void> setTurnAnimation(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(turnAnimationKey, value);
  }

  static Future<void> setReduceMotion(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(reduceMotionKey, value);
  }

  static Future<void> setParallax(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(parallaxKey, value);
  }

  static Future<void> setSnapToPage(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(snapKey, value);
  }

  static Future<void> setKeepScreenAwake(
    SharedPreferences? prefs,
    bool value,
  ) async {
    if (prefs == null) return;
    await prefs.setBool(keepAwakeKey, value);
  }

  static Future<void> clearTransition(SharedPreferences? prefs) async {
    if (prefs == null) return;
    await prefs.remove(transitionKey);
  }

  static Future<void> clearSpeed(SharedPreferences? prefs) async {
    if (prefs == null) return;
    await prefs.remove(speedKey);
  }

  static Future<void> clearAutoScroll(SharedPreferences? prefs) async {
    if (prefs == null) return;
    await prefs.remove(autoScrollKey);
  }

  static Future<void> clearToggles(SharedPreferences? prefs) async {
    if (prefs == null) return;
    await prefs.remove(turnAnimationKey);
    await prefs.remove(reduceMotionKey);
    await prefs.remove(parallaxKey);
    await prefs.remove(snapKey);
    await prefs.remove(keepAwakeKey);
  }

  static Future<void> resetAll(SharedPreferences? prefs) async {
    if (prefs == null) return;
    for (final key in allKeys) {
      await prefs.remove(key);
    }
  }

  /// Resolved page-turn duration; zero when motion is reduced or instant.
  static Duration transitionDuration(SharedPreferences? prefs) {
    if (reduceMotion(prefs)) return Duration.zero;
    return switch (speed(prefs)) {
      speedInstant => Duration.zero,
      speedFast => const Duration(milliseconds: 120),
      speedBalanced => const Duration(milliseconds: 240),
      speedRelaxed => const Duration(milliseconds: 360),
      _ => const Duration(milliseconds: 240),
    };
  }

  static String _onOff(bool value) => value ? 'On' : 'Off';

  static String _capitalize(String value) =>
      value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';

  /// Plain text summary used by the sheet clipboard action.
  static String exportSummary(SharedPreferences? prefs) {
    return [
      'Style: ${_capitalize(transition(prefs))}',
      'Speed: ${_capitalize(speed(prefs))}',
      'Auto-scroll: ${autoScrollSpeed(prefs).toStringAsFixed(1)}×',
      'Turn animation: ${_onOff(turnAnimation(prefs))}',
      'Reduce motion: ${_onOff(reduceMotion(prefs))}',
      'Page parallax: ${_onOff(parallax(prefs))}',
      'Snap to page: ${_onOff(snapToPage(prefs))}',
      'Keep screen awake: ${_onOff(keepScreenAwake(prefs))}',
    ].join('\n');
  }
}

/// Living page-card preview for the motion lab.
///
/// Replays a single transition whenever the style, speed or reduce-motion
/// setting changes, then rests so it never blocks settling animations.
class ReaderPageLabPreview extends StatefulWidget {
  const ReaderPageLabPreview({
    super.key,
    required this.style,
    required this.duration,
    required this.reduceMotion,
    this.parallax = true,
  });

  final String style;
  final Duration duration;
  final bool reduceMotion;
  final bool parallax;

  @override
  State<ReaderPageLabPreview> createState() => _ReaderPageLabPreviewState();
}

class _ReaderPageLabPreviewState extends State<ReaderPageLabPreview>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  Duration get _effectiveDuration {
    if (widget.reduceMotion ||
        widget.style == ReaderPageLabStore.transitionNone) {
      return Duration.zero;
    }
    return widget.duration;
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _effectiveDuration);
    _play();
  }

  void _play() {
    if (_effectiveDuration == Duration.zero) {
      _controller.stop();
      _controller.value = 1;
      return;
    }
    _controller.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant ReaderPageLabPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.style != widget.style ||
        oldWidget.duration != widget.duration ||
        oldWidget.reduceMotion != widget.reduceMotion) {
      _controller.duration = _effectiveDuration;
      _play();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _pageCard(
    ThemeData theme,
    AppLocalizations l10n, {
    required bool ghost,
  }) {
    final scheme = theme.colorScheme;
    return Container(
      width: 120,
      height: 78,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: ghost
            ? scheme.surfaceContainerHighest
            : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BestRadius.sm),
        border: Border.all(
          color: ghost ? scheme.outlineVariant : scheme.outline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (!ghost)
            Text(
              l10n.readerPageLabPreviewText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
          if (!ghost) const SizedBox(height: 6),
          Container(
            height: 6,
            width: 84,
            decoration: BoxDecoration(
              color: scheme.onSurfaceVariant.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(height: 5),
          Container(
            height: 6,
            width: 64,
            decoration: BoxDecoration(
              color: scheme.onSurfaceVariant.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final scheme = theme.colorScheme;
    final reduce =
        widget.reduceMotion ||
        widget.style == ReaderPageLabStore.transitionNone;
    final slide = widget.style == ReaderPageLabStore.transitionSlide;
    final fade = widget.style == ReaderPageLabStore.transitionFade;
    return Container(
      key: const ValueKey('reader-page-preview'),
      height: 124,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(BestRadius.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final progress = reduce
              ? 1.0
              : Curves.easeOutCubic.transform(_controller.value);
          final offset = slide ? (1 - progress) * 44 : 0.0;
          final opacity = fade ? 0.25 + 0.75 * progress : 1.0;
          final showGhost =
              widget.parallax && slide && !reduce && progress < 0.999;
          return Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    l10n.readerPageLabPreviewHint,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              if (showGhost)
                Center(
                  child: Transform.translate(
                    offset: Offset(-14 + 10 * progress, 0),
                    child: Opacity(
                      opacity: 0.5,
                      child: _pageCard(theme, l10n, ghost: true),
                    ),
                  ),
                ),
              Center(
                child: Transform.translate(
                  offset: Offset(offset, 0),
                  child: Opacity(
                    opacity: opacity,
                    child: _pageCard(theme, l10n, ghost: false),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Reader-only page transition and motion lab sheet.
class ReaderPageLabSheet extends ConsumerStatefulWidget {
  const ReaderPageLabSheet({super.key, required this.media, this.onChanged});

  final Media media;
  final VoidCallback? onChanged;

  @override
  ConsumerState<ReaderPageLabSheet> createState() => _ReaderPageLabSheetState();
}

class _ReaderPageLabSheetState extends ConsumerState<ReaderPageLabSheet> {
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
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  void _setTransition(String value) {
    unawaited(ReaderPageLabStore.setTransition(_prefs, value));
    _refresh();
  }

  void _setSpeed(String value) {
    unawaited(ReaderPageLabStore.setSpeed(_prefs, value));
    _refresh();
  }

  void _setAutoScroll(double value) {
    unawaited(ReaderPageLabStore.setAutoScrollSpeed(_prefs, value));
    _refresh();
  }

  void _setTurnAnimation(bool value) {
    unawaited(ReaderPageLabStore.setTurnAnimation(_prefs, value));
    _refresh();
  }

  void _setReduceMotion(bool value) {
    unawaited(ReaderPageLabStore.setReduceMotion(_prefs, value));
    _refresh();
  }

  void _setParallax(bool value) {
    unawaited(ReaderPageLabStore.setParallax(_prefs, value));
    _refresh();
  }

  void _setSnapToPage(bool value) {
    unawaited(ReaderPageLabStore.setSnapToPage(_prefs, value));
    _refresh();
  }

  void _setKeepAwake(bool value) {
    unawaited(ReaderPageLabStore.setKeepScreenAwake(_prefs, value));
    _refresh();
  }

  Future<void> _copySummary() async {
    final l10n = AppLocalizations.of(context);
    await Clipboard.setData(
      ClipboardData(
        text:
            '${l10n.readerPageLabTitle}\n'
            '${ReaderPageLabStore.exportSummary(_prefs)}',
      ),
    );
    if (!mounted) return;
    _snack(l10n.readerPageLabCopied);
  }

  Future<void> _resetDefaults() async {
    await ReaderPageLabStore.resetAll(_prefs);
    _refresh();
    if (!mounted) return;
    _snack(AppLocalizations.of(context).readerPageLabResetDone);
  }

  String _styleLabel(AppLocalizations l10n, String style) => switch (style) {
    ReaderPageLabStore.transitionFade => l10n.readerPageLabStyleFade,
    ReaderPageLabStore.transitionNone => l10n.readerPageLabStyleNone,
    _ => l10n.readerPageLabStyleSlide,
  };

  String _speedLabel(AppLocalizations l10n, String speed) => switch (speed) {
    ReaderPageLabStore.speedInstant => l10n.readerPageLabSpeedInstant,
    ReaderPageLabStore.speedFast => l10n.readerPageLabSpeedFast,
    ReaderPageLabStore.speedRelaxed => l10n.readerPageLabSpeedRelaxed,
    _ => l10n.readerPageLabSpeedBalanced,
  };

  String _autoScrollLabel(AppLocalizations l10n, double value) {
    if (value == ReaderPageLabStore.autoScrollSlow) {
      return l10n.readerPageLabAutoScrollSlow;
    }
    if (value == ReaderPageLabStore.autoScrollFast) {
      return l10n.readerPageLabAutoScrollFast;
    }
    if (value == ReaderPageLabStore.autoScrollTurbo) {
      return l10n.readerPageLabAutoScrollTurbo;
    }
    return l10n.readerPageLabAutoScrollNormal;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = _prefs;
    final height = (MediaQuery.sizeOf(context).height * 0.86)
        .clamp(320.0, 780.0)
        .toDouble();
    final style = ReaderPageLabStore.transition(prefs);
    final speed = ReaderPageLabStore.speed(prefs);
    final autoScroll = ReaderPageLabStore.autoScrollSpeed(prefs);
    final turnAnimation = ReaderPageLabStore.turnAnimation(prefs);
    final reduceMotion = ReaderPageLabStore.reduceMotion(prefs);
    final parallax = ReaderPageLabStore.parallax(prefs);
    final snapToPage = ReaderPageLabStore.snapToPage(prefs);
    final keepAwake = ReaderPageLabStore.keepScreenAwake(prefs);
    final duration = ReaderPageLabStore.transitionDuration(prefs);

    final preview = <Widget>[
      _section(theme, l10n.readerPageLabPreview),
      ReaderPageLabPreview(
        style: style,
        duration: duration,
        reduceMotion: reduceMotion,
        parallax: parallax,
      ),
      const SizedBox(height: BestSpace.xs),
      _valueLabel(
        theme,
        '${_styleLabel(l10n, style)} · ${_speedLabel(l10n, speed)} · '
        '${l10n.readerPageLabDuration} ${duration.inMilliseconds} ms',
      ),
    ];

    final transition = <Widget>[
      _section(theme, l10n.readerPageLabTransitionSection),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderPageLabStore.transitions)
            _choice(
              key: ValueKey('reader-page-style-$option'),
              label: _styleLabel(l10n, option),
              selected: style == option,
              onSelected: () => _setTransition(option),
            ),
        ],
      ),
    ];

    final speedSection = <Widget>[
      _section(theme, l10n.readerPageLabSpeedSection),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderPageLabStore.speeds)
            _choice(
              key: ValueKey('reader-page-speed-$option'),
              label: _speedLabel(l10n, option),
              selected: speed == option,
              onSelected: () => _setSpeed(option),
            ),
        ],
      ),
    ];

    final autoScrollSection = <Widget>[
      _section(theme, l10n.readerPageLabAutoScrollSection),
      Wrap(
        spacing: BestSpace.xs,
        runSpacing: BestSpace.xs,
        children: [
          for (final option in ReaderPageLabStore.autoScrollSpeeds)
            _choice(
              key: ValueKey(
                'reader-page-autoscroll-${option.toStringAsFixed(1)}',
              ),
              label: _autoScrollLabel(l10n, option),
              selected: (autoScroll - option).abs() < 0.01,
              onSelected: () => _setAutoScroll(option),
            ),
        ],
      ),
    ];

    final toggles = <Widget>[
      _section(theme, l10n.readerPageLabTogglesSection),
      _switchTile(
        key: const ValueKey('reader-page-toggle-anim'),
        title: l10n.readerPageLabTurnAnimation,
        value: turnAnimation,
        onChanged: _setTurnAnimation,
      ),
      _switchTile(
        key: const ValueKey('reader-page-toggle-reduce'),
        title: l10n.readerPageLabReduceMotion,
        value: reduceMotion,
        onChanged: _setReduceMotion,
      ),
      _switchTile(
        key: const ValueKey('reader-page-toggle-parallax'),
        title: l10n.readerPageLabPageParallax,
        value: parallax,
        onChanged: _setParallax,
      ),
      _switchTile(
        key: const ValueKey('reader-page-toggle-snap'),
        title: l10n.readerPageLabSnapToPage,
        value: snapToPage,
        onChanged: _setSnapToPage,
      ),
      _switchTile(
        key: const ValueKey('reader-page-toggle-awake'),
        title: l10n.readerPageLabKeepAwake,
        value: keepAwake,
        onChanged: _setKeepAwake,
      ),
    ];

    final actions = <Widget>[
      _section(theme, l10n.readerPageLabActionsSection),
      _buttonGrid([
        _actionButton(
          key: const ValueKey('reader-page-copy'),
          icon: Icons.copy_rounded,
          label: l10n.readerPageLabCopy,
          onPressed: () => unawaited(_copySummary()),
        ),
        _actionButton(
          key: const ValueKey('reader-page-reset'),
          icon: Icons.restart_alt_rounded,
          label: l10n.readerPageLabReset,
          onPressed: () => unawaited(_resetDefaults()),
        ),
      ]),
    ];

    return SafeArea(
      key: const ValueKey('reader-page-sheet'),
      top: false,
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
                          l10n.readerPageLabTitle,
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
                    key: const ValueKey('reader-page-close'),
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
                        l10n.readerPageLabSubtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    ...preview,
                    ...transition,
                    ...speedSection,
                    ...autoScrollSection,
                    ...toggles,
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

  Widget _valueLabel(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.xs, bottom: BestSpace.xs),
      child: Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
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
}
