import 'dart:io';

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../providers.dart';
import 'library_models.dart';
import 'library_state.dart';

/// A custom cover drawn from a local file or an http(s) URL, honouring the
/// person's crop focus, zoom and aspect ratio. Any failure falls back to the
/// generated cover so a missing file never leaves an empty slot.
class LibraryCoverImage extends StatelessWidget {
  const LibraryCoverImage({
    super.key,
    required this.title,
    required this.config,
    this.radius = 0,
  });

  final String title;
  final CoverConfig config;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (!config.hasSource) {
      return BestCover(title: title, radius: radius);
    }
    final alignment = Alignment(
      config.focusX * 2 - 1,
      config.focusY * 2 - 1,
    );
    final fallback = BestCover(title: title, radius: 0);
    Widget errorBuilder(BuildContext context, Object error, StackTrace? stack) =>
        fallback;
    final source = config.source.trim();
    final remote = source.startsWith('http://') || source.startsWith('https://');
    final image = remote
        ? Image.network(
            source,
            fit: BoxFit.cover,
            alignment: alignment,
            gaplessPlayback: true,
            errorBuilder: errorBuilder,
          )
        : Image.file(
            File(source),
            fit: BoxFit.cover,
            alignment: alignment,
            gaplessPlayback: true,
            errorBuilder: errorBuilder,
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ClipRect(
        child: Transform.scale(
          scale: config.zoom.clamp(1.0, 3.0).toDouble(),
          alignment: alignment,
          child: SizedBox.expand(child: image),
        ),
      ),
    );
  }
}

/// The poster card used when a work has a custom cover. It mirrors the shape
/// and text roles of [WorkCard] so customs and defaults sit together cleanly.
class LibraryCustomPoster extends StatelessWidget {
  const LibraryCustomPoster({
    super.key,
    required this.title,
    required this.config,
    this.subtitle,
    this.footnote,
    this.badge,
    this.progress = 0,
    this.selected = false,
    this.onTap,
    this.onLongPress,
  });

  final String title;
  final CoverConfig config;
  final String? subtitle;
  final String? footnote;
  final String? badge;
  final double progress;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: onTap != null,
      label: title,
      child: BestTapScale(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(BestRadius.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 2 / 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(BestRadius.md),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: scheme.surfaceContainerHighest),
                    Center(
                      child: AspectRatio(
                        aspectRatio: config.ratio,
                        child: LibraryCoverImage(
                          title: title,
                          config: config,
                        ),
                      ),
                    ),
                    if (selected)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.22),
                          ),
                          child: Center(
                            child: Icon(
                              Icons.check_circle_rounded,
                              size: 30,
                              color: scheme.onPrimary,
                            ),
                          ),
                        ),
                      ),
                    if (badge != null && badge!.trim().isNotEmpty)
                      PositionedDirectional(
                        top: BestSpace.sm,
                        start: BestSpace.sm,
                        end: BestSpace.sm,
                        child: Align(
                          alignment: AlignmentDirectional.topStart,
                          child: CoverBadge(label: badge!),
                        ),
                      ),
                    if (progress > 0)
                      PositionedDirectional(
                        start: 0,
                        end: 0,
                        bottom: 0,
                        child: BestProgressRule(
                          value: progress,
                          track: Colors.black.withValues(alpha: 0.45),
                        ),
                      ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(BestRadius.md),
                            border: Border.all(
                              color: selected
                                  ? scheme.primary
                                  : scheme.outlineVariant,
                              width: selected ? 2 : 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: BestSpace.sm),
            Flexible(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textDirection: autoTextDirection(
                  title,
                  Directionality.of(context),
                ),
                style: BestType.cardTitle(context),
              ),
            ),
            if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: autoTextDirection(
                  subtitle!,
                  Directionality.of(context),
                ),
                style: BestType.meta(context),
              ),
            ],
            if (footnote != null && footnote!.trim().isNotEmpty) ...[
              const SizedBox(height: 1),
              Text(
                footnote!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: autoTextDirection(
                  footnote!,
                  Directionality.of(context),
                ),
                style: BestType.meta(context).copyWith(
                  fontSize: 10.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Row-density card for a work with a custom cover: a small cropped thumbnail
/// beside the same title/subtitle/footnote stack the default row card uses.
class LibraryCustomRow extends StatelessWidget {
  const LibraryCustomRow({
    super.key,
    required this.title,
    required this.config,
    this.subtitle,
    this.footnote,
    this.progress = 0,
    this.selected = false,
    this.trailing,
    this.onTap,
    this.onLongPress,
  });

  final String title;
  final CoverConfig config;
  final String? subtitle;
  final String? footnote;
  final double progress;
  final bool selected;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: onTap != null,
      label: title,
      child: Material(
        color: selected
            ? scheme.primaryContainer.withValues(alpha: 0.35)
            : scheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BestRadius.md),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.all(BestSpace.sm),
                child: SizedBox(
                  width: 56,
                  child: AspectRatio(
                    aspectRatio: 2 / 3,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        LibraryCoverImage(
                          title: title,
                          config: config,
                          radius: BestRadius.sm,
                        ),
                        if (selected)
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: 0.3),
                                borderRadius: BorderRadius.circular(
                                  BestRadius.sm,
                                ),
                              ),
                              child: Icon(
                                Icons.check_circle_rounded,
                                size: 26,
                                color: scheme.onPrimary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.symmetric(
                    vertical: BestSpace.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textDirection: autoTextDirection(
                          title,
                          Directionality.of(context),
                        ),
                        style: BestType.cardTitle(context),
                      ),
                      if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: autoTextDirection(
                            subtitle!,
                            Directionality.of(context),
                          ),
                          style: BestType.meta(context),
                        ),
                      ],
                      if (footnote != null && footnote!.trim().isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          footnote!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: autoTextDirection(
                            footnote!,
                            Directionality.of(context),
                          ),
                          style: BestType.meta(context).copyWith(
                            fontSize: 10.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (progress > 0) ...[
                        const SizedBox(height: 6),
                        BestProgressRule(value: progress),
                      ],
                    ],
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
    );
  }
}

/// Small read-only star row for the compact list and summary panels.
class LibraryRatingStars extends StatelessWidget {
  const LibraryRatingStars({
    super.key,
    required this.rating,
    this.size = 14,
  });

  final int rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    final safe = rating.clamp(1, 5).toInt();
    return Semantics(
      label: '$safe / 5',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < safe; i++)
            Icon(Icons.star_rounded, size: size, color: BestColors.gold),
        ],
      ),
    );
  }
}

/// The information-only compact list row: title, state/progress/source lines,
/// optional rating and an actions button. No cover is built at all.
class LibraryCompactTile extends StatelessWidget {
  const LibraryCompactTile({
    super.key,
    required this.title,
    required this.lines,
    this.rating,
    this.pinned = false,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.trailing,
  });

  final String title;
  final List<String> lines;
  final int? rating;
  final bool pinned;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: selected
          ? scheme.primaryContainer.withValues(alpha: 0.35)
          : scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BestRadius.md),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: selected ? 1.8 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            BestSpace.md,
            BestSpace.sm,
            trailing == null ? BestSpace.md : BestSpace.xxs,
            BestSpace.sm,
          ),
          child: Row(
            children: [
              if (selected) ...[
                Icon(
                  Icons.check_circle_rounded,
                  size: 20,
                  color: scheme.primary,
                ),
                const SizedBox(width: BestSpace.sm),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        if (pinned) ...[
                          Icon(
                            Icons.push_pin_rounded,
                            size: 14,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: autoTextDirection(
                              title,
                              Directionality.of(context),
                            ),
                            style: BestType.cardTitle(context),
                          ),
                        ),
                        if (rating != null) ...[
                          const SizedBox(width: 6),
                          LibraryRatingStars(rating: rating!, size: 13),
                        ],
                      ],
                    ),
                    for (final line in lines)
                      if (line.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            line,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: autoTextDirection(
                              line,
                              Directionality.of(context),
                            ),
                            style: BestType.meta(context),
                          ),
                        ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
    );
  }
}

/// Side letter strip. Each letter is a 48 dp target; the strip scrolls when a
/// library spans more letters than fit on screen.
class LibraryAlphabetIndex extends StatelessWidget {
  const LibraryAlphabetIndex({
    super.key,
    required this.letters,
    required this.onLetter,
    required this.label,
  });

  final List<String> letters;
  final ValueChanged<String> onLetter;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: label,
      child: SizedBox(
        width: 48,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow.withValues(alpha: 0.7),
            border: BorderDirectional(
              start: BorderSide(color: scheme.outlineVariant),
            ),
          ),
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: letters.length,
            itemBuilder: (context, index) {
              final letter = letters[index];
              return SizedBox(
                height: 48,
                child: InkWell(
                  key: ValueKey('library-index-$letter'),
                  onTap: () => onLetter(letter),
                  child: Center(
                    child: Text(
                      letter,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The foldable strip of pinned works above the shelf.
class LibraryPinnedStrip extends StatelessWidget {
  const LibraryPinnedStrip({
    super.key,
    required this.entries,
    required this.collapsed,
    required this.onToggle,
    required this.onOpen,
    required this.onUnpin,
  });

  final List<LibraryEntry> entries;
  final bool collapsed;
  final VoidCallback onToggle;
  final ValueChanged<Media> onOpen;
  final ValueChanged<Media> onUnpin;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.push_pin_rounded, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${l10n.pinnedTitle} (${entries.length})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('library-pinned-toggle'),
                tooltip: collapsed ? l10n.pinnedExpand : l10n.pinnedCollapse,
                onPressed: onToggle,
                icon: Icon(
                  collapsed
                      ? Icons.expand_more_rounded
                      : Icons.expand_less_rounded,
                ),
              ),
            ],
          ),
          if (!collapsed)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in entries)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Center(
                          child: InputChip(
                            key: ValueKey('library-pinned-${entry.media.id}'),
                            avatar: const Icon(
                              Icons.push_pin_rounded,
                              size: 16,
                            ),
                            label: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 180),
                              child: Text(
                                entry.media.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            onPressed: () => onOpen(entry.media),
                            onDeleted: () => onUnpin(entry.media),
                            deleteButtonTooltipMessage: l10n.unpinAction,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Picks a personal 1–5 rating. Returns 0 to clear, null when dismissed.
Future<int?> showPersonalRatingSheet(
  BuildContext context, {
  required String title,
  int? current,
}) {
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final l10n = AppLocalizations.of(sheetContext);
      final theme = Theme.of(sheetContext);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.ratingSheetTitle,
                style: BestType.sectionTitle(sheetContext),
              ),
              const SizedBox(height: 4),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      key: ValueKey('rating-star-$i'),
                      tooltip: '$i ★',
                      iconSize: 30,
                      onPressed: () => Navigator.of(sheetContext).pop(i),
                      icon: Icon(
                        i <= (current ?? 0)
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        color: i <= (current ?? 0)
                            ? BestColors.gold
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              if (current != null)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    key: const ValueKey('rating-clear'),
                    onPressed: () => Navigator.of(sheetContext).pop(0),
                    icon: const Icon(Icons.star_outline_rounded, size: 18),
                    label: Text(l10n.ratingClear),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Bulk metadata editor with one preview panel before any write happens.
class BulkEditSheet extends StatefulWidget {
  const BulkEditSheet({
    super.key,
    required this.selected,
    required this.categories,
  });

  final List<Media> selected;
  final List<String> categories;

  @override
  State<BulkEditSheet> createState() => _BulkEditSheetState();
}

class _BulkEditSheetState extends State<BulkEditSheet> {
  final TextEditingController _newCategory = TextEditingController();
  final Set<String> _addTags = <String>{};
  final Set<String> _removeTags = <String>{};
  int _stateChoice = -1;
  int _favoriteChoice = -1;
  int _ratingChoice = -1;

  @override
  void dispose() {
    _newCategory.dispose();
    super.dispose();
  }

  BulkEditPlan _plan() {
    final pending = _newCategory.text.trim();
    final add = <String>{
      ..._addTags.where((tag) => !_removeTags.contains(tag)),
      if (pending.isNotEmpty) pending,
    };
    final remove = _removeTags.where((tag) => !add.contains(tag)).toList();
    return BulkEditPlan(
      setState: _stateChoice >= 0,
      state: _stateChoice >= 0 ? ReadingState.values[_stateChoice] : ReadingState.none,
      setFavorite: _favoriteChoice >= 0,
      favorite: _favoriteChoice == 1,
      addTags: List.unmodifiable(add),
      removeTags: List.unmodifiable(remove),
      setRating: _ratingChoice >= 0,
      rating: _ratingChoice == 0 ? null : _ratingChoice,
    );
  }

  void _toggleAdd(String name) {
    setState(() {
      _removeTags.remove(name);
      if (!_addTags.remove(name)) _addTags.add(name);
    });
  }

  void _toggleRemove(String name) {
    setState(() {
      _addTags.remove(name);
      if (!_removeTags.remove(name)) _removeTags.add(name);
    });
  }

  void _commitNewCategory() {
    final name = _newCategory.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _removeTags.remove(name);
      _addTags.add(name);
      _newCategory.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final plan = _plan();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.bulkEditTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BestType.sectionTitle(context),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${widget.selected.length} ${l10n.bulkSelected}',
                      style: theme.textTheme.labelMedium,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionLabel(context, l10n.bulkEditState),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          ChoiceChip(
                            label: Text(l10n.bulkEditUnchanged),
                            selected: _stateChoice == -1,
                            onSelected: (_) =>
                                setState(() => _stateChoice = -1),
                          ),
                          ChoiceChip(
                            label: Text(l10n.bulkStateClear),
                            selected: _stateChoice == 0,
                            onSelected: (_) => setState(() => _stateChoice = 0),
                          ),
                          for (final state in ReadingState.values)
                            if (state != ReadingState.none)
                              ChoiceChip(
                                label: Text(stateLabel(l10n, state)),
                                selected:
                                    _stateChoice == ReadingState.values.indexOf(state),
                                onSelected: (_) => setState(
                                  () => _stateChoice =
                                      ReadingState.values.indexOf(state),
                                ),
                              ),
                        ],
                      ),
                      _sectionLabel(context, l10n.bulkEditFavorite),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          ChoiceChip(
                            label: Text(l10n.bulkEditUnchanged),
                            selected: _favoriteChoice == -1,
                            onSelected: (_) =>
                                setState(() => _favoriteChoice = -1),
                          ),
                          ChoiceChip(
                            label: Text(l10n.bulkEditFavoriteYes),
                            selected: _favoriteChoice == 1,
                            onSelected: (_) =>
                                setState(() => _favoriteChoice = 1),
                          ),
                          ChoiceChip(
                            label: Text(l10n.bulkEditFavoriteNo),
                            selected: _favoriteChoice == 0,
                            onSelected: (_) =>
                                setState(() => _favoriteChoice = 0),
                          ),
                        ],
                      ),
                      _sectionLabel(context, l10n.bulkEditAddCategory),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _newCategory,
                              textInputAction: TextInputAction.done,
                              onChanged: (_) => setState(() {}),
                              onSubmitted: (_) => _commitNewCategory(),
                              decoration: InputDecoration(
                                hintText: l10n.categoryName,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: l10n.add,
                            onPressed: _commitNewCategory,
                            icon: const Icon(Icons.add_rounded),
                          ),
                        ],
                      ),
                      if (widget.categories.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final name in widget.categories)
                              FilterChip(
                                label: Text(name),
                                selected: _addTags.contains(name),
                                onSelected: (_) => _toggleAdd(name),
                              ),
                          ],
                        ),
                      ],
                      if (_addTags.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final name in _addTags)
                              InputChip(
                                avatar: const Icon(Icons.add_rounded, size: 16),
                                label: Text(name),
                                onDeleted: () =>
                                    setState(() => _addTags.remove(name)),
                              ),
                          ],
                        ),
                      ],
                      _sectionLabel(context, l10n.bulkEditRemoveCategory),
                      if (widget.categories.isEmpty)
                        Text(
                          l10n.categoryNone,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final name in widget.categories)
                              FilterChip(
                                label: Text(name),
                                selected: _removeTags.contains(name),
                                onSelected: (_) => _toggleRemove(name),
                              ),
                          ],
                        ),
                      _sectionLabel(context, l10n.ratingSheetTitle),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          ChoiceChip(
                            label: Text(l10n.bulkEditUnchanged),
                            selected: _ratingChoice == -1,
                            onSelected: (_) =>
                                setState(() => _ratingChoice = -1),
                          ),
                          ChoiceChip(
                            label: Text(l10n.ratingClear),
                            selected: _ratingChoice == 0,
                            onSelected: (_) =>
                                setState(() => _ratingChoice = 0),
                          ),
                          for (var i = 1; i <= 5; i++)
                            ChoiceChip(
                              label: Text('$i ★'),
                              selected: _ratingChoice == i,
                              onSelected: (_) =>
                                  setState(() => _ratingChoice = i),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _preview(context, l10n, plan),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      key: const ValueKey('bulk-edit-cancel'),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(l10n.cancel),
                    ),
                    FilledButton(
                      key: const ValueKey('bulk-edit-apply'),
                      onPressed:
                          plan.isEmpty ? null : () => Navigator.of(context).pop(plan),
                      child: Text(l10n.bulkEditApply),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _preview(
    BuildContext context,
    AppLocalizations l10n,
    BulkEditPlan plan,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BestRadius.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.bulkEditPreview,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            plan.isEmpty ? l10n.bulkEditNothing : plan.describe(l10n),
            style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
          ),
          if (widget.selected.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final media in widget.selected.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '• ${media.displayTitle}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (widget.selected.length > 6)
              Text(
                '+${widget.selected.length - 6}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

enum CoverEditorOutcome { saved, removed }

/// Custom cover editor: local path or URL, crop focus, zoom and aspect ratio,
/// with a live preview before saving.
class CoverEditorSheet extends ConsumerStatefulWidget {
  const CoverEditorSheet({super.key, required this.media, this.initial});

  final Media media;
  final CoverConfig? initial;

  @override
  ConsumerState<CoverEditorSheet> createState() => _CoverEditorSheetState();
}

class _CoverEditorSheetState extends ConsumerState<CoverEditorSheet> {
  late final TextEditingController _source;
  late double _focusX;
  late double _focusY;
  late double _zoom;
  late double _ratio;
  String? _error;

  static const List<String> _ratioLabels = ['2:3', '3:4', '1:1', '4:3', '16:9'];
  static const List<double> _ratioValues = [2 / 3, 3 / 4, 1.0, 4 / 3, 16 / 9];

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _source = TextEditingController(text: initial?.source ?? '');
    _focusX = initial?.focusX ?? 0.5;
    _focusY = initial?.focusY ?? 0.5;
    _zoom = initial?.zoom ?? 1;
    _ratio = initial?.ratio ?? 2 / 3;
  }

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  CoverConfig get _config => CoverConfig(
        source: _source.text.trim(),
        focusX: _focusX,
        focusY: _focusY,
        zoom: _zoom,
        ratio: _ratio,
      );

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final source = _source.text.trim();
    if (source.isEmpty) {
      await ref
          .read(libraryCustomCoversProvider.notifier)
          .removeCover(widget.media.id);
      if (mounted) Navigator.of(context).pop(CoverEditorOutcome.removed);
      return;
    }
    final remote = source.startsWith('http://') || source.startsWith('https://');
    if (!remote) {
      if (source.contains('://')) {
        setState(() => _error = l10n.coverUrlInvalid);
        return;
      }
      if (!File(source).existsSync()) {
        setState(() => _error = l10n.coverMissingFile);
        return;
      }
    }
    await ref
        .read(libraryCustomCoversProvider.notifier)
        .setCover(widget.media.id, _config);
    if (mounted) Navigator.of(context).pop(CoverEditorOutcome.saved);
  }

  Future<void> _remove() async {
    await ref
        .read(libraryCustomCoversProvider.notifier)
        .removeCover(widget.media.id);
    if (mounted) Navigator.of(context).pop(CoverEditorOutcome.removed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canRemove =
        (widget.initial?.hasSource ?? false) || _source.text.trim().isNotEmpty;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.92,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  l10n.coverMenu,
                  style: BestType.sectionTitle(context),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: 180,
                        child: Center(
                          child: AspectRatio(
                            aspectRatio: _ratio.clamp(0.4, 2.5).toDouble(),
                            child: LibraryCoverImage(
                              title: widget.media.displayTitle,
                              config: _config,
                              radius: BestRadius.md,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('cover-source'),
                        controller: _source,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) => setState(() => _error = null),
                        decoration: InputDecoration(
                          labelText: l10n.coverPathLabel,
                          hintText: l10n.coverPathHint,
                        ),
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            _error!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.error,
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      _slider(
                        context,
                        label: l10n.coverCropX,
                        valueLabel: '${(_focusX * 100).round()}%',
                        value: _focusX,
                        min: 0,
                        max: 1,
                        onChanged: (value) => setState(() => _focusX = value),
                      ),
                      _slider(
                        context,
                        label: l10n.coverCropY,
                        valueLabel: '${(_focusY * 100).round()}%',
                        value: _focusY,
                        min: 0,
                        max: 1,
                        onChanged: (value) => setState(() => _focusY = value),
                      ),
                      _slider(
                        context,
                        label: l10n.coverZoom,
                        valueLabel: '${_zoom.toStringAsFixed(1)}×',
                        value: _zoom,
                        min: 1,
                        max: 3,
                        onChanged: (value) => setState(() => _zoom = value),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 6),
                        child: Text(
                          l10n.coverRatio,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (var i = 0; i < _ratioLabels.length; i++)
                            ChoiceChip(
                              label: Text(_ratioLabels[i]),
                              selected: (_ratio - _ratioValues[i]).abs() < 0.01,
                              onSelected: (_) =>
                                  setState(() => _ratio = _ratioValues[i]),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (canRemove)
                      TextButton.icon(
                        key: const ValueKey('cover-remove'),
                        onPressed: _remove,
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        label: Text(l10n.coverRemove),
                      ),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(l10n.cancel),
                    ),
                    FilledButton(
                      key: const ValueKey('cover-save'),
                      onPressed: _save,
                      child: Text(l10n.coverSave),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _slider(
    BuildContext context, {
    required String label,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.labelMedium)),
            Text(valueLabel, style: theme.textTheme.labelSmall),
          ],
        ),
        Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class SmartSourceChoice {
  const SmartSourceChoice(this.id, this.label);

  final String id;
  final String label;
}

/// Opens the smart shelf editor, filling the source and category choices from
/// the installed sources and the current shelf.
Future<SmartShelf?> showSmartShelfEditor(
  BuildContext context,
  WidgetRef ref,
) async {
  final entries = ref.read(allLibraryProvider).value ?? const <LibraryEntry>[];
  final registry = ref.read(sourceRegistryProvider);
  final sources = <SmartSourceChoice>[];
  final seen = <String>{};
  for (final source in registry.all) {
    if (seen.add(source.id)) {
      sources.add(SmartSourceChoice(source.id, source.name));
    }
  }
  for (final entry in entries) {
    final id = entry.media.ref.sourceId;
    if (seen.add(id)) {
      sources.add(SmartSourceChoice(id, registry.byId(id)?.name ?? id));
    }
  }
  final tags = <String>[];
  final categories =
      ref.read(libraryCategoriesProvider).value ?? const <CategorySummary>[];
  for (final category in categories) {
    if (!tags.contains(category.name)) tags.add(category.name);
  }
  return showModalBottomSheet<SmartShelf>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SmartShelfEditorSheet(sources: sources, tags: tags),
  );
}

class SmartShelfEditorSheet extends StatefulWidget {
  const SmartShelfEditorSheet({
    super.key,
    required this.sources,
    required this.tags,
  });

  final List<SmartSourceChoice> sources;
  final List<String> tags;

  @override
  State<SmartShelfEditorSheet> createState() => _SmartShelfEditorSheetState();
}

class _SmartShelfEditorSheetState extends State<SmartShelfEditorSheet> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _year = TextEditingController();
  String _sourceId = '';
  String _tag = '';
  String _state = '';
  String _status = '';
  bool _favorites = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _year.dispose();
    super.dispose();
  }

  void _save() {
    final l10n = AppLocalizations.of(context);
    final name = _name.text.trim();
    final yearText = _year.text.trim();
    final year = yearText.isEmpty ? null : int.tryParse(yearText);
    if (yearText.isNotEmpty && year == null) {
      setState(() => _error = l10n.smartShelfInvalid);
      return;
    }
    ReadingState? state;
    for (final value in ReadingState.values) {
      if (value != ReadingState.none && value.name == _state) state = value;
    }
    MediaStatus? status;
    for (final value in MediaStatus.values) {
      if (value != MediaStatus.unknown && value.name == _status) status = value;
    }
    final rule = SmartShelfRule(
      sourceId: _sourceId.isEmpty ? null : _sourceId,
      tag: _tag.isEmpty ? null : _tag,
      state: state,
      status: status,
      year: year,
      favoritesOnly: _favorites,
    );
    if (name.isEmpty || rule.isEmpty) {
      setState(() => _error = l10n.smartShelfInvalid);
      return;
    }
    Navigator.of(context).pop(
      SmartShelf(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: name,
        rule: rule,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  l10n.smartShelfNew,
                  style: BestType.sectionTitle(context),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const ValueKey('smart-shelf-name'),
                        controller: _name,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: l10n.smartShelfName,
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _sourceId,
                        decoration: InputDecoration(
                          labelText: l10n.smartShelfSource,
                        ),
                        items: [
                          DropdownMenuItem(
                            value: '',
                            child: Text(l10n.smartShelfSource),
                          ),
                          for (final source in widget.sources)
                            DropdownMenuItem(
                              value: source.id,
                              child: Text(
                                source.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) =>
                            setState(() => _sourceId = value ?? ''),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _tag,
                        decoration: InputDecoration(
                          labelText: l10n.smartShelfTag,
                        ),
                        items: [
                          DropdownMenuItem(
                            value: '',
                            child: Text(l10n.smartShelfTag),
                          ),
                          for (final tag in widget.tags)
                            DropdownMenuItem(
                              value: tag,
                              child: Text(
                                tag,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) =>
                            setState(() => _tag = value ?? ''),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _state,
                        decoration: InputDecoration(
                          labelText: l10n.smartShelfState,
                        ),
                        items: [
                          DropdownMenuItem(
                            value: '',
                            child: Text(l10n.smartShelfAnyState),
                          ),
                          for (final state in ReadingState.values)
                            if (state != ReadingState.none)
                              DropdownMenuItem(
                                value: state.name,
                                child: Text(stateLabel(l10n, state)),
                              ),
                        ],
                        onChanged: (value) =>
                            setState(() => _state = value ?? ''),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _status,
                        decoration: InputDecoration(
                          labelText: l10n.smartShelfStatus,
                        ),
                        items: [
                          DropdownMenuItem(
                            value: '',
                            child: Text(l10n.smartShelfAnyStatus),
                          ),
                          for (final status in MediaStatus.values)
                            if (status != MediaStatus.unknown)
                              DropdownMenuItem(
                                value: status.name,
                                child: Text(statusLabel(l10n, status)),
                              ),
                        ],
                        onChanged: (value) =>
                            setState(() => _status = value ?? ''),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey('smart-shelf-year'),
                        controller: _year,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: l10n.smartShelfYear,
                          hintText: l10n.smartShelfYearHint,
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n.smartShelfFavorites),
                        value: _favorites,
                        onChanged: (value) => setState(() => _favorites = value),
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            _error!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.error,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(l10n.cancel),
                    ),
                    FilledButton(
                      key: const ValueKey('smart-shelf-save'),
                      onPressed: _save,
                      child: Text(l10n.smartShelfSave),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Smart shelf manager: shows rules, lets the person switch to one or delete
/// it, and opens the editor for a new shelf.
class SmartShelvesSheet extends ConsumerWidget {
  const SmartShelvesSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final shelves = ref.watch(librarySmartShelvesProvider);
    final active = ref.watch(libraryActiveSmartShelfProvider);
    final registry = ref.watch(sourceRegistryProvider);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.smartShelves,
                      style: BestType.sectionTitle(context),
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.smartShelfNew,
                    onPressed: () async {
                      final shelf = await showSmartShelfEditor(context, ref);
                      if (shelf == null) return;
                      await ref
                          .read(librarySmartShelvesProvider.notifier)
                          .save(shelf);
                    },
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                l10n.smartShelfEmptyBody,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ),
            Flexible(
              child: shelves.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                      child: Text(
                        l10n.smartShelfEmpty,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final shelf in shelves)
                          ListTile(
                            contentPadding: const EdgeInsetsDirectional.only(
                              start: 24,
                              end: 8,
                            ),
                            leading: Icon(
                              shelf.id == active
                                  ? Icons.auto_awesome_rounded
                                  : Icons.auto_awesome_outlined,
                            ),
                            title: Text(
                              shelf.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              shelf.rule.describe(
                                l10n,
                                sourceName: (id) =>
                                    registry.byId(id)?.name ?? id,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () {
                              ref
                                  .read(libraryActiveSmartShelfProvider.notifier)
                                  .select(shelf.id == active ? null : shelf.id);
                              Navigator.of(context).pop();
                            },
                            trailing: IconButton(
                              tooltip: l10n.smartShelfDelete,
                              onPressed: () async {
                                await ref
                                    .read(librarySmartShelvesProvider.notifier)
                                    .remove(shelf.id);
                                if (active == shelf.id) {
                                  ref
                                      .read(
                                        libraryActiveSmartShelfProvider.notifier,
                                      )
                                      .select(null);
                                }
                              },
                              icon: const Icon(Icons.delete_outline_rounded),
                            ),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// Export sheet with JSON/CSV preview, copy and system share.
class LibraryExportSheet extends StatefulWidget {
  const LibraryExportSheet({
    super.key,
    required this.entries,
    required this.ratings,
  });

  final List<LibraryEntry> entries;
  final Map<String, int> ratings;

  @override
  State<LibraryExportSheet> createState() => _LibraryExportSheetState();
}

class _LibraryExportSheetState extends State<LibraryExportSheet> {
  bool _csv = false;

  List<LibraryExportWork> get _works => [
        for (final entry in widget.entries)
          if (entry.media.inLibrary)
            LibraryExportWork.fromEntry(
              entry,
              personalRating: widget.ratings[entry.media.id],
            ),
      ];

  Future<void> _copy(AppLocalizations l10n, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.libraryCopied)));
  }

  Future<void> _share(AppLocalizations l10n, String text) async {
    try {
      final directory = await getTemporaryDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final extension = _csv ? 'csv' : 'json';
      final path = '${directory.path}/best-library-$stamp.$extension';
      await File(path).writeAsString(text, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile(
              path,
              mimeType: _csv ? 'text/csv' : 'application/json',
            ),
          ],
          title: l10n.libraryExportTitle,
          subject: l10n.libraryExportTitle,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.libraryShareFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final works = _works;
    final text = _csv
        ? encodeLibraryCsv(works)
        : encodeLibraryJson(works);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.libraryExportTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BestType.sectionTitle(context),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: const [
                      ButtonSegment(value: false, label: Text('JSON')),
                      ButtonSegment(value: true, label: Text('CSV')),
                    ],
                    selected: {_csv},
                    onSelectionChanged: (values) =>
                        setState(() => _csv = values.first),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                l10n.libraryExportNote,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
              if (works.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    l10n.libraryExportEmpty,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else ...[
                Container(
                  height: 180,
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(BestRadius.md),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      text,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('library-export-copy'),
                      onPressed: () => _copy(l10n, text),
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: Text(l10n.libraryCopy),
                    ),
                    FilledButton.icon(
                      key: const ValueKey('library-export-share'),
                      onPressed: () => _share(l10n, text),
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: Text(l10n.libraryShare),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Import sheet: paste a JSON or CSV export, preview what was found, then hand
/// the parsed works back to the screen for merging.
class LibraryImportSheet extends StatefulWidget {
  const LibraryImportSheet({super.key});

  @override
  State<LibraryImportSheet> createState() => _LibraryImportSheetState();
}

class _LibraryImportSheetState extends State<LibraryImportSheet> {
  final TextEditingController _text = TextEditingController();
  List<LibraryExportWork> _works = const <LibraryExportWork>[];
  bool _valid = true;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final result = decodeLibraryImport(value);
    setState(() {
      _works = result.works;
      _valid = result.valid;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final typed = _text.text.trim().isNotEmpty;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                child: Text(
                  l10n.libraryImportTitle,
                  style: BestType.sectionTitle(context),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  l10n.libraryImportNote,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: TextField(
                  key: const ValueKey('library-import-text'),
                  controller: _text,
                  minLines: 3,
                  maxLines: 5,
                  onChanged: _onChanged,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                  decoration: InputDecoration(
                    hintText: l10n.libraryImportPlaceholder,
                    hintMaxLines: 2,
                  ),
                ),
              ),
              if (typed && _works.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                  child: Text(
                    _valid
                        ? l10n.libraryImportEmpty
                        : l10n.libraryImportError,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              if (_works.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                  child: Text(
                    '${l10n.libraryImportFound} (${_works.length})',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: _works.length > 30 ? 30 : _works.length,
                    itemBuilder: (context, index) {
                      final work = _works[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            Icon(
                              work.kind.isReading
                                  ? Icons.menu_book_outlined
                                  : Icons.movie_outlined,
                              size: 16,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                work.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(l10n.cancel),
                    ),
                    FilledButton(
                      key: const ValueKey('library-import-apply'),
                      onPressed: _works.isEmpty
                          ? null
                          : () => Navigator.of(context).pop(_works),
                      child: Text(l10n.libraryImportApply),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
