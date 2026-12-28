import 'dart:async';
import 'dart:math' as math;

import 'package:best_domain/best_domain.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import 'reader_extras.dart';

/// Hub for the reading aids that do not belong in the main settings sheet:
/// notes, quick jump, session timer, crop, smart webtoon, read-aloud, region
/// translation and page sharing.
class ReaderExtrasSheet extends ConsumerStatefulWidget {
  const ReaderExtrasSheet({
    super.key,
    required this.regionMode,
    required this.onRegionModeChanged,
    required this.sessionMinutes,
    required this.sessionRunning,
    required this.sessionRemaining,
    required this.onSessionMinutesChanged,
    required this.onSessionToggle,
    required this.onSessionReset,
    required this.onOpenNotes,
    required this.onOpenJump,
    required this.onOpenReadAloud,
    required this.onSharePage,
    required this.onChanged,
    this.onSessionStatsReset,
    this.sessionElapsedSeconds = 0,
    this.sessionPagesRead = 0,
    this.currentPage = 0,
    this.totalPages = 0,
  });

  final bool regionMode;
  final ValueChanged<bool> onRegionModeChanged;
  final int sessionMinutes;
  final bool sessionRunning;
  final ValueListenable<int> sessionRemaining;
  final ValueChanged<int> onSessionMinutesChanged;
  final VoidCallback onSessionToggle;
  final VoidCallback onSessionReset;
  final VoidCallback onOpenNotes;
  final VoidCallback onOpenJump;
  final VoidCallback onOpenReadAloud;
  final VoidCallback onSharePage;
  final VoidCallback onChanged;
  final VoidCallback? onSessionStatsReset;
  final int sessionElapsedSeconds;
  final int sessionPagesRead;
  final int currentPage;
  final int totalPages;

  @override
  ConsumerState<ReaderExtrasSheet> createState() => _ReaderExtrasSheetState();
}

class _ReaderExtrasSheetState extends ConsumerState<ReaderExtrasSheet> {
  late int _minutes;
  late bool _running;
  late bool _cropEnabled;
  late bool _cropAuto;
  late double _cropMargin;
  late bool _smartWebtoon;
  bool _statsCleared = false;

  int get _displayElapsedSeconds =>
      _statsCleared ? 0 : widget.sessionElapsedSeconds;
  int get _displayPagesRead => _statsCleared ? 0 : widget.sessionPagesRead;

  @override
  void initState() {
    super.initState();
    _minutes = widget.sessionMinutes;
    _running = widget.sessionRunning;
    final prefs = ref.read(preferencesProvider);
    _cropEnabled = ReaderExtrasStore.prefBool(
      prefs,
      ReaderExtrasStore.cropEnabledKey,
      fallback: false,
    );
    _cropAuto = ReaderExtrasStore.prefBool(
      prefs,
      ReaderExtrasStore.autoCropKey,
      fallback: true,
    );
    _cropMargin = ReaderExtrasStore.prefDouble(
      prefs,
      ReaderExtrasStore.cropMarginKey,
      fallback: 0.06,
    ).clamp(0.02, 0.18).toDouble();
    _smartWebtoon = ReaderExtrasStore.prefBool(
      prefs,
      ReaderExtrasStore.smartWebtoonKey,
      fallback: false,
    );
  }

  void _closeThen(VoidCallback callback) {
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) => callback());
  }

  void _pickMinutes(int value) {
    setState(() {
      _minutes = value;
      _running = value > 0;
    });
    widget.onSessionMinutesChanged(value);
  }

  void _toggleSession() {
    if (_minutes <= 0) return;
    setState(() => _running = !_running);
    widget.onSessionToggle();
  }

  void _resetSession() {
    setState(() => _running = false);
    widget.onSessionReset();
  }

  void _setCropEnabled(bool value) {
    setState(() => _cropEnabled = value);
    unawaited(
      ReaderExtrasStore.setBool(
        ref.read(preferencesProvider),
        ReaderExtrasStore.cropEnabledKey,
        value,
      ),
    );
    widget.onChanged();
  }

  void _setCropAuto(bool value) {
    setState(() => _cropAuto = value);
    unawaited(
      ReaderExtrasStore.setBool(
        ref.read(preferencesProvider),
        ReaderExtrasStore.autoCropKey,
        value,
      ),
    );
    widget.onChanged();
  }

  void _setCropMargin(double value) {
    final rounded = double.parse(value.toStringAsFixed(2));
    setState(() => _cropMargin = rounded);
    unawaited(
      ReaderExtrasStore.setDouble(
        ref.read(preferencesProvider),
        ReaderExtrasStore.cropMarginKey,
        rounded,
      ),
    );
    widget.onChanged();
  }

  void _setSmartWebtoon(bool value) {
    setState(() => _smartWebtoon = value);
    unawaited(
      ReaderExtrasStore.setBool(
        ref.read(preferencesProvider),
        ReaderExtrasStore.smartWebtoonKey,
        value,
      ),
    );
    widget.onChanged();
  }

  void _toggleRegion(bool value) {
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => widget.onRegionModeChanged(value),
    );
  }

  String _sessionStatsText(AppLocalizations l10n) {
    final pages = _displayPagesRead;
    final seconds = _displayElapsedSeconds;
    final average = pages > 0 && seconds > 0
        ? ReaderExtrasStore.formatClock(seconds ~/ pages)
        : ReaderExtrasStore.formatClock(0);
    final total = widget.totalPages;
    final current = total > 0 ? widget.currentPage.clamp(0, total) : 0;
    final percent = total > 0 ? ' · ${((current / total) * 100).round()}%' : '';
    return '${l10n.readerSessionTitle}\n'
        '${l10n.readerSessionPagesLabel}: $pages\n'
        '${l10n.readerSessionTimeLabel}: '
        '${ReaderExtrasStore.formatClock(seconds)}\n'
        '${l10n.readerSessionAvgPage}: $average\n'
        '${l10n.readerProgressLabel}: $current / $total$percent';
  }

  Future<void> _copySessionStats(AppLocalizations l10n) async {
    await Clipboard.setData(ClipboardData(text: _sessionStatsText(l10n)));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(l10n.readerSessionStatsCopied),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      key: const ValueKey('reader-extras-sheet'),
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BestSpace.xl,
              BestSpace.sm,
              BestSpace.xl,
              BestSpace.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.readerExtras,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFamily: BestFontFamily.heading,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('reader-extras-close'),
                  tooltip: MaterialLocalizations.of(
                    context,
                  ).closeButtonTooltip,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                BestSpace.xl,
                0,
                BestSpace.xl,
                BestSpace.xl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.readerExtrasBody,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: BestSpace.md),
                  Row(
                    children: [
                      Expanded(
                        child: _toolButton(
                          key: const ValueKey('reader-extras-notes'),
                          icon: Icons.sticky_note_2_outlined,
                          label: l10n.readerNotesTitle,
                          onPressed: () => _closeThen(widget.onOpenNotes),
                        ),
                      ),
                      const SizedBox(width: BestSpace.sm),
                      Expanded(
                        child: _toolButton(
                          key: const ValueKey('reader-extras-jump'),
                          icon: Icons.pin_drop_outlined,
                          label: l10n.readerJumpTitle,
                          onPressed: () => _closeThen(widget.onOpenJump),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: BestSpace.sm),
                  Row(
                    children: [
                      Expanded(
                        child: _toolButton(
                          key: const ValueKey('reader-extras-read-aloud'),
                          icon: Icons.record_voice_over_outlined,
                          label: l10n.readerReadAloud,
                          onPressed: () => _closeThen(widget.onOpenReadAloud),
                        ),
                      ),
                      const SizedBox(width: BestSpace.sm),
                      Expanded(
                        child: _toolButton(
                          key: const ValueKey('reader-extras-share'),
                          icon: Icons.ios_share_rounded,
                          label: l10n.readerSharePage,
                          onPressed: () => _closeThen(widget.onSharePage),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile.adaptive(
                    key: const ValueKey('reader-region-mode'),
                    contentPadding: EdgeInsets.zero,
                    value: widget.regionMode,
                    onChanged: _toggleRegion,
                    secondary: const Icon(Icons.crop_free_rounded, size: 20),
                    title: Text(
                      l10n.readerRegionTranslateOn,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      l10n.readerRegionTranslateBody,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ),
                  _section(theme, l10n.readerSessionTitle),
                  Text(
                    l10n.readerSessionBody,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: BestSpace.sm),
                  Wrap(
                    spacing: BestSpace.sm,
                    runSpacing: BestSpace.sm,
                    children: [
                      _chip(
                        label: l10n.readerSessionOff,
                        selected: _minutes == 0,
                        onSelected: () => _pickMinutes(0),
                      ),
                      _chip(
                        label: l10n.readerSessionMinutes15,
                        selected: _minutes == 15,
                        onSelected: () => _pickMinutes(15),
                      ),
                      _chip(
                        label: l10n.readerSessionMinutes30,
                        selected: _minutes == 30,
                        onSelected: () => _pickMinutes(30),
                      ),
                      _chip(
                        label: l10n.readerSessionMinutes45,
                        selected: _minutes == 45,
                        onSelected: () => _pickMinutes(45),
                      ),
                      _chip(
                        label: l10n.readerSessionMinutes60,
                        selected: _minutes == 60,
                        onSelected: () => _pickMinutes(60),
                      ),
                    ],
                  ),
                  const SizedBox(height: BestSpace.sm),
                  Wrap(
                    key: const ValueKey('reader-session-stats'),
                    spacing: BestSpace.sm,
                    runSpacing: BestSpace.xs,
                    children: [
                      Text(
                        '${l10n.readerSessionPagesLabel}: '
                        '$_displayPagesRead',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        '${l10n.readerSessionTimeLabel} · '
                        '${ReaderExtrasStore.formatClock(_displayElapsedSeconds)}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontFamily: BestFontFamily.mono,
                        ),
                      ),
                      if (_displayPagesRead > 0 &&
                          _displayElapsedSeconds > 0)
                        Text(
                          '${l10n.readerSessionAvgPage} · '
                          '${ReaderExtrasStore.formatClock(_displayElapsedSeconds ~/ _displayPagesRead)}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontFamily: BestFontFamily.mono,
                          ),
                        ),
                      if (widget.totalPages > 0)
                        Text(
                          '${l10n.readerProgressLabel} · '
                          '${widget.currentPage.clamp(0, widget.totalPages)} / '
                          '${widget.totalPages} · '
                          '${((widget.currentPage.clamp(0, widget.totalPages) / widget.totalPages) * 100).round()}%',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontFamily: BestFontFamily.mono,
                          ),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: BestSpace.xs,
                    runSpacing: BestSpace.xs,
                    children: [
                      TextButton.icon(
                        key: const ValueKey('reader-session-copy-stats'),
                        onPressed: () => unawaited(_copySessionStats(l10n)),
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: Text(l10n.readerCopySessionStats),
                      ),
                      TextButton.icon(
                        key: const ValueKey('reader-session-reset-stats'),
                        onPressed: () {
                          setState(() => _statsCleared = true);
                          widget.onSessionStatsReset?.call();
                          widget.onChanged();
                        },
                        icon: const Icon(Icons.restart_alt_rounded, size: 16),
                        label: Text(l10n.readerSessionStatsReset),
                      ),
                    ],
                  ),
                  if (_minutes > 0) ...[
                    const SizedBox(height: BestSpace.sm),
                    ValueListenableBuilder<int>(
                      valueListenable: widget.sessionRemaining,
                      builder: (context, remaining, _) {
                        return Text(
                          '${l10n.readerSessionRemaining} · '
                          '${ReaderExtrasStore.formatClock(remaining)}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontFamily: BestFontFamily.mono,
                            fontWeight: FontWeight.w700,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: BestSpace.sm),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const ValueKey('reader-session-toggle'),
                            onPressed: _toggleSession,
                            icon: Icon(
                              _running
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 18,
                            ),
                            label: Text(
                              _running
                                  ? l10n.readerSessionPause
                                  : l10n.readerSessionStart,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: BestSpace.sm),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const ValueKey('reader-session-reset'),
                            onPressed: _resetSession,
                            icon: const Icon(Icons.restart_alt_rounded, size: 18),
                            label: Text(
                              l10n.readerSessionReset,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  _section(theme, l10n.readerCropTitle),
                  Text(
                    l10n.readerCropBody,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  SwitchListTile.adaptive(
                    key: const ValueKey('reader-crop-enable'),
                    contentPadding: EdgeInsets.zero,
                    value: _cropEnabled,
                    onChanged: _setCropEnabled,
                    secondary: const Icon(Icons.crop_rounded, size: 20),
                    title: Text(
                      l10n.readerCropEnable,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (_cropEnabled) ...[
                    SwitchListTile.adaptive(
                      key: const ValueKey('reader-crop-auto'),
                      contentPadding: EdgeInsets.zero,
                      value: _cropAuto,
                      onChanged: _setCropAuto,
                      secondary: const Icon(
                        Icons.auto_fix_high_rounded,
                        size: 20,
                      ),
                      title: Text(
                        l10n.readerCropAuto,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${l10n.readerCropMargin} · '
                            '${(_cropMargin * 100).round()}%',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 150,
                          child: Slider(
                            key: const ValueKey('reader-crop-margin'),
                            value: _cropMargin,
                            min: 0.02,
                            max: 0.18,
                            divisions: 8,
                            onChanged: _setCropMargin,
                          ),
                        ),
                      ],
                    ),
                  ],
                  _section(theme, l10n.readerSmartWebtoon),
                  SwitchListTile.adaptive(
                    key: const ValueKey('reader-smart-webtoon'),
                    contentPadding: EdgeInsets.zero,
                    value: _smartWebtoon,
                    onChanged: _setSmartWebtoon,
                    secondary: const Icon(Icons.auto_stories_rounded, size: 20),
                    title: Text(
                      l10n.readerSmartWebtoon,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      l10n.readerSmartWebtoonBody,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolButton({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton.icon(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 56),
        padding: const EdgeInsets.symmetric(
          horizontal: BestSpace.sm,
          vertical: 10,
        ),
      ),
      icon: Icon(icon, size: 18),
      label: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
    );
  }

  Widget _section(ThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.lg, bottom: BestSpace.sm),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      selectedColor: scheme.primary.withValues(alpha: 0.16),
      side: BorderSide(
        color: selected
            ? scheme.primary.withValues(alpha: BestAlpha.borderStrong)
            : scheme.outlineVariant,
      ),
      onSelected: (_) => onSelected(),
    );
  }
}

/// Notes for the current page plus a quick-return list of every note written
/// for this work, newest first.
class ReaderNotesSheet extends ConsumerStatefulWidget {
  const ReaderNotesSheet({
    super.key,
    required this.mediaId,
    required this.unitId,
    required this.unitUrl,
    required this.unitTitle,
    required this.page,
    required this.onJump,
    required this.onShareNote,
  });

  final String mediaId;
  final String unitId;
  final String unitUrl;
  final String unitTitle;
  final int page;
  final ValueChanged<ReaderNote> onJump;
  final ValueChanged<String> onShareNote;

  @override
  ConsumerState<ReaderNotesSheet> createState() => _ReaderNotesSheetState();
}

class _ReaderNotesSheetState extends ConsumerState<ReaderNotesSheet> {
  final TextEditingController _controller = TextEditingController();
  List<ReaderNote> _notes = const <ReaderNote>[];
  bool _hasCurrent = false;
  String? _feedback;
  String _query = '';
  bool _newestFirst = true;

  List<ReaderNote> get _visibleNotes {
    final q = _query.trim().toLowerCase();
    final list = _notes
        .where(
          (note) =>
              q.isEmpty ||
              note.text.toLowerCase().contains(q) ||
              note.unitTitle.toLowerCase().contains(q),
        )
        .toList();
    list.sort(
      (a, b) => _newestFirst
          ? b.updatedAt.compareTo(a.updatedAt)
          : a.updatedAt.compareTo(b.updatedAt),
    );
    return list;
  }

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(preferencesProvider);
    _notes = ReaderExtrasStore.loadNotes(prefs, widget.mediaId);
    final current = _findCurrent();
    _hasCurrent = current != null;
    _controller.text = current?.text ?? '';
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  ReaderNote? _findCurrent() {
    for (final note in _notes) {
      if (note.unitId == widget.unitId && note.page == widget.page) {
        return note;
      }
    }
    return null;
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final text = _controller.text.trim();
    final prefs = ref.read(preferencesProvider);
    if (text.isEmpty) {
      if (!_hasCurrent) return;
      final current = _findCurrent();
      if (current == null) return;
      final next = await ReaderExtrasStore.removeNote(prefs, current);
      if (!mounted) return;
      setState(() {
        _notes = next;
        _hasCurrent = false;
        _feedback = l10n.readerNoteDeleted;
      });
      return;
    }
    final note = ReaderNote(
      mediaId: widget.mediaId,
      unitId: widget.unitId,
      unitUrl: widget.unitUrl,
      unitTitle: widget.unitTitle,
      page: widget.page,
      text: text,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    final next = await ReaderExtrasStore.upsertNote(prefs, note);
    if (!mounted) return;
    setState(() {
      _notes = next;
      _hasCurrent = true;
      _feedback = l10n.readerNoteSaved;
    });
  }

  Future<void> _deleteCurrent() async {
    final l10n = AppLocalizations.of(context);
    final current = _findCurrent();
    if (current == null) return;
    final next = await ReaderExtrasStore.removeNote(
      ref.read(preferencesProvider),
      current,
    );
    if (!mounted) return;
    setState(() {
      _notes = next;
      _hasCurrent = false;
      _controller.clear();
      _feedback = l10n.readerNoteDeleted;
    });
  }

  Future<void> _deleteNote(ReaderNote note) async {
    final l10n = AppLocalizations.of(context);
    final next = await ReaderExtrasStore.removeNote(
      ref.read(preferencesProvider),
      note,
    );
    if (!mounted) return;
    setState(() {
      _notes = next;
      if (note.unitId == widget.unitId && note.page == widget.page) {
        _hasCurrent = false;
        _controller.clear();
      }
      _feedback = l10n.readerNoteDeleted;
    });
  }

  String _allNotesText(AppLocalizations l10n) {
    final buffer = StringBuffer()
      ..writeln(widget.unitTitle)
      ..writeln(l10n.readerNotesTitle);
    for (final note in _notes) {
      buffer.writeln(
        '\n${note.unitTitle} · ${l10n.readerRecentPage} ${note.page + 1}\n'
        '${note.text}',
      );
    }
    return buffer.toString().trim();
  }

  void _shareAll() {
    if (_notes.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    widget.onShareNote(_allNotesText(l10n));
  }

  Future<void> _copyAll() async {
    if (_notes.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    await Clipboard.setData(
      ClipboardData(text: _allNotesText(l10n)),
    );
    if (!mounted) return;
    setState(() => _feedback = l10n.readerAllNotesCopied);
  }

  Future<void> _copyNote(ReaderNote note) async {
    final l10n = AppLocalizations.of(context);
    final line =
        '${note.unitTitle} · ${l10n.readerRecentPage} ${note.page + 1}\n'
        '${note.text}';
    await Clipboard.setData(ClipboardData(text: line));
    if (!mounted) return;
    setState(() => _feedback = l10n.readerNoteCopied);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final visible = _visibleNotes;
    return SafeArea(
      key: const ValueKey('reader-notes-sheet'),
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BestSpace.xl,
              BestSpace.sm,
              BestSpace.xl,
              BestSpace.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${l10n.readerNotesTitle} · '
                    '${l10n.readerRecentPage} ${widget.page + 1}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFamily: BestFontFamily.heading,
                    ),
                  ),
                ),
                if (_notes.isNotEmpty)
                  IconButton(
                    key: const ValueKey('reader-notes-copy-all'),
                    tooltip: l10n.readerCopyAllNotes,
                    onPressed: () => unawaited(_copyAll()),
                    icon: const Icon(Icons.copy_all_rounded, size: 20),
                  ),
                if (_notes.isNotEmpty)
                  IconButton(
                    key: const ValueKey('reader-notes-share-all'),
                    tooltip: l10n.readerShareAllNotes,
                    onPressed: _shareAll,
                    icon: const Icon(Icons.share_rounded, size: 20),
                  ),
                IconButton(
                  key: const ValueKey('reader-notes-close'),
                  tooltip: MaterialLocalizations.of(
                    context,
                  ).closeButtonTooltip,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                BestSpace.xl,
                0,
                BestSpace.xl,
                BestSpace.xl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.readerNotesBody,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: BestSpace.sm),
                  TextField(
                    key: const ValueKey('reader-note-field'),
                    controller: _controller,
                    minLines: 2,
                    maxLines: 4,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _save(),
                    decoration: InputDecoration(
                      hintText: l10n.readerNoteHint,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(BestRadius.md),
                      ),
                    ),
                  ),
                  const SizedBox(height: BestSpace.sm),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('reader-note-save'),
                          onPressed: _save,
                          icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                          label: Text(
                            l10n.readerNoteSave,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      if (_hasCurrent) ...[
                        const SizedBox(width: BestSpace.sm),
                        OutlinedButton.icon(
                          key: const ValueKey('reader-note-delete'),
                          onPressed: _deleteCurrent,
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          label: Text(
                            l10n.readerNoteDelete,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (_feedback != null) ...[
                    const SizedBox(height: BestSpace.sm),
                    Text(
                      _feedback!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: BestSpace.lg),
                  TextField(
                    key: const ValueKey('reader-notes-search'),
                    onChanged: (value) => setState(() => _query = value),
                    decoration: InputDecoration(
                      hintText: l10n.readerNotesSearch,
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(BestRadius.md),
                      ),
                    ),
                  ),
                  const SizedBox(height: BestSpace.xs),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: const ValueKey('reader-notes-sort'),
                      onPressed: () => setState(() {
                        _newestFirst = !_newestFirst;
                      }),
                      icon: const Icon(Icons.swap_vert_rounded, size: 18),
                      label: Text(
                        _newestFirst
                            ? l10n.readerNotesSortNewest
                            : l10n.readerNotesSortOldest,
                      ),
                    ),
                  ),
                  const SizedBox(height: BestSpace.sm),
                  Text(
                    l10n.readerNotesTitle,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: BestSpace.sm),
                  if (_notes.isEmpty)
                    Text(
                      l10n.readerNotesEmpty,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else if (visible.isEmpty)
                    Text(
                      l10n.readerNotesNoMatches,
                      key: const ValueKey('reader-notes-no-matches'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    for (final note in visible)
                      Padding(
                        padding: const EdgeInsets.only(bottom: BestSpace.sm),
                        child: Material(
                          color: theme.colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(BestRadius.md),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              Navigator.of(context).pop();
                              widget.onJump(note);
                            },
                            child: Padding(
                              padding: const EdgeInsetsDirectional.fromSTEB(
                                BestSpace.md,
                                10,
                                4,
                                10,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          note.text,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyMedium,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${note.unitTitle} · '
                                          '${l10n.readerRecentPage} '
                                          '${note.page + 1}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    key: ValueKey(
                                      'reader-note-copy-${note.unitId}-${note.page}',
                                    ),
                                    tooltip: l10n.readerCopyNote,
                                    onPressed: () => unawaited(_copyNote(note)),
                                    icon: const Icon(
                                      Icons.copy_rounded,
                                      size: 18,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: l10n.readerShareNote,
                                    onPressed: () {
                                      Navigator.of(context).pop();
                                      widget.onShareNote(note.text);
                                    },
                                    icon: const Icon(
                                      Icons.ios_share_rounded,
                                      size: 18,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: l10n.readerNoteDelete,
                                    onPressed: () => _deleteNote(note),
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Numeric page jump with the last visited positions and a chapter shortcut.
class ReaderJumpSheet extends StatefulWidget {
  const ReaderJumpSheet({
    super.key,
    this.currentPage = 0,
    required this.totalPages,
    required this.recents,
    required this.onJump,
    required this.onOpenRecent,
    required this.onOpenChapters,
  });

  final int currentPage;
  final int totalPages;
  final List<ReaderRecentPosition> recents;
  final ValueChanged<int> onJump;
  final ValueChanged<ReaderRecentPosition> onOpenRecent;
  final VoidCallback onOpenChapters;

  @override
  State<ReaderJumpSheet> createState() => _ReaderJumpSheetState();
}

class _ReaderJumpSheetState extends State<ReaderJumpSheet> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null ||
        parsed < 1 ||
        (widget.totalPages > 0 && parsed > widget.totalPages)) {
      setState(() => _error = l10n.readerJumpInvalid);
      return;
    }
    Navigator.of(context).pop();
    widget.onJump(parsed - 1);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      key: const ValueKey('reader-jump-sheet'),
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BestSpace.xl,
              BestSpace.sm,
              BestSpace.xl,
              BestSpace.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.readerJumpTitle,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFamily: BestFontFamily.heading,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(
                    context,
                  ).closeButtonTooltip,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                BestSpace.xl,
                0,
                BestSpace.xl,
                BestSpace.xl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.readerJumpBody,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  if (widget.currentPage > 0 && widget.totalPages > 0) ...[
                    const SizedBox(height: BestSpace.xs),
                    Text(
                      '${l10n.readerJumpCurrent} · '
                      '${widget.currentPage.clamp(1, widget.totalPages)} / '
                      '${widget.totalPages}',
                      key: const ValueKey('reader-jump-current'),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontFamily: BestFontFamily.mono,
                      ),
                    ),
                  ],
                  const SizedBox(height: BestSpace.md),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('reader-jump-input'),
                          controller: _controller,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          textInputAction: TextInputAction.go,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: l10n.readerJumpPageLabel,
                            errorText: _error,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                BestRadius.md,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: BestSpace.sm),
                      FilledButton(
                        key: const ValueKey('reader-jump-go'),
                        onPressed: _submit,
                        child: Text(l10n.readerJumpGo),
                      ),
                    ],
                  ),
                  const SizedBox(height: BestSpace.md),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const ValueKey('reader-jump-chapters'),
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onOpenChapters();
                      },
                      icon: const Icon(Icons.format_list_numbered_rounded, size: 18),
                      label: Text(l10n.readerJumpChapters),
                    ),
                  ),
                  const SizedBox(height: BestSpace.sm),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('reader-jump-first'),
                          onPressed: widget.totalPages > 0
                              ? () {
                                  Navigator.of(context).pop();
                                  widget.onJump(0);
                                }
                              : null,
                          icon: const Icon(Icons.first_page_rounded, size: 18),
                          label: Text(
                            l10n.readerJumpFirstPage,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: BestSpace.sm),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('reader-jump-last'),
                          onPressed: widget.totalPages > 0
                              ? () {
                                  Navigator.of(context).pop();
                                  widget.onJump(widget.totalPages - 1);
                                }
                              : null,
                          icon: const Icon(Icons.last_page_rounded, size: 18),
                          label: Text(
                            l10n.readerJumpLastPage,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: BestSpace.lg),
                  Text(
                    l10n.readerJumpRecent,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: BestSpace.sm),
                  if (widget.recents.isEmpty)
                    Text(
                      l10n.readerJumpRecentsEmpty,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    for (final recent in widget.recents)
                      Padding(
                        padding: const EdgeInsets.only(bottom: BestSpace.sm),
                        child: Material(
                          color: theme.colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(BestRadius.md),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              Navigator.of(context).pop();
                              widget.onOpenRecent(recent);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: BestSpace.md,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.history_rounded, size: 18),
                                  const SizedBox(width: BestSpace.sm),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${l10n.readerRecentPage} '
                                          '${recent.page + 1}',
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        if (recent.unitTitle.isNotEmpty)
                                          Text(
                                            recent.unitTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Word-by-word read-along of the page dialogue.
///
/// The project ships no speech engine dependency, so this presents an honest
/// karaoke-style follow along (with speed and language choices) instead of
/// pretending to emit audio.
class ReaderReadAloudSheet extends StatefulWidget {
  const ReaderReadAloudSheet({super.key, required this.bubbles});

  final List<Bubble> bubbles;

  @override
  State<ReaderReadAloudSheet> createState() => _ReaderReadAloudSheetState();
}

class _ReaderReadAloudSheetState extends State<ReaderReadAloudSheet> {
  static const List<double> _speeds = <double>[0.75, 1.0, 1.25, 1.5, 2.0];

  int _line = 0;
  int _word = 0;
  bool _playing = false;
  bool _original = false;
  int _speedIndex = 1;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  List<String> _wordsFor(int line) {
    if (line < 0 || line >= widget.bubbles.length) return const <String>[];
    final bubble = widget.bubbles[line];
    final text = _original ? (bubble.rawEnglishText ?? bubble.text) : bubble.text;
    return text
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList(growable: false);
  }

  void _startTimer() {
    _timer?.cancel();
    final ms = (300 / _speeds[_speedIndex]).round();
    _timer = Timer.periodic(Duration(milliseconds: math.max(80, ms)), (_) {
      if (!mounted || !_playing) {
        _timer?.cancel();
        return;
      }
      _advanceWord();
    });
  }

  void _advanceWord() {
    final words = _wordsFor(_line);
    if (words.isEmpty) {
      _advanceLine();
      return;
    }
    if (_word + 1 < words.length) {
      setState(() => _word++);
      return;
    }
    _advanceLine();
  }

  void _advanceLine() {
    if (_line + 1 < widget.bubbles.length) {
      setState(() {
        _line++;
        _word = 0;
      });
      return;
    }
    _timer?.cancel();
    setState(() {
      _playing = false;
      _line = math.max(0, widget.bubbles.length - 1);
      _word = 0;
    });
  }

  void _togglePlay() {
    if (widget.bubbles.isEmpty) return;
    setState(() => _playing = !_playing);
    if (_playing) {
      _startTimer();
    } else {
      _timer?.cancel();
    }
  }

  void _restart() {
    _timer?.cancel();
    setState(() {
      _line = 0;
      _word = 0;
      _playing = false;
    });
  }

  void _nextLine() {
    _timer?.cancel();
    setState(() {
      _playing = false;
      if (_line + 1 < widget.bubbles.length) _line++;
      _word = 0;
    });
  }

  void _cycleSpeed() {
    setState(() => _speedIndex = (_speedIndex + 1) % _speeds.length);
    if (_playing) _startTimer();
  }

  void _setOriginal(bool value) {
    if (_original == value) return;
    setState(() {
      _original = value;
      _word = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final bubbles = widget.bubbles;
    return SafeArea(
      key: const ValueKey('reader-read-aloud-sheet'),
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BestSpace.xl,
              BestSpace.sm,
              BestSpace.xl,
              BestSpace.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.readerReadAloud,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFamily: BestFontFamily.heading,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('reader-read-aloud-close'),
                  tooltip: MaterialLocalizations.of(
                    context,
                  ).closeButtonTooltip,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                BestSpace.xl,
                0,
                BestSpace.xl,
                BestSpace.xl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.readerReadAloudNoVoice,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  if (bubbles.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: BestSpace.lg),
                      child: Text(
                        l10n.readerReadAloudEmpty,
                        style: theme.textTheme.bodyMedium,
                      ),
                    )
                  else ...[
                    const SizedBox(height: BestSpace.md),
                    Text(
                      l10n.readerReadAloudVoice,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: BestSpace.xs),
                    Wrap(
                      spacing: BestSpace.sm,
                      children: [
                        ChoiceChip(
                          label: Text(l10n.readerReadAloudArabic),
                          selected: !_original,
                          showCheckmark: false,
                          onSelected: (_) => _setOriginal(false),
                        ),
                        ChoiceChip(
                          label: Text(l10n.readerReadAloudOriginal),
                          selected: _original,
                          showCheckmark: false,
                          onSelected: (_) => _setOriginal(true),
                        ),
                      ],
                    ),
                    const SizedBox(height: BestSpace.md),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.readerReadAloudSpeed,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        OutlinedButton(
                          key: const ValueKey('reader-read-aloud-speed'),
                          onPressed: _cycleSpeed,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(72, 48),
                          ),
                          child: Text('${_speeds[_speedIndex]}×'),
                        ),
                      ],
                    ),
                    const SizedBox(height: BestSpace.sm),
                    Text(
                      '${l10n.readerReadAloudProgress} '
                      '${_line + 1} / ${bubbles.length}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontFamily: BestFontFamily.mono,
                      ),
                    ),
                    const SizedBox(height: BestSpace.sm),
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 220),
                      padding: const EdgeInsets.all(BestSpace.md),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(BestRadius.md),
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var i = 0; i < bubbles.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _ReadAlongLine(
                                  words: _wordsFor(i),
                                  active:
                                      i == _line &&
                                      _wordsFor(i).isNotEmpty,
                                  activeWord: i == _line ? _word : -1,
                                  highlight: theme.colorScheme.primary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: BestSpace.md),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton.filled(
                          key: const ValueKey('reader-read-aloud-play'),
                          tooltip: _playing
                              ? l10n.readerReadAloudPause
                              : l10n.readerReadAloudPlay,
                          onPressed: _togglePlay,
                          icon: Icon(
                            _playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                        ),
                        IconButton.outlined(
                          key: const ValueKey('reader-read-aloud-restart'),
                          tooltip: l10n.readerReadAloudRestart,
                          onPressed: _restart,
                          icon: const Icon(Icons.replay_rounded),
                        ),
                        IconButton.outlined(
                          key: const ValueKey('reader-read-aloud-next'),
                          tooltip: l10n.readerReadAloudNext,
                          onPressed: _nextLine,
                          icon: const Icon(Icons.skip_next_rounded),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadAlongLine extends StatelessWidget {
  const _ReadAlongLine({
    required this.words,
    required this.active,
    required this.activeWord,
    required this.highlight,
  });

  final List<String> words;
  final bool active;
  final int activeWord;
  final Color highlight;

  bool _isArabic(String text) =>
      RegExp(r'[\u0600-\u06FF]').hasMatch(text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseColor = active
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7);
    final joined = words.join(' ');
    final rtl = _isArabic(joined);
    if (!active || activeWord < 0 || activeWord >= words.length) {
      return Text(
        joined,
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: baseColor,
          height: 1.45,
        ),
      );
    }
    return Text.rich(
      TextSpan(
        style: theme.textTheme.bodyMedium?.copyWith(
          color: baseColor,
          height: 1.45,
        ),
        children: [
          for (var i = 0; i < words.length; i++)
            TextSpan(
              text: i == words.length - 1 ? words[i] : '${words[i]} ',
              style: i == activeWord
                  ? TextStyle(
                      color: highlight,
                      fontWeight: FontWeight.w800,
                      backgroundColor: highlight.withValues(alpha: 0.18),
                    )
                  : null,
            ),
        ],
      ),
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
    );
  }
}

/// Loads the page dialogue before showing [ReaderReadAloudSheet], so slow
/// OCR never blocks the sheet from opening.
class ReaderReadAloudLoader extends StatefulWidget {
  const ReaderReadAloudLoader({super.key, required this.load});

  final Future<List<Bubble>> Function() load;

  @override
  State<ReaderReadAloudLoader> createState() => _ReaderReadAloudLoaderState();
}

class _ReaderReadAloudLoaderState extends State<ReaderReadAloudLoader> {
  List<Bubble>? _bubbles;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    List<Bubble> bubbles;
    try {
      bubbles = await widget.load();
    } catch (_) {
      bubbles = const <Bubble>[];
    }
    if (!mounted) return;
    setState(() => _bubbles = bubbles);
  }

  @override
  Widget build(BuildContext context) {
    final bubbles = _bubbles;
    if (bubbles == null) {
      final l10n = AppLocalizations.of(context);
      final theme = Theme.of(context);
      return SafeArea(
        key: const ValueKey('reader-read-aloud-loading'),
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(BestSpace.xl),
          child: Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: BestSpace.md),
              Expanded(
                child: Text(
                  l10n.readerReadAloudLoading,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ReaderReadAloudSheet(bubbles: bubbles);
  }
}

/// Result of a region translation, with tap-to-copy lines.
class ReaderRegionResultSheet extends StatelessWidget {
  const ReaderRegionResultSheet({super.key, required this.bubbles});

  final List<Bubble> bubbles;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      key: const ValueKey('reader-region-result-sheet'),
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BestSpace.xl,
              BestSpace.sm,
              BestSpace.xl,
              BestSpace.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.readerRegionTranslate,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFamily: BestFontFamily.heading,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('reader-region-result-close'),
                  tooltip: MaterialLocalizations.of(
                    context,
                  ).closeButtonTooltip,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                BestSpace.xl,
                0,
                BestSpace.xl,
                BestSpace.xl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (bubbles.isEmpty)
                    Text(
                      l10n.readerRegionTranslateEmpty,
                      style: theme.textTheme.bodyMedium,
                    )
                  else
                    for (final bubble in bubbles)
                      Padding(
                        padding: const EdgeInsets.only(bottom: BestSpace.sm),
                        child: _RegionLine(bubble: bubble),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RegionLine extends StatefulWidget {
  const _RegionLine({required this.bubble});

  final Bubble bubble;

  @override
  State<_RegionLine> createState() => _RegionLineState();
}

class _RegionLineState extends State<_RegionLine> {
  bool _copied = false;

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final bubble = widget.bubble;
    final rtl = RegExp(r'[\u0600-\u06FF]').hasMatch(bubble.text);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(BestRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  bubble.text,
                  textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
                ),
                if (bubble.rawEnglishText != null &&
                    bubble.rawEnglishText != bubble.text) ...[
                  const SizedBox(height: 4),
                  Text(
                    bubble.rawEnglishText!,
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: l10n.readerWordCopy,
            onPressed: () => _copy(bubble.text),
            icon: Icon(
              _copied ? Icons.check_rounded : Icons.copy_rounded,
              size: 18,
            ),
          ),
        ],
      ),
    );
  }
}
