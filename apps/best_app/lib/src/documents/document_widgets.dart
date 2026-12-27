import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/generated/app_localizations.dart';
import 'archive_repair.dart';
import 'document_exporter.dart';
import 'document_models.dart';
import 'document_store.dart';

const int kBookmarkColorRed = 0xFFE5484D;
const int kBookmarkColorOrange = 0xFFF08C3A;
const int kBookmarkColorAmber = 0xFFE8A45C;
const int kBookmarkColorGreen = 0xFF45B36B;
const int kBookmarkColorTeal = 0xFF2BB7A8;
const int kBookmarkColorBlue = 0xFF3B82F6;
const int kBookmarkColorPurple = 0xFF9B6BE8;
const int kBookmarkColorPink = 0xFFE85D9E;

const List<int> kBookmarkColorValues = <int>[
  kBookmarkColorRed,
  kBookmarkColorOrange,
  kBookmarkColorAmber,
  kBookmarkColorGreen,
  kBookmarkColorTeal,
  kBookmarkColorBlue,
  kBookmarkColorPurple,
  kBookmarkColorPink,
];

String bookmarkColorLabel(AppLocalizations l10n, int value) {
  return switch (value) {
    kBookmarkColorRed => l10n.docColorRed,
    kBookmarkColorOrange => l10n.docColorOrange,
    kBookmarkColorAmber => l10n.docColorAmber,
    kBookmarkColorGreen => l10n.docColorGreen,
    kBookmarkColorTeal => l10n.docColorTeal,
    kBookmarkColorBlue => l10n.docColorBlue,
    kBookmarkColorPurple => l10n.docColorPurple,
    kBookmarkColorPink => l10n.docColorPink,
    _ => l10n.docColorRed,
  };
}

class BookmarkDraft {
  const BookmarkDraft({required this.name, required this.color});

  final String name;
  final int color;
}

class NoteDraft {
  const NoteDraft({required this.text, required this.color});

  final String text;
  final int color;
}

Color colorFromValue(int value) => Color(value);

Widget _colorChoiceRow({
  required int selected,
  required ValueChanged<int> onSelected,
  required AppLocalizations l10n,
  String keyPrefix = 'doc-color',
}) {
  return Wrap(
    spacing: BestSpace.sm,
    runSpacing: BestSpace.sm,
    children: <Widget>[
      for (var i = 0; i < kBookmarkColorValues.length; i++)
        Builder(
          builder: (BuildContext context) {
            final value = kBookmarkColorValues[i];
            final active = value == selected;
            return Semantics(
              button: true,
              selected: active,
              label:
                  '${bookmarkColorLabel(l10n, value)} · ${l10n.docBookmarkColor}',
              child: InkWell(
                key: ValueKey<String>('$keyPrefix-$i'),
                customBorder: const CircleBorder(),
                onTap: () => onSelected(value),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Color(value),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: active
                              ? Theme.of(context).colorScheme.onSurface
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: active
                          ? const Icon(
                              Icons.check_rounded,
                              size: 18,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
    ],
  );
}

class _BookmarkEditorDialog extends StatefulWidget {
  const _BookmarkEditorDialog({
    required this.initialName,
    required this.initialColor,
  });

  final String initialName;
  final int initialColor;

  @override
  State<_BookmarkEditorDialog> createState() => _BookmarkEditorDialogState();
}

class _BookmarkEditorDialogState extends State<_BookmarkEditorDialog> {
  late final TextEditingController _name;
  late int _color;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName);
    _color = kBookmarkColorValues.contains(widget.initialColor)
        ? widget.initialColor
        : kBookmarkColorValues.first;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.docBookmarkAdd),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              key: const ValueKey('doc-bookmark-name'),
              controller: _name,
              autofocus: true,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: l10n.docBookmarkName,
                hintText: l10n.docBookmarkNameHint,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: BestSpace.lg),
            Text(
              l10n.docBookmarkColor,
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: BestSpace.sm),
            _colorChoiceRow(
              selected: _color,
              onSelected: (int value) => setState(() => _color = value),
              l10n: l10n,
              keyPrefix: 'doc-bookmark-color',
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('doc-bookmark-save'),
          onPressed: _submit,
          child: Text(l10n.save),
        ),
      ],
    );
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    final name = _name.text.trim();
    Navigator.of(context).pop(
      BookmarkDraft(
        name: name.isEmpty ? l10n.docBookmarkDefaultName : name,
        color: _color,
      ),
    );
  }
}

Future<BookmarkDraft?> showBookmarkEditorDialog(
  BuildContext context, {
  String initialName = '',
  int initialColor = kBookmarkColorOrange,
}) {
  return showDialog<BookmarkDraft>(
    context: context,
    builder: (BuildContext _) => _BookmarkEditorDialog(
      initialName: initialName,
      initialColor: initialColor,
    ),
  );
}

class _NoteEditorDialog extends StatefulWidget {
  const _NoteEditorDialog({
    required this.title,
    required this.initialQuote,
    required this.initialText,
    required this.initialColor,
    required this.allowEmptyText,
  });

  final String title;
  final String initialQuote;
  final String initialText;
  final int initialColor;
  final bool allowEmptyText;

  @override
  State<_NoteEditorDialog> createState() => _NoteEditorDialogState();
}

class _NoteEditorDialogState extends State<_NoteEditorDialog> {
  late final TextEditingController _text;
  late int _color;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: widget.initialText);
    _color = kBookmarkColorValues.contains(widget.initialColor)
        ? widget.initialColor
        : kBookmarkColorValues.first;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _canSave =>
      widget.allowEmptyText ||
      widget.initialQuote.trim().isNotEmpty ||
      _text.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (widget.initialQuote.trim().isNotEmpty) ...<Widget>[
              Text(
                l10n.docNoteQuoteLabel,
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: BestSpace.xs),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(BestSpace.sm),
                decoration: BoxDecoration(
                  color: Color(_color).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(BestRadius.sm),
                ),
                child: Text(
                  widget.initialQuote.trim(),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: BestSpace.md),
            ],
            TextField(
              key: const ValueKey('doc-note-text'),
              controller: _text,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: l10n.docNoteText,
                hintText: l10n.docNoteHint,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: BestSpace.lg),
            Text(
              l10n.docBookmarkColor,
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: BestSpace.xs),
            _colorChoiceRow(
              selected: _color,
              onSelected: (int value) => setState(() => _color = value),
              l10n: l10n,
              keyPrefix: 'doc-note-color',
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('doc-note-save'),
          onPressed: _canSave
              ? () => Navigator.of(context).pop(
                    NoteDraft(text: _text.text.trim(), color: _color),
                  )
              : null,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

Future<NoteDraft?> showNoteEditorDialog(
  BuildContext context, {
  required String title,
  String initialQuote = '',
  String initialText = '',
  int initialColor = kBookmarkColorAmber,
  bool allowEmptyText = false,
}) {
  return showDialog<NoteDraft>(
    context: context,
    builder: (BuildContext _) => _NoteEditorDialog(
      title: title,
      initialQuote: initialQuote,
      initialText: initialText,
      initialColor: initialColor,
      allowEmptyText: allowEmptyText,
    ),
  );
}

// ---------------------------------------------------------------------------
// Unified bookmarks panel
// ---------------------------------------------------------------------------

class _BookmarkPanelSheet extends StatefulWidget {
  const _BookmarkPanelSheet({
    required this.bookmarks,
    required this.subtitleOf,
    required this.onJump,
    required this.onDelete,
    required this.onAdd,
    required this.onEdit,
  });

  final List<DocumentBookmark> bookmarks;
  final String Function(DocumentBookmark) subtitleOf;
  final ValueChanged<DocumentBookmark> onJump;
  final Future<List<DocumentBookmark>> Function(DocumentBookmark) onDelete;
  final Future<List<DocumentBookmark>> Function() onAdd;
  final Future<List<DocumentBookmark>> Function(DocumentBookmark) onEdit;

  @override
  State<_BookmarkPanelSheet> createState() => _BookmarkPanelSheetState();
}

class _BookmarkPanelSheetState extends State<_BookmarkPanelSheet> {
  late List<DocumentBookmark> _items;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _items = List<DocumentBookmark>.of(widget.bookmarks);
  }

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _busy = true);
    final next = await widget.onAdd();
    if (!mounted) return;
    setState(() {
      _items = next;
      _busy = false;
    });
  }

  Future<void> _delete(DocumentBookmark bookmark) async {
    if (_busy) return;
    setState(() => _busy = true);
    final next = await widget.onDelete(bookmark);
    if (!mounted) return;
    setState(() {
      _items = next;
      _busy = false;
    });
  }

  Future<void> _edit(DocumentBookmark bookmark) async {
    if (_busy) return;
    setState(() => _busy = true);
    final next = await widget.onEdit(bookmark);
    if (!mounted) return;
    setState(() {
      _items = next;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                BestSpace.xl,
                BestSpace.sm,
                BestSpace.lg,
                BestSpace.sm,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      l10n.docBookmarks,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('doc-bookmark-panel-add'),
                    onPressed: _busy ? null : _add,
                    icon: const Icon(Icons.bookmark_add_outlined, size: 19),
                    label: Text(l10n.add),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(BestSpace.xl),
                        child: Text(
                          l10n.docBookmarksEmpty,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        vertical: BestSpace.sm,
                      ),
                      itemCount: _items.length,
                      separatorBuilder: (BuildContext _, int _) =>
                          const Divider(height: 1, indent: BestSpace.xl),
                      itemBuilder: (BuildContext _, int index) {
                        final bookmark = _items[index];
                        final color = Color(bookmark.color);
                        return ListTile(
                          key: ValueKey<String>('doc-bookmark-${bookmark.id}'),
                          leading: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          title: Text(
                            bookmark.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            widget.subtitleOf(bookmark),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () {
                            Navigator.of(context).pop();
                            widget.onJump(bookmark);
                          },
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                tooltip: l10n.docBookmarkColor,
                                onPressed: _busy ? null : () => _edit(bookmark),
                                icon: const Icon(Icons.palette_outlined),
                              ),
                              IconButton(
                                key: ValueKey<String>(
                                  'doc-bookmark-delete-${bookmark.id}',
                                ),
                                tooltip: l10n.delete,
                                onPressed: _busy ? null : () => _delete(bookmark),
                                icon: const Icon(Icons.delete_outline_rounded),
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

Future<void> showBookmarkPanel(
  BuildContext context, {
  required List<DocumentBookmark> bookmarks,
  required String Function(DocumentBookmark) subtitleOf,
  required ValueChanged<DocumentBookmark> onJump,
  required Future<List<DocumentBookmark>> Function(DocumentBookmark) onDelete,
  required Future<List<DocumentBookmark>> Function() onAdd,
  required Future<List<DocumentBookmark>> Function(DocumentBookmark) onEdit,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext _) => _BookmarkPanelSheet(
      bookmarks: bookmarks,
      subtitleOf: subtitleOf,
      onJump: onJump,
      onDelete: onDelete,
      onAdd: onAdd,
      onEdit: onEdit,
    ),
  );
}

// ---------------------------------------------------------------------------
// Unified highlights / notes panel
// ---------------------------------------------------------------------------

class _NotesPanelSheet extends StatefulWidget {
  const _NotesPanelSheet({
    required this.notes,
    required this.subtitleOf,
    required this.onJump,
    required this.onDelete,
    required this.onAdd,
    required this.onEdit,
  });

  final List<DocumentNote> notes;
  final String Function(DocumentNote) subtitleOf;
  final ValueChanged<DocumentNote> onJump;
  final Future<List<DocumentNote>> Function(DocumentNote) onDelete;
  final Future<List<DocumentNote>> Function() onAdd;
  final Future<List<DocumentNote>> Function(DocumentNote) onEdit;

  @override
  State<_NotesPanelSheet> createState() => _NotesPanelSheetState();
}

class _NotesPanelSheetState extends State<_NotesPanelSheet> {
  late List<DocumentNote> _items;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _items = List<DocumentNote>.of(widget.notes);
  }

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _busy = true);
    final next = await widget.onAdd();
    if (!mounted) return;
    setState(() {
      _items = next;
      _busy = false;
    });
  }

  Future<void> _delete(DocumentNote note) async {
    if (_busy) return;
    setState(() => _busy = true);
    final next = await widget.onDelete(note);
    if (!mounted) return;
    setState(() {
      _items = next;
      _busy = false;
    });
  }

  Future<void> _edit(DocumentNote note) async {
    if (_busy) return;
    setState(() => _busy = true);
    final next = await widget.onEdit(note);
    if (!mounted) return;
    setState(() {
      _items = next;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                BestSpace.xl,
                BestSpace.sm,
                BestSpace.lg,
                BestSpace.sm,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      l10n.docNotes,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('doc-notes-panel-add'),
                    onPressed: _busy ? null : _add,
                    icon: const Icon(Icons.note_add_outlined, size: 19),
                    label: Text(l10n.add),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(BestSpace.xl),
                        child: Text(
                          l10n.docNotesEmpty,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        vertical: BestSpace.sm,
                      ),
                      itemCount: _items.length,
                      separatorBuilder: (BuildContext _, int _) =>
                          const Divider(height: 1, indent: BestSpace.xl),
                      itemBuilder: (BuildContext _, int index) {
                        final note = _items[index];
                        final color = Color(note.color);
                        return ListTile(
                          key: ValueKey<String>('doc-note-${note.id}'),
                          leading: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          title: Text(
                            widget.subtitleOf(note),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            note.text.trim().isEmpty
                                ? note.quote.trim()
                                : (note.quote.trim().isEmpty
                                    ? note.text.trim()
                                    : '${note.quote.trim()}\n${note.text.trim()}'),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () {
                            Navigator.of(context).pop();
                            widget.onJump(note);
                          },
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                tooltip: l10n.docNoteEdit,
                                onPressed: _busy ? null : () => _edit(note),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              IconButton(
                                key: ValueKey<String>(
                                  'doc-note-delete-${note.id}',
                                ),
                                tooltip: l10n.delete,
                                onPressed: _busy ? null : () => _delete(note),
                                icon: const Icon(Icons.delete_outline_rounded),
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

Future<void> showNotesPanel(
  BuildContext context, {
  required List<DocumentNote> notes,
  required String Function(DocumentNote) subtitleOf,
  required ValueChanged<DocumentNote> onJump,
  required Future<List<DocumentNote>> Function(DocumentNote) onDelete,
  required Future<List<DocumentNote>> Function() onAdd,
  required Future<List<DocumentNote>> Function(DocumentNote) onEdit,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext _) => _NotesPanelSheet(
      notes: notes,
      subtitleOf: subtitleOf,
      onJump: onJump,
      onDelete: onDelete,
      onAdd: onAdd,
      onEdit: onEdit,
    ),
  );
}

// ---------------------------------------------------------------------------
// Export chooser + result dialog
// ---------------------------------------------------------------------------

enum DocExportAction { notesMarkdown, notesHtml, notesJson, pdf, images }

class DocExportRequest {
  const DocExportRequest({required this.action, this.wholeBook = true});

  final DocExportAction action;
  final bool wholeBook;
}

class _ExportSheet extends StatefulWidget {
  const _ExportSheet({
    required this.supportsScope,
    required this.hasNotes,
  });

  final bool supportsScope;
  final bool hasNotes;

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  bool _wholeBook = true;

  void _pick(DocExportAction action) {
    Navigator.of(context).pop(
      DocExportRequest(action: action, wholeBook: _wholeBook),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          BestSpace.xl,
          0,
          BestSpace.xl,
          BestSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l10n.docExportTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: BestSpace.md),
            if (widget.supportsScope) ...<Widget>[
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: <ButtonSegment<bool>>[
                  ButtonSegment<bool>(
                    value: true,
                    label: Text(l10n.docExportScopeBook),
                  ),
                  ButtonSegment<bool>(
                    value: false,
                    label: Text(l10n.docExportScopeChapter),
                  ),
                ],
                selected: <bool>{_wholeBook},
                onSelectionChanged: (Set<bool> selection) {
                  if (selection.isEmpty) return;
                  setState(() => _wholeBook = selection.first);
                },
              ),
              const SizedBox(height: BestSpace.lg),
            ],
            Text(
              l10n.docNotes,
              style: theme.textTheme.titleSmall,
            ),
            if (!widget.hasNotes)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: BestSpace.sm),
                child: Text(
                  l10n.docExportNotesEmpty,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            _exportTile(
              key: const ValueKey('doc-export-md'),
              icon: Icons.description_outlined,
              label: l10n.docExportNotesMarkdown,
              enabled: widget.hasNotes,
              onTap: () => _pick(DocExportAction.notesMarkdown),
            ),
            _exportTile(
              key: const ValueKey('doc-export-html'),
              icon: Icons.code_rounded,
              label: l10n.docExportNotesHtml,
              enabled: widget.hasNotes,
              onTap: () => _pick(DocExportAction.notesHtml),
            ),
            _exportTile(
              key: const ValueKey('doc-export-json'),
              icon: Icons.data_object_rounded,
              label: l10n.docExportNotesJson,
              enabled: widget.hasNotes,
              onTap: () => _pick(DocExportAction.notesJson),
            ),
            const Divider(height: BestSpace.xl),
            Text(
              l10n.docExportTitle,
              style: theme.textTheme.titleSmall,
            ),
            _exportTile(
              key: const ValueKey('doc-export-pdf'),
              icon: Icons.picture_as_pdf_outlined,
              label: l10n.docExportPdf,
              enabled: true,
              onTap: () => _pick(DocExportAction.pdf),
            ),
            _exportTile(
              key: const ValueKey('doc-export-images'),
              icon: Icons.collections_outlined,
              label: l10n.docExportImages,
              enabled: true,
              onTap: () => _pick(DocExportAction.images),
            ),
          ],
        ),
      ),
    );
  }

  Widget _exportTile({
    required Key key,
    required IconData icon,
    required String label,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return ListTile(
      key: key,
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(label),
      enabled: enabled,
      onTap: enabled ? onTap : null,
    );
  }
}

Future<DocExportRequest?> showDocumentExportSheet(
  BuildContext context, {
  required bool supportsScope,
  required bool hasNotes,
}) {
  return showModalBottomSheet<DocExportRequest>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext _) => _ExportSheet(
      supportsScope: supportsScope,
      hasNotes: hasNotes,
    ),
  );
}

String _mimeForPath(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.pdf')) return 'application/pdf';
  if (lower.endsWith('.json')) return 'application/json';
  if (lower.endsWith('.html') || lower.endsWith('.htm')) return 'text/html';
  if (lower.endsWith('.md')) return 'text/markdown';
  if (lower.endsWith('.zip')) return 'application/zip';
  return 'application/octet-stream';
}

Future<void> _shareFile(
  BuildContext context,
  String path,
  String title,
) async {
  final l10n = AppLocalizations.of(context);
  try {
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(path, mimeType: _mimeForPath(path))],
        title: title,
        subject: title,
      ),
    );
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.docExportFailed)));
  }
}

Future<void> showExportResultDialog(
  BuildContext context, {
  required ExportResult result,
  required String title,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) {
      final l10n = AppLocalizations.of(dialogContext);
      return AlertDialog(
        title: Text(l10n.docExportDone),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (result.truncated) ...<Widget>[
                Text(
                  l10n.docExportTruncated,
                  style: Theme.of(dialogContext).textTheme.bodySmall,
                ),
                const SizedBox(height: BestSpace.sm),
              ],
              if (result.pages > 0) ...<Widget>[
                Text('${l10n.docExportPagesLabel}: ${result.pages}'),
                const SizedBox(height: BestSpace.sm),
              ],
              Text(
                l10n.docDetailPath,
                style: Theme.of(dialogContext).textTheme.labelLarge,
              ),
              const SizedBox(height: BestSpace.xs),
              SelectableText(
                result.path,
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: result.path));
              if (!dialogContext.mounted) return;
              ScaffoldMessenger.of(dialogContext)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(content: Text(l10n.docPathCopied)),
                );
            },
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: Text(l10n.docCopyPath),
          ),
          TextButton.icon(
            onPressed: () => _shareFile(dialogContext, result.path, title),
            icon: const Icon(Icons.ios_share_rounded, size: 18),
            label: Text(l10n.docShare),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.docClose),
          ),
        ],
      );
    },
  );
}

/// Runs an export task behind a modal progress dialog, then shows the saved
/// file result (or a localized failure message).
Future<void> runDocumentExport(
  BuildContext context, {
  required String title,
  required Future<ExportResult> Function() task,
}) async {
  final l10n = AppLocalizations.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext dialogContext) {
      final dialogL10n = AppLocalizations.of(dialogContext);
      return PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: <Widget>[
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              const SizedBox(width: BestSpace.md),
              Expanded(child: Text(dialogL10n.docExportTitle)),
            ],
          ),
        ),
      );
    },
  );
  ExportResult? result;
  try {
    result = await task();
  } catch (_) {
    result = null;
  }
  if (!context.mounted) return;
  navigator.pop();
  if (result == null) {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.docExportFailed)));
    return;
  }
  await showExportResultDialog(context, result: result, title: title);
}

// ---------------------------------------------------------------------------
// Archive repair report dialog
// ---------------------------------------------------------------------------

String archiveIssueLabel(AppLocalizations l10n, String issue) {
  return switch (issue) {
    ArchiveIssue.missingEnd => l10n.docRepairIssueMissingEnd,
    ArchiveIssue.badDirectory => l10n.docRepairIssueBadDirectory,
    ArchiveIssue.badEntry => l10n.docRepairIssueBadEntry,
    ArchiveIssue.badData => l10n.docRepairIssueBadData,
    ArchiveIssue.encrypted => l10n.docRepairIssueEncrypted,
    ArchiveIssue.unsupported => l10n.docRepairIssueUnsupported,
    ArchiveIssue.missingMimetype => l10n.docRepairIssueMissingMimetype,
    ArchiveIssue.missingContainer => l10n.docRepairIssueMissingContainer,
    ArchiveIssue.missingOpf => l10n.docRepairIssueMissingOpf,
    ArchiveIssue.rebuilt => l10n.docRepairIssueRebuilt,
    ArchiveIssue.noEntries => l10n.docRepairIssueNoEntries,
    ArchiveIssue.truncated => l10n.docRepairIssueTruncated,
    ArchiveIssue.noImages => l10n.docRepairIssueNoImages,
    ArchiveIssue.writeFailed => l10n.docRepairIssueWriteFailed,
    ArchiveIssue.badName => l10n.docRepairIssueBadName,
    _ => l10n.docRepairReport,
  };
}

Future<void> showRepairReportDialog(
  BuildContext context, {
  required ArchiveRepairReport report,
  VoidCallback? onOpenRepaired,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) {
      final l10n = AppLocalizations.of(dialogContext);
      final theme = Theme.of(dialogContext);
      final title = report.healthy
          ? l10n.docRepairHealthy
          : report.repaired
              ? l10n.docRepairDone
              : l10n.docRepairFailed;
      final issues = <String>[
        for (final String issue in report.issues)
          archiveIssueLabel(l10n, issue),
      ];
      return AlertDialog(
        key: const ValueKey('doc-repair-report'),
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('${l10n.docRepairEntries}: ${report.recoveredEntries}'),
              if (report.skippedEntries > 0)
                Text('${l10n.docRepairSkipped}: ${report.skippedEntries}'),
              if (issues.isNotEmpty) ...<Widget>[
                const SizedBox(height: BestSpace.sm),
                Text(
                  l10n.docRepairIssues,
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: BestSpace.xs),
                for (final String issue in issues)
                  Padding(
                    padding: const EdgeInsets.only(bottom: BestSpace.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text('•  '),
                        Expanded(
                          child: Text(
                            issue,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              if (report.outputPath != null) ...<Widget>[
                const SizedBox(height: BestSpace.sm),
                Text(
                  l10n.docRepairOutput,
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: BestSpace.xs),
                SelectableText(
                  report.outputPath!,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        actions: <Widget>[
          if (report.repaired &&
              report.outputPath != null &&
              onOpenRepaired != null)
            FilledButton(
              key: const ValueKey('doc-repair-open'),
              onPressed: () {
                Navigator.of(dialogContext).pop();
                onOpenRepaired();
              },
              child: Text(l10n.docRepairOpen),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(
              report.repaired ? l10n.docClose : l10n.cancel,
            ),
          ),
        ],
      );
    },
  );
}

// ---------------------------------------------------------------------------
// Library backup (M70)
// ---------------------------------------------------------------------------

Future<String?> showLibraryBackupMenu(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      final l10n = AppLocalizations.of(sheetContext);
      final theme = Theme.of(sheetContext);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            BestSpace.xl,
            0,
            BestSpace.xl,
            BestSpace.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(l10n.docBackup, style: theme.textTheme.titleLarge),
              const SizedBox(height: BestSpace.xs),
              Text(
                l10n.docBackupExportNote,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: BestSpace.md),
              ListTile(
                key: const ValueKey('doc-backup-export'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.file_upload_outlined),
                title: Text(l10n.docBackupExport),
                onTap: () => Navigator.of(sheetContext).pop('export'),
              ),
              ListTile(
                key: const ValueKey('doc-backup-import'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.file_download_outlined),
                title: Text(l10n.docBackupImport),
                subtitle: Text(l10n.docBackupMergeNote),
                onTap: () => Navigator.of(sheetContext).pop('import'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> exportLibraryBackup(
  BuildContext context,
  DocumentRepository repo,
) async {
  final l10n = AppLocalizations.of(context);
  if (!repo.hasBackupContent) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.docBackupEmpty)));
    return;
  }
  try {
    final json = repo.exportBackupJson();
    final file = await writeLibraryBackupFile(json);
    if (!context.mounted) return;
    await showExportResultDialog(
      context,
      result: ExportResult(path: file.path, pages: 0),
      title: l10n.docBackup,
    );
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.docExportFailed)));
  }
}

class _BackupImportDialog extends StatefulWidget {
  const _BackupImportDialog({required this.repo, required this.onChanged});

  final DocumentRepository repo;
  final VoidCallback onChanged;

  @override
  State<_BackupImportDialog> createState() => _BackupImportDialogState();
}

class _BackupImportDialogState extends State<_BackupImportDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    try {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text;
      if (text != null && text.trim().isNotEmpty && mounted) {
        _controller.text = text;
        setState(() {});
      }
    } catch (_) {}
  }

  Future<void> _restore() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final raw = _controller.text.trim();
    if (raw.isEmpty) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.docBackupInvalid)));
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await widget.repo.importBackupJson(raw);
      if (!mounted) return;
      widget.onChanged();
      Navigator.of(context).pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '${l10n.docBackupImported} ${l10n.docShelfCount}: '
              '${result.documents} · ${l10n.docBookmarks}: '
              '${result.bookmarks} · ${l10n.docNotes}: ${result.notes}',
            ),
          ),
        );
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.docBackupInvalid)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(l10n.docBackupImport),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(l10n.docBackupMergeNote, style: theme.textTheme.bodySmall),
            const SizedBox(height: BestSpace.md),
            TextField(
              key: const ValueKey('doc-backup-import-field'),
              controller: _controller,
              minLines: 4,
              maxLines: 8,
              style: theme.textTheme.bodySmall,
              decoration: InputDecoration(
                hintText: l10n.docBackupPasteHint,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: BestSpace.sm),
            OutlinedButton.icon(
              key: const ValueKey('doc-backup-paste'),
              onPressed: _busy ? null : _paste,
              icon: const Icon(Icons.content_paste_rounded, size: 18),
              label: Text(l10n.docBackupPaste),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('doc-backup-restore'),
          onPressed: _busy ? null : _restore,
          child: Text(l10n.docBackupRestore),
        ),
      ],
    );
  }
}

Future<void> showLibraryBackupImportDialog(
  BuildContext context, {
  required DocumentRepository repo,
  required VoidCallback onChanged,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext _) =>
        _BackupImportDialog(repo: repo, onChanged: onChanged),
  );
}

Future<bool> showDocumentConfirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      final l10n = AppLocalizations.of(dialogContext);
      return AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('doc-confirm-action'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result == true;
}
