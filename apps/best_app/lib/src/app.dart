import 'dart:async';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'l10n/generated/app_localizations.dart';
import 'providers.dart';
import 'router.dart';
import 'network.dart';
import 'updates.dart';
import 'navigation.dart';

class BestApp extends ConsumerStatefulWidget {
  const BestApp({super.key});

  @override
  ConsumerState<BestApp> createState() => _BestAppState();
}

class _BestAppState extends ConsumerState<BestApp> with WidgetsBindingObserver {
  late final GoRouter _router = buildRouter();
  Timer? _updates;
  bool _foreground = true;
  bool _authenticated = false;
  bool _authenticating = false;
  bool _authFailed = false;
  AppLocalizations? _l10n;

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.detached;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkUpdates();
      _checkAppUpdate();
      _checkBiometrics();
    });
    _updates = Timer.periodic(const Duration(hours: 6), (_) => _checkUpdates());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      _checkUpdates();
      _checkAppUpdate();
      _checkBiometrics();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (ref.read(settingsProvider).biometricLockEnabled) {
        setState(() => _authenticated = false);
      }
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
        });
      } else {
        _authenticating = false;
        _authenticated = ok;
      }
    }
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

  @override
  void dispose() {
    _updates?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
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

    final locked = settings.biometricLockEnabled && !_authenticated;
    final themePreset = ref.watch(themePresetProvider);

    return MaterialApp.router(
      onGenerateTitle: (context) => AppLocalizations.of(context).appName,
      debugShowCheckedModeBanner: false,
      theme: bestThemeForPreset(themePreset, Brightness.light),
      darkTheme: bestThemeForPreset(themePreset, Brightness.dark),
      themeMode: settings.themeMode,
      locale: settings.languageCode == null
          ? null
          : Locale(settings.languageCode!),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      routerConfig: _router,
      builder: (BuildContext context, Widget? child) {
        final l10n = AppLocalizations.of(context);
        _l10n = l10n;
        if (locked) {
          return _BiometricLockScreen(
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
          );
        }
        // The 2.0 ceiling preserves Android's largest accessibility fonts
        // without letting arbitrary system scaling clip fixed-height cards past
        // the point any readable layout can recover. The floor keeps very small
        // settings readable. Screens with tight rails should still avoid
        // hard-coded heights when they can wrap instead.
        return MediaQuery.withClampedTextScaling(
          minScaleFactor: 0.9,
          maxScaleFactor: 2.0,
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}

class _BiometricLockScreen extends StatelessWidget {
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
                            Icons.fingerprint_rounded,
                            size: 46,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          body,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.6,
                          ),
                        ),
                        if (failed) ...[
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
                                borderRadius: BorderRadius.circular(BestRadius.md),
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
                                      failedLabel,
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.bodyMedium?.copyWith(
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
                        const SizedBox(height: 32),
                        FilledButton.icon(
                          key: const ValueKey('lock-unlock'),
                          onPressed: busy ? null : onUnlock,
                          icon: busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.lock_open_rounded),
                          label: Text(
                            busy
                                ? busyLabel
                                : failed
                                ? retryLabel
                                : unlockLabel,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          hint,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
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
