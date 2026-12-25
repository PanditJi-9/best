import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_themes.dart';
import 'contracts.dart';

/// Clean bridge interface backed by `flutter_rust_bridge` v2 in production
/// and deterministic stubs during widget tests / Phase 0 shell bring-up.
abstract interface class BestCoreBridge {
  Future<HealthSnapshot> initRuntime({
    required String dbPath,
    required String cacheDir,
  });

  Future<HealthSnapshot> healthSnapshot();

  Future<void> trimMemory(int pressureLevel);
}

/// Deterministic Phase 0 bridge used before native `.so` codegen lands in Phase 1.
class StubBestCoreBridge implements BestCoreBridge {
  const StubBestCoreBridge();

  static const HealthSnapshot _phase0Snapshot = HealthSnapshot(
    runtimeVersion: '0.1.0-phase0',
    schemaMajor: 1,
    schemaMinor: 0,
    walEnabled: true,
    tableCount: 26,
    cacheDir: 'app-private/cache',
    features: FeatureFlagsSnapshot(
      studio: false,
      insights: false,
      sync: false,
      immersion: false,
      novel: false,
      night: false,
    ),
  );

  @override
  Future<HealthSnapshot> initRuntime({
    required String dbPath,
    required String cacheDir,
  }) async {
    return _phase0Snapshot;
  }

  @override
  Future<HealthSnapshot> healthSnapshot() async {
    return _phase0Snapshot;
  }

  @override
  Future<void> trimMemory(int pressureLevel) async {}
}

final Provider<BestCoreBridge> coreBridgeProvider = Provider<BestCoreBridge>(
  (Ref ref) => const StubBestCoreBridge(),
);

final FutureProvider<HealthSnapshot> runtimeHealthProvider =
    FutureProvider<HealthSnapshot>(
      (Ref ref) => ref.watch(coreBridgeProvider).healthSnapshot(),
    );

final StateProvider<BestThemePreset> themePresetProvider =
    StateProvider<BestThemePreset>((Ref ref) => BestThemePreset.obsidian);

final StateProvider<Locale> localeProvider = StateProvider<Locale>(
  (Ref ref) => const Locale('ar'),
);

final StateProvider<Color> adaptiveSeedColorProvider = StateProvider<Color>(
  (Ref ref) => const Color(0xFF4F8EF7),
);
