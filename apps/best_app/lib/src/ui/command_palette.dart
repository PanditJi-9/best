import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/generated/app_localizations.dart';
import '../navigation.dart';
import '../providers.dart';
import '../actions.dart';
import '../labels.dart';
import 'feedback_sheet.dart';
import 'notifications.dart';
import 'shortcuts_help.dart';

/// Opens the global command palette over the current route.
///
/// The palette searches the six rooms, areas of the app, quick actions and the
/// works on the shelf. It is the keyboard-first counterpart to the home search
/// field, so the same query style works in either language.
Future<void> showCommandPalette(BuildContext context, WidgetRef ref) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (dialogContext) =>
        _CommandPalette(parentContext: context, parentRef: ref),
  );
}

enum _PaletteGroup { screens, actions, works }

class _PaletteAction {
  const _PaletteAction({
    required this.id,
    required this.title,
    required this.icon,
    required this.group,
    required this.run,
    this.subtitle,
    this.keywords = '',
  });

  final String id;
  final String title;
  final String? subtitle;
  final IconData icon;
  final _PaletteGroup group;
  final String keywords;
  final void Function(BuildContext context, WidgetRef ref) run;

  String get haystack =>
      '$title ${subtitle ?? ''} $keywords'.toLowerCase();
}

class _CommandPalette extends ConsumerStatefulWidget {
  const _CommandPalette({required this.parentContext, required this.parentRef});

  final BuildContext parentContext;
  final WidgetRef parentRef;

  @override
  ConsumerState<_CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends ConsumerState<_CommandPalette> {
  final TextEditingController _query = TextEditingController();
  final ScrollController _scroll = ScrollController();
  int _selected = 0;
  List<_PaletteAction> _visible = const [];

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<_PaletteAction> _actions(AppLocalizations l10n) {
    return [
      _PaletteAction(
        id: 'screen-home',
        title: l10n.navHome,
        icon: Icons.home_rounded,
        group: _PaletteGroup.screens,
        keywords: 'home start',
        run: (context, ref) => context.go(Routes.home),
      ),
      _PaletteAction(
        id: 'screen-library',
        title: l10n.navLibrary,
        icon: Icons.collections_bookmark_rounded,
        group: _PaletteGroup.screens,
        keywords: 'library shelf',
        run: (context, ref) => context.go(Routes.library),
      ),
      _PaletteAction(
        id: 'screen-updates',
        title: l10n.navUpdates,
        icon: Icons.new_releases_rounded,
        group: _PaletteGroup.screens,
        keywords: 'updates new chapters',
        run: (context, ref) => context.go(Routes.updates),
      ),
      _PaletteAction(
        id: 'screen-downloads',
        title: l10n.navDownloads,
        icon: Icons.download_for_offline_rounded,
        group: _PaletteGroup.screens,
        keywords: 'downloads offline',
        run: (context, ref) => context.go(Routes.downloads),
      ),
      _PaletteAction(
        id: 'screen-database',
        title: l10n.navDatabase,
        icon: Icons.explore_rounded,
        group: _PaletteGroup.screens,
        keywords: 'encyclopedia database',
        run: (context, ref) => context.go(Routes.database),
      ),
      _PaletteAction(
        id: 'screen-history',
        title: l10n.navHistory,
        icon: Icons.history_rounded,
        group: _PaletteGroup.screens,
        keywords: 'history recent',
        run: (context, ref) => context.go(Routes.history),
      ),
      _PaletteAction(
        id: 'screen-search',
        title: l10n.searchEverything,
        subtitle: l10n.searchEverythingBody,
        icon: Icons.search_rounded,
        group: _PaletteGroup.screens,
        keywords: 'search find',
        run: (context, ref) => context.push(Routes.metaSearch),
      ),
      _PaletteAction(
        id: 'screen-sources',
        title: l10n.sources,
        icon: Icons.extension_rounded,
        group: _PaletteGroup.screens,
        keywords: 'sources extensions add',
        run: (context, ref) => context.push(Routes.sources),
      ),
      _PaletteAction(
        id: 'screen-manage-sources',
        title: l10n.sourcesManage,
        icon: Icons.tune_rounded,
        group: _PaletteGroup.screens,
        keywords: 'manage sources visibility',
        run: (context, ref) => context.push(Routes.manageSources),
      ),
      _PaletteAction(
        id: 'screen-settings',
        title: l10n.settingsTitle,
        icon: Icons.settings_rounded,
        group: _PaletteGroup.screens,
        keywords: 'settings preferences options',
        run: (context, ref) => context.push(Routes.settings),
      ),
      _PaletteAction(
        id: 'action-shortcuts',
        title: l10n.appShortcutsTitle,
        icon: Icons.keyboard_rounded,
        group: _PaletteGroup.actions,
        keywords: 'keyboard shortcuts help',
        run: (context, ref) => showShortcutsHelp(context),
      ),
      _PaletteAction(
        id: 'action-feedback',
        title: l10n.feedbackTitle,
        subtitle: l10n.feedbackSubtitle,
        icon: Icons.vibration,
        group: _PaletteGroup.actions,
        keywords: 'sound haptics vibration feedback',
        run: (context, ref) => showFeedbackSettings(context),
      ),
      _PaletteAction(
        id: 'action-notifications',
        title: l10n.notificationsTitle,
        icon: Icons.notifications_rounded,
        group: _PaletteGroup.actions,
        keywords: 'notifications alerts inbox',
        run: (context, ref) => showNotificationCenter(context, ref),
      ),
      _PaletteAction(
        id: 'action-backup',
        title: l10n.backupTitle,
        subtitle: l10n.backupShort,
        icon: Icons.backup_rounded,
        group: _PaletteGroup.actions,
        keywords: 'export backup restore file',
        run: (context, ref) => context.push(Routes.backup),
      ),
      _PaletteAction(
        id: 'action-sync',
        title: l10n.syncTitle,
        subtitle: l10n.syncShort,
        icon: Icons.sync_rounded,
        group: _PaletteGroup.actions,
        keywords: 'sync webdav cloud devices',
        run: (context, ref) => context.push(Routes.sync),
      ),
      _PaletteAction(
        id: 'action-stats',
        title: l10n.statsTitle,
        subtitle: l10n.statsSubtitle,
        icon: Icons.insights_rounded,
        group: _PaletteGroup.actions,
        keywords: 'stats statistics reading activity',
        run: (context, ref) => context.push(Routes.stats),
      ),
      _PaletteAction(
        id: 'action-guide',
        title: l10n.openGuide,
        icon: Icons.auto_stories_rounded,
        group: _PaletteGroup.actions,
        keywords: 'guide demo sample',
        run: (context, ref) => openGuide(context, ref),
      ),
    ];
  }

  List<_PaletteAction> _build(
    AppLocalizations l10n,
    String query,
    List<LibraryEntry> works,
  ) {
    final base = _actions(l10n);
    final workEntries = <_PaletteAction>[
      for (final entry in works)
        _PaletteAction(
          id: 'work-${entry.media.id}',
          title: entry.media.displayTitle,
          subtitle:
              '${kindLabel(l10n, entry.media.kind)} · ${entry.media.ref.sourceId}',
          icon: entry.media.kind.isWatching
              ? Icons.play_circle_outline_rounded
              : Icons.menu_book_rounded,
          group: _PaletteGroup.works,
          keywords: '${entry.media.ref.url} ${entry.media.genres.join(' ')}',
          run: (context, ref) => openSeries(context, ref, entry.media),
        ),
    ];
    final all = [...base, ...workEntries];
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return all;
    return all.where((action) => action.haystack.contains(needle)).toList();
  }

  void _activate(_PaletteAction action) {
    Navigator.of(context).pop();
    final parent = widget.parentContext;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!parent.mounted) return;
      action.run(parent, widget.parentRef);
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      if (_visible.isEmpty) return KeyEventResult.handled;
      setState(() => _selected = (_selected + 1) % _visible.length);
      _ensureVisible();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (_visible.isEmpty) return KeyEventResult.handled;
      setState(
        () => _selected = (_selected - 1 + _visible.length) % _visible.length,
      );
      _ensureVisible();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _ensureVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients || _visible.isEmpty) return;
      final fraction = (_selected + 0.5) / _visible.length;
      final target = (fraction * _scroll.position.maxScrollExtent).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      _scroll.animateTo(
        target,
        duration: BestMotion.fast,
        curve: BestMotion.curve,
      );
    });
  }

  void _onQueryChanged(String value) {
    setState(() => _selected = 0);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final works = ref.watch(allLibraryProvider).value ?? const <LibraryEntry>[];
    final visible = _build(l10n, _query.text, works);
    _visible = visible;
    if (_selected >= visible.length) {
      _selected = visible.isEmpty ? 0 : visible.length - 1;
    }
    final selected = visible.isEmpty ? null : visible[_selected];

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: EdgeInsets.fromLTRB(
        16,
        48,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: (MediaQuery.sizeOf(context).height - 96).clamp(
            260.0,
            560.0,
          ),
        ),
        child: Focus(
          onKeyEvent: _onKey,
          child: Material(
          key: const ValueKey('command-palette'),
          color: scheme.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(BestRadius.xl),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 8, 10),
                child: Row(
                  children: [
                    Icon(
                      Icons.keyboard_rounded,
                      size: 20,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('command-palette-input'),
                        controller: _query,
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        onChanged: _onQueryChanged,
                        onSubmitted: (_) {
                          if (selected != null) _activate(selected);
                        },
                        decoration: InputDecoration(
                          hintText: l10n.commandPaletteHint,
                          filled: false,
                          isDense: true,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: scheme.outlineVariant),
              Flexible(
                child: visible.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 34,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              l10n.commandPaletteEmpty,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView(
                        controller: _scroll,
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
                        children: [
                          for (var index = 0; index < visible.length; index++)
                            _PaletteTile(
                              action: visible[index],
                              selected: index == _selected,
                              showGroupHeader:
                                  index == 0 ||
                                  visible[index - 1].group !=
                                      visible[index].group,
                              groupLabel: _groupLabel(
                                l10n,
                                visible[index].group,
                              ),
                              onTap: () => _activate(visible[index]),
                              onHover: () {
                                if (index == _selected) return;
                                setState(() => _selected = index);
                              },
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  String _groupLabel(AppLocalizations l10n, _PaletteGroup group) {
    return switch (group) {
      _PaletteGroup.screens => l10n.commandPaletteScreens,
      _PaletteGroup.actions => l10n.commandPaletteActions,
      _PaletteGroup.works => l10n.commandPaletteWorks,
    };
  }
}

class _PaletteTile extends StatelessWidget {
  const _PaletteTile({
    required this.action,
    required this.selected,
    required this.showGroupHeader,
    required this.groupLabel,
    required this.onTap,
    required this.onHover,
  });

  final _PaletteAction action;
  final bool selected;
  final bool showGroupHeader;
  final String groupLabel;
  final VoidCallback onTap;
  final VoidCallback onHover;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showGroupHeader)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 4),
            child: Text(
              BestType.eyebrowCase(context, groupLabel),
              style: BestType.eyebrow(context).copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Material(
            color: selected
                ? scheme.primary.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(BestRadius.md),
            child: InkWell(
              key: ValueKey('command-entry-${action.id}'),
              borderRadius: BorderRadius.circular(BestRadius.md),
              onTap: onTap,
              onHover: (hovering) {
                if (hovering) onHover();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: BestLayout.minTouch,
                ),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(12, 7, 10, 7),
                  child: Row(
                    children: [
                      Icon(
                        action.icon,
                        size: 20,
                        color: selected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              action.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (action.subtitle != null &&
                                action.subtitle!.trim().isNotEmpty)
                              Text(
                                action.subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: BestType.meta(context),
                              ),
                          ],
                        ),
                      ),
                      if (selected)
                        Icon(
                          Icons.keyboard_return_rounded,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
