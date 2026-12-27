import 'dart:async';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../actions.dart';
import '../l10n/generated/app_localizations.dart';
import '../navigation.dart';
import '../providers.dart';

enum AppNotificationKind {
  update,
  downloadDone,
  downloadActive,
  downloadFailed,
  sourceFailed,
  sourceSlow,
}

class AppNotificationItem {
  const AppNotificationItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.sortKey,
    this.media,
  });

  final String id;
  final AppNotificationKind kind;
  final String title;
  final String subtitle;
  final int sortKey;

  /// Present for library updates so tapping opens the work.
  final Media? media;
}

/// Builds the unified in-app feed from read-only providers: new shelf
/// chapters, download activity and source health. Nothing is fetched here.
List<AppNotificationItem> buildAppNotifications({
  required AppLocalizations l10n,
  required List<LibraryUpdate> updates,
  required List<DownloadTask> downloads,
  required Map<String, SourceHealth> health,
  required SourceRegistry registry,
}) {
  final items = <AppNotificationItem>[];

  for (final update in updates) {
    items.add(
      AppNotificationItem(
        id: 'update:${update.unit.id}',
        kind: AppNotificationKind.update,
        title: update.media.displayTitle,
        subtitle: '${update.unit.displayTitle} · ${l10n.notificationsUpdate}',
        sortKey: update.firstSeenAt,
        media: update.media,
      ),
    );
  }

  for (final task in downloads) {
    if (task.isFinished) {
      items.add(
        AppNotificationItem(
          id: 'download-done:${task.unitId}:${task.updatedAt}',
          kind: AppNotificationKind.downloadDone,
          title: task.mediaTitle,
          subtitle: '${task.unitTitle} · ${l10n.feedbackDownloadComplete}',
          sortKey: task.updatedAt,
        ),
      );
    } else if (task.isFailed) {
      items.add(
        AppNotificationItem(
          id: 'download-failed:${task.unitId}:${task.updatedAt}',
          kind: AppNotificationKind.downloadFailed,
          title: task.mediaTitle,
          subtitle: '${task.unitTitle} · ${l10n.downloadFailed}',
          sortKey: task.updatedAt,
        ),
      );
    } else {
      items.add(
        AppNotificationItem(
          id: 'download-active:${task.unitId}:${task.status.name}',
          kind: AppNotificationKind.downloadActive,
          title: task.mediaTitle,
          subtitle:
              '${task.unitTitle} · ${task.isPaused ? l10n.downloadPaused : l10n.downloadsInProgress}',
          sortKey: task.updatedAt,
        ),
      );
    }
  }

  for (final entry in health.entries) {
    final state = entry.value;
    if (!state.tested) continue;
    final name = registry.byId(entry.key)?.name ?? entry.key;
    if (state.failed) {
      final firstLine = state.lastError?.split('\n').first.trim() ?? '';
      final detail = firstLine.length > 120
          ? '${firstLine.substring(0, 117)}…'
          : firstLine;
      items.add(
        AppNotificationItem(
          id: 'source-failed:${entry.key}:${state.lastFailureAt}',
          kind: AppNotificationKind.sourceFailed,
          title: name,
          subtitle: detail.isEmpty
              ? l10n.notificationsSourceFailed
              : '${l10n.notificationsSourceFailed} · $detail',
          sortKey: state.lastFailureAt,
        ),
      );
    } else if (state.slow) {
      items.add(
        AppNotificationItem(
          id: 'source-slow:${entry.key}:${state.lastSuccessAt}',
          kind: AppNotificationKind.sourceSlow,
          title: name,
          subtitle:
              '${l10n.notificationsSourceSlow} · ${state.lastLatencyMs} ms',
          sortKey: state.lastSuccessAt,
        ),
      );
    }
  }

  items.sort((a, b) => b.sortKey.compareTo(a.sortKey));
  if (items.length > 40) return items.sublist(0, 40);
  return items;
}

class NotificationSeenController extends Notifier<Set<String>> {
  static const String _key = 'notifications_seen_v1';

  @override
  Set<String> build() {
    final prefs = ref.watch(preferencesProvider);
    return Set<String>.unmodifiable(
      prefs?.getStringList(_key) ?? const <String>[],
    );
  }

  void markSeen(Iterable<String> ids) {
    final fresh = <String>[];
    for (final id in ids) {
      if (id.isEmpty || state.contains(id) || fresh.contains(id)) continue;
      fresh.add(id);
    }
    if (fresh.isEmpty) return;
    final list = <String>[...state, ...fresh];
    final trimmed = list.length > 250 ? list.sublist(list.length - 250) : list;
    state = Set<String>.unmodifiable(trimmed);
    unawaited(ref.read(preferencesProvider)?.setStringList(_key, trimmed));
  }
}

final NotifierProvider<NotificationSeenController, Set<String>>
notificationSeenProvider =
    NotifierProvider<NotificationSeenController, Set<String>>(
      NotificationSeenController.new,
    );

List<AppNotificationItem> _readNotifications(
  WidgetRef ref,
  AppLocalizations l10n,
) {
  return buildAppNotifications(
    l10n: l10n,
    updates: ref.read(libraryUpdatesProvider).value ?? const <LibraryUpdate>[],
    downloads: ref.read(downloadsProvider).value ?? const <DownloadTask>[],
    health: ref.read(sourceHealthProvider),
    registry: ref.read(sourceRegistryProvider),
  );
}

/// Opens the notification center and marks the visible items seen. The unread
/// set captured before marking is shown as "new" dots for this visit only.
Future<void> showNotificationCenter(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context);
  final items = _readNotifications(ref, l10n);
  final seen = ref.read(notificationSeenProvider);
  final unread = <String>{
    for (final item in items)
      if (!seen.contains(item.id)) item.id,
  };
  if (unread.isNotEmpty) {
    ref.read(notificationSeenProvider.notifier).markSeen(unread);
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => _NotificationSheet(
      parentContext: context,
      parentRef: ref,
      unreadAtOpen: unread,
    ),
  );
}

class _NotificationSheet extends ConsumerWidget {
  const _NotificationSheet({
    required this.parentContext,
    required this.parentRef,
    required this.unreadAtOpen,
  });

  final BuildContext parentContext;
  final WidgetRef parentRef;
  final Set<String> unreadAtOpen;

  IconData _iconFor(AppNotificationKind kind) {
    return switch (kind) {
      AppNotificationKind.update => Icons.new_releases_rounded,
      AppNotificationKind.downloadDone => Icons.download_done_rounded,
      AppNotificationKind.downloadActive => Icons.downloading_rounded,
      AppNotificationKind.downloadFailed => Icons.error_outline_rounded,
      AppNotificationKind.sourceFailed => Icons.cloud_off_rounded,
      AppNotificationKind.sourceSlow => Icons.speed_rounded,
    };
  }

  Color _colorFor(BuildContext context, AppNotificationKind kind) {
    final scheme = Theme.of(context).colorScheme;
    return switch (kind) {
      AppNotificationKind.update ||
      AppNotificationKind.downloadActive => scheme.primary,
      AppNotificationKind.downloadDone => BestTone.positive.content(context),
      AppNotificationKind.downloadFailed ||
      AppNotificationKind.sourceFailed => scheme.error,
      AppNotificationKind.sourceSlow => BestTone.caution.content(context),
    };
  }

  void _open(BuildContext sheetContext, AppNotificationItem item) {
    Navigator.of(sheetContext).pop();
    final parent = parentContext;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!parent.mounted) return;
      switch (item.kind) {
        case AppNotificationKind.update:
          final media = item.media;
          if (media != null) {
            unawaited(openSeries(parent, parentRef, media));
          } else {
            parent.go(Routes.updates);
          }
          break;
        case AppNotificationKind.downloadDone:
        case AppNotificationKind.downloadActive:
        case AppNotificationKind.downloadFailed:
          parent.go(Routes.downloads);
          break;
        case AppNotificationKind.sourceFailed:
        case AppNotificationKind.sourceSlow:
          parent.push(Routes.manageSources);
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final items = buildAppNotifications(
      l10n: l10n,
      updates:
          ref.watch(libraryUpdatesProvider).value ?? const <LibraryUpdate>[],
      downloads:
          ref.watch(downloadsProvider).value ?? const <DownloadTask>[],
      health: ref.watch(sourceHealthProvider),
      registry: ref.watch(sourceRegistryProvider),
    );

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Material(
          key: const ValueKey('notification-center'),
          color: scheme.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(BestRadius.sheet),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: BestSpace.sm),
                child: Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant,
                    borderRadius: BorderRadius.circular(BestRadius.pill),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 8, 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.notifications_rounded,
                      size: 21,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          l10n.notificationsTitle,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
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
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.notifications_none_rounded,
                        size: 36,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        l10n.notificationsEmptyTitle,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.notificationsEmptyBody,
                        textAlign: TextAlign.center,
                        style: BestType.body(context),
                      ),
                    ],
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    key: const ValueKey('notification-list'),
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: items.length,
                    separatorBuilder: (context, index) => Divider(
                      height: 1,
                      indent: 64,
                      color: scheme.outlineVariant.withValues(alpha: 0.6),
                    ),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final unread = unreadAtOpen.contains(item.id);
                      return ListTile(
                        key: ValueKey('notification-${item.id}'),
                        minTileHeight: BestLayout.minTouch,
                        leading: Icon(
                          _iconFor(item.kind),
                          size: 22,
                          color: _colorFor(context, item.kind),
                        ),
                        title: Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          item.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: BestType.meta(context),
                        ),
                        trailing: unread
                            ? Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  shape: BoxShape.circle,
                                ),
                              )
                            : null,
                        onTap: () => _open(context, item),
                      );
                    },
                  ),
                ),
              const SizedBox(height: BestSpace.sm),
            ],
          ),
        ),
      ),
    );
  }
}
