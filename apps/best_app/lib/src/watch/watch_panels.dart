import 'dart:math' as math;

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';

import '../labels.dart';
import '../l10n/generated/app_localizations.dart';
import 'watch_models.dart';

/// Horizontal "Up next" rail shown inside the player controls.
///
/// Each tile carries the work cover as its thumbnail, the episode title and a
/// thin progress rule (completed episodes get a check). Tapping one replaces
/// the current episode through the caller's episode opener.
class WatchNextUpStrip extends StatelessWidget {
  const WatchNextUpStrip({
    super.key,
    required this.units,
    required this.currentUnitId,
    required this.progress,
    required this.currentFraction,
    required this.coverUrl,
    required this.workTitle,
    required this.onSelected,
  });

  final List<MediaUnit> units;
  final String currentUnitId;
  final Map<String, UnitProgress> progress;
  final double currentFraction;
  final String? coverUrl;
  final String workTitle;
  final ValueChanged<MediaUnit> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (units.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const ValueKey('watch-next-up-strip'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.playlist_play_rounded,
                  size: 14, color: Colors.white60),
              const SizedBox(width: 4),
              Text(
                l10n.watchUpNext,
                style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 50,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: units.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final unit = units[index];
              final row = progress[unit.id];
              final isCurrent = unit.id == currentUnitId;
              final fraction = isCurrent
                  ? math.max(currentFraction, row?.fraction ?? 0)
                  : (row?.fraction ?? 0);
              final completed = !isCurrent && (row?.completed ?? false);
              return _NextUpTile(
                key: ValueKey('watch-next-up-${unit.id}'),
                title: unitTitle(l10n, unit),
                workTitle: workTitle,
                coverUrl: coverUrl,
                fraction: fraction.clamp(0.0, 1.0),
                completed: completed,
                onTap: () => onSelected(unit),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _NextUpTile extends StatelessWidget {
  const _NextUpTile({
    super.key,
    required this.title,
    required this.workTitle,
    required this.coverUrl,
    required this.fraction,
    required this.completed,
    required this.onTap,
  });

  final String title;
  final String workTitle;
  final String? coverUrl;
  final double fraction;
  final bool completed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 176,
      height: 48,
      child: Material(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(BestRadius.sm),
        child: InkWell(
          borderRadius: BorderRadius.circular(BestRadius.sm),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              children: [
                SizedBox(
                  width: 68,
                  height: 40,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(BestRadius.xs + 1),
                    child: BestCover(
                      title: workTitle,
                      url: coverUrl,
                      radius: 0,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: autoTextDirection(
                          title,
                          Directionality.of(context),
                        ),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: completed ? 1 : fraction,
                                minHeight: 3,
                                backgroundColor: Colors.white24,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  completed
                                      ? Colors.white70
                                      : BestColors.jade,
                                ),
                              ),
                            ),
                          ),
                          if (completed) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.check_circle,
                                size: 11, color: Colors.white70),
                          ],
                        ],
                      ),
                    ],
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

/// Modal sheet body listing manual markers/chapters and bookmarks for the
/// current episode. The caller owns the state and shows the dialogs.
class WatchMarkersPanel extends StatelessWidget {
  const WatchMarkersPanel({
    super.key,
    required this.markers,
    required this.bookmarks,
    required this.onAddMarker,
    required this.onJump,
    required this.onRemoveMarker,
    required this.onAddBookmark,
    required this.onRemoveBookmark,
  });

  final List<WatchMarker> markers;
  final List<WatchBookmark> bookmarks;
  final VoidCallback onAddMarker;
  final ValueChanged<int> onJump;
  final ValueChanged<int> onRemoveMarker;
  final VoidCallback onAddBookmark;
  final ValueChanged<int> onRemoveBookmark;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final padding = MediaQuery.paddingOf(context);
    TextStyle sectionStyle() => theme.textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w700) ??
        const TextStyle(fontSize: 16, fontWeight: FontWeight.w700);

    return SingleChildScrollView(
      key: const ValueKey('watch-markers-panel'),
      padding: EdgeInsets.fromLTRB(20, 14, 20, padding.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.watchMarkers, style: sectionStyle()),
          const SizedBox(height: 6),
          Text(
            l10n.watchMarkersHint,
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              key: const ValueKey('watch-add-marker'),
              onPressed: onAddMarker,
              icon: const Icon(Icons.add_location_alt_outlined, size: 18),
              label: Text(l10n.watchAddMarker),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (markers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                l10n.watchNoMarkers,
                style: TextStyle(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontSize: 12.5,
                ),
              ),
            )
          else
            for (final marker in markers)
              _TimelineRow(
                key: ValueKey('watch-marker-${marker.seconds}'),
                time: marker.seconds,
                title: marker.label.trim().isEmpty
                    ? l10n.watchMarkerDefault
                    : marker.label.trim(),
                icon: Icons.bookmark,
                jumpKey: ValueKey('watch-marker-jump-${marker.seconds}'),
                removeKey: ValueKey('watch-marker-delete-${marker.seconds}'),
                jumpTooltip: l10n.watchJump,
                removeTooltip: l10n.watchRemoveMarker,
                onJump: () => onJump(marker.seconds),
                onRemove: () => onRemoveMarker(marker.seconds),
              ),
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 14),
          Text(l10n.watchBookmarks, style: sectionStyle()),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const ValueKey('watch-add-bookmark'),
              onPressed: onAddBookmark,
              icon: const Icon(Icons.bookmark_add_outlined, size: 18),
              label: Text(l10n.watchAddBookmark),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (bookmarks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                l10n.watchNoBookmarks,
                style: TextStyle(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontSize: 12.5,
                ),
              ),
            )
          else
            for (final bookmark in bookmarks)
              _TimelineRow(
                key: ValueKey('watch-bookmark-${bookmark.seconds}'),
                time: bookmark.seconds,
                title: bookmark.note.trim().isEmpty
                    ? l10n.watchBookmarkNote
                    : bookmark.note.trim(),
                icon: Icons.bookmark_outline,
                jumpKey: ValueKey('watch-bookmark-jump-${bookmark.seconds}'),
                removeKey: ValueKey('watch-bookmark-delete-${bookmark.seconds}'),
                jumpTooltip: l10n.watchJump,
                removeTooltip: l10n.watchRemoveBookmark,
                onJump: () => onJump(bookmark.seconds),
                onRemove: () => onRemoveBookmark(bookmark.seconds),
              ),
        ],
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    super.key,
    required this.time,
    required this.title,
    required this.icon,
    required this.jumpKey,
    required this.removeKey,
    required this.jumpTooltip,
    required this.removeTooltip,
    required this.onJump,
    required this.onRemove,
  });

  final int time;
  final String title;
  final IconData icon;
  final Key jumpKey;
  final Key removeKey;
  final String jumpTooltip;
  final String removeTooltip;
  final VoidCallback onJump;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          IconButton(
            key: jumpKey,
            tooltip: jumpTooltip,
            onPressed: onJump,
            icon: const Icon(Icons.play_circle_outline),
            color: theme.colorScheme.primary,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              formatClock(time),
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Icon(icon, size: 14, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textDirection: autoTextDirection(
                title,
                Directionality.of(context),
              ),
              style: theme.textTheme.bodyMedium,
            ),
          ),
          IconButton(
            key: removeKey,
            tooltip: removeTooltip,
            onPressed: onRemove,
            icon: const Icon(Icons.delete_outline),
            color: theme.colorScheme.onSurfaceVariant,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
        ],
      ),
    );
  }
}

/// In-app floating mini player. System Android PiP needs a native manifest and
/// activity hook, so this keeps playback alive in a draggable card inside the
/// app with play/pause, restore and close.
class WatchMiniPlayer extends StatefulWidget {
  const WatchMiniPlayer({
    super.key,
    required this.video,
    required this.title,
    required this.isPlaying,
    required this.onPlayPause,
    required this.onRestore,
    required this.onClose,
  });

  final Widget video;
  final String title;
  final bool isPlaying;
  final VoidCallback onPlayPause;
  final VoidCallback onRestore;
  final VoidCallback onClose;

  @override
  State<WatchMiniPlayer> createState() => _WatchMiniPlayerState();
}

class _WatchMiniPlayerState extends State<WatchMiniPlayer> {
  Offset? _offset;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(264.0, constraints.maxWidth * 0.78);
        final height = width * 9 / 16 + 48;
        final maxX = math.max(8.0, constraints.maxWidth - width - 12);
        final topInset = MediaQuery.paddingOf(context).top + 56;
        final maxY = math.max(
          topInset,
          constraints.maxHeight - height - MediaQuery.paddingOf(context).bottom - 16,
        );
        final fallback = Offset(maxX, maxY);
        final raw = _offset ?? fallback;
        final offset = Offset(
          raw.dx.clamp(8.0, maxX),
          raw.dy.clamp(topInset, maxY),
        );
        return Stack(
          children: [
            Positioned(
              left: offset.dx,
              top: offset.dy,
              width: width,
              child: Material(
                key: const ValueKey('watch-mini-player'),
                elevation: 12,
                color: Colors.black,
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.circular(BestRadius.lg),
                child: GestureDetector(
                  onPanUpdate: (details) {
                    final current = _offset ?? offset;
                    setState(() {
                      _offset = Offset(
                        (current.dx + details.delta.dx).clamp(8.0, maxX),
                        (current.dy + details.delta.dy).clamp(topInset, maxY),
                      );
                    });
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        key: const ValueKey('watch-mini-restore-tap'),
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onRestore,
                        child: SizedBox(
                          width: width,
                          height: width * 9 / 16,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              widget.video,
                              Positioned(
                                left: 0,
                                right: 0,
                                top: 0,
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(8, 4, 4, 8),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.black.withValues(alpha: 0.55),
                                        Colors.transparent,
                                      ],
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.picture_in_picture_alt,
                                          size: 13, color: Colors.white70),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Text(
                                          l10n.watchMiniPlayer,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 48,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            IconButton(
                              key: const ValueKey('watch-mini-play'),
                              tooltip:
                                  widget.isPlaying ? l10n.pause : l10n.play,
                              onPressed: widget.onPlayPause,
                              icon: Icon(widget.isPlaying
                                  ? Icons.pause
                                  : Icons.play_arrow),
                              color: Colors.white,
                            ),
                            IconButton(
                              key: const ValueKey('watch-mini-restore'),
                              tooltip: l10n.watchRestorePlayer,
                              onPressed: widget.onRestore,
                              icon: const Icon(Icons.fullscreen),
                              color: Colors.white,
                            ),
                            IconButton(
                              key: const ValueKey('watch-mini-close'),
                              tooltip: l10n.watchCloseMiniPlayer,
                              onPressed: widget.onClose,
                              icon: const Icon(Icons.close),
                              color: Colors.white,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Advanced playback statistics. Only values the player actually exposes are
/// shown; frame rate is labelled "Not reported" because video_player has no
/// fps stream.
class WatchStatsOverlay extends StatelessWidget {
  const WatchStatsOverlay({
    super.key,
    required this.resolution,
    required this.frameRate,
    required this.buffering,
    required this.speed,
    required this.buffer,
    required this.position,
    required this.fit,
  });

  final String resolution;
  final String frameRate;
  final String buffering;
  final String speed;
  final String buffer;
  final String position;
  final String fit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final rows = <(String, String)>[
      (l10n.watchResolution, resolution),
      (l10n.watchFrameRate, frameRate),
      (l10n.watchBuffering, buffering),
      (l10n.watchSpeed, speed),
      (l10n.watchBuffer, buffer),
      (l10n.watchFit, fit),
      (l10n.watchStatsPosition, position),
    ];
    return IgnorePointer(
      child: Container(
        key: const ValueKey('watch-stats-overlay'),
        width: 206,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.66),
          borderRadius: BorderRadius.circular(BestRadius.sm),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1.5),
                child: Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: Text(
                        row.$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 9.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      flex: 6,
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          row.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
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

/// Floating skip-intro / skip-outro pill shown while the playhead is inside a
/// marked range.
class WatchSkipButton extends StatelessWidget {
  const WatchSkipButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.skip_next_rounded, size: 20),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: BestColors.jade,
        foregroundColor: BestColors.ink,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );
  }
}
