import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/app_themes.dart';
import '../../core/bridge/rust_bridge.dart';
import '../../core/manifests/manifest_loader.dart';
import '../../core/providers/app_providers.dart';
import '../../modules/optical_night/optical_comfort_sheet.dart';
import '../../modules/sync_p2p/sync_screen.dart';
import '../sources/screens/sources_screen.dart';
import 'translation_settings_screen.dart';

/// 3-Tier Progressive Disclosure Settings Hub — every row is wired to a real working screen.
class SettingsHubScreen extends ConsumerWidget {
  const SettingsHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final BestThemePreset preset = ref.watch(themePresetProvider);
    final Locale locale = ref.watch(localeProvider);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        _Tier1Row(
          key: const ValueKey<String>('settings_row_reading'),
          icon: Icons.menu_book_outlined,
          title: l10n.isArabic
              ? 'القراءة والراحة البصرية'
              : 'Reading & Optical',
          subtitle: l10n.isArabic
              ? 'تظليل دافئ/سيبيا/AMOLED • تباين • E-Ink حيّ على القارئ'
              : 'Live Warm/Sepia/AMOLED tint • Contrast • E-Ink',
          onTap: () {
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext _) => const OpticalComfortScreen(),
              ),
            );
          },
        ),
        _Tier1Row(
          key: const ValueKey<String>('settings_row_translation'),
          icon: Icons.translate_outlined,
          title: l10n.isArabic ? 'الترجمة والخصوصية' : 'Translation & Privacy',
          subtitle: l10n.isArabic
              ? 'BYOK • OCR + نص (DeepSeek) أو Vision • بدون رفع صامت'
              : 'BYOK • OCR + Text LLM (DeepSeek) or Vision',
          onTap: () {
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext _) => const TranslationSettingsScreen(),
              ),
            );
          },
        ),
        _Tier1Row(
          key: const ValueKey<String>('settings_row_models'),
          icon: Icons.storage_outlined,
          title: l10n.isArabic ? 'الكاش والتراخيص' : 'Storage & Licenses',
          subtitle: l10n.isArabic
              ? 'مسح كاش الصور • عرض إشعارات التراخيص'
              : 'Manage disk image cache • License notices',
          onTap: () => _showCacheAndLicenses(context, ref, l10n),
        ),
        _Tier1Row(
          key: const ValueKey<String>('settings_row_sources'),
          icon: Icons.public_outlined,
          title: l10n.isArabic ? 'إدارة المصادر' : 'Sources',
          subtitle: l10n.isArabic
              ? 'MangaDex • CBZ/ZIP • Suwayomi • Source Packs'
              : 'MangaDex • CBZ/ZIP • Suwayomi • Source Packs',
          onTap: () {
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext _) => const SourcesScreen(),
              ),
            );
          },
        ),
        _Tier1Row(
          key: const ValueKey<String>('settings_row_sync'),
          icon: Icons.sync_outlined,
          title: l10n.isArabic ? 'المزامنة والنسخ الاحتياطي' : 'Sync & Backup',
          subtitle: l10n.isArabic
              ? 'نسخ مشفّرة .bestbak • WebDAV شرطي (If-Match/412)'
              : 'Encrypted .bestbak • Conditional WebDAV sync',
          onTap: () {
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext _) => const SyncP2pScreen(),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    ChoiceChip(
                      label: Text(l10n.themeObsidian),
                      selected: preset == BestThemePreset.obsidian,
                      onSelected: (bool _) =>
                          ref.read(themePresetProvider.notifier).state =
                              BestThemePreset.obsidian,
                    ),
                    ChoiceChip(
                      label: Text(l10n.themePaperInk),
                      selected: preset == BestThemePreset.paperInk,
                      onSelected: (bool _) =>
                          ref.read(themePresetProvider.notifier).state =
                              BestThemePreset.paperInk,
                    ),
                    ChoiceChip(
                      label: Text(l10n.themeSoftMist),
                      selected: preset == BestThemePreset.softMist,
                      onSelected: (bool _) =>
                          ref.read(themePresetProvider.notifier).state =
                              BestThemePreset.softMist,
                    ),
                    ChoiceChip(
                      label: Text(l10n.themeAdaptiveCover),
                      selected: preset == BestThemePreset.adaptiveCover,
                      onSelected: (bool _) =>
                          ref.read(themePresetProvider.notifier).state =
                              BestThemePreset.adaptiveCover,
                    ),
                  ],
                ),
                const Divider(height: 20),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    ChoiceChip(
                      label: const Text('العربية'),
                      selected: locale.languageCode == 'ar',
                      onSelected: (bool _) =>
                          ref.read(localeProvider.notifier).state =
                              const Locale('ar'),
                    ),
                    ChoiceChip(
                      label: const Text('English'),
                      selected: locale.languageCode == 'en',
                      onSelected: (bool _) =>
                          ref.read(localeProvider.notifier).state =
                              const Locale('en'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showCacheAndLicenses(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) {
    final cache = ref.read(pageImageCacheProvider);
    return showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              FutureBuilder<int>(
                future: cache.diskUsageBytes(),
                builder: (BuildContext _, AsyncSnapshot<int> snap) {
                  final String mb = ((snap.data ?? 0) / (1024 * 1024))
                      .toStringAsFixed(1);
                  return Text(
                    l10n.isArabic
                        ? 'حجم كاش الصور: $mb MB (الحد 160 MB)'
                        : 'Page image cache: $mb MB (cap 160 MB)',
                  );
                },
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  await cache.clear();
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                icon: const Icon(Icons.cleaning_services_outlined),
                label: Text(
                  l10n.isArabic ? 'مسح كاش الصور' : 'Clear Image Cache',
                ),
              ),
              const Divider(height: 20),
              FutureBuilder<GeneratedNoticesBundle>(
                future: GeneratedNoticesBundle.loadFromAssets(),
                builder:
                    (
                      BuildContext _,
                      AsyncSnapshot<GeneratedNoticesBundle> snapshot,
                    ) {
                      if (!snapshot.hasData) {
                        return const Text('SAFE_COMMERCIAL manifests active.');
                      }
                      final GeneratedNoticesBundle b = snapshot.data!;
                      return Text(
                        '${b.safeModels.length} SAFE_COMMERCIAL models • '
                        '${b.fontFamilies.length} SIL OFL fonts',
                      );
                    },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tier1Row extends StatelessWidget {
  const _Tier1Row({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
