import 'package:flutter/material.dart';

import '../../../app/l10n/app_localizations.dart';
import '../models/source_models.dart';

/// Safe Sources screen: Local Archives, OPDS, Komga/Kavita/Suwayomi, and signed connectors.
class SourcesScreen extends StatefulWidget {
  const SourcesScreen({super.key});

  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> {
  String _query = '';

  static const List<SourceEntry> _builtInSources = <SourceEntry>[
    SourceEntry(
      id: 'local',
      name: 'Local Archives (CBZ / ZIP / PDF)',
      tier: SourceTier.local,
      allowedDomains: <String>[],
      trusted: true,
    ),
    SourceEntry(
      id: 'opds',
      name: 'OPDS 1.2 / 2.0 Catalog',
      tier: SourceTier.opds,
      allowedDomains: <String>['localhost'],
      trusted: true,
    ),
    SourceEntry(
      id: 'komga',
      name: 'Komga / Kavita / Suwayomi',
      tier: SourceTier.selfHosted,
      allowedDomains: <String>['localhost'],
      trusted: true,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String q = normalizeSearchQuery(_query);
    final List<SourceEntry> filtered = _builtInSources
        .where(
          (SourceEntry s) =>
              q.isEmpty || normalizeSearchQuery(s.name).contains(q),
        )
        .toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.isArabic ? 'المصادر الآمنة' : 'Safe Sources'),
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              onChanged: (String value) => setState(() => _query = value),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: l10n.isArabic
                    ? 'بحث في المصادر (يدعم العربية بدون تشكيل)'
                    : 'Search sources',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: filtered.length,
              itemBuilder: (BuildContext context, int index) {
                final SourceEntry src = filtered[index];
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.verified_user_outlined),
                    title: Text(src.name),
                    subtitle: Text(
                      src.allowedDomains.isEmpty
                          ? (l10n.isArabic
                                ? 'محلي على الجهاز'
                                : 'Local on device')
                          : 'HTTPS / LAN allowlist: ${src.allowedDomains.join(', ')}',
                    ),
                    trailing: src.anchorMarker != null
                        ? const Icon(Icons.flag_outlined, color: Colors.grey)
                        : null,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
