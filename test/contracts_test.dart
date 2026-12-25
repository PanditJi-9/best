import 'package:best_app/app/l10n/app_localizations.dart';
import 'package:best_app/core/bridge/contracts.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PrivacyScope JSON round-trips cleanly', () {
    const PrivacyScope local = PrivacyScope.onDeviceOnly();
    expect(
      PrivacyScope.fromJson(local.toJson()).kind,
      PrivacyScopeKind.onDeviceOnly,
    );

    const PrivacyScope textCloud = PrivacyScope.textOnlyCloud(
      providerId: 'openai',
    );
    final PrivacyScope parsedText = PrivacyScope.fromJson(textCloud.toJson());
    expect(parsedText.kind, PrivacyScopeKind.textOnlyCloud);
    expect(parsedText.providerId, 'openai');

    const PrivacyScope cropCloud = PrivacyScope.cropImageCloud(
      providerId: 'gemini',
      maxEdgePx: 512,
    );
    final PrivacyScope parsedCrop = PrivacyScope.fromJson(cropCloud.toJson());
    expect(parsedCrop.kind, PrivacyScopeKind.cropImageCloud);
    expect(parsedCrop.maxEdgePx, 512);
  });

  test('Arabic and English HTTP error explanations are localized', () {
    const AppLocalizations ar = AppLocalizations(Locale('ar'));
    const AppLocalizations en = AppLocalizations(Locale('en'));

    expect(ar.localizedHttpError(401), contains('API'));
    expect(ar.localizedHttpError(429), isNotEmpty);
    expect(en.localizedHttpError(404), contains('not found'));
    expect(ar.chaptersCount(0), 'لا توجد فصول');
    expect(ar.chaptersCount(2), 'فصلان');
    expect(en.chaptersCount(1), '1 chapter');
    expect(en.chaptersCount(3), '3 chapters');
  });
}
