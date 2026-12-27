import 'package:flutter/material.dart';

import 'tokens.dart';

/// One row in a [BestContextMenu].
class BestContextMenuItem<T> {
  const BestContextMenuItem({
    required this.value,
    required this.label,
    required this.icon,
    this.key,
    this.destructive = false,
    this.enabled = true,
  });

  final T value;
  final String label;
  final IconData icon;
  final Key? key;
  final bool destructive;
  final bool enabled;
}

/// The app's one rounded context menu.
///
/// Every surface that long-presses a work should present the same sheet: a
/// printed card header with a preview, then a short list of 48 dp actions.
/// Labels are passed in already localised, so the package stays locale-free.
abstract final class BestContextMenu {
  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    String? subtitle,
    Widget? preview,
    required List<BestContextMenuItem<T>> items,
    Key? sheetKey,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
            ),
            child: Material(
              key: sheetKey,
              color: scheme.surfaceContainerLow,
              clipBehavior: Clip.antiAlias,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(BestRadius.sheet),
                ),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.82,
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
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        BestSpace.lg,
                        BestSpace.md,
                        BestSpace.lg,
                        BestSpace.md,
                      ),
                      child: Row(
                        children: [
                          if (preview != null) ...[
                            preview,
                            const SizedBox(width: BestSpace.md),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: BestType.cardTitle(sheetContext),
                                ),
                                if (subtitle != null &&
                                    subtitle.trim().isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: BestType.meta(sheetContext),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: scheme.outlineVariant),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: BestSpace.sm,
                          vertical: BestSpace.sm,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final item in items)
                              ListTile(
                                key: item.key,
                                enabled: item.enabled,
                                minTileHeight: BestLayout.minTouch,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    BestRadius.lg,
                                  ),
                                ),
                                leading: Icon(item.icon, size: 22),
                                title: Text(
                                  item.label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: item.destructive
                                        ? scheme.error
                                        : scheme.onSurface,
                                  ),
                                ),
                                iconColor: item.destructive
                                    ? scheme.error
                                    : scheme.onSurfaceVariant,
                                onTap: item.enabled
                                    ? () =>
                                          Navigator.of(sheetContext)
                                              .pop(item.value)
                                    : null,
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: BestSpace.xs),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
