import 'dart:async';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'l10n/generated/app_localizations.dart';
import 'providers.dart';
import 'router.dart';
import 'network.dart';
import 'security/secure_preview.dart';
import 'settings/app_theme.dart';
import 'settings/diagnostics.dart';
import 'settings/whats_new.dart';
import 'updates.dart';
import 'navigation.dart';

const String _whatsNewSeenKey = 'whats_new_seen_version';

class BestApp extends ConsumerStatefulWidget {
  const BestApp({super.key});

  @override
  ConsumerState<BestApp> createState() => _BestAppState();
}

class _BestAppState extends ConsumerState<BestApp> with WidgetsBindingObserver {
  late final GoRouter _router = buildRouter();
  Timer? _updates;
  Timer? _idleTimer;
  Timer? _backupTimer;
  bool _foreground = true;
  bool _authenticated = false;
  bool _authenticating = false;
  bool _authFailed = false;
  bool _obscured = false;
  bool _whatsNewChecked = false;
  String? _whatsNewVersion;
  DateTime _lastTouch = DateTime.now();
  AppLocalizations? _l10n;

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.detached;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      DiagnosticsLog.instance.add('app launch');
      _checkUpdates();
      _checkAppUpdate();
      _checkBiometrics();
      _runAutoBackup();
      _maybeShowWhatsNew();
      final lock = ref.read(settingsProvider);
      if (lock.biometricLockEnabled && lock.securePreview) {
        unawaited(SecurePreview.setEnabled(true));
      }
    });
    _updates = Timer.periodic(const Duration(hours: 6), (_) => _checkUpdates());
    _idleTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _checkIdleLock(),
    );
    _backupTimer = Timer.periodic(
      const Duration(minutes: 30),
      (_) => _runAutoBackup(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasForeground = _foreground;
    _foreground = state == AppLifecycleState.resumed;
    final settings = ref.read(settingsProvider);
    if (state == AppLifecycleState.resumed) {
      _lastTouch = DateTime.now();
      if (_obscured && mounted) setState(() => _obscured = false);
      if (!wasForeground) DiagnosticsLog.instance.add('app resumed');
      _checkUpdates();
      _checkAppUpdate();
      _checkBiometrics();
      _runAutoBackup();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      if (settings.biometricLockEnabled &&
          settings.securePreview &&
          !_obscured &&
          mounted) {
        setState(() => _obscured = true);
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (settings.biometricLockEnabled) {
        if (mounted) {
          setState(() => _authenticated = false);
        } else {
          _authenticated = false;
        }
      }
      DiagnosticsLog.instance.add('app paused');
    }
  }

  Future<void> _checkBiometrics() async {
    if (!_foreground) return;
    final enabled = ref.read(settingsProvider).biometricLockEnabled;
    if (!enabled || _authenticated || _authenticating) return;
    final l10n = _l10n;
    if (l10n == null || !mounted) return;

    setState(() {
      _authenticating = true;
      _authFailed = false;
    });
    var ok = false;
    try {
      final client = ref.read(biometricClientProvider);
      ok = await client.authenticate(
        title: l10n.biometricUnlockTitle,
        subtitle: l10n.biometricUnlockBody,
      );
    } catch (_) {
      ok = false;
    } finally {
      if (mounted) {
        setState(() {
          _authenticating = false;
          _authFailed = !ok;
          _authenticated = ok;
          if (ok) _lastTouch = DateTime.now();
        });
      } else {
        _authenticating = false;
        _authenticated = ok;
      }
    }
  }

  void _checkIdleLock() {
    if (!mounted || !_foreground) return;
    final settings = ref.read(settingsProvider);
    if (!settings.biometricLockEnabled) return;
    final minutes = settings.idleLockMinutes;
    if (minutes <= 0 || !_authenticated) return;
    if (DateTime.now().difference(_lastTouch) >= Duration(minutes: minutes)) {
      DiagnosticsLog.instance.add('locked after idle timeout');
      setState(() => _authenticated = false);
    }
  }

  void _touch() {
    _lastTouch = DateTime.now();
  }

  Future<void> _runAutoBackup() async {
    if (!mounted) return;
    if (!ref.read(settingsProvider).autoBackupEnabled) return;
    try {
      await ref.read(autoBackupProvider.notifier).maybeRun();
    } catch (_) {
      // Automatic backup failures are logged inside the controller.
    }
  }

  Future<void> _maybeShowWhatsNew() async {
    if (_whatsNewChecked) return;
    _whatsNewChecked = true;
    final preferences = ref.read(preferencesProvider);
    if (preferences == null) return;
    final AppBuild build;
    try {
      build = await ref.read(appBuildProvider.future);
    } catch (_) {
      return;
    }
    final seen = preferences.getString(_whatsNewSeenKey);
    if (seen == build.version) return;
    await preferences.setString(_whatsNewSeenKey, build.version);
    if (!mounted || !_foreground) return;
    setState(() => _whatsNewVersion = build.version);
  }

  /// The release check is a plain GitHub read, so it waits for a real
  /// connection and lets [UpdateController] enforce its six-hour gap. A
  /// platform without the connectivity plugin reports `unknown`; that is not
  /// enough evidence to spend the reader's data.
  void _checkAppUpdate() {
    if (!mounted || !_foreground) return;
    final network = ref.read(networkProvider).value;
    if (network != NetworkKind.wifi && network != NetworkKind.mobile) return;
    unawaited(ref.read(updateProvider.notifier).check());
  }

  void _checkUpdates() {
    if (!mounted || !_foreground || !ref.read(extensionAutoUpdatesProvider)) {
      return;
    }
    final network = ref.read(networkProvider).value;
    if (network == NetworkKind.none) return;
    if (ref.read(settingsProvider).wifiOnly && network != NetworkKind.wifi) {
      return;
    }
    unawaited(ref.read(extensionUpdatesProvider.notifier).check());
  }

  void _onPinUnlocked() {
    setState(() {
      _authenticated = true;
      _authFailed = false;
      _lastTouch = DateTime.now();
    });
  }

  @override
  void dispose() {
    _updates?.cancel();
    _idleTimer?.cancel();
    _backupTimer?.cancel();
    unawaited(SecurePreview.setEnabled(false));
    WidgetsBinding.instance.removeObserver(this);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final hasPin = ref.watch(pinLockProvider) != null;
    ref.watch(backgroundDownloadsProvider);
    ref.listen(backgroundDownloadsProvider, (previous, next) {
      if (next.openRequests != (previous?.openRequests ?? 0)) {
        _router.go(Routes.downloads);
      }
    });
    ref.listen(networkProvider, (previous, next) {
      if (next.value == NetworkKind.wifi && previous?.value != next.value) {
        _checkUpdates();
      }
      if ((next.value == NetworkKind.wifi ||
              next.value == NetworkKind.mobile) &&
          previous?.value != next.value) {
        _checkAppUpdate();
      }
    });
    ref.listen(extensionAutoUpdatesProvider, (previous, enabled) {
      if (enabled) _checkUpdates();
    });
    ref.listen<bool>(
      settingsProvider.select(
        (value) => value.biometricLockEnabled && value.securePreview,
      ),
      (previous, next) {
        unawaited(SecurePreview.setEnabled(next));
      },
    );

    final locked = settings.biometricLockEnabled && !_authenticated;
    final themePreset = ref.watch(themePresetProvider);
    final platformReduceMotion = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
    final reduceMotion = settings.reduceMotion || platformReduceMotion;

    ThemeData themeFor(Brightness brightness) {
      // Silently migrate legacy overlapping AppThemeVariant choices into the
      // unified BestThemePreset system; only High Contrast layers on top.
      final effectivePreset = switch (settings.colorTheme) {
        AppThemeVariant.oledBlack => BestThemePreset.obsidianAmoled,
        AppThemeVariant.warm => BestThemePreset.paperInk,
        AppThemeVariant.standard || AppThemeVariant.highContrast => themePreset,
      };
      var theme = bestThemeForPreset(effectivePreset, brightness);
      if (settings.colorTheme == AppThemeVariant.highContrast) {
        theme = applyAppThemeVariant(
          theme,
          AppThemeVariant.highContrast,
          brightness,
        );
      }
      if (reduceMotion) theme = applyReducedMotion(theme);
      return theme;
    }

    return MaterialApp.router(
      onGenerateTitle: (context) => AppLocalizations.of(context).appName,
      debugShowCheckedModeBanner: false,
      theme: themeFor(Brightness.light),
      darkTheme: themeFor(Brightness.dark),
      themeMode: settings.themeMode,
      themeAnimationDuration: reduceMotion
          ? Duration.zero
          : kThemeAnimationDuration,
      locale: settings.languageCode == null
          ? null
          : Locale(settings.languageCode!),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      routerConfig: _router,
      builder: (BuildContext context, Widget? child) {
        final l10n = AppLocalizations.of(context);
        _l10n = l10n;
        var content = child ?? const SizedBox.shrink();
        // The default persists the historical 0.9–2.0 clamp so very large
        // system scales never clip fixed cards; an explicit app font scale
        // replaces the clamp with the chosen value.
        final media = MediaQuery.of(context);
        final scaler = settings.fontScale > 0
            ? TextScaler.linear(settings.fontScale)
            : media.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 2.0);
        content = MediaQuery(
          data: media.copyWith(
            textScaler: scaler,
            disableAnimations: settings.reduceMotion || media.disableAnimations,
          ),
          child: content,
        );
        if (locked) {
          content = _BiometricLockScreen(
            onUnlock: _checkBiometrics,
            busy: _authenticating,
            failed: _authFailed,
            title: l10n.lockTitle,
            body: l10n.lockBody,
            hint: l10n.biometricUnlockBody,
            unlockLabel: l10n.lockUnlockAction,
            busyLabel: l10n.lockBusy,
            failedLabel: l10n.lockFailed,
            retryLabel: l10n.retry,
            pinSet: hasPin,
            pinTitle: l10n.securityPinUnlockTitle,
            pinBody: l10n.securityPinUnlockBody,
            pinUseLabel: l10n.securityPinUse,
            pinConfirmLabel: l10n.lockUnlockAction,
            pinWrongLabel: l10n.securityPinWrong,
            verifyPin: (pin) => ref.read(pinLockProvider.notifier).verify(pin),
            onPinUnlocked: _onPinUnlocked,
          );
        } else if (_whatsNewVersion != null) {
          content = WhatsNewScreen(
            version: _whatsNewVersion!,
            onDismiss: () => setState(() => _whatsNewVersion = null),
          );
        } else if (_obscured) {
          content = const _PrivacyCover();
        }
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _touch(),
          onPointerSignal: (_) => _touch(),
          child: content,
        );
      },
    );
  }
}

/// Opaque cover shown while Best is in the app switcher so the last screen is
/// never visible in a thumbnail.
class _PrivacyCover extends StatelessWidget {
  const _PrivacyCover();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('privacy-cover'),
      color: scheme.surface,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BestMark(size: 64),
            const SizedBox(height: 18),
            Icon(Icons.lock_rounded, size: 30, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _BiometricLockScreen extends StatefulWidget {
  const _BiometricLockScreen({
    required this.onUnlock,
    required this.busy,
    required this.failed,
    required this.title,
    required this.body,
    required this.hint,
    required this.unlockLabel,
    required this.busyLabel,
    required this.failedLabel,
    required this.retryLabel,
    required this.pinSet,
    required this.pinTitle,
    required this.pinBody,
    required this.pinUseLabel,
    required this.pinConfirmLabel,
    required this.pinWrongLabel,
    required this.verifyPin,
    required this.onPinUnlocked,
  });

  final Future<void> Function() onUnlock;
  final bool busy;
  final bool failed;
  final String title;
  final String body;
  final String hint;
  final String unlockLabel;
  final String busyLabel;
  final String failedLabel;
  final String retryLabel;
  final bool pinSet;
  final String pinTitle;
  final String pinBody;
  final String pinUseLabel;
  final String pinConfirmLabel;
  final String pinWrongLabel;
  final bool Function(String pin) verifyPin;
  final VoidCallback onPinUnlocked;

  @override
  State<_BiometricLockScreen> createState() => _BiometricLockScreenState();
}

class _BiometricLockScreenState extends State<_BiometricLockScreen> {
  final TextEditingController _pin = TextEditingController();
  bool _showPin = false;
  String? _pinError;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  void _submitPin() {
    final value = _pin.text.trim();
    if (widget.verifyPin(value)) {
      _pin.clear();
      widget.onPinUnlocked();
      return;
    }
    setState(() => _pinError = widget.pinWrongLabel);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return PopScope(
      canPop: false,
      child: Material(
        color: scheme.surface,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.45),
              radius: 0.9,
              colors: [scheme.primary.withValues(alpha: 0.16), scheme.surface],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const BestMark(size: 56),
                        const SizedBox(height: 28),
                        Container(
                          width: 84,
                          height: 84,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: scheme.primary.withValues(alpha: 0.12),
                            border: Border.all(
                              color: scheme.primary.withValues(alpha: 0.40),
                              width: 1.5,
                            ),
                          ),
                          child: Icon(
                            _showPin
                                ? Icons.pin_rounded
                                : Icons.fingerprint_rounded,
                            size: 46,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          _showPin ? widget.pinTitle : widget.title,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _showPin ? widget.pinBody : widget.body,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.6,
                          ),
                        ),
                        if (widget.failed && !_showPin) ...[
                          const SizedBox(height: 16),
                          Semantics(
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.errorContainer.withValues(
                                  alpha: 0.55,
                                ),
                                borderRadius: BorderRadius.circular(
                                  BestRadius.md,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.error_outline_rounded,
                                    size: 18,
                                    color: scheme.error,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      widget.failedLabel,
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: scheme.error,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (!_showPin) ...[
                          const SizedBox(height: 32),
                          FilledButton.icon(
                            key: const ValueKey('lock-unlock'),
                            onPressed: widget.busy ? null : widget.onUnlock,
                            icon: widget.busy
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.lock_open_rounded),
                            label: Text(
                              widget.busy
                                  ? widget.busyLabel
                                  : widget.failed
                                  ? widget.retryLabel
                                  : widget.unlockLabel,
                            ),
                          ),
                          if (widget.pinSet) ...[
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              key: const ValueKey('lock-use-pin'),
                              onPressed: widget.busy
                                  ? null
                                  : () => setState(() {
                                      _showPin = true;
                                      _pinError = null;
                                    }),
                              icon: const Icon(Icons.pin_outlined, size: 18),
                              label: Text(widget.pinUseLabel),
                            ),
                          ],
                          const SizedBox(height: 14),
                          Text(
                            widget.hint,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                        ] else ...[
                          const SizedBox(height: 22),
                          TextField(
                            key: const ValueKey('lock-pin-field'),
                            controller: _pin,
                            autofocus: true,
                            obscureText: true,
                            keyboardType: TextInputType.number,
                            maxLength: 8,
                            enabled: !widget.busy,
                            onSubmitted: (_) => _submitPin(),
                            decoration: InputDecoration(
                              counterText: '',
                              errorText: _pinError,
                              prefixIcon: const Icon(
                                Icons.pin_outlined,
                                size: 18,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          FilledButton(
                            key: const ValueKey('lock-pin-confirm'),
                            onPressed: widget.busy ? null : _submitPin,
                            child: Text(widget.pinConfirmLabel),
                          ),
                          const SizedBox(height: 10),
                          TextButton(
                            key: const ValueKey('lock-pin-back'),
                            onPressed: () => setState(() {
                              _showPin = false;
                              _pinError = null;
                              _pin.clear();
                            }),
                            child: Text(widget.unlockLabel),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
