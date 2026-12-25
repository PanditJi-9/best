import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

@immutable
class NoticeModelEntry {
  const NoticeModelEntry({
    required this.id,
    required this.name,
    required this.publisher,
    required this.spdx,
    required this.tier,
    required this.role,
    required this.sha256Status,
    required this.datasetNotice,
  });

  final String id;
  final String name;
  final String publisher;
  final String spdx;
  final String tier;
  final String role;
  final String sha256Status;
  final String datasetNotice;

  static NoticeModelEntry fromJson(Map<String, Object?> json) =>
      NoticeModelEntry(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        publisher: (json['publisher'] as String?) ?? '',
        spdx: (json['spdx'] as String?) ?? '',
        tier: (json['tier'] as String?) ?? '',
        role: (json['role'] as String?) ?? '',
        sha256Status: (json['sha256_status'] as String?) ?? '',
        datasetNotice: (json['dataset_notice'] as String?) ?? '',
      );
}

@immutable
class NoticeFontFamilyEntry {
  const NoticeFontFamilyEntry({
    required this.familyName,
    required this.role,
    required this.weights,
    required this.scriptCoverage,
    required this.spdx,
  });

  final String familyName;
  final String role;
  final List<int> weights;
  final List<String> scriptCoverage;
  final String spdx;

  static NoticeFontFamilyEntry fromJson(Map<String, Object?> json) =>
      NoticeFontFamilyEntry(
        familyName: (json['family_name'] as String?) ?? '',
        role: (json['role'] as String?) ?? '',
        weights: ((json['weights'] as List<Object?>?) ?? const <Object?>[])
            .whereType<num>()
            .map((num n) => n.toInt())
            .toList(growable: false),
        scriptCoverage:
            ((json['script_coverage'] as List<Object?>?) ?? const <Object?>[])
                .whereType<String>()
                .toList(growable: false),
        spdx: (json['spdx'] as String?) ?? '',
      );
}

@immutable
class NoticeOptInEntry {
  const NoticeOptInEntry({
    required this.id,
    required this.name,
    required this.publisher,
    required this.spdx,
    required this.consentSummary,
  });

  final String id;
  final String name;
  final String publisher;
  final String spdx;
  final String consentSummary;

  static NoticeOptInEntry fromJson(Map<String, Object?> json) =>
      NoticeOptInEntry(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        publisher: (json['publisher'] as String?) ?? '',
        spdx: (json['spdx'] as String?) ?? '',
        consentSummary: (json['consent_summary'] as String?) ?? '',
      );
}

@immutable
class GeneratedNoticesBundle {
  const GeneratedNoticesBundle({
    required this.safeModels,
    required this.fontFamilies,
    required this.optInItems,
  });

  final List<NoticeModelEntry> safeModels;
  final List<NoticeFontFamilyEntry> fontFamilies;
  final List<NoticeOptInEntry> optInItems;

  static Future<GeneratedNoticesBundle> loadFromAssets() async {
    final String raw = await rootBundle.loadString(
      'assets/manifests/notices.generated.json',
    );
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Invalid notices.generated.json root.');
    }
    return fromJson(decoded);
  }

  static GeneratedNoticesBundle fromJson(Map<String, Object?> json) {
    final List<Object?> rawModels =
        (json['safe_commercial_models'] as List<Object?>?) ?? const <Object?>[];
    final List<Object?> rawFonts =
        (json['bundled_font_families'] as List<Object?>?) ?? const <Object?>[];
    final List<Object?> rawOptIn =
        (json['opt_in_gated_items'] as List<Object?>?) ?? const <Object?>[];

    return GeneratedNoticesBundle(
      safeModels: rawModels
          .whereType<Map<String, Object?>>()
          .map(NoticeModelEntry.fromJson)
          .toList(growable: false),
      fontFamilies: rawFonts
          .whereType<Map<String, Object?>>()
          .map(NoticeFontFamilyEntry.fromJson)
          .toList(growable: false),
      optInItems: rawOptIn
          .whereType<Map<String, Object?>>()
          .map(NoticeOptInEntry.fromJson)
          .toList(growable: false),
    );
  }
}
