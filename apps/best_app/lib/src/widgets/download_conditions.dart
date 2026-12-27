import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../download/download_automation.dart';
import '../download/download_rules.dart';
import '../labels.dart';
import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import 'download_data_usage_dialog.dart';
import 'download_storage_dialog.dart';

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

/// Opens the sheet that owns the queue conditions and the download rules
/// (schedule, auto-delete, retry, auto-download, reconnect resume, quality)
/// plus the storage and data-usage tools.
Future<void> showDownloadConditionsSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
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
  late DownloadRules _rules;

  @override
  void initState() {
    super.initState();
    final preferences = ref.read(preferencesProvider);
    final conditions = readDownloadConditions(preferences);
    _chargingOnly = conditions.chargingOnly;
    _batterySaver = conditions.batterySaver;
    _rules = DownloadRules.read(preferences);
  }

  SharedPreferences? get _preferences => ref.read(preferencesProvider);

  void _storeCondition(String key, bool value) {
    final preferences = _preferences;
    if (preferences != null) unawaited(preferences.setBool(key, value));
  }

  void _rulesChanged(DownloadRules next) {
    setState(() => _rules = next);
    unawaited(
        ref.read(downloadAutomationProvider.notifier).rulesChanged(next));
  }

  void _setBool(String key, bool value, DownloadRules Function(DownloadRules) apply) {
    final preferences = _preferences;
    if (preferences != null) unawaited(preferences.setBool(key, value));
    _rulesChanged(apply(_rules));
  }

  void _setInt(String key, int value, DownloadRules Function(DownloadRules) apply) {
    final preferences = _preferences;
    if (preferences != null) unawaited(preferences.setInt(key, value));
    _rulesChanged(apply(_rules));
  }

  Future<void> _pickScheduleTime() async {
    final initial = TimeOfDay(
      hour: _rules.scheduleMinute ~/ 60,
      minute: _rules.scheduleMinute % 60,
    );
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null || !mounted) return;
    _setInt(
      downloadScheduleMinuteKey,
      picked.hour * 60 + picked.minute,
      (rules) => rules.copyWith(scheduleMinute: picked.hour * 60 + picked.minute),
    );
  }

  String _formatMinute(int minute, BuildContext context) {
    final time = TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
    return time.format(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final automation = ref.watch(downloadAutomationProvider);
    final now = DateTime.now();
    final nextStart = downloadNextScheduleStart(now, _rules.scheduleMinute);
    final inWindow = downloadScheduleIsActive(now, _rules.scheduleMinute);
    final bodyStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      height: 1.5,
    );

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.downloadConditions, style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(l10n.downloadConditionsBody, style: bodyStyle),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const ValueKey('downloads-charging-only'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.downloadChargingOnly),
                subtitle: Text(l10n.downloadChargingOnlyBody),
                value: _chargingOnly,
                onChanged: (value) {
                  setState(() => _chargingOnly = value);
                  _storeCondition(downloadChargingOnlyPrefKey, value);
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
                  _storeCondition(downloadBatterySaverPrefKey, value);
                },
              ),
              const Divider(height: 20),
              _SectionTitle(l10n.downloadScheduleTitle),
              const SizedBox(height: 4),
              Text(l10n.downloadScheduleBody, style: bodyStyle),
              SwitchListTile(
                key: const ValueKey('downloads-schedule-enabled'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.downloadScheduleEnabled),
                value: _rules.scheduleEnabled,
                onChanged: (value) => _setBool(
                  downloadScheduleEnabledKey,
                  value,
                  (rules) => rules.copyWith(scheduleEnabled: value),
                ),
              ),
              if (_rules.scheduleEnabled) ...[
                ListTile(
                  key: const ValueKey('downloads-schedule-time'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: const Icon(Icons.schedule_rounded, size: 22),
                  title: Text(l10n.downloadScheduleTime),
                  subtitle: Text(
                    inWindow
                        ? l10n.downloadScheduleActive
                        : '${l10n.downloadScheduleNext} '
                            '${shortDateTime(nextStart.millisecondsSinceEpoch)}',
                  ),
                  trailing: Text(
                    _formatMinute(_rules.scheduleMinute, context),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  onTap: _pickScheduleTime,
                ),
                SwitchListTile(
                  key: const ValueKey('downloads-schedule-wifi-only'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.downloadScheduleWifi),
                  subtitle: Text(l10n.downloadScheduleWifiBody),
                  value: _rules.scheduleWifiOnly,
                  onChanged: (value) => _setBool(
                    downloadScheduleWifiOnlyKey,
                    value,
                    (rules) => rules.copyWith(scheduleWifiOnly: value),
                  ),
                ),
                if (automation.isHoldingForSchedule)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '${l10n.downloadScheduleHolding} · '
                      '${automation.heldCount}',
                      key: const ValueKey('downloads-schedule-holding'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
              const Divider(height: 20),
              _SectionTitle(l10n.downloadAutoDeleteTitle),
              const SizedBox(height: 4),
              Text(l10n.downloadAutoDeleteBody, style: bodyStyle),
              SwitchListTile(
                key: const ValueKey('downloads-auto-delete-read'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.downloadAutoDeleteRead),
                subtitle: Text(l10n.downloadAutoDeleteReadBody),
                value: _rules.autoDeleteRead,
                onChanged: (value) => _setBool(
                  downloadAutoDeleteReadKey,
                  value,
                  (rules) => rules.copyWith(autoDeleteRead: value),
                ),
              ),
              _RuleLabel(l10n.downloadAutoDeleteAge),
              _RuleChips<int>(
                options: [
                  (value: 0, label: l10n.downloadAutoDeleteCapOff, key: const ValueKey('downloads-auto-delete-days-0')),
                  (value: 7, label: l10n.downloadAutoDeleteDays7, key: const ValueKey('downloads-auto-delete-days-7')),
                  (value: 30, label: l10n.downloadAutoDeleteDays30, key: const ValueKey('downloads-auto-delete-days-30')),
                  (value: 90, label: l10n.downloadAutoDeleteDays90, key: const ValueKey('downloads-auto-delete-days-90')),
                ],
                value: _rules.autoDeleteDays,
                onSelected: (value) => _setInt(
                  downloadAutoDeleteDaysKey,
                  value,
                  (rules) => rules.copyWith(autoDeleteDays: value),
                ),
              ),
              const SizedBox(height: 8),
              _RuleLabel(l10n.downloadAutoDeleteCap),
              _RuleChips<int>(
                options: [
                  (value: 0, label: l10n.downloadAutoDeleteCapOff, key: const ValueKey('downloads-auto-delete-cap-0')),
                  (value: 5, label: l10n.downloadAutoDeleteCap5, key: const ValueKey('downloads-auto-delete-cap-5')),
                  (value: 10, label: l10n.downloadAutoDeleteCap10, key: const ValueKey('downloads-auto-delete-cap-10')),
                  (value: 20, label: l10n.downloadAutoDeleteCap20, key: const ValueKey('downloads-auto-delete-cap-20')),
                ],
                value: _rules.autoDeleteCap,
                onSelected: (value) => _setInt(
                  downloadAutoDeleteCapKey,
                  value,
                  (rules) => rules.copyWith(autoDeleteCap: value),
                ),
              ),
              const Divider(height: 20),
              _SectionTitle(l10n.downloadRetryTitle),
              const SizedBox(height: 4),
              Text(l10n.downloadRetryBody, style: bodyStyle),
              SwitchListTile(
                key: const ValueKey('downloads-retry-enabled'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.downloadRetryEnabled),
                value: _rules.retryEnabled,
                onChanged: (value) => _setBool(
                  downloadRetryEnabledKey,
                  value,
                  (rules) => rules.copyWith(retryEnabled: value),
                ),
              ),
              const Divider(height: 20),
              _SectionTitle(l10n.downloadAutoSeriesTitle),
              const SizedBox(height: 4),
              Text(l10n.downloadAutoSeriesBody, style: bodyStyle),
              SwitchListTile(
                key: const ValueKey('downloads-auto-series-enabled'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.downloadAutoSeriesEnabled),
                value: _rules.autoSeriesEnabled,
                onChanged: (value) => _setBool(
                  downloadAutoSeriesEnabledKey,
                  value,
                  (rules) => rules.copyWith(autoSeriesEnabled: value),
                ),
              ),
              _RuleLabel(l10n.downloadAutoSeriesCap),
              _RuleChips<int>(
                options: [
                  (value: 1, label: l10n.downloadAutoSeriesCap1, key: const ValueKey('downloads-auto-series-cap-1')),
                  (value: 2, label: l10n.downloadAutoSeriesCap2, key: const ValueKey('downloads-auto-series-cap-2')),
                  (value: 5, label: l10n.downloadAutoSeriesCap5, key: const ValueKey('downloads-auto-series-cap-5')),
                ],
                value: _rules.autoSeriesCap,
                onSelected: (value) => _setInt(
                  downloadAutoSeriesCapKey,
                  value,
                  (rules) => rules.copyWith(autoSeriesCap: value),
                ),
              ),
              if (automation.autoQueued > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${l10n.downloadAutoSeriesQueued} · ${automation.autoQueued}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              const Divider(height: 20),
              _SectionTitle(l10n.downloadResumeTitle),
              const SizedBox(height: 4),
              Text(l10n.downloadResumeBody, style: bodyStyle),
              SwitchListTile(
                key: const ValueKey('downloads-resume-reconnect'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.downloadResumeEnabled),
                value: _rules.resumeOnReconnect,
                onChanged: (value) => _setBool(
                  downloadResumeReconnectKey,
                  value,
                  (rules) => rules.copyWith(resumeOnReconnect: value),
                ),
              ),
              const Divider(height: 20),
              _SectionTitle(l10n.downloadQualityTitle),
              const SizedBox(height: 4),
              Text(l10n.downloadQualityBody, style: bodyStyle),
              const SizedBox(height: 8),
              _RuleChips<DownloadQuality>(
                options: [
                  (value: DownloadQuality.original, label: l10n.downloadQualityOriginal, key: const ValueKey('downloads-quality-original')),
                  (value: DownloadQuality.saver, label: l10n.downloadQualitySaver, key: const ValueKey('downloads-quality-saver')),
                ],
                value: _rules.quality,
                onSelected: (value) {
                  final preferences = _preferences;
                  if (preferences != null) {
                    unawaited(preferences.setString(
                      downloadQualityKey,
                      value == DownloadQuality.saver ? 'saver' : 'original',
                    ));
                  }
                  _rulesChanged(_rules.copyWith(quality: value));
                },
              ),
              const SizedBox(height: 6),
              Text(
                l10n.downloadQualityNote,
                key: const ValueKey('downloads-quality-note'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const Divider(height: 20),
              _SectionTitle(l10n.downloadToolsTitle),
              ListTile(
                key: const ValueKey('downloads-data-usage'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.insights_outlined, size: 22),
                title: Text(l10n.downloadUsageTitle),
                subtitle: Text(l10n.downloadUsageBody),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => unawaited(showDownloadDataUsageDialog(context)),
              ),
              ListTile(
                key: const ValueKey('downloads-storage-cleanup'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cleaning_services_outlined, size: 22),
                title: Text(l10n.downloadStorageTitle),
                subtitle: Text(l10n.downloadStorageBody),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => unawaited(showDownloadStorageDialog(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
    );
  }
}

class _RuleLabel extends StatelessWidget {
  const _RuleLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Text(
        text,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _RuleChips<T> extends StatelessWidget {
  const _RuleChips({
    required this.options,
    required this.value,
    required this.onSelected,
  });

  final List<({T value, String label, Key key})> options;
  final T value;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final option in options)
          ChoiceChip(
            key: option.key,
            label: Text(option.label),
            selected: option.value == value,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: (_) => onSelected(option.value),
          ),
      ],
    );
  }
}
