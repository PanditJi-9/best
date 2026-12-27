import 'dart:async';

import 'package:best_data/best_data.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import 'sync_merge.dart';

/// Side-by-side conflict resolution: every differing work or reading position
/// shows the phone value and the server value, with a per-item choice.
class SyncMergeScreen extends ConsumerStatefulWidget {
  const SyncMergeScreen({
    super.key,
    required this.passphrase,
    required this.remote,
    this.remoteEtag,
  });

  final String passphrase;
  final BackupDocument remote;
  final String? remoteEtag;

  @override
  ConsumerState<SyncMergeScreen> createState() => _SyncMergeScreenState();
}

class _SyncMergeScreenState extends ConsumerState<SyncMergeScreen> {
  BackupDocument? _local;
  List<SyncMergeItem>? _items;
  bool _applying = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final exported = await ref.read(backupControllerProvider).export();
      final local = LibraryBackup.decodeDocument(exported.text);
      final items = diffBackupDocuments(local, widget.remote);
      if (!mounted) return;
      setState(() {
        _local = local;
        _items = items;
      });
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() => _error = l10n.syncMergeFailed);
    }
  }

  Future<void> _apply() async {
    if (_applying) return;
    final local = _local;
    final items = _items;
    if (local == null || items == null) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      final merged = applySyncMerge(local, widget.remote, items);
      await ref.read(syncControllerProvider).applyMergedDocument(
            merged,
            widget.passphrase,
            expectedEtag: widget.remoteEtag,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.syncMergeApplied)),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _error = l10n.syncMergeFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.syncMergeTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Text(
            l10n.syncMergeBody,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.syncMergeDefaultHint,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          if (items == null && _error == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Column(
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('…'),
                ],
              ),
            ),
          if (items != null && items.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(BestRadius.lg),
                color: theme.colorScheme.surfaceContainerLow,
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: Text(l10n.syncMergeNoDiff),
            ),
          if (items != null)
            for (var index = 0; index < items.length; index++) ...[
              _MergeCard(
                item: items[index],
                onLocal: () => setState(
                  () => items[index] = items[index]
                      .copyWith(choice: SyncMergeChoice.local),
                ),
                onRemote: () => setState(
                  () => items[index] = items[index]
                      .copyWith(choice: SyncMergeChoice.remote),
                ),
              ),
              const SizedBox(height: 10),
            ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(BestRadius.md),
                color: theme.colorScheme.errorContainer.withValues(alpha: 0.55),
              ),
              child: Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const ValueKey('sync-merge-apply'),
            onPressed:
                items == null || items.isEmpty || _applying ? null : _apply,
            icon: _applying
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.merge_rounded, size: 18),
            label: Text(l10n.syncMergeApply),
          ),
        ],
      ),
    );
  }
}

class _MergeCard extends StatelessWidget {
  const _MergeCard({
    required this.item,
    required this.onLocal,
    required this.onRemote,
  });

  final SyncMergeItem item;
  final VoidCallback onLocal;
  final VoidCallback onRemote;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isWork = item.kind == SyncMergeKind.work;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(BestRadius.lg),
        color: theme.colorScheme.surfaceContainerLow,
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isWork ? Icons.menu_book_outlined : Icons.bookmark_outline,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _SideCard(
                  key: ValueKey('merge-${item.id}-local'),
                  label: l10n.syncMergeLocal,
                  summary: item.hasLocal
                      ? item.localSummary
                      : l10n.syncMergeMissingLocal,
                  selected: item.choice == SyncMergeChoice.local,
                  missing: !item.hasLocal,
                  onTap: onLocal,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SideCard(
                  key: ValueKey('merge-${item.id}-remote'),
                  label: l10n.syncMergeRemote,
                  summary: item.hasRemote
                      ? item.remoteSummary
                      : l10n.syncMergeMissingRemote,
                  selected: item.choice == SyncMergeChoice.remote,
                  missing: !item.hasRemote,
                  onTap: onRemote,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SideCard extends StatelessWidget {
  const _SideCard({
    super.key,
    required this.label,
    required this.summary,
    required this.selected,
    required this.missing,
    required this.onTap,
  });

  final String label;
  final String summary;
  final bool selected;
  final bool missing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.13)
            : scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(BestRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(BestRadius.md),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: BestLayout.minTouch),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(BestRadius.md),
              border: Border.all(
                color: selected ? scheme.primary : scheme.outlineVariant,
                width: selected ? 1.4 : 0.9,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: selected
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (selected)
                      Icon(
                        Icons.check_circle_rounded,
                        size: 15,
                        color: scheme.primary,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  summary,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: missing
                        ? scheme.onSurfaceVariant
                        : scheme.onSurface,
                    fontStyle: missing ? FontStyle.italic : FontStyle.normal,
                    height: 1.35,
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
