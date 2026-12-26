import 'dart:async';
import 'dart:ui' as ui;

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/generated/app_localizations.dart';
import '../navigation.dart';
import '../native/best_rust_bridge.dart';
import '../labels.dart';
import '../providers.dart';
import '../updates.dart';
import '../widgets/translation_model_card.dart';

/// Settings is the "your copy of Best" screen: identity and numbers first, then
/// the option groups. A pinned search field filters the groups by their
/// localized titles and subtitles, and a reset action restores every stored
/// preference to its default.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    setState(() => _query = value);
  }

  void _clearQuery() {
    _searchController.clear();
    setState(() => _query = '');
  }

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[-_/.,;:()\[\]،؛]+'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Every whitespace-separated token must appear in the group's labels, so
  /// "reader cache" narrows to the offline group in either language.
  static bool _matches(String query, List<String> terms) {
    final haystack = _normalize(terms.join(' '));
    for (final token in query.split(RegExp(r'\s+'))) {
      final needle = _normalize(token);
      if (needle.isNotEmpty && !haystack.contains(needle)) return false;
    }
    return true;
  }

  /// Restores every stored option through the existing notifiers, including
  /// the two preferences that live outside [settingsProvider].
  Future<void> _resetToDefaults() async {
    final notifier = ref.read(settingsProvider.notifier);
    notifier
      ..setLanguage(null)
      ..setThemeMode(ThemeMode.system)
      ..setWifiOnly(false)
      ..setStorageCapGb(0)
      ..setSuwayomiUrl(null)
      ..setReaderPreferences(const ReaderPreferences())
      ..setReaderKeepAwake(true)
      ..setReaderPreload(true)
      ..setReaderAutoAdvance(true)
      ..setOcrTranslationEnabled(false)
      ..setBiometricLockEnabled(false)
      ..setAutoRefreshLibrary(true)
      ..setRefreshIntervalHours(12)
      ..setUpdateWifiOnly(true)
      ..setDownloadConcurrency(1);
    await Future.wait<void>([
      ref
          .read(themePresetProvider.notifier)
          .setPreset(BestThemePreset.midnightCobalt),
      ref.read(libraryShowEmptyCategoriesProvider.notifier).set(false),
    ]);
  }

  Future<void> _confirmReset() async {
    final l10n = AppLocalizations.of(context);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final messenger = ScaffoldMessenger.maybeOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          isAr ? 'إعادة ضبط الإعدادات؟' : 'Reset settings to defaults?',
        ),
        content: Text(
          isAr
              ? 'ستعود إعدادات المظهر والقراءة والتنزيلات إلى قيمها الأصلية. '
                    'لا يمكن التراجع.'
              : 'Appearance, reading and download settings return to their '
                    'original values. This cannot be undone.',
        ),
        actions: [
          TextButton(
            key: const ValueKey('settings-reset-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('settings-reset-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAr ? 'إعادة الضبط' : 'Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _resetToDefaults();
    if (!mounted) return;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          isAr
              ? 'أُعيد ضبط الإعدادات إلى الافتراضي'
              : 'Settings reset to defaults',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final works = ref.watch(allLibraryProvider).value?.length ?? 0;
    final downloads = ref.watch(downloadsProvider).value ?? const [];
    final offline = downloads.where((task) => task.isFinished).length;
    final sources = ref.watch(sourceRegistryProvider).all;
    final update = ref.watch(updateProvider);
    final build = ref.watch(appBuildProvider).value;
    final installed = build == null
        ? null
        : '${build.version} (${build.build})';
    final updateSummary = update.isLoading
        ? l10n.checkingUpdates
        : update.value?.available == true
        ? l10n.updateAvailable(update.value!.latestVersion)
        : update.hasError
        ? l10n.updateCheckFailed
        : installed == null
        ? l10n.checkUpdates
        : '${l10n.versionLabel} $installed';
    final neuralTitle = isAr
        ? 'محرك الذكاء الاصطناعي والنماذج'
        : 'Neural Engine & Models';
    final neuralSubtitle = isAr
        ? 'تنزيل وإدارة نماذج الكشف والتعرف (ONNX)'
        : 'On-demand local ONNX detection & OCR packs';
    final resetTitle = isAr ? 'إعادة الضبط' : 'Reset';
    final resetLabel = isAr ? 'إعادة ضبط الإعدادات' : 'Reset settings';
    final resetSubtitle = isAr
        ? 'إرجاع كل الخيارات إلى قيمها الأصلية'
        : 'Restore every option to its original value';
    final query = _query.trim().toLowerCase();
    final searching = query.isNotEmpty;
    bool matches(List<String> terms) => !searching || _matches(query, terms);

    final showLanguage = matches([
      'language locale لغة اللغة',
      l10n.language,
      l10n.languageSystem,
      l10n.english,
      l10n.arabic,
    ]);
    final showAppearance = matches([
      'theme appearance dark light palette مظهر سمة',
      l10n.appearance,
      l10n.themeSystem,
      l10n.themeLight,
      l10n.themeDark,
      'Midnight Cobalt',
      'Ink & Ember',
      'Obsidian',
      'Paper & Ink',
      'Soft Mist',
      'أزرق منتصف الليل',
      'حبر وجمر',
      'AMOLED أسود',
      'ورق وحبر',
      'ضباب هادئ',
    ]);
    final showReading = matches([
      'reader reading ocr translation categories neural engine',
      'قارئ قراءة ترجمة تصنيفات نموذج',
      l10n.readingGroup,
      l10n.readerModePaged,
      l10n.readerModeVertical,
      l10n.readerModeBody,
      l10n.readerOcrTitle,
      l10n.readerOcrBody,
      l10n.readerAutoAdvance,
      l10n.readerAutoAdvanceBody,
      l10n.libraryShowEmpty,
      l10n.libraryShowEmptyBody,
      neuralTitle,
      neuralSubtitle,
    ]);
    final showUpdates = matches([
      'updates refresh interval wifi تحديث تحديثات فاصل',
      l10n.updatesGroup,
      l10n.updatesAutoRefresh,
      l10n.updatesAutoRefreshBody,
      l10n.updatesInterval,
      l10n.updatesWifiOnly,
      l10n.updatesWifiOnlyBody,
    ]);
    final showOffline = matches([
      'offline download wifi storage cache reader cached pages parallel',
      'تنزيل دون اتصال تخزين ذاكرة قارئ',
      l10n.offlineGroup,
      l10n.wifiOnlyTitle,
      l10n.wifiOnlyBody,
      l10n.storageCapTitle,
      l10n.storageCapOff,
      l10n.downloadConcurrency,
      l10n.downloadConcurrencyBody,
      l10n.readerCacheTitle,
      l10n.readerCacheClear,
    ]);
    final showData = matches([
      'data stats statistics backup restore sync',
      'بيانات إحصائيات نسخ مزامنة',
      l10n.dataGroup,
      l10n.statsTitle,
      l10n.statsSubtitle,
      l10n.backupTitle,
      l10n.backupShort,
      l10n.syncTitle,
      l10n.syncShort,
    ]);
    final showSecurity = matches([
      'security privacy biometric lock fingerprint أمان خصوصية قفل بصمة',
      l10n.securityGroup,
      l10n.biometricLock,
      l10n.biometricLockBody,
    ]);
    final showAbout = matches([
      'about updates version app حول تحديثات إصدار',
      l10n.aboutUpdatesGroup,
      l10n.appName,
      l10n.tagline,
      l10n.aboutBody,
      l10n.aboutTitle,
    ]);
    final showReset = matches([
      'reset defaults restore إعادة ضبط افتراضي',
      resetTitle,
      resetLabel,
      resetSubtitle,
    ]);
    final hasResults =
        showLanguage ||
        showAppearance ||
        showReading ||
        showUpdates ||
        showOffline ||
        showData ||
        showSecurity ||
        showAbout ||
        showReset;

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (context.canPop())
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: BackButton(onPressed: () => context.pop()),
                  ),
                PageMasthead(
                  title: l10n.settingsTitle,
                  subtitle: l10n.settingsSubtitle,
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const ValueKey('settings-search'),
                  controller: _searchController,
                  onChanged: _onQueryChanged,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: isAr ? 'ابحث في الإعدادات' : 'Search settings',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: searching
                        ? IconButton(
                            key: const ValueKey('settings-search-clear'),
                            tooltip: l10n.searchRecentClear,
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: _clearQuery,
                          )
                        : null,
                    filled: true,
                    fillColor: theme.colorScheme.surfaceContainerLow,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(BestRadius.pill),
                      borderSide: BorderSide(
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(BestRadius.pill),
                      borderSide: BorderSide(
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(BestRadius.pill),
                      borderSide: BorderSide(
                        color: theme.colorScheme.primary,
                        width: 1.4,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
              children: [
                if (!searching)
                  _ProfileCard(
                    works: works,
                    offline: offline,
                    sources: sources.length,
                  ),
          if (showLanguage)
            _Group(
              title: l10n.language,
              icon: Icons.translate_rounded,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: _Segmented<String?>(
                  selected: settings.languageCode,
                  options: [
                    _SegmentOption(
                      value: null,
                      icon: Icons.brightness_auto_outlined,
                      label: l10n.languageSystem,
                    ),
                    _SegmentOption(
                      value: 'en',
                      icon: Icons.text_fields_rounded,
                      label: l10n.english,
                    ),
                    _SegmentOption(
                      value: 'ar',
                      icon: Icons.language_rounded,
                      label: l10n.arabic,
                    ),
                  ],
                  onSelect: (code) =>
                      ref.read(settingsProvider.notifier).setLanguage(code),
                ),
              ),
            ),
          if (showAppearance)
            _Group(
              title: l10n.appearance,
              icon: Icons.palette_outlined,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Segmented<ThemeMode>(
                      selected: settings.themeMode,
                      options: [
                        for (final mode in ThemeMode.values)
                          _SegmentOption(
                            value: mode,
                            icon: switch (mode) {
                              ThemeMode.system => Icons.brightness_auto_outlined,
                              ThemeMode.light => Icons.light_mode_outlined,
                              ThemeMode.dark => Icons.dark_mode_outlined,
                            },
                            label: themeLabel(l10n, mode),
                          ),
                      ],
                      onSelect: (mode) =>
                          ref.read(settingsProvider.notifier).setThemeMode(mode),
                    ),
                    const SizedBox(height: 12),
                    const _ThemePalettePicker(),
                  ],
                ),
              ),
            ),
          if (showReading)
            _Group(
              title: l10n.readingGroup,
              icon: Icons.menu_book_outlined,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Segmented<ReaderMode>(
                      selected: settings.readerMode,
                      options: [
                        _SegmentOption(
                          value: ReaderMode.paged,
                          icon: Icons.auto_stories_outlined,
                          label: l10n.readerModePaged,
                        ),
                        _SegmentOption(
                          value: ReaderMode.vertical,
                          icon: Icons.view_stream_outlined,
                          label: l10n.readerModeVertical,
                        ),
                      ],
                      onSelect: (mode) =>
                          ref.read(settingsProvider.notifier).setReaderMode(mode),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      l10n.readerModeBody,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.55,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    SwitchListTile.adaptive(
                      value: settings.ocrTranslationEnabled,
                      onChanged: (bool value) => ref
                          .read(settingsProvider.notifier)
                          .setOcrTranslationEnabled(value),
                      secondary: const Icon(Icons.translate_rounded, size: 19),
                      title: Text(
                        l10n.readerOcrTitle,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        l10n.readerOcrBody,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      contentPadding: const EdgeInsetsDirectional.only(
                        start: 2,
                        end: 2,
                      ),
                    ),
                    if (settings.ocrTranslationEnabled) ...[
                      const SizedBox(height: BestSpace.sm),
                      const TranslationModelCard(),
                      const SizedBox(height: BestSpace.sm),
                    ],
                    const Divider(height: 1),
                    SwitchListTile.adaptive(
                      value: settings.readerAutoAdvance,
                      onChanged: (bool value) => ref
                          .read(settingsProvider.notifier)
                          .setReaderAutoAdvance(value),
                      secondary: const Icon(Icons.skip_next_rounded, size: 19),
                      title: Text(
                        l10n.readerAutoAdvance,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        l10n.readerAutoAdvanceBody,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      contentPadding: const EdgeInsetsDirectional.only(
                        start: 2,
                        end: 2,
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile.adaptive(
                      value: ref.watch(libraryShowEmptyCategoriesProvider),
                      onChanged: (bool value) => ref
                          .read(libraryShowEmptyCategoriesProvider.notifier)
                          .set(value),
                      secondary: const Icon(Icons.tab_rounded, size: 19),
                      title: Text(
                        l10n.libraryShowEmpty,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        l10n.libraryShowEmptyBody,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      contentPadding: const EdgeInsetsDirectional.only(
                        start: 2,
                        end: 2,
                      ),
                    ),
                    const Divider(height: 1),
                    _LinkTile(
                      icon: Icons.memory_rounded,
                      title: neuralTitle,
                      subtitle: neuralSubtitle,
                      onTap: () => context.push(Routes.neuralModels),
                    ),
                  ],
                ),
              ),
            ),
          if (showUpdates)
            _Group(
              title: l10n.updatesGroup,
              icon: Icons.new_releases_outlined,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile.adaptive(
                      value: settings.autoRefreshLibrary,
                      onChanged: (bool value) => ref
                          .read(settingsProvider.notifier)
                          .setAutoRefreshLibrary(value),
                      secondary: const Icon(Icons.autorenew_rounded, size: 19),
                      title: Text(
                        l10n.updatesAutoRefresh,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        l10n.updatesAutoRefreshBody,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                    if (settings.autoRefreshLibrary) ...[
                      const SizedBox(height: 4),
                      Text(
                        l10n.updatesInterval,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _Segmented<int>(
                        selected: settings.refreshIntervalHours,
                        options: [
                          for (final hours in const [6, 12, 24, 48])
                            _SegmentOption(
                              value: hours,
                              icon: Icons.schedule_rounded,
                              label: '${hours}h',
                            ),
                        ],
                        onSelect: (hours) => ref
                            .read(settingsProvider.notifier)
                            .setRefreshIntervalHours(hours),
                      ),
                      const SizedBox(height: 6),
                      SwitchListTile.adaptive(
                        value: settings.updateWifiOnly,
                        onChanged: (bool value) => ref
                            .read(settingsProvider.notifier)
                            .setUpdateWifiOnly(value),
                        secondary: const Icon(Icons.wifi_rounded, size: 19),
                        title: Text(
                          l10n.updatesWifiOnly,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          l10n.updatesWifiOnlyBody,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (showOffline)
            _Group(
              title: l10n.offlineGroup,
              icon: Icons.cloud_download_outlined,
              child: Column(
                children: [
                  SwitchListTile.adaptive(
                    value: settings.wifiOnly,
                    onChanged: (value) =>
                        ref.read(settingsProvider.notifier).setWifiOnly(value),
                    secondary: const Icon(Icons.wifi_rounded, size: 19),
                    title: Text(
                      l10n.wifiOnlyTitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      l10n.wifiOnlyBody,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    contentPadding: const EdgeInsetsDirectional.only(
                      start: 14,
                      end: 8,
                    ),
                  ),
                  const Divider(height: 1, indent: 52),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.storage_rounded,
                              size: 19,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                l10n.storageCapTitle,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _Segmented<int>(
                          selected: settings.storageCapGb,
                          options: [
                            _SegmentOption(
                              value: 0,
                              icon: Icons.all_inclusive_rounded,
                              label: l10n.storageCapOff,
                            ),
                            for (final gb in const [1, 2, 5])
                              _SegmentOption(
                                value: gb,
                                icon: Icons.sd_storage_outlined,
                                label: '$gb GB',
                              ),
                          ],
                          onSelect: (value) => ref
                              .read(settingsProvider.notifier)
                              .setStorageCapGb(value),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, indent: 52),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.speed_rounded,
                              size: 19,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                l10n.downloadConcurrency,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.downloadConcurrencyBody,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _Segmented<int>(
                          selected: settings.downloadConcurrency,
                          options: [
                            for (final limit in const [1, 2, 3, 4])
                              _SegmentOption(
                                value: limit,
                                icon: Icons.downloading_rounded,
                                label: '$limit',
                              ),
                          ],
                          onSelect: (value) => ref
                              .read(settingsProvider.notifier)
                              .setDownloadConcurrency(value),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, indent: 52),
                  const _ReaderCacheTile(),
                ],
              ),
            ),
          if (showData)
            _Group(
              title: l10n.dataGroup,
              icon: Icons.shield_moon_outlined,
              child: Column(
                children: [
                  _LinkTile(
                    icon: Icons.insights_outlined,
                    title: l10n.statsTitle,
                    subtitle: l10n.statsSubtitle,
                    onTap: () => context.push(Routes.stats),
                  ),
                  const Divider(height: 1, indent: 52),
                  _LinkTile(
                    icon: Icons.settings_backup_restore,
                    title: l10n.backupTitle,
                    subtitle: l10n.backupShort,
                    onTap: () => context.push(Routes.backup),
                  ),
                  const Divider(height: 1, indent: 52),
                  _LinkTile(
                    icon: Icons.sync_rounded,
                    title: l10n.syncTitle,
                    subtitle: l10n.syncShort,
                    onTap: () => context.push(Routes.sync),
                  ),
                ],
              ),
            ),
          if (showSecurity)
            _Group(
              title: l10n.securityGroup,
              icon: Icons.security_rounded,
              child: Column(
                children: [
                  const _BiometricLockTile(),
                ],
              ),
            ),
          if (showAbout)
            _Group(
              title: l10n.aboutUpdatesGroup,
              icon: Icons.info_outline_rounded,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const BestMark(size: 44),
                            const SizedBox(width: BestSpace.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.appName,
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: BestType.tracking(
                                        context,
                                        -0.3,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    l10n.tagline,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.verified_outlined,
                              size: 20,
                              color: theme.colorScheme.primary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          l10n.aboutBody,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.65,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, indent: 52),
                  _LinkTile(
                    icon: update.value?.available == true
                        ? Icons.system_update_alt_rounded
                        : Icons.info_outline_rounded,
                    title: l10n.aboutTitle,
                    subtitle: updateSummary,
                    onTap: () => context.push(Routes.about),
                  ),
                ],
              ),
            ),
          if (showReset)
            _Group(
              title: resetTitle,
              icon: Icons.restart_alt_rounded,
              child: Column(
                children: [
                  _LinkTile(
                    key: const ValueKey('settings-reset'),
                    icon: Icons.restart_alt_rounded,
                    title: resetLabel,
                    subtitle: resetSubtitle,
                    onTap: _confirmReset,
                  ),
                ],
              ),
            ),
          if (searching && !hasResults)
            _SettingsEmptyState(query: _query.trim(), onClear: _clearQuery),
          if (!searching) ...[
            const SizedBox(height: 18),
            Center(
              child: Text(
                '${l10n.appName} · ${l10n.tagline}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.7,
                  ),
                  letterSpacing: BestType.tracking(context, 0.4),
                ),
              ),
            ),
          ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BiometricLockTile extends ConsumerStatefulWidget {
  const _BiometricLockTile();

  @override
  ConsumerState<_BiometricLockTile> createState() =>
      _BiometricLockTileState();
}

class _BiometricLockTileState extends ConsumerState<_BiometricLockTile> {
  bool _busy = false;

  Future<void> _toggle(bool value) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final client = ref.read(biometricClientProvider);
    setState(() => _busy = true);
    try {
      final ok = await client.authenticate(
        title: l10n.biometricPromptTitle,
        subtitle: l10n.biometricPromptBody,
      );
      if (!ok || !mounted) return;
      ref.read(settingsProvider.notifier).setBiometricLockEnabled(value);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final enabled = ref.watch(
      settingsProvider.select((settings) => settings.biometricLockEnabled),
    );
    return SwitchListTile.adaptive(
      value: enabled,
      onChanged: _busy ? null : _toggle,
      secondary: const Icon(Icons.fingerprint_rounded, size: 19),
      title: Text(
        l10n.biometricLock,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        l10n.biometricLockBody,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      contentPadding: const EdgeInsetsDirectional.only(start: 14, end: 8),
    );
  }
}

class _ReaderCacheTile extends ConsumerStatefulWidget {
  const _ReaderCacheTile();

  @override
  ConsumerState<_ReaderCacheTile> createState() => _ReaderCacheTileState();
}

class _ReaderCacheTileState extends ConsumerState<_ReaderCacheTile> {
  int? _bytes;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final bytes = await ref.read(pageImageCacheProvider).storedBytes();
    if (!mounted) return;
    setState(() => _bytes = bytes);
  }

  Future<void> _clear() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      await ref.read(pageImageCacheProvider).clear();
      if (!mounted) return;
      await _refresh();
      if (!mounted) return;
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.readerCacheCleared)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final bytes = _bytes;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        children: [
          Icon(
            Icons.image_outlined,
            size: 19,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.readerCacheTitle,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.readerCacheBody(
                    bytes == null ? '…' : formatBytes(bytes),
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: _busy ? null : _clear,
            child: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.readerCacheClear),
          ),
        ],
      ),
    );
  }
}

class _SettingsEmptyState extends StatelessWidget {
  const _SettingsEmptyState({
    super.key,
    required this.query,
    required this.onClear,
  });

  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: BestSpace.sm),
      child: EmptyState(
        key: const ValueKey('settings-empty'),
        icon: Icons.search_off_rounded,
        title: l10n.searchNoMatch(query),
        body: l10n.searchNoMatchBody,
        action: OutlinedButton.icon(
          key: const ValueKey('settings-empty-clear'),
          onPressed: onClear,
          icon: const Icon(Icons.close_rounded, size: 18),
          label: Text(l10n.searchRecentClear),
        ),
      ),
    );
  }
}

class _ProfileCard extends ConsumerWidget {
  const _ProfileCard({
    required this.works,
    required this.offline,
    required this.sources,
  });

  final int works;
  final int offline;
  final int sources;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final stats = ref.watch(readingStatsProvider).value;
    final hours = ((stats?.minutes ?? 0) / 60.0).toStringAsFixed(1);
    final chaptersRead = stats?.completedUnits ?? 0;
    final favorites = (ref.watch(allLibraryProvider).value ?? const [])
        .where((m) => m.media.favorite)
        .length;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            theme.colorScheme.primary.withValues(alpha: 0.24),
            theme.colorScheme.primary.withValues(alpha: 0.06),
            const Color(0xFF131822),
          ],
          stops: const [0, 0.52, 1],
        ),
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.28),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              const BestMark(size: 52),
              const SizedBox(width: BestSpace.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.appName,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w900,
                        letterSpacing: BestType.tracking(context, -0.8),
                        height: 1.05,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.tagline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        letterSpacing: BestType.tracking(context, 0.3),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(BestRadius.pill),
                        border: Border.all(
                          color: BestColors.jade.withValues(alpha: 0.45),
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        BestRustBridge.instance.version,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          color: BestColors.jade,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(BestRadius.pill),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Text(
                    l10n.profileReader,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w800,
                      letterSpacing: BestType.tracking(context, 0.4),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ProfileStat(
                  value: hours,
                  label: isAr ? 'ساعات القراءة' : 'Hours',
                ),
              ),
              _Divider(),
              Expanded(
                child: _ProfileStat(
                  value: '$chaptersRead',
                  label: isAr ? 'فصل مقروء' : 'Read',
                ),
              ),
              _Divider(),
              Expanded(
                child: _ProfileStat(
                  value: '$favorites',
                  label: isAr ? 'المفضلة' : 'Favorites',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final chip in <(String, String)>[
                ('$works', l10n.statsWorks),
                ('$offline', l10n.statsDownloads),
                ('$sources', l10n.sources),
              ])
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(BestRadius.pill),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                      width: 0.7,
                    ),
                  ),
                  child: Text(
                    '${chip.$1} ${chip.$2}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 26,
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}

class _ProfileStat extends StatelessWidget {
  const _ProfileStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w900,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.icon, required this.child});

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: 9),
            child: Row(
              children: [
                Icon(icon, size: 15, color: theme.colorScheme.primary),
                const SizedBox(width: 7),
                Text(
                  title,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                    letterSpacing: BestType.tracking(context, 0.7),
                  ),
                ),
              ],
            ),
          ),
          Material(
            color: theme.colorScheme.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(BestRadius.lg),
              side: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            child: child,
          ),
        ],
      ),
    );
  }
}

class _SegmentOption<T> {
  const _SegmentOption({
    required this.value,
    required this.icon,
    required this.label,
  });

  final T value;
  final IconData icon;
  final String label;
}

class _Segmented<T> extends StatelessWidget {
  const _Segmented({
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  final List<_SegmentOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(BestRadius.pill),
      ),
      child: Row(
        children: [
          for (final option in options)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _Segment(
                  option: option,
                  selected: option.value == selected,
                  onTap: () => onSelect(option.value),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Segment<T> extends StatelessWidget {
  const _Segment({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final _SegmentOption<T> option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = selected
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.onSurfaceVariant;
    return Material(
      color: selected ? theme.colorScheme.primary : Colors.transparent,
      borderRadius: BorderRadius.circular(BestRadius.pill),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(option.icon, size: 15, color: foreground),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  option.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LinkTile extends StatelessWidget {
  const _LinkTile({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String title;

  /// Omitted when the row is self-explanatory, e.g. a plain action.
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            Icon(icon, size: 19, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// Visual 4-palette swatch picker merging Best 2.0 "Ink & Ember" with
/// Obsidian AMOLED, Paper & Ink, and Soft Mist.
class _ThemePalettePicker extends ConsumerWidget {
  const _ThemePalettePicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(themePresetProvider);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final theme = Theme.of(context);

    final presets = <(BestThemePreset, String, Color, Color)>[
      (
        BestThemePreset.midnightCobalt,
        isAr ? 'أزرق منتصف الليل (مميز)' : 'Midnight Cobalt (Flagship)',
        const Color(0xFF0B0E14),
        const Color(0xFF3B82F6),
      ),
      (
        BestThemePreset.inkEmber,
        isAr ? 'حبر وجمر' : 'Ink & Ember',
        BestColors.ink,
        BestColors.ember,
      ),
      (
        BestThemePreset.obsidianAmoled,
        isAr ? 'AMOLED أسود' : 'Obsidian',
        Colors.black,
        const Color(0xFFFF6B5A),
      ),
      (
        BestThemePreset.paperInk,
        isAr ? 'ورق وحبر' : 'Paper & Ink',
        const Color(0xFFFBF7EE),
        const Color(0xFFAA3F25),
      ),
      (
        BestThemePreset.softMist,
        isAr ? 'ضباب هادئ' : 'Soft Mist',
        const Color(0xFF171D29),
        const Color(0xFF6FA6FF),
      ),
    ];

    Widget buildTile(
      (BestThemePreset, String, Color, Color) entry, {
      bool expanded = true,
    }) {
      final (preset, label, bgSwatch, accentSwatch) = entry;
      final tile = InkWell(
        borderRadius: BorderRadius.circular(BestRadius.md),
        onTap: () => ref.read(themePresetProvider.notifier).setPreset(preset),
        child: AnimatedContainer(
          duration: BestMotion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: active == preset
                ? theme.colorScheme.primary.withValues(alpha: 0.14)
                : theme.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(BestRadius.md),
            border: Border.all(
              color: active == preset
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outlineVariant,
              width: active == preset ? 1.4 : 0.9,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: bgSwatch,
                  shape: BoxShape.circle,
                  border: Border.all(color: accentSwatch, width: 3),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: active == preset
                        ? FontWeight.w800
                        : FontWeight.w600,
                  ),
                ),
              ),
              if (active == preset)
                Icon(
                  Icons.check_circle_rounded,
                  size: 16,
                  color: theme.colorScheme.primary,
                ),
            ],
          ),
        ),
      );
      return expanded ? Expanded(child: tile) : tile;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildTile(presets[0], expanded: false),
        const SizedBox(height: 8),
        Row(
          children: [
            buildTile(presets[1]),
            const SizedBox(width: 8),
            buildTile(presets[2]),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            buildTile(presets[3]),
            const SizedBox(width: 8),
            buildTile(presets[4]),
          ],
        ),
      ],
    );
  }
}
