import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../native/best_rust_bridge.dart';

/// Native Android SAF archive picker (`MethodChannel('app.best/files')`)
/// supporting `.epub` Light Novels and `.cbz` / `.zip` manga archives via Rust `libbest_ffi.so`.
class LocalArchivePicker {
  const LocalArchivePicker._();

  static const MethodChannel _channel = MethodChannel('app.best/files');

  static Future<void> pickAndOpen(BuildContext context) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'pickArchive',
      );
      if (res == null || !context.mounted) return;
      final path = res['path']?.toString() ?? '';
      final name = res['name']?.toString() ?? 'Archive';
      if (path.isEmpty) return;

      final lower = name.toLowerCase();
      if (lower.endsWith('.epub')) {
        final vol = BestRustBridge.instance.parseEpub(path);
        if (!context.mounted) return;
        if (vol == null || vol.chapters.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isAr
                    ? 'تعذّر فتح ملف EPUB (المحرك الأصلي غير متاح أو الملف فارغ).'
                    : 'Could not parse EPUB archive.',
              ),
            ),
          );
          return;
        }
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => EpubReaderScreen(volume: vol),
          ),
        );
      } else {
        final info = BestRustBridge.instance.inspectCbz(path);
        if (!context.mounted) return;
        final title = info?.series ?? name;
        final count = info?.pageCount ?? 0;
        await showDialog<void>(
          context: context,
          builder: (BuildContext ctx) => AlertDialog(
            title: Text(title),
            content: Text(
              isAr
                  ? 'تم فحص الأرشيف بواسطة محرك Rust بنجاح!\nعدد الصفحات: $count'
                        '${info?.writer != null ? '\nالمؤلف: ${info!.writer}' : ''}'
                  : 'Verified by Rust core!\nPages: $count'
                        '${info?.writer != null ? '\nAuthor: ${info!.writer}' : ''}',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(isAr ? 'حسنًا' : 'OK'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}

/// Editorial Light Novel EPUB reader powered by Rust `best_novel`.
/// Supports Arabic RTL / LTR detection, Sepia / Paper / AMOLED themes, and font scaling.
class EpubReaderScreen extends StatefulWidget {
  const EpubReaderScreen({super.key, required this.volume});

  final RustEpubVolume volume;

  @override
  State<EpubReaderScreen> createState() => _EpubReaderScreenState();
}

enum _NovelTone { sepia, amoled, paper }

class _EpubReaderScreenState extends State<EpubReaderScreen> {
  int _chapterIndex = 0;
  double _fontSize = 18.0;
  _NovelTone _tone = _NovelTone.sepia;

  @override
  Widget build(BuildContext context) {
    final chapter = widget.volume.chapters[_chapterIndex];
    final (Color bg, Color fg) = switch (_tone) {
      _NovelTone.sepia => (const Color(0xFFF4ECDA), const Color(0xFF2B2115)),
      _NovelTone.amoled => (const Color(0xFF000000), const Color(0xFFEBE6DC)),
      _NovelTone.paper => (const Color(0xFFFFFFFF), const Color(0xFF181512)),
    };

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: fg,
        title: Text(
          chapter.title.isEmpty ? widget.volume.title : chapter.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.palette_outlined),
            onPressed: () {
              setState(() {
                _tone = _NovelTone
                    .values[(_tone.index + 1) % _NovelTone.values.length];
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.text_increase_rounded),
            onPressed: () =>
                setState(() => _fontSize = (_fontSize + 2).clamp(14, 30)),
          ),
          IconButton(
            icon: const Icon(Icons.text_decrease_rounded),
            onPressed: () =>
                setState(() => _fontSize = (_fontSize - 2).clamp(14, 30)),
          ),
        ],
      ),
      drawer: Drawer(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            DrawerHeader(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    widget.volume.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (widget.volume.author != null) Text(widget.volume.author!),
                ],
              ),
            ),
            for (var i = 0; i < widget.volume.chapters.length; i++)
              ListTile(
                selected: i == _chapterIndex,
                title: Text(
                  widget.volume.chapters[i].title.isEmpty
                      ? 'Chapter ${i + 1}'
                      : widget.volume.chapters[i].title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () {
                  setState(() => _chapterIndex = i);
                  Navigator.of(context).pop();
                },
              ),
          ],
        ),
      ),
      body: Directionality(
        textDirection: widget.volume.isRtl
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(
            BestSpace.xl,
            BestSpace.lg,
            BestSpace.xl,
            BestSpace.huge,
          ),
          itemCount: chapter.paragraphs.length,
          separatorBuilder: (BuildContext _, int _) =>
              const SizedBox(height: BestSpace.md),
          itemBuilder: (BuildContext _, int i) => SelectableText(
            chapter.paragraphs[i],
            style: TextStyle(
              color: fg,
              fontSize: _fontSize,
              height: widget.volume.isRtl ? 1.75 : 1.6,
            ),
          ),
        ),
      ),
    );
  }
}
