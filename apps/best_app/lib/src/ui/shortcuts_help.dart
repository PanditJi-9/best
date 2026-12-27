import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import 'shortcuts.dart';

/// The global shortcut map, with the two customisation switches the app keeps
/// in preferences. Also the single place every surface opens it from.
Future<void> showShortcutsHelp(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => const _ShortcutsDialog(),
  );
}

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({
    required this.icon,
    required this.label,
    required this.keys,
  });

  final IconData icon;
  final String label;
  final List<String> keys;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 2),
            child: Icon(icon, size: 20, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final key in keys)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(BestRadius.xs),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Text(
                            key,
                            textDirection: TextDirection.ltr,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontFamily: BestFontFamily.mono,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ShortcutsDialog extends ConsumerWidget {
  const _ShortcutsDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = ref.watch(appShortcutSettingsProvider);
    final controller = ref.read(appShortcutSettingsProvider.notifier);

    return Dialog(
      key: const ValueKey('shortcuts-help-dialog'),
      backgroundColor: theme.colorScheme.surfaceContainerLow,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BestRadius.xl),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.sizeOf(context).height * 0.84,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        l10n.appShortcutsTitle,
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
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            Flexible(
              child: SingleChildScrollView(
                key: const ValueKey('shortcuts-help-scroll'),
                padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ShortcutRow(
                      icon: Icons.keyboard_rounded,
                      label: l10n.shortcutCommandPalette,
                      keys: const ['Ctrl / Cmd', 'K'],
                    ),
                    _ShortcutRow(
                      icon: Icons.help_outline_rounded,
                      label: l10n.shortcutShortcutsHelp,
                      keys: const ['?'],
                    ),
                    _ShortcutRow(
                      icon: Icons.dialpad_rounded,
                      label: l10n.shortcutTabs,
                      keys: const ['1-6', 'Alt', '1-6'],
                    ),
                    _ShortcutRow(
                      icon: Icons.search_rounded,
                      label: l10n.shortcutSearch,
                      keys: const ['/'],
                    ),
                    _ShortcutRow(
                      icon: Icons.swap_horiz_rounded,
                      label: l10n.shortcutNavigate,
                      keys: const ['Up', 'Down', 'Left', 'Right'],
                    ),
                    _ShortcutRow(
                      icon: Icons.keyboard_return_rounded,
                      label: l10n.shortcutActivate,
                      keys: const ['Enter', 'Space'],
                    ),
                    _ShortcutRow(
                      icon: Icons.arrow_back_rounded,
                      label: l10n.shortcutBack,
                      keys: const ['Alt', 'Left'],
                    ),
                    const SizedBox(height: 8),
                    Divider(color: theme.colorScheme.outlineVariant),
                    const SizedBox(height: 4),
                    SwitchListTile(
                      key: const ValueKey('shortcuts-enabled-switch'),
                      contentPadding: EdgeInsets.zero,
                      value: settings.enabled,
                      onChanged: controller.setEnabled,
                      title: Text(l10n.shortcutsEnabled),
                    ),
                    SwitchListTile(
                      key: const ValueKey('shortcuts-number-keys-switch'),
                      contentPadding: EdgeInsets.zero,
                      value: settings.numberKeysSwitchTabs,
                      onChanged: controller.setNumberKeysSwitchTabs,
                      title: Text(l10n.shortcutsNumberKeys),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.shortcutsHelpHint,
                      style: BestType.meta(context),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
