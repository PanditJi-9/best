import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../actions.dart';
import '../l10n/generated/app_localizations.dart';
import 'stats_analytics.dart';

/// M98: works that ask for a decision — new unread chapters first, then works
/// that have sat idle with unread units. Read-only until the reader opens one.
class StatsAttentionCard extends ConsumerWidget {
  const StatsAttentionCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final itemsAsync = ref.watch(statsAttentionProvider);

    return Container(
      key: const ValueKey('stats-attention-card'),
      padding: const EdgeInsets.all(BestSpace.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.notification_important_outlined,
                size: 20,
                color: BestColors.brass,
              ),
              const SizedBox(width: BestSpace.sm),
              Expanded(
                child: Text(
                  l10n.statsAttentionTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: BestSpace.sm),
          itemsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (error, _) => Text(
              '$error',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            data: (items) {
              if (items.isEmpty) {
                return Text(
                  l10n.statsAttentionEmpty,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.45,
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in items)
                    _AttentionRow(
                      key: ValueKey('stats-attention-${item.media.id}'),
                      item: item,
                      onOpen: () => openSeries(context, ref, item.media),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _AttentionRow extends StatelessWidget {
  const _AttentionRow({
    super.key,
    required this.item,
    required this.onOpen,
  });

  final AttentionItem item;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final fresh = item.kind == AttentionKind.newChapters;
    final detail = fresh
        ? '${item.newChapters} ${l10n.statsAttentionNewChapters} · '
              '${item.unread} ${l10n.statsAttentionUnread}'
        : '${item.daysIdle} ${l10n.statsAttentionDays} · '
              '${item.unread} ${l10n.statsAttentionUnread}';
    return Padding(
      padding: const EdgeInsets.only(bottom: BestSpace.sm),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: (fresh ? BestColors.jade : BestColors.brass)
                  .withValues(alpha: 0.14),
            ),
            child: Icon(
              fresh ? Icons.auto_awesome_rounded : Icons.hourglass_bottom_rounded,
              size: 16,
              color: fresh ? BestColors.jade : BestColors.brass,
            ),
          ),
          const SizedBox(width: BestSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.media.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: BestSpace.xs),
          TextButton(
            onPressed: onOpen,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: BestSpace.sm),
            ),
            child: Text(l10n.open),
          ),
        ],
      ),
    );
  }
}
