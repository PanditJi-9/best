# حالة بناء تطبيق Best — لوحة التقدّم

**الحالة:** ✅ تم تنفيذ **استعادة التشغيل الفعلي الشامل (Real Usability Recovery)** — التطبيق جاهز لبناء APK حقيقي قابل للاستخدام فورًا على GitHub Actions.

## ما يعمل الآن فعليًا (صفر بيانات وهمية في واجهات التطبيق)
- **المصادر الحقيقية:**
  - `MangaDexSource` مباشر على `api.mangadex.org` (الشائعة، الأحدث، الأعلى تقييمًا، مختارات `assets/curated.json`، البحث، وفلترة العربية والإنجليزية).
  - `SuwayomiSource` (`/api/v1/*`) و`SourcePackAdapter` (مصادر JSON تصريحية عبر HTTP) مع شاشة إضافة وحذف محفوظة في SQLite.
  - مستورد **CBZ/ZIP محلي** حقيقي عبر Android SAF (`file_picker` + `archive`) مع حماية zip-slip وترتيب طبيعي للأرقام العربية واللاتينية.
- **التخزين والكاش والتنزيل:**
  - `SqfliteLibraryRepository` (`best_v2.db`, WAL) لحفظ المكتبة، التقدّم، سجل القراءة `HistoryScreen`، التنزيلات، كاش الترجمة، جلسات القراءة `InsightsScreen`، واستهلاك التوكنات.
  - `PageImageCache` المستعاد من `legacy-prototype` (كاش قرص 160 MB + LRU بالذاكرة 24 عنصرًا) مدمج مباشرة في `CachedMangaImage` والقارئ.
  - `ChapterDownloadService` لتحميل صفحات الفصول فعليًا على القرص وقراءتها أوفلاين.
  - **معمارية نظيفة جاهزة لـ Rust:** كل التخزين/الكاش/OCR/الترجمة معزول خلف Interfaces (`engine_interfaces.dart`).
- **القارئ والراحة البصرية والترجمة:**
  - `ReaderScreen` يعرض الصور الحقيقية (شبكة أوفلاين أو ملفات محمّلة أو CBZ) مع وضع ويبتون/صفحات، حفظ تلقائي للتقدم، وتطبيق إعدادات **الراحة البصرية** حيًّا.
  - محرك **ترجمة مزدوج المسار** (BYOK محفوظ في Android Keystore + شارة خصوصية صريحة بدون أي رفع صامت):
    1. **OCR محلي (Android ML Kit لـ Latin/Japanese/Korean) ← نموذج نصي** (يدعم DeepSeek وOpenAI وGemini وOpenRouter).
    2. **Multimodal Vision** (يدعم Gemini وOpenAI وOpenRouter Vision).
- **المزامنة والنسخ الاحتياطي الحقيقي:**
  - `SyncCipher` (AES-256-GCM + PBKDF2) + `BackupFileStore` (أرشيف `.bestbak` مع لقطة أمان قبل الاستعادة واستثناء مفاتيح API) + `WebDavSync` (كتابات شرطية `If-Match` / `If-None-Match` ورفض تعارض HTTP 412).
- **التنقل النظيف (4 تبويبات حقيقية فقط):** المكتبة • تصفّح • التنزيلات • الإعدادات (وتم إخفاء الوحدات التجريبية غير المربوطة بعد مثل `Studio` و`mTLS P2P` و`Immersion`).
