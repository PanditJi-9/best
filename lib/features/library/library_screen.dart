import 'package:flutter/material.dart';

import '../../app/l10n/app_localizations.dart';
import '../../modules/immersion_novel/immersion_hub_screen.dart';
import '../../modules/insights/insights_screen.dart';
import '../reader/widgets/reader_viewport.dart';
import '../sources/models/source_models.dart';
import '../sources/screens/sources_screen.dart';

enum LibraryFilter { all, following, completed, collections }

@immutable
class LibraryShelfItem {
  const LibraryShelfItem({
    required this.id,
    required this.title,
    required this.altTitle,
    required this.status,
    required this.unreadCount,
    required this.chapterCount,
    this.isCollection = false,
    this.hasGap = false,
    this.nextReleaseDays,
  });

  final String id;
  final String title;
  final String altTitle;
  final LibraryFilter status;
  final int unreadCount;
  final int chapterCount;
  final bool isCollection;
  final bool hasGap;
  final int? nextReleaseDays;
}

/// Phase 6 Library & Collections shelf with Arabic/English normalized search,
/// Merged/Tabbed collection toggle, and `.5`/gap indicators.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  LibraryFilter _filter = LibraryFilter.all;
  bool _mergedCollectionView = true;
  String _query = '';

  static const List<LibraryShelfItem> _items = <LibraryShelfItem>[
    LibraryShelfItem(
      id: 's1',
      title: 'أميرة الظلال',
      altTitle: 'Shadow Princess',
      status: LibraryFilter.following,
      unreadCount: 3,
      chapterCount: 42,
      hasGap: true,
      nextReleaseDays: 4,
    ),
    LibraryShelfItem(
      id: 's2',
      title: 'رحلة الشمال',
      altTitle: 'Northern Journey',
      status: LibraryFilter.following,
      unreadCount: 1,
      chapterCount: 18,
      nextReleaseDays: 7,
    ),
    LibraryShelfItem(
      id: 's3',
      title: 'المدينة الصامتة',
      altTitle: 'Silent City',
      status: LibraryFilter.completed,
      unreadCount: 0,
      chapterCount: 120,
      isCollection: true,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String normalizedQuery = normalizeSearchQuery(_query);

    final List<LibraryShelfItem> visible = _items
        .where((LibraryShelfItem item) {
          final bool matchesFilter = switch (_filter) {
            LibraryFilter.all => true,
            LibraryFilter.collections => item.isCollection,
            _ => item.status == _filter,
          };
          if (!matchesFilter) return false;
          if (normalizedQuery.isEmpty) return true;
          return normalizeSearchQuery(item.title).contains(normalizedQuery) ||
              normalizeSearchQuery(item.altTitle).contains(normalizedQuery);
        })
        .toList(growable: false);

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('library_search_field'),
                  onChanged: (String value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    hintText: l10n.isArabic
                        ? 'بحث ذكي (يدعم العربية بدون تشكيل)'
                        : 'Search library (Arabic/English)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: l10n.isArabic ? 'الإحصاءات والتقويم' : 'Insights',
                onPressed: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (BuildContext context) => const InsightsScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.insights_outlined),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: l10n.isArabic
                    ? 'التعلّم والروايات (EPUB)'
                    : 'Immersion & Novels',
                onPressed: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (BuildContext context) =>
                          const ImmersionNovelScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.auto_stories_outlined),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: l10n.isArabic ? 'المصادر الآمنة' : 'Safe Sources',
                onPressed: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (BuildContext context) => const SourcesScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.public_outlined),
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: <Widget>[
              ChoiceChip(
                label: Text(l10n.isArabic ? 'الكل' : 'All'),
                selected: _filter == LibraryFilter.all,
                onSelected: (bool _) =>
                    setState(() => _filter = LibraryFilter.all),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text(l10n.isArabic ? 'متابعة' : 'Following'),
                selected: _filter == LibraryFilter.following,
                onSelected: (bool _) =>
                    setState(() => _filter = LibraryFilter.following),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text(l10n.isArabic ? 'مكتمل' : 'Completed'),
                selected: _filter == LibraryFilter.completed,
                onSelected: (bool _) =>
                    setState(() => _filter = LibraryFilter.completed),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text(l10n.isArabic ? 'مجموعات' : 'Collections'),
                selected: _filter == LibraryFilter.collections,
                onSelected: (bool _) =>
                    setState(() => _filter = LibraryFilter.collections),
              ),
              if (_filter == LibraryFilter.collections) ...<Widget>[
                const SizedBox(width: 12),
                ActionChip(
                  avatar: Icon(
                    _mergedCollectionView
                        ? Icons.view_stream_outlined
                        : Icons.tab_outlined,
                    size: 16,
                  ),
                  label: Text(
                    _mergedCollectionView
                        ? (l10n.isArabic ? 'مدمجة' : 'Merged')
                        : (l10n.isArabic ? 'تبويبات' : 'Tabbed'),
                  ),
                  onPressed: () => setState(
                    () => _mergedCollectionView = !_mergedCollectionView,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: visible.length,
            separatorBuilder: (BuildContext _, int _) =>
                const SizedBox(height: 10),
            itemBuilder: (BuildContext context, int index) {
              final LibraryShelfItem item = visible[index];
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    child: Text(item.title.characters.first),
                  ),
                  title: Text(item.title),
                  subtitle: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(l10n.chaptersCount(item.chapterCount)),
                      if (item.hasGap)
                        Text(
                          l10n.isArabic ? '• فجوة فصول' : '• Gap detected',
                          style: const TextStyle(color: Colors.amber),
                        ),
                      if (item.nextReleaseDays != null)
                        Text(
                          l10n.isArabic
                              ? '• متوقع خلال ${item.nextReleaseDays} ي'
                              : '• ~${item.nextReleaseDays}d cadence',
                        ),
                    ],
                  ),
                  trailing: item.unreadCount > 0
                      ? Badge.count(count: item.unreadCount)
                      : const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (BuildContext context) => const ReaderScreen(),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
