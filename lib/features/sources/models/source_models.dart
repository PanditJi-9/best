import 'package:flutter/foundation.dart';

enum SourceTier { local, opds, selfHosted, wasmConnector, webLens }

@immutable
class SourceEntry {
  const SourceEntry({
    required this.id,
    required this.name,
    required this.tier,
    required this.allowedDomains,
    this.signingFingerprint,
    this.trusted = false,
    this.anchorMarker,
    this.hasOfflineSnapshot = false,
  });

  final String id;
  final String name;
  final SourceTier tier;
  final List<String> allowedDomains;
  final String? signingFingerprint;
  final bool trusted;
  final String? anchorMarker;
  final bool hasOfflineSnapshot;
}

/// Normalizes Arabic/Latin search queries (strips tashkeel, folds أ/إ/آ -> ا, ة -> ه, ى -> ي).
String normalizeSearchQuery(String input) {
  final String stripped = input.replaceAll(
    RegExp(r'[\u064B-\u065F\u0670\u0640]'),
    '',
  );
  return stripped
      .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .toLowerCase()
      .trim();
}
