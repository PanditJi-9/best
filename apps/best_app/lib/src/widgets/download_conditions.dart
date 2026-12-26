import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';

/// Preferences keys owned by the Downloads screen. They are read straight from
/// [preferencesProvider] so the queue policy can check them without a new
/// settings field.
const String downloadChargingOnlyPrefKey = 'downloads_charging_only';
const String downloadBatterySaverPrefKey = 'downloads_battery_saver';

/// Extra conditions a person can require before queued work starts.
class DownloadConditions {
  const DownloadConditions({
    this.chargingOnly = false,
    this.batterySaver = false,
  });

  final bool chargingOnly;
  final bool batterySaver;
}

DownloadConditions readDownloadConditions(SharedPreferences? preferences) =>
    DownloadConditions(
      chargingOnly: preferences?.getBool(downloadChargingOnlyPrefKey) ?? false,
      batterySaver: preferences?.getBool(downloadBatterySaverPrefKey) ?? false,
    );

/// Pure gate shared by the queue policy and tests: true when the optional
/// charging and battery-saver conditions are satisfied.
bool downloadConditionsAllow(
  DownloadConditions conditions, {
  required bool charging,
  required bool batterySaver,
}) =>
    (!conditions.chargingOnly || charging) &&
    (!conditions.batterySaver || !batterySaver);

/// Opens the small sheet that owns the two persisted conditions.
Future<void> showDownloadConditionsSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _DownloadConditionsSheet(),
    );

class _DownloadConditionsSheet extends ConsumerStatefulWidget {
  const _DownloadConditionsSheet();

  @override
  ConsumerState<_DownloadConditionsSheet> createState() =>
      _DownloadConditionsSheetState();
}

class _DownloadConditionsSheetState
    extends ConsumerState<_DownloadConditionsSheet> {
  late bool _chargingOnly;
  late bool _batterySaver;

  @override
  void initState() {
    super.initState();
    final conditions = readDownloadConditions(ref.read(preferencesProvider));
    _chargingOnly = conditions.chargingOnly;
    _batterySaver = conditions.batterySaver;
  }

  void _store(String key, bool value) {
    final preferences = ref.read(preferencesProvider);
    if (preferences != null) unawaited(preferences.setBool(key, value));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.downloadConditions, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              l10n.downloadConditionsBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const ValueKey('downloads-charging-only'),
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.downloadChargingOnly),
              subtitle: Text(l10n.downloadChargingOnlyBody),
              value: _chargingOnly,
              onChanged: (value) {
                setState(() => _chargingOnly = value);
                _store(downloadChargingOnlyPrefKey, value);
              },
            ),
            SwitchListTile(
              key: const ValueKey('downloads-battery-saver'),
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.downloadBatterySaver),
              subtitle: Text(l10n.downloadBatterySaverBody),
              value: _batterySaver,
              onChanged: (value) {
                setState(() => _batterySaver = value);
                _store(downloadBatterySaverPrefKey, value);
              },
            ),
          ],
        ),
      ),
    );
  }
}
