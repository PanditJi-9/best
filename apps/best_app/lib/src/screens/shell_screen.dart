import 'dart:async';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/generated/app_localizations.dart';
import '../navigation.dart';
import '../providers.dart';

/// The six rooms of the app: the chosen catalogue, the shelf, new chapters,
/// offline downloads, the encyclopedia, and the reading history. Settings is a
/// pushed screen from the home masthead, so the dock stays for content only.
///
/// The 2.0 dock floats inside the page like a printed index tab: a warm raised
/// bar with a hairline edge, one vermilion selected pill, and labels that stay
/// visible in both languages. Switching tabs eases the new page in (a short
/// fade, never a slide: tabs are peers, not steps) and gives a light haptic
/// tick.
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

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _autoRefresh);
    // A cold launch never fires onResume, so ask once the first frame is ready.
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoRefresh());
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
    _lifecycle?.dispose();
    _fade.dispose();
    super.dispose();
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
    return false;
  }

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
    if (!active) {
      HapticFeedback.selectionClick();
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

    // Dock badges: unread new chapters and transfers that still need attention.
    final unreadUpdates = ref.watch(libraryUpdatesProvider).value?.length ?? 0;
    final unfinishedDownloads =
        ref
            .watch(downloadsProvider)
            .value
            ?.where((task) => !task.isFinished)
            .length ??
        0;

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
      ),
      _Destination(
        id: 'updates',
        label: l10n.navUpdates,
        icon: Icons.new_releases_outlined,
        selectedIcon: Icons.new_releases_rounded,
        badge: unreadUpdates,
      ),
      _Destination(
        id: 'downloads',
        label: l10n.navDownloads,
        icon: Icons.download_for_offline_outlined,
        selectedIcon: Icons.download_for_offline_rounded,
        badge: unfinishedDownloads,
      ),
      _Destination(
        id: 'database',
        label: l10n.navDatabase,
        icon: Icons.explore_outlined,
        selectedIcon: Icons.explore_rounded,
      ),
      _Destination(
        id: 'history',
        label: l10n.navHistory,
        icon: Icons.history_rounded,
        selectedIcon: Icons.history_rounded,
      ),
    ];

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          // The room: ink at the foot, a breath of ember at the crown. The
          // glow is an atmosphere, never a background gradient behind text.
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isDark
                ? [
                    theme.colorScheme.surfaceContainerLowest,
                    theme.scaffoldBackgroundColor,
                    theme.scaffoldBackgroundColor,
                  ]
                : const [Color(0xFFFFF8EC), BestColors.paper, BestColors.paper],
            stops: const [0, 0.35, 1],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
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
                          alpha: isDark ? 0.16 : 0.09,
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
                          alpha: isDark ? 0.11 : 0.06,
                        ),
                        theme.colorScheme.secondary.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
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
                      child: FadeTransition(
                        opacity: _opacity,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: _trackScroll,
                          child: widget.navigationShell,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
      bottomNavigationBar: _NavigationDock(
        destinations: destinations,
        currentIndex: widget.navigationShell.currentIndex,
        onSelected: _select,
        // Settings is reachable from every room without spending a seventh
        // dock slot: long-press Home. Home keeps its visible masthead gear too.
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
  });

  final String id;
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// Zero hides the badge.
  final int badge;
}

class _NavigationDock extends StatelessWidget {
  const _NavigationDock({
    required this.destinations,
    required this.currentIndex,
    required this.onSelected,
    this.onLongPress,
  });

  final List<_Destination> destinations;
  final int currentIndex;
  final ValueChanged<int> onSelected;
  final ValueChanged<int>? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // A solid dock instead of a full-width BackdropFilter: blurring a moving
    // page under the bar cost GPU every frame, and the dock already reads as
    // a raised paper tab without it.
    final dock = DecoratedBox(
      decoration: BoxDecoration(
        color: isDark
            ? theme.colorScheme.surfaceContainerLowest
            : BestColors.paperRaised,
        border: Border(
          top: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : theme.colorScheme.outlineVariant,
            width: 0.8,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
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
    );
    return ClipRect(child: dock);
  }
}

/// One dock destination: an icon on a pill that grows when selected, and a
/// label that always stays visible so English and Arabic both fit.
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
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    final duration = BestMotionPolicy.of(context, BestMotion.normal);
    final badge = destination.badge;

    return Semantics(
      button: true,
      selected: selected,
      label: badge > 0 ? '${destination.label}, $badge' : destination.label,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(BestRadius.lg),
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedContainer(
                  duration: duration,
                  curve: BestMotion.curve,
                  width: selected ? 46 : 36,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: selected
                        ? LinearGradient(
                            colors: <Color>[
                              scheme.primary.withValues(alpha: 0.24),
                              scheme.secondary.withValues(alpha: 0.16),
                            ],
                          )
                        : null,
                    border: selected
                        ? Border.all(
                            color: scheme.primary.withValues(alpha: 0.35),
                            width: 0.8,
                          )
                        : null,
                    borderRadius: BorderRadius.circular(BestRadius.pill),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      Icon(
                        selected ? destination.selectedIcon : destination.icon,
                        size: 21.5,
                        color: color,
                      ),
                      if (badge > 0)
                        PositionedDirectional(
                          top: -5,
                          end: -7,
                          child: _NavBadge(
                            id: destination.id,
                            count: badge,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                // Labels wrap to a second line instead of shrinking inside a
                // FittedBox: at large text sizes the tab stays readable, and
                // the dock grows by the line it needs.
                Text(
                  destination.label,
                  maxLines: 2,
                  softWrap: true,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    height: 1.1,
                    letterSpacing: 0,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                    color: color,
                  ),
                ),
                // A hair of vermilion under the active label: the seal again,
                // at the smallest scale the dock can carry.
                AnimatedContainer(
                  duration: duration,
                  margin: const EdgeInsets.only(top: 2),
                  width: selected ? 12 : 0,
                  height: 2,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ],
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
