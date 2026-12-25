import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/bridge/contracts.dart';

/// Phase 0 Arabic-first + English localization surface.
/// Also houses the localized HTTP/network error taxonomy per `00_MASTER_ARCHITECTURE.md`.
class AppLocalizations {
  const AppLocalizations(this.locale);

  static const LocalizationsDelegate<AppLocalizations> delegate =
      AppLocalizationsDelegate();

  final Locale locale;

  bool get isArabic => locale.languageCode == 'ar';

  static AppLocalizations of(BuildContext context) {
    final AppLocalizations? loc = Localizations.of<AppLocalizations>(
      context,
      AppLocalizations,
    );
    return loc ?? const AppLocalizations(Locale('ar'));
  }

  String get appTitle => isArabic ? 'بِست' : 'Best';
  String get navLibrary => isArabic ? 'المكتبة' : 'Library';
  String get navQueue => isArabic ? 'الطابور' : 'Queue';
  String get navSettings => isArabic ? 'الإعدادات' : 'Settings';

  String get libraryEmptyTitle =>
      isArabic ? 'مكتبتك جاهزة للانطلاق' : 'Your clean-room library is ready';
  String get libraryEmptyBody => isArabic
      ? 'أساس المرحلة 0 مهيأ لقراءة المانغا والمانهوا بسرعة 60/120 إطار مع خصوصية كاملة على الجهاز.'
      : 'Phase 0 foundation is ready for 60/120fps manga/manhwa reading and on-device privacy.';

  String get queueEmptyTitle =>
      isArabic ? 'لا توجد مهام نشطة' : 'No active jobs';
  String get queueEmptyBody => isArabic
      ? 'ستظهر هنا التنزيلات ومهام الترجمة والوضع الليلي في طابور موحّد.'
      : 'Downloads, translation jobs, and optional night-read tasks share this unified queue.';

  String get sectionAppearance =>
      isArabic ? 'المظهر واللغة' : 'Appearance & Language';
  String get sectionPrivacy =>
      isArabic ? 'شارات نطاق الخصوصية' : 'Privacy Scope Badges';
  String get sectionRuntime =>
      isArabic ? 'حالة المحرك الأساسي' : 'Core Runtime Health';
  String get sectionLicenses =>
      isArabic ? 'التراخيص والنماذج الموثّقة' : 'Verified Licenses & Manifests';

  String get themeObsidian => isArabic ? 'أوبسيديان (AMOLED)' : 'Obsidian';
  String get themePaperInk => isArabic ? 'الورق والحبر' : 'Paper & Ink';
  String get themeSoftMist => isArabic ? 'ضباب هادئ' : 'Soft Mist';
  String get themeAdaptiveCover =>
      isArabic ? 'لون الغلاف التكيّفي' : 'Adaptive Cover';

  String privacyBadgeLabel(PrivacyScopeKind kind) {
    return switch (kind) {
      PrivacyScopeKind.onDeviceOnly =>
        isArabic ? 'على الجهاز فقط' : 'On-Device Only',
      PrivacyScopeKind.textOnlyCloud =>
        isArabic ? 'سحابي (نص فقط)' : 'Text-Only Cloud',
      PrivacyScopeKind.cropImageCloud =>
        isArabic ? 'سحابي (لقطات مقصوصة)' : 'Crop Image Cloud',
    };
  }

  String localizedHttpError(int statusCode) {
    if (isArabic) {
      return switch (statusCode) {
        400 => 'طلب غير صالح — تحقّق من صيغة الطلب أو إعدادات المزوّد.',
        401 => 'مفتاح API غير صحيح أو منتهي الصلاحية.',
        403 =>
          'الوصول مرفوض — قد تكون جلسة الحماية منتهية أو الصلاحية غير كافية.',
        404 => 'النموذج غير موجود — ربما حُذف أو تغيّر معرّفه.',
        408 => 'انتهت مهلة الاتصال — أعد المحاولة.',
        429 => 'تم بلوغ حدّ الاستخدام أو نفد الرصيد مؤقتًا.',
        500 || 502 || 503 || 504 => 'الخدمة غير متاحة حاليًا — حاول لاحقًا.',
        _ => 'خطأ في الشبكة (رمز $statusCode).',
      };
    }
    return switch (statusCode) {
      400 => 'Bad request — check request format or provider settings.',
      401 => 'Unauthorized — invalid or expired API key.',
      403 => 'Forbidden — session expired or insufficient permissions.',
      404 => 'Model not found — it may have been removed or renamed.',
      408 => 'Request timed out — please retry.',
      429 => 'Rate limit or quota reached — try again later.',
      500 ||
      502 ||
      503 ||
      504 => 'Service temporarily unavailable — retry later.',
      _ => 'Network error (HTTP $statusCode).',
    };
  }

  String chaptersCount(int count) {
    if (isArabic) {
      if (count == 0) return 'لا توجد فصول';
      if (count == 1) return 'فصل واحد';
      if (count == 2) return 'فصلان';
      if (count <= 10) return '$count فصول';
      return '$count فصلًا';
    }
    return count == 1 ? '1 chapter' : '$count chapters';
  }
}

class AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'ar' || locale.languageCode == 'en';

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(AppLocalizations(locale));
  }

  @override
  bool shouldReload(AppLocalizationsDelegate old) => false;
}
