import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

const String _enabledKey = 'shortcuts_enabled';
const String _numberKeysKey = 'shortcuts_number_keys';

class AppShortcutSettings {
  const AppShortcutSettings({
    this.enabled = true,
    this.numberKeysSwitchTabs = true,
  });

  final bool enabled;

  /// When false, digits only switch tabs with Alt held.
  final bool numberKeysSwitchTabs;
}

class AppShortcutSettingsController extends Notifier<AppShortcutSettings> {
  @override
  AppShortcutSettings build() {
    final prefs = ref.watch(preferencesProvider);
    return AppShortcutSettings(
      enabled: prefs?.getBool(_enabledKey) ?? true,
      numberKeysSwitchTabs: prefs?.getBool(_numberKeysKey) ?? true,
    );
  }

  void setEnabled(bool value) {
    if (state.enabled == value) return;
    state = AppShortcutSettings(
      enabled: value,
      numberKeysSwitchTabs: state.numberKeysSwitchTabs,
    );
    unawaited(ref.read(preferencesProvider)?.setBool(_enabledKey, value));
  }

  void setNumberKeysSwitchTabs(bool value) {
    if (state.numberKeysSwitchTabs == value) return;
    state = AppShortcutSettings(
      enabled: state.enabled,
      numberKeysSwitchTabs: value,
    );
    unawaited(ref.read(preferencesProvider)?.setBool(_numberKeysKey, value));
  }
}

final NotifierProvider<AppShortcutSettingsController, AppShortcutSettings>
appShortcutSettingsProvider =
    NotifierProvider<AppShortcutSettingsController, AppShortcutSettings>(
      AppShortcutSettingsController.new,
    );
