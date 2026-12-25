import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/sources/adapters/mangadex_source.dart';
import '../../features/translate_overlay/translation_service.dart';
import '../../modules/optical_night/optical_comfort_sheet.dart';
import '../cache/page_image_cache.dart';
import '../services/engine_interfaces.dart';
import '../storage/sqflite_library_repository.dart';

/// Shared live optical comfort settings applied directly to `ReaderScreen` & `VectorTypesetOverlay`.
@immutable
class OpticalSettingsState {
  const OpticalSettingsState({
    this.tint = OpticalTintMode.none,
    this.tintIntensity = 0.35,
    this.contrast = 1.0,
    this.eInkMode = false,
  });

  final OpticalTintMode tint;
  final double tintIntensity;
  final double contrast;
  final bool eInkMode;

  OpticalSettingsState copyWith({
    OpticalTintMode? tint,
    double? tintIntensity,
    double? contrast,
    bool? eInkMode,
  }) {
    return OpticalSettingsState(
      tint: tint ?? this.tint,
      tintIntensity: tintIntensity ?? this.tintIntensity,
      contrast: contrast ?? this.contrast,
      eInkMode: eInkMode ?? this.eInkMode,
    );
  }
}

final Provider<http.Client> httpClientProvider = Provider<http.Client>((
  Ref ref,
) {
  final http.Client client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final Provider<LibraryRepository> libraryRepositoryProvider =
    Provider<LibraryRepository>((Ref ref) => SqfliteLibraryRepository());

final Provider<ImageCacheEngine> pageImageCacheProvider =
    Provider<ImageCacheEngine>(
      (Ref ref) => PageImageCache(client: ref.watch(httpClientProvider)),
    );

final Provider<MangaDexSource> mangaDexSourceProvider =
    Provider<MangaDexSource>(
      (Ref ref) => MangaDexSource(client: ref.watch(httpClientProvider)),
    );

final Provider<FlutterSecureStorage> secureStorageProvider =
    Provider<FlutterSecureStorage>((Ref ref) => const FlutterSecureStorage());

final Provider<OcrEngine> ocrEngineProvider = Provider<OcrEngine>(
  (Ref ref) => const MlKitOcrEngine(),
);

final Provider<TranslationEngine> translationEngineProvider =
    Provider<TranslationEngine>(
      (Ref ref) => DualPathTranslationEngine(
        client: ref.watch(httpClientProvider),
        ocrEngine: ref.watch(ocrEngineProvider),
      ),
    );

final StateProvider<OpticalSettingsState> opticalSettingsProvider =
    StateProvider<OpticalSettingsState>(
      (Ref ref) => const OpticalSettingsState(),
    );

/// Loads persisted BYOK translation config from SharedPreferences + Android Keystore.
class TranslationConfigNotifier extends AsyncNotifier<TranslationConfig> {
  static const String _apiKeySlot = 'best_byok_api_key';

  @override
  Future<TranslationConfig> build() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final FlutterSecureStorage secure = ref.read(secureStorageProvider);
    String key = '';
    try {
      key = await secure.read(key: _apiKeySlot) ?? '';
    } catch (_) {}

    final int provIdx = (prefs.getInt('tr_provider') ?? 0).clamp(
      0,
      TranslationProviderKind.values.length - 1,
    );
    final TranslationProviderKind provider =
        TranslationProviderKind.values[provIdx];
    final int pathIdx = (prefs.getInt('tr_path') ?? 0).clamp(
      0,
      TranslationPathMode.values.length - 1,
    );
    return TranslationConfig(
      provider: provider,
      pathMode: TranslationPathMode.values[pathIdx],
      ocrScript: prefs.getString('tr_ocr_script') ?? 'latin',
      model:
          prefs.getString('tr_model') ??
          DualPathTranslationEngine.defaultModel(provider),
      customBaseUrl: prefs.getString('tr_custom_url') ?? '',
      apiKey: key,
      targetLanguage: prefs.getString('tr_target_lang') ?? 'ar',
      cloudConsentGranted: prefs.getBool('tr_cloud_consent') ?? false,
    );
  }

  Future<void> save(TranslationConfig config) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final FlutterSecureStorage secure = ref.read(secureStorageProvider);
    await prefs.setInt('tr_provider', config.provider.index);
    await prefs.setInt('tr_path', config.pathMode.index);
    await prefs.setString('tr_ocr_script', config.ocrScript);
    await prefs.setString('tr_model', config.model);
    await prefs.setString('tr_custom_url', config.customBaseUrl);
    await prefs.setString('tr_target_lang', config.targetLanguage);
    await prefs.setBool('tr_cloud_consent', config.cloudConsentGranted);
    try {
      await secure.write(key: _apiKeySlot, value: config.apiKey.trim());
    } catch (_) {}
    state = AsyncData<TranslationConfig>(config);
  }
}

final AsyncNotifierProvider<TranslationConfigNotifier, TranslationConfig>
translationConfigProvider =
    AsyncNotifierProvider<TranslationConfigNotifier, TranslationConfig>(
      TranslationConfigNotifier.new,
    );

/// Increment this counter whenever library / history / downloads mutate to refresh screens.
final StateProvider<int> libraryVersionProvider = StateProvider<int>(
  (Ref ref) => 0,
);
final StateProvider<int> historyVersionProvider = StateProvider<int>(
  (Ref ref) => 0,
);
final StateProvider<int> downloadsVersionProvider = StateProvider<int>(
  (Ref ref) => 0,
);
