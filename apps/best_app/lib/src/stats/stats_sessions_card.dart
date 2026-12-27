import 'dart:async';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import 'reading_sessions.dart';

/// M95: a manual session timer and log. Starting and ending a session stores
/// its real start, end and duration; the summary can be filtered by week and
/// by what the session was spent on.
class ReadingSessionsCard extends ConsumerStatefulWidget {
  const ReadingSessionsCard({super.key, required this.now});

  final DateTime Function() now;

  @override
  ConsumerState<ReadingSessionsCard> createState() =>
      _ReadingSessionsCardState();
}

class _ReadingSessionsCardState extends ConsumerState<ReadingSessionsCard> {
  Timer? _ticker;
  SessionKind _draftKind = SessionKind.reading;
  bool _weekOnly = true;
  SessionKind? _kindFilter;

  @override
  void initState() {
    super.initState();
    if (ref.read(readingSessionsProvider).active) _startTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  Future<void> _start() async {
    await ref
        .read(readingSessionsProvider.notifier)
        .start(_draftKind, widget.now());
    if (!mounted) return;
    _startTicker();
  }

  Future<void> _stop() async {
    await ref.read(readingSessionsProvider.notifier).stop(widget.now());
    _stopTicker();
    if (mounted) setState(() {});
  }

  Future<void> _cancel() async {
    await ref.read(readingSessionsProvider.notifier).cancel();
    _stopTicker();
    if (mounted) setState(() {});
  }

  String _kindLabel(AppLocalizations l10n, SessionKind kind) =>
      kind == SessionKind.reading
      ? l10n.statsSessionReading
      : l10n.statsSessionWatching;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final state = ref.watch(readingSessionsProvider);
    final active = state.active;
    if (active && _ticker == null) _startTicker();
    if (!active && _ticker != null) _stopTicker();

    var sessions = state.sessions.reversed.toList(growable: false);
    if (_weekOnly) {
      sessions = sessionsThisWeek(sessions, widget.now());
    }
    if (_kindFilter != null) {
      sessions = [
        for (final session in sessions)
          if (session.kind == _kindFilter) session,
      ];
    }
    final totalSeconds = totalSessionSeconds(sessions);

    return Container(
      key: const ValueKey('stats-sessions-card'),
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
                Icons.timer_outlined,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: BestSpace.sm),
              Expanded(
                child: Text(
                  l10n.statsSessionsTitle,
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
          if (!active) ...[
            Wrap(
              spacing: BestSpace.sm,
              runSpacing: BestSpace.xs,
              children: [
                for (final kind in SessionKind.values)
                  ChoiceChip(
                    key: ValueKey('stats-session-kind-${kind.name}'),
                    label: Text(_kindLabel(l10n, kind)),
                    selected: _draftKind == kind,
                    onSelected: (_) => setState(() => _draftKind = kind),
                  ),
              ],
            ),
            const SizedBox(height: BestSpace.sm),
            FilledButton.icon(
              key: const ValueKey('stats-session-start'),
              onPressed: _start,
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 48),
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: Text(l10n.statsSessionStart),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(BestSpace.md),
              decoration: BoxDecoration(
                color: BestColors.jade.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(BestRadius.md),
                border: Border.all(
                  color: BestColors.jade.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.fiber_manual_record_rounded,
                        size: 12,
                        color: BestColors.jade,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          l10n.statsSessionActive,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: BestColors.jade,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        _kindLabel(l10n, state.activeKind),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: BestSpace.sm),
                  Text(
                    formatSessionDuration(
                      widget.now()
                          .difference(
                            DateTime.fromMillisecondsSinceEpoch(
                              state.activeStartedAt ?? 0,
                            ),
                          )
                          .inSeconds,
                    ),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontFamily: BestFontFamily.mono,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: BestSpace.sm),
                  Wrap(
                    spacing: BestSpace.sm,
                    runSpacing: BestSpace.xs,
                    children: [
                      FilledButton.icon(
                        key: const ValueKey('stats-session-stop'),
                        onPressed: _stop,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        icon: const Icon(Icons.stop_rounded, size: 18),
                        label: Text(l10n.statsSessionStop),
                      ),
                      OutlinedButton(
                        onPressed: _cancel,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        child: Text(l10n.cancel),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: BestSpace.md),
          Wrap(
            spacing: BestSpace.sm,
            runSpacing: BestSpace.xs,
            children: [
              ChoiceChip(
                key: const ValueKey('stats-session-filter-week'),
                label: Text(l10n.statsSessionThisWeek),
                selected: _weekOnly,
                onSelected: (_) => setState(() => _weekOnly = true),
              ),
              ChoiceChip(
                key: const ValueKey('stats-session-filter-all'),
                label: Text(l10n.statsSessionAll),
                selected: !_weekOnly,
                onSelected: (_) => setState(() => _weekOnly = false),
              ),
              for (final kind in SessionKind.values)
                FilterChip(
                  key: ValueKey('stats-session-filter-${kind.name}'),
                  label: Text(_kindLabel(l10n, kind)),
                  selected: _kindFilter == kind,
                  onSelected: (selected) => setState(
                    () => _kindFilter = selected ? kind : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: BestSpace.sm),
          Row(
            children: [
              Expanded(
                child: _SessionMetric(
                  label: l10n.statsSessionCount,
                  value: '${sessions.length}',
                ),
              ),
              Expanded(
                child: _SessionMetric(
                  label: l10n.statsSessionTotal,
                  value: formatSessionDuration(totalSeconds),
                ),
              ),
            ],
          ),
          const SizedBox(height: BestSpace.sm),
          if (state.sessions.isEmpty)
            Text(
              l10n.statsSessionsEmpty,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            )
          else if (sessions.isEmpty)
            Text(
              l10n.statsSessionAutoNote,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            for (final session in sessions.take(30))
              _SessionRow(
                session: session,
                kindLabel: _kindLabel(l10n, session.kind),
                onRemove: () =>
                    ref.read(readingSessionsProvider.notifier).remove(session.id),
              ),
          const SizedBox(height: BestSpace.xs),
          Text(
            l10n.statsSessionAutoNote,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionMetric extends StatelessWidget {
  const _SessionMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontFamily: BestFontFamily.mono,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 10.5,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({
    required this.session,
    required this.kindLabel,
    required this.onRemove,
  });

  final ReadingSession session;
  final String kindLabel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final started = shortDateTime(session.startedAt);
    final ended = shortTime(session.endedAt);
    return Row(
      children: [
        Icon(
          session.kind == SessionKind.watching
              ? Icons.play_circle_outline_rounded
              : Icons.menu_book_outlined,
          size: 18,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: BestSpace.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$kindLabel · ${formatSessionDuration(session.duration.inSeconds)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '$started – $ended',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: 48,
          height: 48,
          child: IconButton(
            tooltip: l10n.statsSessionRemove,
            onPressed: onRemove,
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ),
      ],
    );
  }
}
