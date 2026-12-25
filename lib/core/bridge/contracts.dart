import 'package:flutter/foundation.dart';

/// Explicit privacy scope required on every OCR / translation call.
/// Structurally enforces Zero-Silent-Cloud-Fallback.
enum PrivacyScopeKind { onDeviceOnly, textOnlyCloud, cropImageCloud }

@immutable
class PrivacyScope {
  const PrivacyScope.onDeviceOnly()
    : kind = PrivacyScopeKind.onDeviceOnly,
      providerId = null,
      maxEdgePx = null;

  const PrivacyScope.textOnlyCloud({required String this.providerId})
    : kind = PrivacyScopeKind.textOnlyCloud,
      maxEdgePx = null;

  const PrivacyScope.cropImageCloud({
    required String this.providerId,
    required int this.maxEdgePx,
  }) : kind = PrivacyScopeKind.cropImageCloud;

  final PrivacyScopeKind kind;
  final String? providerId;
  final int? maxEdgePx;

  Map<String, Object?> toJson() {
    return switch (kind) {
      PrivacyScopeKind.onDeviceOnly => <String, Object?>{
        'kind': 'on_device_only',
      },
      PrivacyScopeKind.textOnlyCloud => <String, Object?>{
        'kind': 'text_only_cloud',
        'provider_id': providerId,
      },
      PrivacyScopeKind.cropImageCloud => <String, Object?>{
        'kind': 'crop_image_cloud',
        'provider_id': providerId,
        'max_edge_px': maxEdgePx,
      },
    };
  }

  static PrivacyScope fromJson(Map<String, Object?> json) {
    final String? kind = json['kind'] as String?;
    return switch (kind) {
      'on_device_only' => const PrivacyScope.onDeviceOnly(),
      'text_only_cloud' => PrivacyScope.textOnlyCloud(
        providerId: (json['provider_id'] as String?) ?? '',
      ),
      'crop_image_cloud' => PrivacyScope.cropImageCloud(
        providerId: (json['provider_id'] as String?) ?? '',
        maxEdgePx: (json['max_edge_px'] as num?)?.toInt() ?? 512,
      ),
      _ => throw FormatException('Unknown PrivacyScope kind: $kind'),
    };
  }
}

/// Opaque zero-copy handle referencing a content-addressed page image in Rust.
@immutable
class AssetHandle {
  const AssetHandle({
    required this.assetId,
    required this.width,
    required this.height,
    required this.isWebtoonStrip,
    required this.sliceCount,
    required this.localPath,
    this.textureId,
  });

  final String assetId;
  final int width;
  final int height;
  final bool isWebtoonStrip;
  final int sliceCount;
  final String localPath;
  final int? textureId;

  Map<String, Object?> toJson() => <String, Object?>{
    'asset_id': assetId,
    'width': width,
    'height': height,
    'is_webtoon_strip': isWebtoonStrip,
    'slice_count': sliceCount,
    'local_path': localPath,
    'texture_id': textureId,
  };

  static AssetHandle fromJson(Map<String, Object?> json) => AssetHandle(
    assetId: (json['asset_id'] as String?) ?? '',
    width: (json['width'] as num?)?.toInt() ?? 0,
    height: (json['height'] as num?)?.toInt() ?? 0,
    isWebtoonStrip: (json['is_webtoon_strip'] as bool?) ?? false,
    sliceCount: (json['slice_count'] as num?)?.toInt() ?? 1,
    localPath: (json['local_path'] as String?) ?? '',
    textureId: (json['texture_id'] as num?)?.toInt(),
  );
}

/// Compile-time feature flags exposed by `best_ffi`.
@immutable
class FeatureFlagsSnapshot {
  const FeatureFlagsSnapshot({
    required this.studio,
    required this.insights,
    required this.sync,
    required this.immersion,
    required this.novel,
    required this.night,
  });

  final bool studio;
  final bool insights;
  final bool sync;
  final bool immersion;
  final bool novel;
  final bool night;

  static FeatureFlagsSnapshot fromJson(Map<String, Object?> json) =>
      FeatureFlagsSnapshot(
        studio: (json['studio'] as bool?) ?? false,
        insights: (json['insights'] as bool?) ?? false,
        sync: (json['sync'] as bool?) ?? false,
        immersion: (json['immersion'] as bool?) ?? false,
        novel: (json['novel'] as bool?) ?? false,
        night: (json['night'] as bool?) ?? false,
      );
}

/// Health snapshot reported by the Rust core bridge.
@immutable
class HealthSnapshot {
  const HealthSnapshot({
    required this.runtimeVersion,
    required this.schemaMajor,
    required this.schemaMinor,
    required this.walEnabled,
    required this.tableCount,
    required this.cacheDir,
    required this.features,
  });

  final String runtimeVersion;
  final int schemaMajor;
  final int schemaMinor;
  final bool walEnabled;
  final int tableCount;
  final String cacheDir;
  final FeatureFlagsSnapshot features;

  static HealthSnapshot fromJson(Map<String, Object?> json) => HealthSnapshot(
    runtimeVersion: (json['runtime_version'] as String?) ?? '0.1.0',
    schemaMajor: (json['schema_major'] as num?)?.toInt() ?? 1,
    schemaMinor: (json['schema_minor'] as num?)?.toInt() ?? 0,
    walEnabled: (json['wal_enabled'] as bool?) ?? true,
    tableCount: (json['table_count'] as num?)?.toInt() ?? 0,
    cacheDir: (json['cache_dir'] as String?) ?? '',
    features: FeatureFlagsSnapshot.fromJson(
      (json['features'] as Map<String, Object?>?) ?? const <String, Object?>{},
    ),
  );
}
