import 'dart:io';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import '../updates.dart';
import 'diagnostics.dart';

/// Builds, reviews and shares the diagnostics bundle. Screens and secrets stay
/// out: the reader sees exactly what will leave the phone before sharing.
class SettingsDiagnosticsScreen extends ConsumerStatefulWidget {
  const SettingsDiagnosticsScreen({super.key});

  @override
  ConsumerState<SettingsDiagnosticsScreen> createState() =>
      _SettingsDiagnosticsScreenState();
}

class _SettingsDiagnosticsScreenState
    extends ConsumerState<SettingsDiagnosticsScreen> {
  bool _busy = false;

  Map<String, Object?> _settingsSummary() {
    final settings = ref.read(settingsProvider);
    return <String, Object?>{
      'language': settings.languageCode ?? 'system',
      'themeMode': settings.themeMode.name,
      'themePreset': ref.read(themePresetProvider).name,
      'colorTheme': settings.colorTheme.name,
      'fontScale': settings.fontScale,
      'reduceMotion': settings.reduceMotion,
      'dataSaver': settings.dataSaver,
      'imageQuality': settings.imageQuality.name,
      'wifiOnly': settings.wifiOnly,
      'downloadConcurrency': settings.downloadConcurrency,
      'autoRefreshLibrary': settings.autoRefreshLibrary,
      'biometricLockEnabled': settings.biometricLockEnabled,
      'idleLockMinutes': settings.idleLockMinutes,
      'securePreview': settings.securePreview,
      'autoBackupEnabled': settings.autoBackupEnabled,
      'autoBackupDays': settings.autoBackupDays,
      'autoBackupKeep': settings.autoBackupKeep,
      'profiles': ref.read(profilesProvider).profiles.length,
    };
  }

  List<Map<String, Object?>> _sources() {
    final registry = ref.read(sourceRegistryProvider);
    final health = ref.read(sourceHealthProvider);
    return [
      for (final source in registry.all)
        <String, Object?>{
          'id': source.id,
          'name': source.name,
          'tested': health[source.id]?.tested ?? false,
          'failed': health[source.id]?.failed ?? false,
          'lastLatencyMs': health[source.id]?.lastLatencyMs ?? 0,
          'lastSuccessAt': health[source.id]?.lastSuccessAt ?? 0,
          'lastFailureAt': health[source.id]?.lastFailureAt ?? 0,
        },
    ];
  }

  Future<void> _export() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final build = ref.read(appBuildProvider).value;
    final logs = DiagnosticsLog.instance.entries;
    final sources = _sources();
    final summary = _settingsSummary();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.diagnosticsReviewTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.diagnosticsReviewBody),
              const SizedBox(height: BestSpace.md),
              Text(
                '${l10n.diagnosticsSectionSources}: ${sources.length}',
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
              Text(
                '${l10n.diagnosticsSectionLogs}: ${logs.length} ${l10n.diagnosticsEntries}',
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
              Text(
                '${l10n.diagnosticsSectionSettings}: ${summary.length}',
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(MaterialLocalizations.of(dialogContext).cancelButtonLabel),
          ),
          FilledButton(
            key: const ValueKey('diagnostics-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.diagnosticsExportAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final bundle = encodeDiagnosticsBundle(
        appVersion: build?.version ?? 'unknown',
        appBuild: build?.build ?? 'unknown',
        platform: Platform.operatingSystem,
        operatingSystem: Platform.operatingSystemVersion,
        dartVersion: Platform.version.split(' ').first,
        settingsSummary: summary,
        sources: sources,
        logs: logs,
      );
      final root = ref.read(downloadRootProvider);
      final directory = Directory(p.join(root.path, 'diagnostics'));
      await directory.create(recursive: true);
      final stamp = DateTime.now().toUtc().millisecondsSinceEpoch;
      final file = File(p.join(directory.path, 'best-diagnostics-$stamp.json'));
      await file.writeAsString(bundle, flush: true);
      await ref.read(backupFileSharerProvider).share(
            file.path,
            title: l10n.diagnosticsTitle,
          );
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.diagnosticsExported)),
      );
    } catch (_) {
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.diagnosticsExportFailed)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final build = ref.watch(appBuildProvider).value;
    final logs = DiagnosticsLog.instance.entries;
    final sourceCount = ref.watch(sourceRegistryProvider).all.length;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.diagnosticsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Text(
            l10n.diagnosticsSubtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(BestRadius.lg),
              color: theme.colorScheme.surfaceContainerLow,
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _row(
                  theme,
                  l10n.diagnosticsSectionVersions,
                  build == null
                      ? l10n.statusUnknown
                      : '${build.version} (${build.build})',
                ),
                const SizedBox(height: 8),
                _row(
                  theme,
                  l10n.diagnosticsSectionSources,
                  '$sourceCount',
                ),
                const SizedBox(height: 8),
                _row(
                  theme,
                  l10n.diagnosticsSectionLogs,
                  '${logs.length} ${l10n.diagnosticsEntries}',
                ),
                const SizedBox(height: 10),
                Text(
                  l10n.diagnosticsCopyNote,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            key: const ValueKey('diagnostics-export'),
            onPressed: _busy ? null : _export,
            icon: const Icon(Icons.ios_share_rounded, size: 18),
            label: Text(l10n.diagnosticsExportAction),
          ),
        ],
      ),
    );
  }

  Widget _row(ThemeData theme, String label, String value) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
