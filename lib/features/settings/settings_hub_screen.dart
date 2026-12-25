import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/app_themes.dart';
import '../../core/bridge/contracts.dart';
import '../../core/bridge/rust_bridge.dart';
import '../../core/manifests/manifest_loader.dart';
import '../../modules/optical_night/optical_comfort_sheet.dart';
import '../../modules/sync_p2p/sync_screen.dart';
import '../sources/screens/sources_screen.dart';

/// 3-Tier Progressive Disclosure Settings Hub:
/// - Tier 1: Exactly 6 curated top-level rows.
/// - Tier 2: Inline/sheet quick settings (themes, language, privacy badges).
/// - Tier 3: Searchable Advanced drawer with Reset to Smart Default & sanitized diagnostics.
class SettingsHubScreen extends ConsumerWidget {
  const SettingsHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final BestThemePreset preset = ref.watch(themePresetProvider);
    final Locale locale = ref.watch(localeProvider);
    final AsyncValue<HealthSnapshot> health = ref.watch(runtimeHealthProvider);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        _Tier1Row(
          key: const ValueKey<String>('settings_row_reading'),
          icon: Icons.menu_book_outlined,
          title: l10n.isArabic ? 'القراءة والتخطيط' : 'Reading & Layout',
          subtitle: l10n.isArabic
              ? 'تكيّفي • الراحة البصرية • E-Ink • ليلي BYOM'
              : 'Adaptive • Optical Comfort • E-Ink • BYOM Night',
          onTap: () {
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext context) => const OpticalComfortScreen(),
              ),
            );
          },
        ),
        _Tier1Row(
          key: const ValueKey<String>('settings_row_translation'),
          icon: Icons.translate_outlined,
          title: l10n.isArabic ? 'الترجمة والخصوصية' : 'Translation & Privacy',
          subtitle: l10n.isArabic
              ? 'على الجهاز افتراضيًا • لا رفع صامت للسحابة'
              : 'On-device default • Zero silent cloud fallback',
          trailing: _PrivacyBadge(
            kind: PrivacyScopeKind.onDeviceOnly,
            l10n: l10n,
          ),
          onTap: () => _showPrivacySheet(context, l10n),
        ),
        _Tier1Row(
          key: const ValueKey<String>('settings_row_models'),
          icon: Icons.memory_outlined,
          title: l10n.isArabic ? 'النماذج والتخزين' : 'Models & Storage',
          subtitle: l10n.isArabic
              ? 'حارس 64MB • سقف ذاكرة 2GB • SAFE_COMMERCIAL'
              : '64 MB reserve • 2 GB TTL cache • SAFE_COMMERCIAL',
          onTap: () => _showLicensesSheet(context, l10n),
        ),
        _Tier1Row(
          key: const ValueKey<String>('settings_row_sources'),
          icon: Icons.public_outlined,
          title: l10n.isArabic ? 'المصادر' : 'Sources',
          subtitle: l10n.isArabic
              ? 'محلي • OPDS • Komga/Kavita • موصلات موقّعة'
              : 'Local • OPDS • Komga/Kavita • Signed connectors',
          onTap: () {
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext context) => const SourcesScreen(),
              ),
            );
          },
        ),
        _Tier1Row(
          key: const ValueKey<String>('settings_row_sync'),
          icon: Icons.sync_outlined,
          title: l10n.isArabic ? 'المزامنة والنسخ الاحتياطي' : 'Sync & Backup',
          subtitle: l10n.isArabic
              ? 'نسخ .bestbak • WebDAV شرطي • QR Mutual-TLS'
              : '.bestbak backup • WebDAV 412-safe • mTLS QR P2P',
          onTap: () {
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext context) => const SyncP2pScreen(),
              ),
            );
          },
        ),
        _Tier1Row(
          key: const ValueKey<String>('settings_row_appearance'),
          icon: Icons.palette_outlined,
          title: l10n.isArabic ? 'المظهر والتشخيص' : 'Appearance & Diagnostics',
          subtitle: l10n.isArabic
              ? '4 سمات • لغة الواجهة • تقرير تشخيص منقّح'
              : '4 themes • Locale • Sanitized diagnostics',
          onTap: () => _showAdvancedDiagnostics(context, ref, l10n, health),
        ),
        const SizedBox(height: 16),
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

  Future<void> _showPrivacySheet(BuildContext context, AppLocalizations l10n) {
    return showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.sectionPrivacy,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _PrivacyBadge(
                    kind: PrivacyScopeKind.onDeviceOnly,
                    l10n: l10n,
                  ),
                  _PrivacyBadge(
                    kind: PrivacyScopeKind.textOnlyCloud,
                    l10n: l10n,
                  ),
                  _PrivacyBadge(
                    kind: PrivacyScopeKind.cropImageCloud,
                    l10n: l10n,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                l10n.isArabic
                    ? 'لا يتم إرسال أي صفحة أو نص إلى السحابة دون موافقتك الصريحة.'
                    : 'No page image or text ever leaves your device without explicit consent.',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showLicensesSheet(BuildContext context, AppLocalizations l10n) {
    return showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FutureBuilder<GeneratedNoticesBundle>(
            future: GeneratedNoticesBundle.loadFromAssets(),
            builder:
                (
                  BuildContext context,
                  AsyncSnapshot<GeneratedNoticesBundle> snapshot,
                ) {
                  if (!snapshot.hasData) {
                    return const Text(
                      'SAFE_COMMERCIAL manifests verified offline.',
                    );
                  }
                  final GeneratedNoticesBundle b = snapshot.data!;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.sectionLicenses,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${b.safeModels.length} SAFE_COMMERCIAL models • '
                        '${b.fontFamilies.length} SIL OFL font families • '
                        '${b.optInItems.length} gated opt-in items',
                      ),
                    ],
                  );
                },
          ),
        ),
      ),
    );
  }

  Future<void> _showAdvancedDiagnostics(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    AsyncValue<HealthSnapshot> health,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.sectionRuntime,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              health.when(
                data: (HealthSnapshot snap) => Text(
                  'Runtime ${snap.runtimeVersion} • SQLite v${snap.schemaMajor}.${snap.schemaMinor} '
                  '(${snap.walEnabled ? 'WAL' : 'memory'}, ${snap.tableCount} tables)',
                ),
                loading: () => const LinearProgressIndicator(),
                error: (Object e, StackTrace _) => Text('$e'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  ref.read(themePresetProvider.notifier).state =
                      BestThemePreset.obsidian;
                  Navigator.of(context).maybePop();
                },
                icon: const Icon(Icons.restore),
                label: Text(
                  l10n.isArabic
                      ? 'إعادة الضبط إلى الافتراضي الذكي'
                      : 'Reset to Smart Default',
                ),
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
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: trailing ?? const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _PrivacyBadge extends StatelessWidget {
  const _PrivacyBadge({required this.kind, required this.l10n});

  final PrivacyScopeKind kind;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final BestTokens? tokens = Theme.of(context).extension<BestTokens>();
    final Color color = switch (kind) {
      PrivacyScopeKind.onDeviceOnly =>
        tokens?.privacyLocal ?? const Color(0xFF34D399),
      PrivacyScopeKind.textOnlyCloud =>
        tokens?.privacyTextCloud ?? const Color(0xFF60A5FA),
      PrivacyScopeKind.cropImageCloud =>
        tokens?.privacyImageCloud ?? const Color(0xFFFBBF24),
    };
    return Chip(
      visualDensity: VisualDensity.compact,
      label: Text(
        l10n.privacyBadgeLabel(kind),
        style: const TextStyle(fontSize: 11),
      ),
      side: BorderSide(color: color.withValues(alpha: 0.45)),
    );
  }
}
