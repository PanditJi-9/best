import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';

/// Version whose highlights are bundled with this build. Kept beside the
/// localized bullets instead of fetching release notes, so the screen works
/// offline and never shows a blank page after an update.
const String whatsNewVersion = '1.6.0';

class WhatsNewScreen extends StatelessWidget {
  const WhatsNewScreen({
    super.key,
    this.version = whatsNewVersion,
    this.onDismiss,
  });

  final String version;

  /// Used when the screen is shown by the app shell without a Navigator route
  /// (for example the post-update summary).
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final items = <(IconData, String, String)>[
      (
        Icons.people_alt_outlined,
        l10n.whatsNewFeatureProfilesTitle,
        l10n.whatsNewFeatureProfilesBody,
      ),
      (
        Icons.lock_clock_outlined,
        l10n.whatsNewFeatureLockTitle,
        l10n.whatsNewFeatureLockBody,
      ),
      (
        Icons.enhanced_encryption_outlined,
        l10n.whatsNewFeatureBackupTitle,
        l10n.whatsNewFeatureBackupBody,
      ),
      (
        Icons.sync_problem_rounded,
        l10n.whatsNewFeatureMergeTitle,
        l10n.whatsNewFeatureMergeBody,
      ),
      (
        Icons.accessibility_new_rounded,
        l10n.whatsNewFeatureAccessTitle,
        l10n.whatsNewFeatureAccessBody,
      ),
      (
        Icons.tune_rounded,
        l10n.whatsNewFeatureToolsTitle,
        l10n.whatsNewFeatureToolsBody,
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l10n.whatsNewTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(BestRadius.lg),
              border: Border.all(color: theme.colorScheme.outlineVariant),
              color: theme.colorScheme.surfaceContainerLow,
            ),
            child: Row(
              children: [
                const BestMark(size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.whatsNewSubtitle,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${l10n.versionLabel} $version',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (final (icon, title, body) in items) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(BestRadius.lg),
                color: theme.colorScheme.surfaceContainerLow,
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          body,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          FilledButton(
            key: const ValueKey('whats-new-close'),
            onPressed: () {
              final dismiss = onDismiss;
              if (dismiss != null) {
                dismiss();
              } else {
                Navigator.of(context).maybePop();
              }
            },
            child: Text(l10n.whatsNewDismiss),
          ),
        ],
      ),
    );
  }
}

Future<void> openWhatsNew(BuildContext context, {String? version}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => WhatsNewScreen(version: version ?? whatsNewVersion),
    ),
  );
}
