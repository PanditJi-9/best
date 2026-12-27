import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../actions.dart';
import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../providers.dart';

/// The chapters that appeared after a work was already on the shelf.
///
/// This is a reading feed, not an app-version banner: every row opens the
/// chapter, and a chapter disappears once it has been started. A work's first
/// chapter list never lands here, so adding a series does not flood the tab.
class LibraryUpdatesScreen extends ConsumerStatefulWidget {
  const LibraryUpdatesScreen({super.key, this.embedded = false});

  /// True when shown inside LibraryScreen's Updates subtab.
  final bool embedded;

  @override
  ConsumerState<LibraryUpdatesScreen> createState() =>
      _LibraryUpdatesScreenState();
}

enum _UpdatesKindFilter { all, manga, anime }

class _LibraryUpdatesScreenState extends ConsumerState<LibraryUpdatesScreen> {
  _UpdatesKindFilter _kind = _UpdatesKindFilter.all;

  Future<void> _refresh() =>
      ref.read(libraryAutoRefreshProvider.notifier).refreshNow();

  Future<void> _markRead(
    BuildContext context,
    List<LibraryUpdate> updates,
  ) async {
    if (updates.isEmpty) return;
    final repository = ref.read(repositoryProvider);
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final update in updates) {
      final total = update.unit.pageCount;
      await repository.saveProgress(
        UnitProgress(
          unitId: update.unit.id,
          position: total > 0 ? total - 1 : 0,
          total: total,
          completed: true,
          started: true,
          updatedAt: now,
        ),
      );
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).updatesMarkedRead)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final updates = ref.watch(libraryUpdatesProvider);
    final progress = ref.watch(libraryRefreshProvider);
    final lastRefresh = ref.watch(libraryAutoRefreshProvider);
    final allRows = updates.value ?? const <LibraryUpdate>[];

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            BestLayout.gutter,
            widget.embedded ? 8 : 18,
            8,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: widget.embedded
                    ? Text(
                        lastRefresh != null
                            ? l10n.updatesLastRefresh(
                                shortDateTime(
                                  lastRefresh.millisecondsSinceEpoch,
                                ),
                              )
                            : l10n.updatesSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.updatesTitle,
                            style: BestType.pageTitle(context),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            l10n.updatesSubtitle,
                            style: BestType.body(context),
                          ),
                        ],
                      ),
              ),
              IconButton(
                tooltip: l10n.updatesRefreshNow,
                onPressed: progress.running ? null : _refresh,
                icon: const Icon(Icons.refresh_rounded),
              ),
              IconButton(
                tooltip: l10n.updatesMarkAllRead,
                onPressed: allRows.isEmpty
                    ? null
                    : () => _markRead(context, allRows),
                icon: const Icon(Icons.done_all_rounded),
              ),
            ],
          ),
        ),
        if (!widget.embedded && lastRefresh != null)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              BestLayout.gutter,
              6,
              BestLayout.gutter,
              0,
            ),
            child: Text(
              l10n.updatesLastRefresh(
                shortDateTime(lastRefresh.millisecondsSinceEpoch),
              ),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (allRows.isNotEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              BestLayout.gutter,
              8,
              BestLayout.gutter,
              0,
            ),
            child: Wrap(
              spacing: 8,
              children: [
                for (final option in <(_UpdatesKindFilter, String)>[
                  (_UpdatesKindFilter.all, l10n.filterAll),
                  (_UpdatesKindFilter.manga, l10n.kindManga),
                  (_UpdatesKindFilter.anime, l10n.kindAnime),
                ])
                  ChoiceChip(
                    key: ValueKey('updates-filter-${option.$1.name}'),
                    label: Text(option.$2),
                    selected: _kind == option.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _kind = option.$1),
                  ),
              ],
            ),
          ),
        if (progress.running) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: progress.total == 0 ? null : progress.fraction,
            minHeight: 2,
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              BestLayout.gutter,
              6,
              BestLayout.gutter,
              0,
            ),
            child: Text(
              l10n.updatesRefreshProgress(progress.settled, progress.total),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: updates.when(
              loading: () => ListView(
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.all(BestLayout.gutter),
                children: const [RowListSkeleton(count: 5)],
              ),
              error: (error, _) => ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SizedBox(
                    height: 360,
                    child: EmptyState(
                      icon: Icons.cloud_off_rounded,
                      title: l10n.updatesEmptyTitle,
                      body: '$error',
                      action: FilledButton(
                        onPressed: _refresh,
                        child: Text(l10n.updatesRefresh),
                      ),
                    ),
                  ),
                ],
              ),
              data: (rows) {
                final filtered = switch (_kind) {
                  _UpdatesKindFilter.all => rows,
                  _UpdatesKindFilter.manga =>
                    rows
                        .where((u) => u.media.kind.isReading)
                        .toList(growable: false),
                  _UpdatesKindFilter.anime =>
                    rows
                        .where((u) => u.media.kind.isWatching)
                        .toList(growable: false),
                };
                if (filtered.isEmpty) {
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      SizedBox(
                        height: 380,
                        child: EmptyState(
                          icon: Icons.inbox_outlined,
                          title: l10n.updatesEmptyTitle,
                          body: l10n.updatesEmptyBody,
                          action: FilledButton.icon(
                            onPressed: progress.running ? null : _refresh,
                            icon: const Icon(Icons.refresh_rounded),
                            label: Text(l10n.updatesRefresh),
                          ),
                        ),
                      ),
                    ],
                  );
                }
                final groups = <String, List<LibraryUpdate>>{};
                for (final update in filtered) {
                  groups.putIfAbsent(update.media.id, () => []).add(update);
                }
                return ListView.builder(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    BestLayout.gutter,
                    4,
                    BestLayout.gutter,
                    28,
                  ),
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: groups.length,
                  itemBuilder: (context, index) {
                    final group = groups.values.elementAt(index);
                    return _UpdateGroup(
                      updates: group,
                      onOpenWork: () =>
                          openSeries(context, ref, group.first.media),
                      onOpenUnit: (update) =>
                          openUnit(context, ref, update.media, update.unit),
                      onMarkRead: (update) => _markRead(context, [update]),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );

    if (widget.embedded) return content;
    return SafeArea(bottom: false, child: content);
  }
}

class _UpdateGroup extends StatefulWidget {
  const _UpdateGroup({
    required this.updates,
    required this.onOpenWork,
    required this.onOpenUnit,
    required this.onMarkRead,
  });

  final List<LibraryUpdate> updates;
  final VoidCallback onOpenWork;
  final ValueChanged<LibraryUpdate> onOpenUnit;
  final ValueChanged<LibraryUpdate> onMarkRead;

  @override
  State<_UpdateGroup> createState() => _UpdateGroupState();
}

class _UpdateGroupState extends State<_UpdateGroup> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final updates = widget.updates;
    final media = updates.first.media;
    final hasExtra = updates.length > 1;
    final extraCount = updates.length - 1;
    final shown = _expanded || !hasExtra ? updates : updates.take(1).toList();
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final statusColor = switch (media.status) {
      MediaStatus.ongoing => BestColors.cobalt,
      MediaStatus.completed => BestColors.jade,
      MediaStatus.hiatus => BestColors.amber,
      _ => null,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(BestRadius.lg),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Column(
          children: [
            InkWell(
              onTap: widget.onOpenWork,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(BestRadius.lg),
              ),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 12, 8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(BestRadius.sm),
                      child: SizedBox(
                        width: 44,
                        height: 66,
                        child: BestCover(
                          title: media.displayTitle,
                          url: media.coverUrl,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (statusColor != null) ...[
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: statusColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                              Expanded(
                                child: Text(
                                  media.displayTitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textDirection: autoTextDirection(
                                    media.displayTitle,
                                    Directionality.of(context),
                                  ),
                                  style: BestType.cardTitle(context),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            l10n.updatesChapterCount(updates.length),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w700,
                              fontFeatures: BestType.tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: BestMotionPolicy.of(context, BestMotion.normal),
              curve: BestMotion.springCurve,
              alignment: Alignment.topCenter,
              child: Column(
                children: [
                  for (final update in shown)
                    InkWell(
                      onTap: () => widget.onOpenUnit(update),
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          68,
                          6,
                          4,
                          6,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    update.unit.displayTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textDirection: autoTextDirection(
                                      update.unit.displayTitle,
                                      Directionality.of(context),
                                    ),
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (update.firstSeenAt > 0)
                                    Text(
                                      shortDate(update.firstSeenAt),
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                            fontFeatures:
                                                BestType.tabularFigures,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: l10n.updatesMarkAllRead,
                              onPressed: () => widget.onMarkRead(update),
                              icon: const Icon(Icons.check_rounded, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (hasExtra)
                    InkWell(
                      key: ValueKey('updates-expand-${media.id}'),
                      onTap: () {
                        BestHaptics.action();
                        setState(() => _expanded = !_expanded);
                      },
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(BestRadius.lg),
                      ),
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          68,
                          4,
                          12,
                          10,
                        ),
                        child: Row(
                          children: [
                            Text(
                              _expanded
                                  ? (isRtl ? 'عرض أقل' : 'Show less')
                                  : (isRtl
                                        ? '+$extraCount فصول أخرى'
                                        : '+$extraCount more'),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w700,
                                fontFeatures: BestType.tabularFigures,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              _expanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                          ],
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
