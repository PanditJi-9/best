import 'dart:async';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import 'document_models.dart';
import 'document_opener.dart';
import 'document_store.dart';

/// Opens [documents] in a multi-document tab screen. Each open reader keeps
/// its own state alive inside an [IndexedStack].
Future<void> openDocumentsInTabs(
  BuildContext context, {
  required List<LocalDocument> documents,
  int initialIndex = 0,
  bool replace = false,
}) async {
  if (documents.isEmpty) return;
  final route = MaterialPageRoute<void>(
    builder: (BuildContext _) => DocumentTabsScreen(
      documents: documents,
      initialIndex: initialIndex,
    ),
  );
  if (replace) {
    await Navigator.of(context).pushReplacement<void, void>(route);
  } else {
    await Navigator.of(context).push<void>(route);
  }
}

/// Up to 8 local books open side by side, preserving each reader's position
/// and scroll state while switching tabs.
class DocumentTabsScreen extends StatefulWidget {
  const DocumentTabsScreen({
    super.key,
    required this.documents,
    this.initialIndex = 0,
  });

  final List<LocalDocument> documents;
  final int initialIndex;

  @override
  State<DocumentTabsScreen> createState() => _DocumentTabsScreenState();
}

class _DocumentTabsScreenState extends State<DocumentTabsScreen> {
  static const int _maxTabs = 8;

  final Map<String, Widget> _readers = <String, Widget>{};
  late List<LocalDocument> _tabs;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _tabs = List<LocalDocument>.of(widget.documents);
    if (_tabs.length > _maxTabs) _tabs = _tabs.take(_maxTabs).toList();
    if (_tabs.isNotEmpty) {
      _current = widget.initialIndex.clamp(0, _tabs.length - 1).toInt();
      for (final doc in _tabs) {
        _readers[doc.id] = buildDocumentReader(doc, showTabsAction: false);
      }
    }
  }

  IconData _kindIcon(LocalDocKind kind) => switch (kind) {
        LocalDocKind.epub => Icons.menu_book_rounded,
        LocalDocKind.cbz => Icons.photo_library_outlined,
        LocalDocKind.txt => Icons.article_outlined,
      };

  void _select(int index) {
    if (index < 0 || index >= _tabs.length || index == _current) return;
    setState(() => _current = index);
  }

  void _close(int index) {
    if (index < 0 || index >= _tabs.length) return;
    if (_tabs.length <= 1) {
      Navigator.of(context).maybePop();
      return;
    }
    final doc = _tabs[index];
    setState(() {
      _tabs.removeAt(index);
      _readers.remove(doc.id);
      if (index < _current) _current--;
      if (_current >= _tabs.length) _current = _tabs.length - 1;
    });
  }

  Future<void> _addTab() async {
    final l10n = AppLocalizations.of(context);
    if (_tabs.length >= _maxTabs) {
      _snack(l10n.docTabsLimit);
      return;
    }
    final repo = await DocumentRepository.load();
    if (!mounted) return;
    final openIds = _tabs.map((LocalDocument d) => d.id).toSet();
    final candidates = repo.documents
        .where((LocalDocument d) => !openIds.contains(d.id))
        .toList();
    if (candidates.isEmpty) {
      _snack(AppLocalizations.of(context).docTabsEmpty);
      return;
    }
    final picked = await showModalBottomSheet<LocalDocument>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        final sheetL10n = AppLocalizations.of(sheetContext);
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    BestSpace.xl,
                    BestSpace.sm,
                    BestSpace.xl,
                    BestSpace.sm,
                  ),
                  child: Text(
                    sheetL10n.docTabsAdd,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: candidates.length,
                    itemBuilder: (BuildContext _, int index) {
                      final doc = candidates[index];
                      return ListTile(
                        key: ValueKey<String>('doc-tab-candidate-${doc.id}'),
                        leading: Icon(_kindIcon(doc.kind)),
                        title: Text(
                          doc.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          documentKindLabel(sheetL10n, doc.kind),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => Navigator.of(sheetContext).pop(doc),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    final reader = buildDocumentReader(picked, showTabsAction: false);
    setState(() {
      _readers[picked.id] = reader;
      _tabs.add(picked);
      _current = _tabs.length - 1;
    });
  }

  void _snack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            Container(
              height: 56,
              color: theme.colorScheme.surfaceContainerLow,
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: BestSpace.sm,
                      ),
                      itemCount: _tabs.length,
                      separatorBuilder: (BuildContext _, int _) =>
                          const SizedBox(width: BestSpace.xs),
                      itemBuilder: (BuildContext _, int index) {
                        final doc = _tabs[index];
                        final selected = index == _current;
                        return Center(
                          child: Material(
                            color: selected
                                ? theme.colorScheme.secondaryContainer
                                : theme.colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(
                              BestRadius.pill,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                InkWell(
                                  key: ValueKey<String>('doc-tab-$index'),
                                  borderRadius: BorderRadius.circular(
                                    BestRadius.pill,
                                  ),
                                  onTap: () => _select(index),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minHeight: 48,
                                      maxWidth: 168,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: BestSpace.md,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          Icon(_kindIcon(doc.kind), size: 16),
                                          const SizedBox(width: BestSpace.xs),
                                          Flexible(
                                            child: Text(
                                              doc.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme
                                                  .textTheme.labelLarge,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                InkWell(
                                  key: ValueKey<String>(
                                    'doc-tab-close-$index',
                                  ),
                                  customBorder: const CircleBorder(),
                                  onTap: () => _close(index),
                                  child: Semantics(
                                    button: true,
                                    label: l10n.docTabsClose,
                                    child: const SizedBox(
                                      width: 40,
                                      height: 48,
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('doc-tab-add'),
                    tooltip: l10n.docTabsAdd,
                    onPressed: () => unawaited(_addTab()),
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _tabs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(BestSpace.xl),
                        child: Text(
                          l10n.docTabsEmpty,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : IndexedStack(
                      index: _current,
                      children: <Widget>[
                        for (final doc in _tabs)
                          KeyedSubtree(
                            key: ValueKey<String>('doc-tab-page-${doc.id}'),
                            child: _readers[doc.id] ??
                                const SizedBox.shrink(),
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
