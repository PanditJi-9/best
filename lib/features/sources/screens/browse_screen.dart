import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../core/providers/app_providers.dart';
import '../../reader/widgets/cached_manga_image.dart';
import '../../series/series_detail_screen.dart';
import '../adapters/local_cbz_importer.dart';
import '../models/catalog_models.dart';
import 'sources_screen.dart';

enum _BrowseFeed { curated, popular, latest, topRated }

/// Real Browse screen backed by live `api.mangadex.org` + `assets/curated.json`
/// + real Local CBZ/ZIP SAF importer + Manage Sources (Suwayomi / JSON Packs).
class BrowseScreen extends ConsumerStatefulWidget {
  const BrowseScreen({super.key});

  @override
  ConsumerState<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends ConsumerState<BrowseScreen> {
  final TextEditingController _searchController = TextEditingController();
  _BrowseFeed _feed = _BrowseFeed.popular;
  String _langMode = 'both'; // 'ar' | 'en' | 'both'
  bool _loading = false;
  String? _error;
  List<MangaSeries> _results = const <MangaSeries>[];

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<String> get _languages => switch (_langMode) {
    'ar' => const <String>['ar'],
    'en' => const <String>['en'],
    _ => const <String>['ar', 'en'],
  };

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final src = ref.read(mangaDexSourceProvider);
      final String q = _searchController.text.trim();
      final List<MangaSeries> data;
      if (q.isNotEmpty) {
        data = await src.search(q, languages: _languages);
      } else {
        data = switch (_feed) {
          _BrowseFeed.curated => await src.curated(),
          _BrowseFeed.popular => await src.popular(languages: _languages),
          _BrowseFeed.latest => await src.latest(languages: _languages),
          _BrowseFeed.topRated => await src.topRated(languages: _languages),
        };
      }
      if (!mounted) return;
      setState(() {
        _results = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _importLocalCbz() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    try {
      final MangaSeries? imported = await LocalCbzImporter.pickAndImportCbz(
        ref.read(libraryRepositoryProvider),
      );
      if (imported == null || !mounted) return;
      ref.read(libraryVersionProvider.notifier).state++;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => SeriesDetailScreen(series: imported),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.isArabic ? 'تعذّر الاستيراد: $e' : 'Import failed: $e',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (String _) => _fetch(),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    hintText: l10n.isArabic
                        ? 'ابحث في MangaDex...'
                        : 'Search MangaDex...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: l10n.isArabic ? 'استيراد CBZ/ZIP' : 'Import CBZ/ZIP',
                onPressed: _importLocalCbz,
                icon: const Icon(Icons.folder_zip_outlined),
              ),
              const SizedBox(width: 6),
              IconButton.outlined(
                tooltip: l10n.isArabic ? 'إدارة المصادر' : 'Manage Sources',
                onPressed: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) => const SourcesScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.dns_outlined),
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: <Widget>[
              for (final (_BrowseFeed feed, String label)
                  in <(_BrowseFeed, String)>[
                    (
                      _BrowseFeed.popular,
                      l10n.isArabic ? 'الشائعة' : 'Popular',
                    ),
                    (_BrowseFeed.latest, l10n.isArabic ? 'الأحدث' : 'Latest'),
                    (
                      _BrowseFeed.topRated,
                      l10n.isArabic ? 'الأعلى' : 'Top Rated',
                    ),
                    (
                      _BrowseFeed.curated,
                      l10n.isArabic ? 'مختارات' : 'Curated',
                    ),
                  ]) ...<Widget>[
                ChoiceChip(
                  label: Text(label),
                  selected: _feed == feed,
                  onSelected: (bool _) {
                    setState(() => _feed = feed);
                    _searchController.clear();
                    _fetch();
                  },
                ),
                const SizedBox(width: 6),
              ],
              const SizedBox(width: 6),
              DropdownButton<String>(
                value: _langMode,
                underline: const SizedBox.shrink(),
                items: <DropdownMenuItem<String>>[
                  DropdownMenuItem<String>(
                    value: 'both',
                    child: Text(l10n.isArabic ? 'ع + EN' : 'AR + EN'),
                  ),
                  DropdownMenuItem<String>(
                    value: 'ar',
                    child: Text(l10n.isArabic ? 'العربية' : 'Arabic'),
                  ),
                  const DropdownMenuItem<String>(
                    value: 'en',
                    child: Text('English'),
                  ),
                ],
                onChanged: (String? v) {
                  if (v == null) return;
                  setState(() => _langMode = v);
                  _fetch();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(Icons.wifi_off_outlined, size: 42),
                        const SizedBox(height: 8),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _fetch,
                          icon: const Icon(Icons.refresh),
                          label: Text(
                            l10n.isArabic ? 'إعادة المحاولة' : 'Retry',
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 160,
                    childAspectRatio: 0.64,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: _results.length,
                  itemBuilder: (BuildContext context, int index) {
                    final MangaSeries item = _results[index];
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (BuildContext _) =>
                                SeriesDetailScreen(series: item),
                          ),
                        );
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: CachedMangaImage(
                                remoteUrl: item.coverUrl,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
