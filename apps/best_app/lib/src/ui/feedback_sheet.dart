import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import 'event_feedback.dart';

/// A sheet with per-event sound switches and haptic levels.
///
/// It lives beside the home and palette menus because the Settings screen is
/// owned by another surface; the choices persist in the same preference store.
Future<void> showFeedbackSettings(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => const _FeedbackSheet(),
  );
}

class _FeedbackSheet extends ConsumerWidget {
  const _FeedbackSheet();

  String _eventLabel(AppLocalizations l10n, FeedbackEvent event) {
    return switch (event) {
      FeedbackEvent.pageTurn => l10n.feedbackPageTurn,
      FeedbackEvent.save => l10n.feedbackSave,
      FeedbackEvent.downloadComplete => l10n.feedbackDownloadComplete,
    };
  }

  IconData _eventIcon(FeedbackEvent event) {
    return switch (event) {
      FeedbackEvent.pageTurn => Icons.auto_stories_rounded,
      FeedbackEvent.save => Icons.bookmark_added_rounded,
      FeedbackEvent.downloadComplete => Icons.download_done_rounded,
    };
  }

  String _levelLabel(AppLocalizations l10n, FeedbackLevel level) {
    return switch (level) {
      FeedbackLevel.off => l10n.feedbackOff,
      FeedbackLevel.subtle => l10n.feedbackSubtle,
      FeedbackLevel.strong => l10n.feedbackStrong,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = ref.watch(eventFeedbackProvider);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.feedbackTitle,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l10n.feedbackSubtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 20),
                itemCount: FeedbackEvent.values.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final event = FeedbackEvent.values[index];
                  final prefs = settings.forEvent(event);
                  return Material(
                    color: theme.colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(BestRadius.lg),
                      side: BorderSide(
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                    child: Column(
                      children: [
                        SwitchListTile(
                          key: ValueKey('feedback-sound-${event.name}'),
                          value: prefs.sound,
                          onChanged: (value) => ref
                              .read(eventFeedbackProvider.notifier)
                              .setSound(event, value),
                          secondary: Icon(_eventIcon(event)),
                          title: Text(
                            _eventLabel(l10n, event),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(l10n.feedbackSound),
                        ),
                        Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            16,
                            0,
                            12,
                            10,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  l10n.feedbackHaptics,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              Flexible(
                                child: DropdownButtonHideUnderline(
                                  child: DropdownButton<FeedbackLevel>(
                                    key: ValueKey(
                                      'feedback-haptics-${event.name}',
                                    ),
                                    value: prefs.haptics,
                                    borderRadius: BorderRadius.circular(
                                      BestRadius.md,
                                    ),
                                    items: [
                                      for (final level
                                          in FeedbackLevel.values)
                                        DropdownMenuItem<FeedbackLevel>(
                                          value: level,
                                          child: Text(
                                            _levelLabel(l10n, level),
                                          ),
                                        ),
                                    ],
                                    onChanged: (value) {
                                      if (value == null) return;
                                      ref
                                          .read(
                                            eventFeedbackProvider.notifier,
                                          )
                                          .setHaptics(event, value);
                                    },
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              TextButton(
                                key: ValueKey('feedback-test-${event.name}'),
                                onPressed: () =>
                                    EventFeedback.emit(ref, event),
                                child: Text(l10n.feedbackTest),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
