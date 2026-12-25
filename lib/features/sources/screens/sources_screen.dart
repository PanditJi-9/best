import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/services/engine_interfaces.dart';
import '../../series/series_detail_screen.dart';
import '../adapters/local_cbz_importer.dart';
import '../adapters/source_pack.dart';
import '../adapters/suwayomi_source.dart';
import '../models/catalog_models.dart';

/// Real Sources Manager persisted in SQLite:
/// - Built-in MangaDex API
/// - Local CBZ/ZIP via Android SAF
/// - User-added Suwayomi Servers & JSON Source Packs
class SourcesScreen extends ConsumerStatefulWidget {
  const SourcesScreen({super.key});

  @override
  ConsumerState<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends ConsumerState<SourcesScreen> {
  List<CustomSourceRecord> _customSources = const <CustomSourceRecord>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final List<CustomSourceRecord> list = await ref
        .read(libraryRepositoryProvider)
        .listCustomSources();
    if (!mounted) return;
    setState(() {
      _customSources = list;
      _loading = false;
    });
  }

  Future<void> _addSourceDialog(String kind) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController urlCtrl = TextEditingController();
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(
          kind == 'suwayomi'
              ? (l10n.isArabic ? 'إضافة خادم Suwayomi' : 'Add Suwayomi Server')
              : (l10n.isArabic
                    ? 'إضافة رابط Source Pack (JSON)'
                    : 'Add JSON Source Pack'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                labelText: l10n.isArabic ? 'الاسم' : 'Name',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: urlCtrl,
              decoration: InputDecoration(
                labelText: kind == 'suwayomi'
                    ? 'http://127.0.0.1:4567'
                    : 'https://example.com/catalog.json',
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.isArabic ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.isArabic ? 'حفظ' : 'Save'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final String url = urlCtrl.text.trim();
    if (url.isEmpty) return;
    final int now = DateTime.now().millisecondsSinceEpoch;
    await ref
        .read(libraryRepositoryProvider)
        .upsertCustomSource(
          CustomSourceRecord(
            id: '$kind:$now',
            kind: kind,
            name: nameCtrl.text.trim().isEmpty
                ? (kind == 'suwayomi' ? 'Suwayomi Server' : 'Source Pack')
                : nameCtrl.text.trim(),
            url: url,
            addedAtMs: now,
          ),
        );
    await _load();
  }

  Future<void> _openCustomSource(CustomSourceRecord source) async {
    try {
      List<MangaSeries> items = const <MangaSeries>[];
      if (source.kind == 'source_pack') {
        items = await SourcePackAdapter(
          packId: source.id,
          manifestUrl: source.url,
          client: ref.read(httpClientProvider),
        ).fetchCatalog();
      } else {
        final SuwayomiSource client = SuwayomiSource(
          baseUrl: source.url,
          client: ref.read(httpClientProvider),
        );
        final List<Map<String, String>> srcs = await client.listSources();
        if (srcs.isNotEmpty) {
          items = await client.browseSource(srcs.first['id']!);
        }
      }
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => Scaffold(
            appBar: AppBar(title: Text(source.name)),
            body: ListView.builder(
              itemCount: items.length,
              itemBuilder: (BuildContext ctx, int i) {
                final MangaSeries s = items[i];
                return ListTile(
                  title: Text(s.title),
                  onTap: () => Navigator.of(ctx).push<void>(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) =>
                          SeriesDetailScreen(series: s),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.isArabic ? 'إدارة المصادر' : 'Manage Sources'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            child: ListTile(
              leading: const Icon(Icons.public),
              title: const Text('MangaDex (Built-in)'),
              subtitle: const Text('https://api.mangadex.org • AR / EN'),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.folder_zip_outlined),
              title: Text(
                l10n.isArabic
                    ? 'استيراد أرشيف محلي (CBZ / ZIP)'
                    : 'Import Local Archive (CBZ / ZIP)',
              ),
              subtitle: Text(
                l10n.isArabic ? 'عبر Android SAF' : 'Via Android SAF picker',
              ),
              onTap: () async {
                final MangaSeries? s = await LocalCbzImporter.pickAndImportCbz(
                  ref.read(libraryRepositoryProvider),
                );
                if (s != null && mounted) {
                  ref.read(libraryVersionProvider.notifier).state++;
                  await Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) =>
                          SeriesDetailScreen(series: s),
                    ),
                  );
                }
              },
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              FilledButton.icon(
                onPressed: () => _addSourceDialog('suwayomi'),
                icon: const Icon(Icons.add),
                label: Text(l10n.isArabic ? 'إضافة Suwayomi' : 'Add Suwayomi'),
              ),
              OutlinedButton.icon(
                onPressed: () => _addSourceDialog('source_pack'),
                icon: const Icon(Icons.add_link),
                label: Text(
                  l10n.isArabic ? 'إضافة Source Pack' : 'Add Source Pack',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else
            ..._customSources.map(
              (CustomSourceRecord src) => Card(
                child: ListTile(
                  leading: Icon(
                    src.kind == 'suwayomi' ? Icons.dns : Icons.extension,
                  ),
                  title: Text(src.name),
                  subtitle: Text(src.url),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await ref
                          .read(libraryRepositoryProvider)
                          .deleteCustomSource(src.id);
                      await _load();
                    },
                  ),
                  onTap: () => _openCustomSource(src),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
