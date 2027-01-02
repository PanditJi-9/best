import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/generated/app_localizations.dart';
import '../navigation.dart';
import '../providers.dart';
import '../ui/command_palette.dart';
import '../ui/event_feedback.dart';
import '../ui/shortcuts.dart';
import '../ui/shortcuts_help.dart';

/// The four flagship rooms of the app: the chosen catalogue, the shelf (with
/// Updates), the encyclopedia, and Activity (History + Downloads). Settings is
/// a pushed screen from the home masthead (or long-press on Home), so the dock
/// stays for content only.
///
/// On compact widths (`<600 dp`) the dock sits at the bottom and collapses
/// smoothly on scroll-down without leaving a dead empty slot. On wide screens
/// (`>=600 dp`) it adapts to a side `NavigationRail`. Switching tabs eases the
/// new page in (a short fade, never a slide: tabs are peers, not steps) and
/// gives a light haptic tick.
class ShellScreen extends ConsumerStatefulWidget {
  const ShellScreen({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends ConsumerState<ShellScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: BestMotion.normal,
    value: 1,
  );
  late final Animation<double> _opacity = Tween<double>(
    begin: 0.4,
    end: 1,
  ).animate(CurvedAnimation(parent: _fade, curve: BestMotion.curve));
  AppLifecycleListener? _lifecycle;

  /// The top-level vertical scroll position last seen on each branch, so
  /// re-tapping the active tab can return it to the top without every screen
  /// sharing a controller.
  final Map<int, ScrollPosition> _branchPositions = <int, ScrollPosition>{};

  /// The bottom dock slides away while scrolling down and returns on an upward
  /// scroll or tab change. Collapsing its height avoids leaving a dead void.
  bool _dockHidden = false;
  double? _lastScrollPixels;
  bool _doneSeenInitialised = false;
  final Set<String> _doneUnits = <String>{};

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _autoRefresh);
    // A cold launch never fires onResume, so ask once the first frame is ready.
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoRefresh());
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  void _autoRefresh() {
    if (!mounted) return;
    unawaited(ref.read(libraryAutoRefreshProvider.notifier).maybeRefresh());
  }

  @override
  void didUpdateWidget(covariant ShellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.navigationShell.currentIndex !=
            widget.navigationShell.currentIndex &&
        !BestMotionPolicy.reduced(context)) {
      _fade.forward(from: 0);
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _lifecycle?.dispose();
    _fade.dispose();
    super.dispose();
  }

  bool get _isEditingText {
    final primary = FocusManager.instance.primaryFocus;
    final focusContext = primary?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _onHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    // A sheet, dialog or pushed screen owns the keyboard while it is on top.
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    final settings = ref.read(appShortcutSettingsProvider);
    if (!settings.enabled) return false;
    final keyboard = HardwareKeyboard.instance;
    final mod = keyboard.isControlPressed || keyboard.isMetaPressed;
    final key = event.logicalKey;

    if (mod && key == LogicalKeyboardKey.keyK) {
      unawaited(showCommandPalette(context, ref));
      return true;
    }
    if (_isEditingText) return false;
    if (key == LogicalKeyboardKey.question ||
        (key == LogicalKeyboardKey.slash && keyboard.isShiftPressed)) {
      unawaited(showShortcutsHelp(context));
      return true;
    }
    if (key == LogicalKeyboardKey.slash) {
      unawaited(context.push(Routes.metaSearch));
      return true;
    }
    if (keyboard.isAltPressed &&
        (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.arrowRight)) {
      if (Navigator.of(context).canPop()) {
        unawaited(Navigator.of(context).maybePop());
        return true;
      }
      return false;
    }
    final tab = switch (key) {
      LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1 => 0,
      LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2 => 1,
      LogicalKeyboardKey.digit3 || LogicalKeyboardKey.numpad3 => 2,
      LogicalKeyboardKey.digit4 || LogicalKeyboardKey.numpad4 => 3,
      _ => null,
    };
    if (tab != null &&
        !mod &&
        (keyboard.isAltPressed || settings.numberKeysSwitchTabs)) {
      _select(tab);
      return true;
    }
    return false;
  }

  void _onDownloadsChanged(
    AsyncValue<List<DownloadTask>>? previous,
    AsyncValue<List<DownloadTask>> next,
  ) {
    final tasks = next.value;
    if (tasks == null) return;
    final done = <String>{
      for (final task in tasks)
        if (task.isFinished) task.unitId,
    };
    if (!_doneSeenInitialised) {
      _doneSeenInitialised = true;
      _doneUnits.addAll(done);
      return;
    }
    final fresh = done.difference(_doneUnits);
    _doneUnits
      ..clear()
      ..addAll(done);
    if (fresh.isNotEmpty) {
      EventFeedback.emit(ref, FeedbackEvent.downloadComplete);
    }
  }

  bool _trackScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification.metrics.axis != Axis.vertical) return false;
    final notificationContext = notification.context;
    if (notificationContext == null) return false;
    final scrollable =
        Scrollable.maybeOf(notificationContext) ??
        notificationContext.findAncestorStateOfType<ScrollableState>();
    final position = scrollable?.position;
    if (position != null) {
      _branchPositions[widget.navigationShell.currentIndex] = position;
    }
    if (notification is! ScrollUpdateNotification) return false;
    final pixels = notification.metrics.pixels;
    final previous = _lastScrollPixels;
    final branchChanged = _scrollBranch != widget.navigationShell.currentIndex;
    _lastScrollPixels = pixels;
    _scrollBranch = widget.navigationShell.currentIndex;
    if (branchChanged || previous == null) return false;
    // Content must have some distance to travel before the dock steps aside.
    final hidden = _dockHidden;
    final delta = notification.scrollDelta;
    if (delta != null && delta > 3) {
      if (!hidden &&
          pixels > 48 &&
          position != null &&
          position.hasContentDimensions) {
        setState(() => _dockHidden = true);
      }
    } else if (hidden && ((delta != null && delta < -3) || pixels <= 0)) {
      setState(() => _dockHidden = false);
    }
    return false;
  }

  int _scrollBranch = 0;

  void _scrollActiveToTop(int index) {
    final position = _branchPositions[index];
    if (position == null) return;
    if (!position.hasPixels || !position.hasContentDimensions) return;
    if (position.pixels <= 0) return;
    if (BestMotionPolicy.reduced(context)) {
      position.jumpTo(0);
      return;
    }
    unawaited(
      position.animateTo(
        0,
        duration: BestMotion.normal,
        curve: BestMotion.curve,
      ),
    );
  }

  void _select(int index) {
    final shell = widget.navigationShell;
    final active = index == shell.currentIndex;
    if (_dockHidden) {
      setState(() => _dockHidden = false);
    }
    if (!active) {
      BestHaptics.tab();
      // Tab switches are the page-turn feedback event: subtle haptic by
      // default, the same light tick the shell always gave.
      EventFeedback.emit(ref, FeedbackEvent.pageTurn);
      // A snackbar belongs to the action that raised it. Carrying "removed
      // from shelf" into Downloads makes the new tab look like it failed.
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    } else {
      // Re-tapping the room you are already in returns it to the top.
      _scrollActiveToTop(index);
    }
    shell.goBranch(index, initialLocation: active);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    // Keeps the offline queue alive while any tab is open: leaving Downloads
    // must not pause a chapter that is already downloading.
    ref.watch(downloadManagerProvider);
    // A chapter that finishes while the reader is on another tab still gets
    // its configured feedback.
    ref.listen<AsyncValue<List<DownloadTask>>>(
      downloadsProvider,
      _onDownloadsChanged,
    );

    // Dock badges: unread new chapters and transfers that still need attention.
    final unreadUpdates = ref.watch(libraryUpdatesProvider).value?.length ?? 0;
    final unfinishedDownloads =
        ref
            .watch(downloadsProvider)
            .value
            ?.where((task) => !task.isFinished)
            .length ??
        0;

    final isAmoled =
        isDark && theme.colorScheme.surface == const Color(0xFF000000);
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    final settings = ref.watch(settingsProvider);
    final showPrivacyBar =
        settings.biometricLockEnabled && settings.securePreview;

    final destinations = <_Destination>[
      _Destination(
        id: 'home',
        label: l10n.navHome,
        icon: Icons.home_outlined,
        selectedIcon: Icons.home_rounded,
      ),
      _Destination(
        id: 'library',
        label: l10n.navLibrary,
        icon: Icons.collections_bookmark_outlined,
        selectedIcon: Icons.collections_bookmark_rounded,
        badge: unreadUpdates,
        badgeId: 'updates',
      ),
      _Destination(
        id: 'database',
        label: l10n.navDatabase,
        icon: Icons.explore_outlined,
        selectedIcon: Icons.explore_rounded,
      ),
      _Destination(
        id: 'history',
        label: l10n.navActivity,
        icon: Icons.history_rounded,
        selectedIcon: Icons.history_rounded,
        badge: unfinishedDownloads,
        badgeId: 'downloads',
      ),
    ];

    final mainContent = DecoratedBox(
      decoration: BoxDecoration(
        // Pure AMOLED keeps a true #000000 canvas with no ambient gradients.
        color: isAmoled ? const Color(0xFF000000) : null,
        gradient: isAmoled
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: isDark
                    ? [
                        theme.colorScheme.surfaceContainerLowest,
                        theme.scaffoldBackgroundColor,
                        theme.scaffoldBackgroundColor,
                      ]
                    : [
                        theme.colorScheme.surfaceContainerLowest,
                        theme.scaffoldBackgroundColor,
                        theme.scaffoldBackgroundColor,
                      ],
                stops: const [0, 0.35, 1],
              ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!isAmoled) ...[
            PositionedDirectional(
              top: -180,
              start: -120,
              child: IgnorePointer(
                child: Container(
                  width: 420,
                  height: 420,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        theme.colorScheme.primary.withValues(
                          alpha: isDark ? 0.14 : 0.08,
                        ),
                        theme.colorScheme.primary.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              bottom: -140,
              end: -100,
              child: IgnorePointer(
                child: Container(
                  width: 340,
                  height: 340,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        theme.colorScheme.secondary.withValues(
                          alpha: isDark ? 0.09 : 0.05,
                        ),
                        theme.colorScheme.secondary.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
          // Tabs use InkWell for their cards and rows. Scaffold does not put
          // a Material above its body, so without this the ink lookups fail
          // in debug as soon as a tab with a tappable card is opened.
          LayoutBuilder(
            builder: (context, constraints) {
              final contentWidth =
                  constraints.maxWidth > BestLayout.maxContentWidth
                  ? BestLayout.maxContentWidth
                  : constraints.maxWidth;
              return Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: contentWidth,
                  height: constraints.maxHeight,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Column(
                      children: [
                        if (showPrivacyBar)
                          const SizedBox(
                            key: ValueKey('shell-privacy-bar'),
                            width: double.infinity,
                            height: 2.5,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    BestColors.violet,
                                    BestColors.cobalt,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        Expanded(
                          child: FadeTransition(
                            opacity: _opacity,
                            child: NotificationListener<ScrollNotification>(
                              onNotification: _trackScroll,
                              child: widget.navigationShell,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );

    return Scaffold(
      body: isWide
          ? Row(
              children: [
                _AdaptiveNavRail(
                  destinations: destinations,
                  currentIndex: widget.navigationShell.currentIndex,
                  onSelected: _select,
                  onSettings: () => context.push(Routes.settings),
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 0.8,
                  color: isAmoled
                      ? BestColors.amoledRim
                      : theme.colorScheme.outlineVariant,
                ),
                Expanded(child: mainContent),
              ],
            )
          : mainContent,
      bottomNavigationBar: isWide
          ? null
          : _NavigationDock(
              destinations: destinations,
              currentIndex: widget.navigationShell.currentIndex,
              hidden: _dockHidden,
              onSelected: _select,
              onSearch: () => context.push(Routes.metaSearch),
              searchTooltip: l10n.searchEverything,
              // Settings is reachable from every room without spending a fifth
              // dock slot: long-press Home. Home keeps its visible gear too.
              onLongPress: (index) {
                if (index == 0) context.push(Routes.settings);
              },
            ),
    );
  }
}

class _Destination {
  const _Destination({
    required this.id,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.badge = 0,
    String? badgeId,
  }) : badgeId = badgeId ?? id;

  final String id;
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// Zero hides the badge.
  final int badge;

  /// Key suffix for `nav-badge-<badgeId>`, kept stable across tab merges.
  final String badgeId;
}

class _AdaptiveNavRail extends StatelessWidget {
  const _AdaptiveNavRail({
    required this.destinations,
    required this.currentIndex,
    required this.onSelected,
    required this.onSettings,
  });

  final List<_Destination> destinations;
  final int currentIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final extended = MediaQuery.sizeOf(context).width >= 1040;
    return NavigationRail(
      backgroundColor: scheme.surfaceContainerLowest,
      selectedIndex: currentIndex,
      extended: extended,
      labelType: extended
          ? NavigationRailLabelType.none
          : NavigationRailLabelType.all,
      onDestinationSelected: onSelected,
      leading: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 16),
        child: const BestMark(size: 32),
      ),
      trailing: Expanded(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: IconButton(
              tooltip: l10n.navSettings,
              onPressed: onSettings,
              icon: const Icon(Icons.settings_outlined),
            ),
          ),
        ),
      ),
      destinations: [
        for (var i = 0; i < destinations.length; i++)
          NavigationRailDestination(
            icon: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPress: i == 0 ? onSettings : null,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(destinations[i].icon),
                  if (destinations[i].badge > 0)
                    PositionedDirectional(
                      top: -5,
                      end: -7,
                      child: _NavBadge(
                        id: destinations[i].badgeId,
                        count: destinations[i].badge,
                      ),
                    ),
                ],
              ),
            ),
            selectedIcon: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPress: i == 0 ? onSettings : null,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(destinations[i].selectedIcon),
                  if (destinations[i].badge > 0)
                    PositionedDirectional(
                      top: -5,
                      end: -7,
                      child: _NavBadge(
                        id: destinations[i].badgeId,
                        count: destinations[i].badge,
                      ),
                    ),
                ],
              ),
            ),
            label: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPress: i == 0 ? onSettings : null,
              child: Text(destinations[i].label),
            ),
          ),
      ],
    );
  }
}

class _NavigationDock extends StatelessWidget {
  const _NavigationDock({
    required this.destinations,
    required this.currentIndex,
    required this.onSelected,
    required this.onSearch,
    required this.searchTooltip,
    this.hidden = false,
    this.onLongPress,
  });

  final List<_Destination> destinations;
  final int currentIndex;
  final bool hidden;
  final ValueChanged<int> onSelected;
  final VoidCallback onSearch;
  final String searchTooltip;
  final ValueChanged<int>? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isAmoled = isDark && scheme.surface == const Color(0xFF000000);
    final pillSurface = isAmoled
        ? const Color(0xFF0B0E14)
        : isDark
        ? Color.lerp(scheme.surfaceContainerLow, const Color(0xFF141B29), 0.72)!
        : scheme.surfaceContainerLowest;
    final rimColor = isAmoled
        ? BestColors.amoledRim
        : isDark
        ? Colors.white.withValues(alpha: 0.11)
        : scheme.outlineVariant;

    final dock = SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
        child: Row(
          children: [
            Expanded(
              child: Container(
                height: 60,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: pillSurface,
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: rimColor, width: 0.9),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.48 : 0.14,
                      ),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: FocusTraversalGroup(
                  child: Row(
                    children: [
                      for (var index = 0; index < destinations.length; index++)
                        Expanded(
                          child: _NavItem(
                            destination: destinations[index],
                            selected: index == currentIndex,
                            onTap: () => onSelected(index),
                            onLongPress: index == 0 && onLongPress != null
                                ? () => onLongPress!(0)
                                : null,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Tooltip(
              message: searchTooltip,
              child: BestTapScale(
                onTap: () {
                  BestHaptics.tab();
                  onSearch();
                },
                borderRadius: BorderRadius.circular(30),
                scale: 0.93,
                child: Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: pillSurface,
                    shape: BoxShape.circle,
                    border: Border.all(color: rimColor, width: 0.9),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.46 : 0.14,
                        ),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.search_rounded,
                    size: 22,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final duration = BestMotionPolicy.of(context, BestMotion.normal);
    return ClipRect(
      child: AnimatedSlide(
        offset: hidden ? const Offset(0, 1) : Offset.zero,
        duration: duration,
        curve: BestMotion.springCurve,
        child: AnimatedAlign(
          alignment: Alignment.topCenter,
          heightFactor: hidden ? 0 : 1,
          duration: duration,
          curve: BestMotion.springCurve,
          child: IgnorePointer(ignoring: hidden, child: dock),
        ),
      ),
    );
  }
}

/// One dock destination inside the floating capsule: lights up in a glowing
/// cobalt pill when active with crisp white typography and animated scale.
class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });

  final _Destination destination;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final fgColor = selected ? scheme.onPrimary : scheme.onSurfaceVariant;
    final duration = BestMotionPolicy.of(context, BestMotion.normal);
    final badge = destination.badge;

    return Semantics(
      button: true,
      selected: selected,
      label: badge > 0 ? '${destination.label}, $badge' : destination.label,
      child: BestFocusRing(
        borderRadius: BorderRadius.circular(26),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(26),
          child: ExcludeSemantics(
            child: AnimatedContainer(
              duration: duration,
              curve: BestMotion.springCurve,
              height: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: selected
                    ? LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color.lerp(scheme.primary, Colors.white, 0.10) ??
                              scheme.primary,
                          scheme.primary,
                        ],
                      )
                    : null,
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: scheme.primary.withValues(
                            alpha: isDark ? 0.44 : 0.28,
                          ),
                          blurRadius: 14,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: AnimatedScale(
                duration: duration,
                curve: BestMotion.springCurve,
                scale: selected ? 1.0 : 0.94,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        Icon(
                          selected
                              ? destination.selectedIcon
                              : destination.icon,
                          size: 20.5,
                          color: fgColor,
                        ),
                        if (badge > 0)
                          PositionedDirectional(
                            top: -5,
                            end: -9,
                            child: _NavBadge(
                              id: destination.badgeId,
                              count: badge,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      destination.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        height: 1.1,
                        letterSpacing: 0,
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: fgColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A count bubble pinned on a dock icon. Digits only, so it needs no locale
/// string; the parent Semantics label already carries the full count.
class _NavBadge extends StatelessWidget {
  const _NavBadge({required this.id, required this.count});

  final String id;
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wide = count > 9;
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        key: ValueKey<String>('nav-badge-$id'),
        width: wide ? 20 : 15,
        height: 15,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.error,
            borderRadius: BorderRadius.circular(BestRadius.pill),
            border: Border.all(color: scheme.surface, width: 1.2),
          ),
          child: Center(
            child: Text(
              wide ? '9+' : '$count',
              maxLines: 1,
              style: TextStyle(
                fontSize: 9,
                height: 1,
                fontWeight: FontWeight.w800,
                color: scheme.onError,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
