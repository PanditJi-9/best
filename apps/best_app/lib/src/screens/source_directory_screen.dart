import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../extension_host.dart';
import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// Human-readable bilingual labels keyed by lowercase ISO/BCP-47 code.
const _languageNames = <String, String>{
  'ar': 'العربية (AR)',
  'en': 'English (EN)',
  'ja': '日本語 (JA)',
  'ko': '한국어 (KO)',
  'zh': '中文 (ZH)',
  'zh-hans': '中文 简体 (ZH-HANS)',
  'zh-hant': '中文 繁體 (ZH-HANT)',
  'zh-cn': '中文 (ZH-CN)',
  'zh-tw': '中文 (ZH-TW)',
  'fr': 'Français (FR)',
  'es': 'Español (ES)',
  'es-419': 'Español LatAm (ES-419)',
  'pt': 'Português (PT)',
  'pt-br': 'Português BR (PT-BR)',
  'ru': 'Русский (RU)',
  'tr': 'Türkçe (TR)',
  'id': 'Bahasa Indonesia (ID)',
  'th': 'ไทย (TH)',
  'vi': 'Tiếng Việt (VI)',
  'de': 'Deutsch (DE)',
  'it': 'Italiano (IT)',
  'pl': 'Polski (PL)',
  'uk': 'Українська (UK)',
  'fa': 'فارسی (FA)',
  'hi': 'हिन्दी (HI)',
  'tl': 'Tagalog (TL)',
  'ms': 'Bahasa Melayu (MS)',
  'nl': 'Nederlands (NL)',
  'sv': 'Svenska (SV)',
  'cs': 'Čeština (CS)',
  'ro': 'Română (RO)',
  'hu': 'Magyar (HU)',
  'el': 'Ελληνικά (EL)',
  'he': 'עברית (HE)',
  'bn': 'বাংলা (BN)',
  'my': 'မြန်မာ (MY)',
  'mn': 'Монгол (MN)',
  'bg': 'Български (BG)',
  'da': 'Dansk (DA)',
  'fi': 'Suomi (FI)',
  'nb': 'Norsk (NB)',
  'no': 'Norsk (NO)',
  'sk': 'Slovenčina (SK)',
  'sr': 'Српски (SR)',
  'hr': 'Hrvatski (HR)',
  'ca': 'Català (CA)',
  'ka': 'ქართული (KA)',
  'all': 'Multi-language (ALL)',
};

const _popularLanguageCodes = <String>['ar', 'en', 'ja', 'ko', 'zh'];

String _languageFullLabel(String code, AppLocalizations l10n) {
  if (code == '*') return l10n.directoryAllLanguages;
  return _languageNames[code.toLowerCase()] ?? code.toUpperCase();
}

String _languageShortLabel(String code, AppLocalizations l10n) {
  if (code == '*') return l10n.directoryAllLanguages;
  final full = _languageNames[code.toLowerCase()];
  if (full == null) return code.toUpperCase();
  final idx = full.indexOf(' (');
  return idx > 0 ? full.substring(0, idx) : full;
}

String? _resolvedIconUrl(ExtensionEntry entry) {
  final explicit = entry.iconUrl;
  if (explicit != null && explicit.isNotEmpty) return explicit;
  final repo = entry.repositoryUrl;
  if (repo.isEmpty || !repo.startsWith('https://')) return null;
  final slash = repo.lastIndexOf('/');
  if (slash <= 'https://'.length) return null;
  return '${repo.substring(0, slash)}/icon/${entry.packageName}.png';
}

/// Lists APK bundles, not thousands of duplicated language rows. Only visible
/// tiles build/load icons; searching the index makes no requests to the sites.
class SourceDirectoryScreen extends ConsumerStatefulWidget {
  const SourceDirectoryScreen({super.key, this.initialKind});

  /// Optional initial kind filter (`'manga'` or `'anime'`).
  final String? initialKind;

  @override
  ConsumerState<SourceDirectoryScreen> createState() => _SourceDirectoryState();
}

class _SourceDirectoryState extends ConsumerState<SourceDirectoryScreen> {
  final _search = TextEditingController();
  final _busy = <String>{};
  final _confirming = <String>{};
  final _errors = <String, String>{};
  final _trusted = <String>{};
  late String _kind =
      (widget.initialKind == 'anime' || widget.initialKind == 'manga')
      ? widget.initialKind!
      : 'all';
  String _status = 'all';
  String _language = '*';
  bool _adult = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(extensionDirectoryProvider);
    ref.invalidate(extensionCatalogProvider);
    await ref.read(extensionDirectoryProvider.future);
  }

  void _showInfoDialog(ExtensionDirectory? index) {
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.directoryTitle),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (index != null) ...[
                Text(
                  l10n.directoryCounts(index.entries.length, index.sourceCount),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: BestSpace.sm),
              ],
              Text(
                l10n.directoryIntro,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      ),
    );
  }

  Future<void> _showLanguagePicker(Set<String> rawLanguages) async {
    final codes = {if (_language != '*') _language, ...rawLanguages}.toList()
      ..sort();
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) =>
          _LanguagePickerSheet(codes: codes, selected: _language),
    );
    if (selected != null && mounted && selected != _language) {
      setState(() => _language = selected);
    }
  }

  Future<void> _activate(ExtensionEntry entry) async {
    final l10n = AppLocalizations.of(context);
    final host = ref.read(extensionHostProvider);
    if (!host.isAvailable) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.directoryAndroidOnly)));
      return;
    }
    if (_busy.contains(entry.packageName) ||
        _confirming.contains(entry.packageName)) {
      return;
    }
    _confirming.add(entry.packageName);
    try {
      final preferences = ref.read(preferencesProvider);
      final trusted = {
        ..._trusted,
        ...?preferences?.getStringList('extension_trusted_publishers_v1'),
      };
      if (!trusted.contains(entry.repositoryUrl)) {
        final accepted = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(l10n.directoryTrustTitle),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l10n.directoryTrustBody),
                  const SizedBox(height: BestSpace.md),
                  Text(
                    entry.repositoryUrl,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(l10n.directoryTrust),
              ),
            ],
          ),
        );
        if (accepted != true || !mounted) return;
        _trusted.add(entry.repositoryUrl);
        try {
          await preferences?.setStringList(
            'extension_trusted_publishers_v1',
            {...trusted, entry.repositoryUrl}.toList(),
          );
        } catch (_) {
          /* Session trust remains. */
        }
      }
      if (!mounted) return;
      setState(() => _busy.add(entry.packageName));
      final result = await ref.read(extensionInstallerProvider).activate(entry);
      if (!mounted) return;
      setState(() {
        _errors.remove(entry.packageName);
        if (result != entry.packageName) {
          _errors[entry.packageName] = l10n.directoryActivationFailed;
        }
      });
      ref.invalidate(extensionCatalogProvider);
    } catch (error) {
      if (mounted) setState(() => _errors[entry.packageName] = '$error');
    } finally {
      _confirming.remove(entry.packageName);
      if (mounted) setState(() => _busy.remove(entry.packageName));
    }
  }

  Future<void> _remove(ExtensionEntry entry) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.directoryRemove),
        content: Text(l10n.directoryRemoveBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.directoryRemove),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy.contains(entry.packageName)) {
      return;
    }
    setState(() => _busy.add(entry.packageName));
    try {
      final removed = await ref
          .read(extensionInstallerProvider)
          .remove(entry.packageName);
      if (!mounted) return;
      setState(() {
        _errors.remove(entry.packageName);
        if (!removed) _errors[entry.packageName] = l10n.directoryRemoveFailed;
      });
      ref.invalidate(extensionCatalogProvider);
    } catch (error) {
      if (mounted) setState(() => _errors[entry.packageName] = '$error');
    } finally {
      if (mounted) setState(() => _busy.remove(entry.packageName));
    }
  }

  void _details(ExtensionEntry entry) {
    final l10n = AppLocalizations.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.all(BestSpace.lg),
          children: [
            Text(entry.name, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: BestSpace.md),
            SelectableText(
              '${entry.packageName}\nv${entry.version} · ${entry.versionCode}\n${entry.repositoryUrl}',
            ),
            const Divider(height: BestSpace.xl),
            Text(l10n.directoryIntro),
            for (final site in entry.sources)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${site.name} · ${site.language.toUpperCase()}'),
                subtitle: SelectableText(site.homeUrl),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final directory = ref.watch(extensionDirectoryProvider);
    final catalog = ref.watch(extensionCatalogProvider);
    final inventory = catalog.value ?? const ExtensionCatalog.empty();
    final installed = {
      for (final item in inventory.installed) item.packageName: item,
    };
    final problems = {
      for (final problem in inventory.problems) problem.name: problem.message,
    };
    final loaded = inventory.sources.map((s) => s.packageName).toSet();
    final updates = ref.watch(extensionUpdatesProvider);
    final updateErrors = updates.value?.errors ?? const <String, String>{};
    final availableLanguages =
        directory.value?.entries.expand((e) => e.languages).toSet() ??
        const <String>{};
    final allSelected = _kind == 'all' && _language == '*' && _status == 'all';
    final hasFilters =
        _kind != 'all' ||
        _language != '*' ||
        _status != 'all' ||
        _search.text.trim().isNotEmpty ||
        _adult;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.directoryTitle),
        actions: [
          IconButton(
            tooltip: rtl ? 'حول دليل المصادر' : 'About sources',
            onPressed: () => _showInfoDialog(directory.value),
            icon: const Icon(Icons.info_outline_rounded),
          ),
          IconButton(
            tooltip: l10n.retry,
            onPressed: directory.isLoading ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: l10n.extensionsUpdate,
            onPressed: updates.isLoading
                ? null
                : () => ref
                      .read(extensionUpdatesProvider.notifier)
                      .check(force: true),
            icon: const Icon(Icons.system_update_alt_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  BestSpace.lg,
                  BestSpace.xs,
                  BestSpace.lg,
                  BestSpace.xs,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (directory.value?.cached == true)
                      _Notice(text: l10n.directoryCached),
                    if (directory.value?.errors.isNotEmpty == true)
                      _Notice(text: l10n.directoryPartial),
                    if (catalog.hasError) _Notice(text: '${catalog.error}'),
                    if (updates.isLoading)
                      _Notice(text: l10n.directoryUpdating),
                    if (updates.hasError || updateErrors.isNotEmpty)
                      _Notice(text: l10n.directoryUpdateFailed),
                    if (updates.value?.checked == true && updateErrors.isEmpty)
                      _Notice(
                        text: l10n.directoryUpdateDone(updates.value!.updated),
                      ),
                    TextField(
                      key: const ValueKey('directory-search'),
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      style: theme.textTheme.bodyMedium,
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: BestSpace.md,
                          vertical: 10,
                        ),
                        hintText: l10n.directorySearch,
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 40,
                        ),
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: l10n.cancel,
                                visualDensity: VisualDensity.compact,
                                onPressed: () => setState(_search.clear),
                                icon: const Icon(Icons.close_rounded, size: 18),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: BestSpace.lg,
                  vertical: BestSpace.xs,
                ),
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: BestSpace.xs,
                      ),
                      child: ChoiceChip(
                        key: const ValueKey('directory-chip-all'),
                        visualDensity: VisualDensity.compact,
                        label: Text(rtl ? 'الكل' : l10n.allSources),
                        selected: allSelected,
                        onSelected: (_) => setState(() {
                          _kind = 'all';
                          _language = '*';
                          _status = 'all';
                        }),
                      ),
                    ),
                    for (final item in [
                      ('manga', rtl ? 'مانجا' : l10n.kindManga),
                      ('anime', rtl ? 'أنمي' : l10n.kindAnime),
                    ])
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          end: BestSpace.xs,
                        ),
                        child: ChoiceChip(
                          key: ValueKey('directory-chip-${item.$1}'),
                          visualDensity: VisualDensity.compact,
                          label: Text(item.$2),
                          selected: _kind == item.$1,
                          onSelected: (selected) => setState(
                            () => _kind = selected ? item.$1 : 'all',
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: BestSpace.xs,
                      ),
                      child: FilterChip(
                        key: const ValueKey('directory-chip-ar'),
                        visualDensity: VisualDensity.compact,
                        label: Text(rtl ? 'عربي' : 'Arabic'),
                        selected: _language == 'ar',
                        onSelected: (selected) =>
                            setState(() => _language = selected ? 'ar' : '*'),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: BestSpace.xs,
                      ),
                      child: FilterChip(
                        key: const ValueKey('directory-chip-en'),
                        visualDensity: VisualDensity.compact,
                        label: Text(rtl ? 'إنجليزي' : 'English'),
                        selected: _language == 'en',
                        onSelected: (selected) =>
                            setState(() => _language = selected ? 'en' : '*'),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: BestSpace.xs,
                      ),
                      child: FilterChip(
                        key: const ValueKey('directory-chip-installed'),
                        visualDensity: VisualDensity.compact,
                        label: Text(rtl ? 'مثبّت' : l10n.directoryInstalled),
                        selected: _status == 'installed',
                        onSelected: (selected) => setState(
                          () => _status = selected ? 'installed' : 'all',
                        ),
                      ),
                    ),
                    FilterChip(
                      key: const ValueKey('directory-chip-updates'),
                      visualDensity: VisualDensity.compact,
                      label: Text(l10n.directoryUpdates),
                      selected: _status == 'updates',
                      onSelected: (selected) => setState(
                        () => _status = selected ? 'updates' : 'all',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (directory.value != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    BestSpace.lg,
                    2,
                    BestSpace.lg,
                    BestSpace.xs,
                  ),
                  child: Wrap(
                    spacing: BestSpace.sm,
                    runSpacing: BestSpace.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _LanguagePill(
                        label: _languageShortLabel(_language, l10n),
                        active: _language != '*',
                        onTap: () => _showLanguagePicker(availableLanguages),
                      ),
                      Tooltip(
                        message: l10n.directoryAdult,
                        child: FilterChip(
                          key: const ValueKey('directory-adult-toggle'),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          label: Text(
                            '18+',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          selected: _adult,
                          onSelected: (value) => setState(() => _adult = value),
                        ),
                      ),
                      Text(
                        l10n.directoryCounts(
                          directory.value!.entries.length,
                          directory.value!.sourceCount,
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: Divider(
                height: 1,
                color: scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            ...directory.when(
              loading: () => [
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
              error: (error, stack) => [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.cloud_off_outlined,
                    title: l10n.sourceError,
                    body: '$error',
                    action: FilledButton(
                      onPressed: _refresh,
                      child: Text(l10n.retry),
                    ),
                  ),
                ),
              ],
              data: (index) {
                final entries =
                    <ExtensionEntry>[
                          ...index.entries,
                          // A retired/incompatible APK remains visible and removable.
                          for (final item in installed.values)
                            if (!index.entries.any(
                              (e) => e.packageName == item.packageName,
                            ))
                              ExtensionEntry(
                                name: item.packageName.split('.').last,
                                packageName: item.packageName,
                                apkUrl: '',
                                language: 'all',
                                version: item.versionName,
                                versionCode: item.versionCode,
                                nsfw: false,
                                kind: item.kind,
                              ),
                        ]
                        .where(
                          (e) =>
                              (_kind == 'all' || e.kind == _kind) &&
                              (_adult ||
                                  !e.nsfw ||
                                  installed.containsKey(e.packageName)) &&
                              (_language == '*' ||
                                  e.languages.contains(_language)) &&
                              e.matches(_search.text) &&
                              (_status != 'installed' ||
                                  installed.containsKey(e.packageName)) &&
                              (_status != 'updates' ||
                                  (installed.containsKey(e.packageName) &&
                                      e.versionCode >
                                          installed[e.packageName]!
                                              .versionCode)),
                        )
                        .toList();
                if (entries.isEmpty) {
                  return [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: EmptyState(
                        icon: Icons.travel_explore_rounded,
                        title: l10n.directoryEmpty,
                        body: l10n.directoryEmptyBody,
                      ),
                    ),
                  ];
                }
                return <Widget>[
                  if (hasFilters)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          BestSpace.lg,
                          BestSpace.xs,
                          BestSpace.lg,
                          0,
                        ),
                        child: Text(
                          l10n.resultCount(entries.length),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  SliverList.builder(
                    itemCount: entries.length,
                    itemBuilder: (context, position) {
                      final entry = entries[position];
                      final item = installed[entry.packageName];
                      final error =
                          _errors[entry.packageName] ??
                          problems[entry.packageName] ??
                          updateErrors[entry.packageName];
                      return _ExtensionTile(
                        entry: entry,
                        installed: item,
                        busy:
                            _busy.contains(entry.packageName) ||
                            updates.isLoading,
                        error: error,
                        loaded: loaded.contains(entry.packageName),
                        onActivate: catalog.isLoading
                            ? null
                            : () => _activate(entry),
                        onRemove: () => _remove(entry),
                        onDetails: () => _details(entry),
                      );
                    },
                  ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: BestSpace.xl),
                  ),
                ];
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _LanguagePill extends StatelessWidget {
  const _LanguagePill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: active
          ? scheme.primaryContainer
          : scheme.surfaceContainerHighest.withValues(alpha: 0.65),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: active
              ? scheme.primary.withValues(alpha: 0.5)
              : scheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: InkWell(
        key: const ValueKey('directory-language-picker'),
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.translate_rounded,
                size: 16,
                color: active ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: active
                        ? scheme.onPrimaryContainer
                        : scheme.onSurface,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: active ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LanguagePickerSheet extends StatefulWidget {
  const _LanguagePickerSheet({required this.codes, required this.selected});

  final List<String> codes;
  final String selected;

  @override
  State<_LanguagePickerSheet> createState() => _LanguagePickerSheetState();
}

class _LanguagePickerSheetState extends State<_LanguagePickerSheet> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final q = _query.text.trim().toLowerCase();

    bool matches(String code) {
      if (q.isEmpty) return true;
      return code.toLowerCase().contains(q) ||
          _languageFullLabel(code, l10n).toLowerCase().contains(q);
    }

    final popular = [
      if (matches('*')) '*',
      for (final code in _popularLanguageCodes)
        if (widget.codes.contains(code) && matches(code)) code,
    ];
    final rest = widget.codes
        .where((c) => !_popularLanguageCodes.contains(c) && matches(c))
        .toList();

    Widget buildTile(String code) {
      final isSelected = code == widget.selected;
      return ListTile(
        dense: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        selected: isSelected,
        selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.45),
        leading: Icon(
          code == '*' ? Icons.public_rounded : Icons.translate_rounded,
          size: 20,
          color: isSelected ? scheme.primary : scheme.onSurfaceVariant,
        ),
        title: Text(
          _languageFullLabel(code, l10n),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        trailing: isSelected
            ? Icon(Icons.check_rounded, size: 20, color: scheme.primary)
            : null,
        onTap: () => Navigator.pop(context, code),
      );
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      maxChildSize: 0.9,
      minChildSize: 0.4,
      builder: (context, scrollController) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BestSpace.lg,
              0,
              BestSpace.lg,
              BestSpace.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rtl ? 'اختر اللغة' : 'Select language',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: BestSpace.sm),
                TextField(
                  controller: _query,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: BestSpace.md,
                      vertical: 10,
                    ),
                    hintText: rtl ? 'ابحث عن لغة...' : 'Search languages...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _query.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: l10n.cancel,
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(_query.clear),
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              controller: scrollController,
              padding: const EdgeInsets.symmetric(
                horizontal: BestSpace.sm,
                vertical: BestSpace.xs,
              ),
              children: [
                if (popular.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      BestSpace.md,
                      BestSpace.sm,
                      BestSpace.md,
                      BestSpace.xs,
                    ),
                    child: Text(
                      rtl ? 'اللغات الشائعة' : 'Popular',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  for (final code in popular) buildTile(code),
                ],
                if (rest.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      BestSpace.md,
                      BestSpace.md,
                      BestSpace.md,
                      BestSpace.xs,
                    ),
                    child: Text(
                      rtl ? 'كل اللغات' : 'All languages',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  for (final code in rest) buildTile(code),
                ],
                if (popular.isEmpty && rest.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(BestSpace.xl),
                    child: Center(
                      child: Text(
                        rtl ? 'لا توجد لغة مطابقة' : 'No matching languages',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: BestSpace.xs),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}

class _ExtensionTile extends StatelessWidget {
  const _ExtensionTile({
    required this.entry,
    required this.installed,
    required this.busy,
    required this.error,
    required this.loaded,
    required this.onActivate,
    required this.onRemove,
    required this.onDetails,
  });
  final ExtensionEntry entry;
  final InstalledExtension? installed;
  final bool busy;
  final bool loaded;
  final String? error;
  final VoidCallback? onActivate;
  final VoidCallback onRemove;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final newer =
        installed != null && entry.versionCode > installed!.versionCode;
    final String? status = entry.apkUrl.isEmpty
        ? l10n.directoryUnavailable
        : installed == null
        ? null
        : loaded
        ? l10n.directoryLoaded
        : l10n.extensionsFailed(1);

    final iconUrl = _resolvedIconUrl(entry);
    final Widget fallbackIcon = Icon(
      entry.kind == 'anime'
          ? Icons.play_circle_outline_rounded
          : Icons.menu_book_rounded,
      size: 20,
      color: scheme.onSurfaceVariant,
    );

    return Column(
      key: ValueKey(entry.packageName),
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onDetails,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: BestSpace.lg,
              vertical: 10,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(
                      alpha: 0.7,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: iconUrl == null
                      ? fallbackIcon
                      : Image.network(
                          iconUrl,
                          width: 40,
                          height: 40,
                          fit: BoxFit.cover,
                          cacheWidth: 96,
                          errorBuilder: (_, error, stack) => fallbackIcon,
                        ),
                ),
                const SizedBox(width: BestSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.name.replaceFirst(
                          RegExp(r'^Aniyomi:\s*', caseSensitive: false),
                          '',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 6,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${entry.kind == 'anime' ? l10n.kindAnime : l10n.kindManga} · ${entry.languages.join(', ').toUpperCase()} · v${entry.version}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          if (entry.contentWarning != 'safe')
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: entry.nsfw
                                    ? scheme.errorContainer.withValues(
                                        alpha: 0.65,
                                      )
                                    : scheme.surfaceContainerHighest.withValues(
                                        alpha: 0.8,
                                      ),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                entry.nsfw
                                    ? l10n.directoryNsfw
                                    : l10n.directoryMixed,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                  color: entry.nsfw
                                      ? scheme.onErrorContainer
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (newer)
                        Text(
                          'v${installed!.versionName} → v${entry.version}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                      if (status != null)
                        Text(
                          status,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      if (error != null)
                        Text(
                          error!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: BestSpace.sm),
                if (busy)
                  const SizedBox(
                    width: 34,
                    height: 34,
                    child: Padding(
                      padding: EdgeInsets.all(7),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (installed == null || newer)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _CompactActionPill(
                        label: newer
                            ? l10n.directoryUpdates
                            : l10n.directoryActivate,
                        emphasized: newer,
                        onPressed: entry.apkUrl.isEmpty ? null : onActivate,
                      ),
                      if (installed != null)
                        PopupMenuButton<String>(
                          tooltip: l10n.directoryDetails,
                          padding: EdgeInsets.zero,
                          onSelected: (value) =>
                              value == 'remove' ? onRemove() : onDetails(),
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'details',
                              child: Text(l10n.directoryDetails),
                            ),
                            PopupMenuItem(
                              value: 'remove',
                              child: Text(l10n.directoryRemove),
                            ),
                          ],
                        ),
                    ],
                  )
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: l10n.directoryDetails,
                        padding: EdgeInsets.zero,
                        onSelected: (value) =>
                            value == 'remove' ? onRemove() : onDetails(),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'details',
                            child: Text(l10n.directoryDetails),
                          ),
                          PopupMenuItem(
                            value: 'remove',
                            child: Text(l10n.directoryRemove),
                          ),
                        ],
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        Divider(
          height: 1,
          indent: 56 + BestSpace.lg,
          endIndent: BestSpace.lg,
          color: scheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ],
    );
  }
}

class _CompactActionPill extends StatelessWidget {
  const _CompactActionPill({
    required this.label,
    required this.emphasized,
    required this.onPressed,
  });

  final String label;
  final bool emphasized;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final disabled = onPressed == null;
    final bgColor = disabled
        ? scheme.surfaceContainerHighest.withValues(alpha: 0.5)
        : emphasized
        ? scheme.primaryContainer
        : scheme.primaryContainer.withValues(alpha: 0.42);
    final fgColor = disabled ? scheme.onSurfaceVariant : scheme.primary;
    final borderColor = disabled
        ? scheme.outlineVariant.withValues(alpha: 0.4)
        : scheme.primary.withValues(alpha: emphasized ? 0.65 : 0.45);

    return Material(
      color: bgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onPressed,
        child: Container(
          constraints: const BoxConstraints(minHeight: 32, minWidth: 64),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              color: fgColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
