import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bridge/contracts.dart';
import '../../core/bridge/rust_bridge.dart';
import '../../core/manifests/manifest_loader.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_themes.dart';
import '../../features/downloads/screens/unified_queue_screen.dart';
import '../../features/reader/widgets/reader_viewport.dart';

/// Responsive shell adapting cleanly at 600 dp and 840 dp breakpoints.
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

    final Widget body = switch (_selectedIndex) {
      0 => _LibraryPlaceholderPane(l10n: l10n),
      1 => const UnifiedQueueScreen(),
      _ => _SettingsFoundationPane(l10n: l10n),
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
                onDestinationSelected: (int index) {
                  setState(() => _selectedIndex = index);
                },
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
                    icon: const Icon(Icons.queue_outlined),
                    selectedIcon: const Icon(Icons.queue),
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
        onDestinationSelected: (int index) {
          setState(() => _selectedIndex = index);
        },
        destinations: <NavigationDestination>[
          NavigationDestination(
            icon: const Icon(Icons.collections_bookmark_outlined),
            selectedIcon: const Icon(Icons.collections_bookmark),
            label: l10n.navLibrary,
          ),
          NavigationDestination(
            icon: const Icon(Icons.queue_outlined),
            selectedIcon: const Icon(Icons.queue),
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

class _LibraryPlaceholderPane extends StatelessWidget {
  const _LibraryPlaceholderPane({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.auto_stories_outlined, size: 56),
            const SizedBox(height: 16),
            Text(
              l10n.libraryEmptyTitle,
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              l10n.libraryEmptyBody,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: <Widget>[
                _PrivacyScopeBadge(
                  kind: PrivacyScopeKind.onDeviceOnly,
                  l10n: l10n,
                ),
                _PrivacyScopeBadge(
                  kind: PrivacyScopeKind.textOnlyCloud,
                  l10n: l10n,
                ),
                _PrivacyScopeBadge(
                  kind: PrivacyScopeKind.cropImageCloud,
                  l10n: l10n,
                ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (BuildContext context) => const ReaderScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.menu_book_outlined),
              label: Text(l10n.isArabic ? 'فتح القارئ' : 'Open Reader'),
            ),
          ],
        ),
      ),
    );
  }
}

class _QueuePlaceholderPane extends StatelessWidget {
  const _QueuePlaceholderPane({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.downloading_outlined, size: 52),
            const SizedBox(height: 16),
            Text(
              l10n.queueEmptyTitle,
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              l10n.queueEmptyBody,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsFoundationPane extends ConsumerWidget {
  const _SettingsFoundationPane({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BestThemePreset preset = ref.watch(themePresetProvider);
    final Locale locale = ref.watch(localeProvider);
    final AsyncValue<HealthSnapshot> health = ref.watch(runtimeHealthProvider);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Text(
          l10n.sectionAppearance,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    ChoiceChip(
                      label: Text(l10n.themeObsidian),
                      selected: preset == BestThemePreset.obsidian,
                      onSelected: (bool _) =>
                          ref.read(themePresetProvider.notifier).state =
                              BestThemePreset.obsidian,
                    ),
                    ChoiceChip(
                      label: Text(l10n.themePaperInk),
                      selected: preset == BestThemePreset.paperInk,
                      onSelected: (bool _) =>
                          ref.read(themePresetProvider.notifier).state =
                              BestThemePreset.paperInk,
                    ),
                    ChoiceChip(
                      label: Text(l10n.themeSoftMist),
                      selected: preset == BestThemePreset.softMist,
                      onSelected: (bool _) =>
                          ref.read(themePresetProvider.notifier).state =
                              BestThemePreset.softMist,
                    ),
                    ChoiceChip(
                      label: Text(l10n.themeAdaptiveCover),
                      selected: preset == BestThemePreset.adaptiveCover,
                      onSelected: (bool _) =>
                          ref.read(themePresetProvider.notifier).state =
                              BestThemePreset.adaptiveCover,
                    ),
                  ],
                ),
                const Divider(height: 24),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    ChoiceChip(
                      label: const Text('العربية'),
                      selected: locale.languageCode == 'ar',
                      onSelected: (bool _) =>
                          ref.read(localeProvider.notifier).state =
                              const Locale('ar'),
                    ),
                    ChoiceChip(
                      label: const Text('English'),
                      selected: locale.languageCode == 'en',
                      onSelected: (bool _) =>
                          ref.read(localeProvider.notifier).state =
                              const Locale('en'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          l10n.sectionPrivacy,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                _PrivacyScopeBadge(
                  kind: PrivacyScopeKind.onDeviceOnly,
                  l10n: l10n,
                ),
                _PrivacyScopeBadge(
                  kind: PrivacyScopeKind.textOnlyCloud,
                  l10n: l10n,
                ),
                _PrivacyScopeBadge(
                  kind: PrivacyScopeKind.cropImageCloud,
                  l10n: l10n,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          l10n.sectionRuntime,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: health.when(
              data: (HealthSnapshot snap) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Runtime: ${snap.runtimeVersion}'),
                  Text(
                    'SQLite Schema: v${snap.schemaMajor}.${snap.schemaMinor} '
                    '(${snap.walEnabled ? 'WAL' : 'memory'}, ${snap.tableCount} tables)',
                  ),
                ],
              ),
              loading: () => const LinearProgressIndicator(),
              error: (Object err, StackTrace _) => Text('$err'),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          l10n.sectionLicenses,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Card(
          child: FutureBuilder<GeneratedNoticesBundle>(
            future: GeneratedNoticesBundle.loadFromAssets(),
            builder:
                (
                  BuildContext context,
                  AsyncSnapshot<GeneratedNoticesBundle> snapshot,
                ) {
                  if (!snapshot.hasData) {
                    return const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('SAFE_COMMERCIAL manifests loaded offline.'),
                    );
                  }
                  final GeneratedNoticesBundle bundle = snapshot.data!;
                  return Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '${bundle.safeModels.length} SAFE_COMMERCIAL models • '
                          '${bundle.fontFamilies.length} SIL OFL font families • '
                          '${bundle.optInItems.length} gated opt-in items',
                        ),
                      ],
                    ),
                  );
                },
          ),
        ),
      ],
    );
  }
}

class _PrivacyScopeBadge extends StatelessWidget {
  const _PrivacyScopeBadge({required this.kind, required this.l10n});

  final PrivacyScopeKind kind;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final BestTokens? tokens = Theme.of(context).extension<BestTokens>();
    final Color color = switch (kind) {
      PrivacyScopeKind.onDeviceOnly =>
        tokens?.privacyLocal ?? const Color(0xFF34D399),
      PrivacyScopeKind.textOnlyCloud =>
        tokens?.privacyTextCloud ?? const Color(0xFF60A5FA),
      PrivacyScopeKind.cropImageCloud =>
        tokens?.privacyImageCloud ?? const Color(0xFFFBBF24),
    };
    final IconData icon = switch (kind) {
      PrivacyScopeKind.onDeviceOnly => Icons.shield_outlined,
      PrivacyScopeKind.textOnlyCloud => Icons.cloud_outlined,
      PrivacyScopeKind.cropImageCloud => Icons.crop_original_outlined,
    };

    return Chip(
      avatar: Icon(icon, size: 16, color: color),
      label: Text(l10n.privacyBadgeLabel(kind)),
      side: BorderSide(color: color.withValues(alpha: 0.45)),
    );
  }
}
