import 'dart:async';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import '../native/best_rust_bridge.dart';
import '../screens/cbz_reader_screen.dart';
import '../screens/epub_reader_screen.dart';
import 'background_load.dart';
import 'document_models.dart';
import 'document_parsers.dart';

/// Localized label for a document kind.
String documentKindLabel(AppLocalizations l10n, LocalDocKind kind) {
  return switch (kind) {
    LocalDocKind.epub => l10n.docKindEpub,
    LocalDocKind.cbz => l10n.docKindCbz,
    LocalDocKind.txt => l10n.docKindTxt,
  };
}

/// Loads the readable volume for EPUB / TXT documents; CBZ returns null.
RustEpubVolume? loadVolumeForDocument(LocalDocument doc) {
  switch (doc.kind) {
    case LocalDocKind.epub:
      return openEpubVolume(doc.path, fallbackTitle: doc.title);
    case LocalDocKind.txt:
      return readTxtVolumeSync(doc.path, fallbackTitle: doc.title);
    case LocalDocKind.cbz:
      return null;
  }
}

/// Builds the reader screen for [doc], or a localized error screen when the
/// local file is missing or unreadable.
Widget buildDocumentReader(
  LocalDocument doc, {
  bool showTabsAction = true,
  RustEpubVolume? preloaded,
}) {
  switch (doc.kind) {
    case LocalDocKind.cbz:
      return CbzReaderScreen(
        filePath: doc.path,
        title: doc.title,
        showTabsAction: showTabsAction,
      );
    case LocalDocKind.epub:
      final volume = preloaded ?? loadVolumeForDocument(doc);
      if (volume != null && volume.chapters.isNotEmpty) {
        return EpubReaderScreen(
          volume: volume,
          sourcePath: doc.path,
          showTabsAction: showTabsAction,
        );
      }
      return _MissingDocumentScreen(document: doc);
    case LocalDocKind.txt:
      final volume = preloaded ?? loadVolumeForDocument(doc);
      if (volume != null && volume.chapters.isNotEmpty) {
        return EpubReaderScreen(
          volume: volume,
          sourcePath: doc.path,
          isPlainText: true,
          showTabsAction: showTabsAction,
        );
      }
      return _MissingDocumentScreen(document: doc);
  }
}

class _MissingDocumentScreen extends StatelessWidget {
  const _MissingDocumentScreen({required this.document});

  final LocalDocument document;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          document.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(BestSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.broken_image_outlined, size: 48),
              const SizedBox(height: BestSpace.md),
              Text(
                document.kind == LocalDocKind.txt
                    ? l10n.docTxtOpenFailed
                    : l10n.epubOpenFailed,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: BestSpace.sm),
              Text(l10n.sourceErrorBody, textAlign: TextAlign.center),
              const SizedBox(height: BestSpace.md),
              SelectableText(
                document.path,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pushes the reader for a bookshelf document.
Future<void> openDocument(BuildContext context, LocalDocument doc) async {
  RustEpubVolume? preloaded;
  if (doc.kind == LocalDocKind.txt) {
    preloaded = await readTxtVolume(doc.path, fallbackTitle: doc.title);
    if (!context.mounted) return;
  } else if (doc.kind == LocalDocKind.epub) {
    preloaded = await openEpubVolumeAsync(doc.path, fallbackTitle: doc.title);
    if (!context.mounted) return;
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext _) =>
          buildDocumentReader(doc, preloaded: preloaded),
    ),
  );
}

/// Opens a local EPUB / CBZ / TXT file path in the matching reader, or shows a
/// localized error message and returns false when it cannot be read.
Future<bool> openLocalPath(
  BuildContext context,
  String path, {
  String? title,
  bool replace = false,
}) async {
  final l10n = AppLocalizations.of(context);
  final kind = localDocKindFromPath(path);
  if (kind == null) {
    _snack(context, l10n.epubOpenFailed);
    return false;
  }
  final meta = await readLocalDocumentMetadataAsync(path, kind);
  if (!context.mounted) return false;
  final resolvedTitle = (title?.trim().isNotEmpty ?? false)
      ? title!.trim()
      : meta.title;
  Widget? reader;
  if (kind == LocalDocKind.epub) {
    final volume = await openEpubVolumeAsync(
      path,
      fallbackTitle: resolvedTitle,
    );
    if (!context.mounted) return false;
    if (volume == null || volume.chapters.isEmpty) {
      _snack(context, l10n.epubOpenFailed);
      return false;
    }
    reader = EpubReaderScreen(volume: volume, sourcePath: path);
  } else if (kind == LocalDocKind.txt) {
    final volume = await readTxtVolume(path, fallbackTitle: resolvedTitle);
    if (!context.mounted) return false;
    if (volume == null || volume.chapters.isEmpty) {
      _snack(context, l10n.docTxtOpenFailed);
      return false;
    }
    reader = EpubReaderScreen(
      volume: volume,
      sourcePath: path,
      isPlainText: true,
    );
  } else {
    final callerContext = context;
    final fileName = path.split('/').last;
    reader = CbzReaderScreen(
      filePath: path,
      title: (title?.trim().isNotEmpty ?? false)
          ? title!.trim()
          : (meta.title.trim().isNotEmpty ? meta.title : fileName),
      onPickAnother: () {
        if (callerContext.mounted) {
          unawaited(LocalArchivePicker.pickAndOpen(callerContext));
        }
      },
    );
  }
  final route = MaterialPageRoute<void>(builder: (BuildContext _) => reader!);
  if (replace) {
    await Navigator.of(context).pushReplacement<void, void>(route);
  } else {
    await Navigator.of(context).push<void>(route);
  }
  return true;
}

void _snack(BuildContext context, String message) {
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
