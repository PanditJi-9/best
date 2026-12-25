import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/downloads/screens/unified_queue_screen.dart';
import '../../features/library/library_screen.dart';
import '../../features/settings/settings_hub_screen.dart';
import '../../features/sources/screens/browse_screen.dart';
import '../l10n/app_localizations.dart';

/// Responsive shell with 4 real, fully wired tabs:
/// Library • Browse (MangaDex / Suwayomi / SourcePack / CBZ) • Downloads • Settings.
/// Unwired prototype modules remain hidden from navigation.
class AdaptiveShell extends ConsumerStatefulWidget {
  const AdaptiveShell({super.key});

  @override
  ConsumerState<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends ConsumerState<AdaptiveShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double width = MediaQuery.sizeOf(context).width;
    final bool useRail = width >= 600;
    final bool extendedRail = width >= 840;
    final String browseLabel = l10n.isArabic ? 'تصفّح' : 'Browse';

    final Widget body = switch (_selectedIndex) {
      0 => const LibraryScreen(),
      1 => const BrowseScreen(),
      2 => const UnifiedQueueScreen(),
      _ => const SettingsHubScreen(),
    };

    if (useRail) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: <Widget>[
              NavigationRail(
                key: ValueKey<String>(
                  extendedRail ? 'rail_extended' : 'rail_compact',
                ),
                extended: extendedRail,
                selectedIndex: _selectedIndex,
                onDestinationSelected: (int index) =>
                    setState(() => _selectedIndex = index),
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    l10n.appTitle,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                destinations: <NavigationRailDestination>[
                  NavigationRailDestination(
                    icon: const Icon(Icons.collections_bookmark_outlined),
                    selectedIcon: const Icon(Icons.collections_bookmark),
                    label: Text(l10n.navLibrary),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.explore_outlined),
                    selectedIcon: const Icon(Icons.explore),
                    label: Text(browseLabel),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.downloading_outlined),
                    selectedIcon: const Icon(Icons.downloading),
                    label: Text(l10n.navQueue),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(Icons.settings_outlined),
                    selectedIcon: const Icon(Icons.settings),
                    label: Text(l10n.navSettings),
                  ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: body),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.appTitle)),
      body: SafeArea(child: body),
      bottomNavigationBar: NavigationBar(
        key: const ValueKey<String>('bottom_nav_bar'),
        selectedIndex: _selectedIndex,
        onDestinationSelected: (int index) =>
            setState(() => _selectedIndex = index),
        destinations: <NavigationDestination>[
          NavigationDestination(
            icon: const Icon(Icons.collections_bookmark_outlined),
            selectedIcon: const Icon(Icons.collections_bookmark),
            label: l10n.navLibrary,
          ),
          NavigationDestination(
            icon: const Icon(Icons.explore_outlined),
            selectedIcon: const Icon(Icons.explore),
            label: browseLabel,
          ),
          NavigationDestination(
            icon: const Icon(Icons.downloading_outlined),
            selectedIcon: const Icon(Icons.downloading),
            label: l10n.navQueue,
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: l10n.navSettings,
          ),
        ],
      ),
    );
  }
}
