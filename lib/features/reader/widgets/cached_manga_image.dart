import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/services/engine_interfaces.dart';
import '../../sources/adapters/local_cbz_importer.dart';
import '../../sources/models/catalog_models.dart';

/// Shared image widget that renders real network pages via [PageImageCache]
/// (disk + RAM LRU), downloaded local files, or CBZ archive entries.
class CachedMangaImage extends ConsumerStatefulWidget {
  const CachedMangaImage({
    super.key,
    this.remoteUrl,
    this.localFilePath,
    this.archivePath,
    this.archiveEntryName,
    this.headers = const <String, String>{},
    this.fit = BoxFit.contain,
    this.onLoaded,
  });

  final String? remoteUrl;
  final String? localFilePath;
  final String? archivePath;
  final String? archiveEntryName;
  final Map<String, String> headers;
  final BoxFit fit;
  final void Function(Uint8List bytes, File? diskFile)? onLoaded;

  @override
  ConsumerState<CachedMangaImage> createState() => _CachedMangaImageState();
}

class _CachedMangaImageState extends ConsumerState<CachedMangaImage> {
  Uint8List? _bytes;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CachedMangaImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.remoteUrl != widget.remoteUrl ||
        oldWidget.localFilePath != widget.localFilePath ||
        oldWidget.archivePath != widget.archivePath ||
        oldWidget.archiveEntryName != widget.archiveEntryName) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });

    try {
      if (widget.localFilePath != null) {
        final File f = File(widget.localFilePath!);
        if (await f.exists()) {
          final Uint8List data = await f.readAsBytes();
          if (!mounted) return;
          setState(() {
            _bytes = data;
            _loading = false;
          });
          widget.onLoaded?.call(data, f);
          return;
        }
      }

      if (widget.archivePath != null && widget.archiveEntryName != null) {
        final Uint8List? data = await LocalCbzImporter.readArchiveEntryBytes(
          widget.archivePath!,
          widget.archiveEntryName!,
        );
        if (!mounted) return;
        if (data != null && data.isNotEmpty) {
          setState(() {
            _bytes = data;
            _loading = false;
          });
          widget.onLoaded?.call(data, null);
          return;
        }
      }

      if (widget.remoteUrl != null && widget.remoteUrl!.isNotEmpty) {
        final ImageCacheEngine cache = ref.read(pageImageCacheProvider);
        final Uint8List? mem = cache.memoryBytes(
          widget.remoteUrl!,
          headers: widget.headers,
        );
        if (mem != null && mem.isNotEmpty) {
          if (!mounted) return;
          setState(() {
            _bytes = mem;
            _loading = false;
          });
          widget.onLoaded?.call(mem, null);
          return;
        }
        final Uint8List? data = await cache.load(
          widget.remoteUrl!,
          headers: widget.headers,
        );
        if (!mounted) return;
        if (data != null && data.isNotEmpty) {
          setState(() {
            _bytes = data;
            _loading = false;
          });
          widget.onLoaded?.call(data, null);
          return;
        }
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_bytes != null) {
      return Image.memory(
        _bytes!,
        fit: widget.fit,
        gaplessPlayback: true,
        errorBuilder: (BuildContext _, Object _, StackTrace? _) => _errorBox(),
      );
    }
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_failed) {
      return _errorBox();
    }
    return const SizedBox.shrink();
  }

  Widget _errorBox() {
    return Center(
      child: IconButton(
        tooltip: 'Retry',
        onPressed: _load,
        icon: const Icon(Icons.refresh),
      ),
    );
  }
}

/// Helper to build a [CachedMangaImage] directly from a [ChapterPage].
CachedMangaImage pageToCachedImage(
  ChapterPage page, {
  BoxFit fit = BoxFit.contain,
}) {
  return CachedMangaImage(
    remoteUrl: page.remoteUrl,
    localFilePath: page.localFilePath,
    archivePath: page.archivePath,
    archiveEntryName: page.archiveEntryName,
    headers: page.headers,
    fit: fit,
  );
}
