import 'dart:io';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// One screen that explains every permission Best can ask for, why it needs
/// it, and jumps to the system settings page that controls it.
class PermissionsGuideScreen extends ConsumerStatefulWidget {
  const PermissionsGuideScreen({super.key});

  @override
  ConsumerState<PermissionsGuideScreen> createState() =>
      _PermissionsGuideScreenState();
}

class _PermissionsGuideScreenState
    extends ConsumerState<PermissionsGuideScreen> {
  String? _packageName;
  bool? _biometricReady;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _packageName = info.packageName);
    } catch (_) {
      // Widget tests and unsupported platforms have no package metadata.
    }
    var ready = false;
    try {
      ready = await ref.read(biometricClientProvider).canAuthenticate();
    } catch (_) {
      ready = false;
    }
    if (mounted) setState(() => _biometricReady = ready);
  }

  Future<void> _openSystemSettings() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final package = _packageName;
    var opened = false;
    if (Platform.isAndroid && package != null && package.isNotEmpty) {
      for (final uri in [
        Uri.parse('package:$package'),
        Uri.parse('android.settings.APPLICATION_DETAILS_SETTINGS'),
      ]) {
        try {
          opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
        } catch (_) {
          opened = false;
        }
        if (opened) break;
      }
    } else {
      try {
        opened = await launchUrl(
          Uri.parse('app-settings:'),
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {
        opened = false;
      }
    }
    if (!opened) {
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.permissionsOpenFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final entries = <(IconData, String, String, String?)>[
      (
        Icons.notifications_active_outlined,
        l10n.permissionsNotificationsTitle,
        l10n.permissionsNotificationsBody,
        null,
      ),
      (
        Icons.folder_outlined,
        l10n.permissionsFilesTitle,
        l10n.permissionsFilesBody,
        null,
      ),
      (
        Icons.fingerprint_rounded,
        l10n.permissionsBiometricTitle,
        l10n.permissionsBiometricBody,
        _biometricReady == null
            ? null
            : _biometricReady!
                ? l10n.permissionsGranted
                : l10n.permissionsNeedsAction,
      ),
      (
        Icons.battery_saver_outlined,
        l10n.permissionsBatteryTitle,
        l10n.permissionsBatteryBody,
        null,
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l10n.permissionsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Text(
            l10n.permissionsSubtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          for (final (icon, title, body, status) in entries) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(BestRadius.lg),
                color: theme.colorScheme.surfaceContainerLow,
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              title,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (status != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary.withValues(
                                    alpha: 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    BestRadius.pill,
                                  ),
                                ),
                                child: Text(
                                  status,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          body,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const ValueKey('permissions-open-settings'),
            onPressed: _openSystemSettings,
            icon: const Icon(Icons.settings_outlined, size: 18),
            label: Text(l10n.permissionsOpenSettings),
          ),
        ],
      ),
    );
  }
}
