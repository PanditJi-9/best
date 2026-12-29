import 'dart:async';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';

import 'neural_engine_client.dart';

/// Clean, low-confusion model manager organized around the 3 real pipeline
/// roles (Detector -> OCR -> Local Translator) plus a 10-feature live checklist,
/// with BiDi-safe LTR rendering for sizes, versions, and model IDs.
class ModelManagerScreen extends StatefulWidget {
  const ModelManagerScreen({
    super.key,
    NeuralEngineClient? client,
    LocalLlmClient? localLlmClient,
  }) : _client = client ?? const NeuralEngineClient(),
       _localLlm = localLlmClient ?? const LocalLlmClient();

  final NeuralEngineClient _client;
  final LocalLlmClient _localLlm;

  @override
  State<ModelManagerScreen> createState() => _ModelManagerScreenState();
}

class _ModelManagerScreenState extends State<ModelManagerScreen> {
  static const Color _cobaltSurface = Color(0xFF131822);
  static const Color _cobaltAccent = Color(0xFF3B82F6);
  static const Color _cobaltBg = Color(0xFF0B0E14);

  NeuralRuntimeInfo _runtime = NeuralRuntimeInfo.unavailable();
  LocalLlmRuntimeInfo _llmRuntime = LocalLlmRuntimeInfo.unavailable();
  Set<String> _installedIds = <String>{};
  final Set<String> _busyIds = <String>{};
  final Map<String, String> _statusById = <String, String>{};
  final Map<String, NeuralDownloadProgress> _progressById =
      <String, NeuralDownloadProgress>{};
  StreamSubscription<NeuralDownloadProgress>? _progressSub;
  NeuralLayoutMode _layoutMode = NeuralLayoutMode.overlay;
  bool _loading = true;
  bool _unloading = false;
  bool _testingLlm = false;
  String? _llmTestResult;
  bool _installingPack = false;

  static const Set<String> _unwiredIds = <String>{
    'bubble-pop-fp16',
    'ppocr-v6-tiny-det',
  };

  @override
  void initState() {
    super.initState();
    try {
      _progressSub = widget._client.downloadProgress().listen((event) {
        if (!mounted || event.id.isEmpty) return;
        setState(() {
          _progressById[event.id] = event;
        });
      }, onError: (_) {});
    } catch (_) {}
    unawaited(_refresh());
  }

  @override
  void dispose() {
    unawaited(_progressSub?.cancel());
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final info = await widget._client.runtimeInfo();
    final llmInfo = await widget._localLlm.runtimeInfo();
    final installed = await widget._client.listInstalledModels();
    if (!mounted) return;
    setState(() {
      _runtime = info;
      _llmRuntime = llmInfo;
      _installedIds = installed
          .map((m) => m['id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();
      _loading = false;
    });
  }

  String? get _activeDetectorId {
    if (_installedIds.contains('ogkalu-detector-int8')) {
      return 'ogkalu-detector-int8';
    }
    if (_installedIds.contains('ogkalu-rtdetr-v4s-int8')) {
      return 'ogkalu-rtdetr-v4s-int8';
    }
    return null;
  }

  String? get _activePrimaryOcrId {
    for (final id in const [
      'ppocr-v6-small-rec',
      'ppocr-v6-manga-rec-fp16',
      'ppocr-v5-en-rec',
    ]) {
      if (_installedIds.contains(id)) return id;
    }
    return null;
  }

  String? get _activeLlmId =>
      LocalLlmClient.pickInstalledModel(_installedIds)?.id;

  String _roleBadge(NeuralModelSpec spec, {required bool isAr}) {
    if (_unwiredIds.contains(spec.id)) {
      return isAr ? 'قيد الربط' : 'Coming Soon';
    }
    if (spec.id == _activeDetectorId ||
        spec.id == _activePrimaryOcrId ||
        spec.id == _activeLlmId ||
        (spec.id == 'ppocr-v5-ko-rec' && _installedIds.contains(spec.id)) ||
        (spec.id == 'pplcnet-textline-ori' &&
            _installedIds.contains(spec.id))) {
      return isAr ? 'نشط الآن' : 'Active';
    }
    if (spec.id == 'ppocr-v5-en-rec' || spec.id == 'ppocr-v5-ar-rec') {
      return isAr ? 'احتياطي' : 'Fallback';
    }
    if (spec.role.startsWith('llm_local')) {
      return _installedIds.contains(spec.id)
          ? (isAr ? 'بديل جاهز' : 'Standby')
          : (isAr ? 'اختر واحداً' : 'Pick 1');
    }
    return isAr ? 'أساسي' : 'Core';
  }

  Future<void> _installProOfflinePack(bool isAr) async {
    if (_installingPack) return;
    final ids = NeuralModelCatalog.proOfflinePackIds(
      totalRamMb: _llmRuntime.totalRamMb,
    );
    final missing = ids
        .where((id) => !_installedIds.contains(id) && !_unwiredIds.contains(id))
        .map(NeuralModelCatalog.byId)
        .whereType<NeuralModelSpec>()
        .where((s) => s.downloadable)
        .toList(growable: false);
    if (missing.isEmpty) return;
    setState(() => _installingPack = true);
    try {
      for (final spec in missing) {
        if (!mounted) break;
        await _download(spec, isAr);
      }
    } finally {
      if (mounted) setState(() => _installingPack = false);
    }
  }

  Future<bool> _confirmConsent(NeuralModelSpec spec, bool isAr) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: Text(isAr ? 'تأكيد مراجعة الترخيص' : 'Confirm Model License'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isAr ? spec.nameAr : spec.name,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                isAr
                    ? (spec.notesAr ??
                          'يتطلب هذا النموذج موافقة صريحة على شروط الترخيص.')
                    : (spec.notes ??
                          'This optional model requires explicit license acknowledgement.'),
              ),
              const SizedBox(height: 10),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  '${spec.licenseTag} · ${spec.licenseSpdx} · ${spec.formattedSize}',
                  style: Theme.of(ctx).textTheme.labelSmall,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(isAr ? 'إلغاء' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(isAr ? 'أوافق وأتابع' : 'I Understand'),
            ),
          ],
        );
      },
    );
    return accepted == true;
  }

  Future<void> _download(NeuralModelSpec spec, bool isAr) async {
    if (spec.requiresConsent) {
      final ok = await _confirmConsent(spec, isAr);
      if (!ok || !mounted) return;
    }
    setState(() {
      _busyIds.add(spec.id);
      _statusById[spec.id] = isAr
          ? 'جارٍ التنزيل والتحقق من البصمة...'
          : 'Downloading & verifying SHA-256...';
    });
    try {
      await widget._client.downloadModel(spec);
      if (!mounted) return;
      setState(() {
        _statusById[spec.id] = isAr
            ? 'تم التثبيت والتحقق بنجاح'
            : 'Installed & SHA-256 verified';
      });
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusById[spec.id] = isAr ? 'فشل التنزيل: $e' : 'Download failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _busyIds.remove(spec.id);
          _progressById.remove(spec.id);
        });
      }
    }
  }

  Future<void> _verify(NeuralModelSpec spec, bool isAr) async {
    setState(() {
      _busyIds.add(spec.id);
      _statusById[spec.id] = isAr ? 'جارٍ التحقق...' : 'Verifying checksum...';
    });
    try {
      final res = await widget._client.verifyModel(spec);
      final valid = res['valid'] == true;
      if (!mounted) return;
      setState(() {
        _statusById[spec.id] = valid
            ? (isAr ? 'البصمة سليمة (SHA-256 مطابق)' : 'Checksum OK')
            : (isAr ? 'الملف تالف أو غير مكتمل' : 'Checksum mismatch');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusById[spec.id] = isAr ? 'تعذر التحقق: $e' : 'Verify failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _busyIds.remove(spec.id));
      }
    }
  }

  Future<void> _delete(NeuralModelSpec spec, bool isAr) async {
    setState(() => _busyIds.add(spec.id));
    final ok = await widget._client.deleteModel(spec.id);
    if (!mounted) return;
    setState(() {
      _busyIds.remove(spec.id);
      _statusById[spec.id] = ok
          ? (isAr ? 'تم حذف النموذج' : 'Model removed')
          : (isAr ? 'تعذر الحذف' : 'Delete failed');
    });
    await _refresh();
  }

  Future<void> _unloadAll(bool isAr) async {
    setState(() => _unloading = true);
    await widget._client.unloadAll();
    await widget._localLlm.unload();
    if (!mounted) return;
    setState(() => _unloading = false);
    await _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isAr
              ? 'تم تفريغ نماذج ONNX و llama.cpp من الذاكرة'
              : 'Unloaded all ONNX & llama.cpp sessions',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = isDark
        ? _cobaltSurface
        : theme.colorScheme.surfaceContainerLow;
    final accent = isDark ? _cobaltAccent : theme.colorScheme.primary;

    final detectors = NeuralModelCatalog.defaultModels
        .where(
          (m) =>
              m.id == 'ogkalu-rtdetr-v4s-int8' ||
              m.id == 'ogkalu-detector-int8',
        )
        .toList(growable: false);
    final ocrModels = NeuralModelCatalog.defaultModels
        .where(
          (m) =>
              m.id == 'ppocr-v6-small-rec' ||
              m.id == 'ppocr-v5-ko-rec' ||
              m.id == 'pplcnet-textline-ori' ||
              m.id == 'ppocr-v5-en-rec' ||
              m.id == 'ppocr-v5-ar-rec',
        )
        .toList(growable: false);
    final llmModels = NeuralModelCatalog.defaultModels
        .where((m) => m.role.startsWith('llm_local'))
        .toList(growable: false);
    final unwiredModels = NeuralModelCatalog.defaultModels
        .where((m) => _unwiredIds.contains(m.id))
        .toList(growable: false);

    return Scaffold(
      backgroundColor: isDark ? _cobaltBg : theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          isAr ? 'محرك الذكاء الاصطناعي والنماذج' : 'Neural Engine & Models',
        ),
        actions: [
          IconButton(
            tooltip: isAr ? 'تحديث' : 'Refresh',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
        children: [
          _buildPipelineSummaryCard(
            context,
            isAr: isAr,
            cardColor: cardColor,
            accent: accent,
          ),
          const SizedBox(height: BestSpace.md),
          _buildProPackBanner(
            context,
            isAr: isAr,
            cardColor: cardColor,
            accent: accent,
          ),
          const SizedBox(height: BestSpace.md),
          _buildTenFeaturesCard(
            context,
            isAr: isAr,
            cardColor: cardColor,
            accent: accent,
          ),
          const SizedBox(height: BestSpace.md),
          _buildRuntimeCard(
            context,
            isAr: isAr,
            cardColor: cardColor,
            accent: accent,
          ),
          const SizedBox(height: BestSpace.lg),
          _buildLayoutSelector(
            context,
            isAr: isAr,
            cardColor: cardColor,
            accent: accent,
          ),
          const SizedBox(height: BestSpace.xl),
          _SectionLabel(
            icon: Icons.crop_free_rounded,
            label: isAr
                ? '1 · كاشف الفقاعات (يعمل واحد فقط)'
                : '1 · Bubble Detector (1 Active)',
            subtitle: isAr
                ? 'إذا ثبّتّ النسختين يعمل الرائد R50VD تلقائياً.'
                : 'When both are installed, R50VD runs automatically.',
            color: BestColors.teal,
          ),
          const SizedBox(height: BestSpace.sm),
          for (final spec in detectors) ...[
            _buildModelCard(
              spec,
              isAr: isAr,
              cardColor: cardColor,
              accent: accent,
              caution: false,
            ),
            const SizedBox(height: BestSpace.sm),
          ],
          const SizedBox(height: BestSpace.lg),
          _SectionLabel(
            icon: Icons.text_fields_rounded,
            label: isAr
                ? '2 · قارئ النصوص (OCR) ومصحّح الاتجاه'
                : '2 · Text Recognizer (OCR) & Orientation',
            subtitle: isAr
                ? 'PP-OCRv6 يغطي 50 لغة، وPP-OCRv5 الكوري للمانهوا فقط.'
                : 'PP-OCRv6 covers 50 languages; Korean pack is for manhwa.',
            color: BestColors.teal,
          ),
          const SizedBox(height: BestSpace.sm),
          for (final spec in ocrModels) ...[
            _buildModelCard(
              spec,
              isAr: isAr,
              cardColor: cardColor,
              accent: accent,
              caution: false,
            ),
            const SizedBox(height: BestSpace.sm),
          ],
          const SizedBox(height: BestSpace.lg),
          _SectionLabel(
            icon: Icons.translate_rounded,
            label: isAr
                ? '3 · المترجم المحلي بلا API (اختر واحداً فقط)'
                : '3 · Local AI Translator (Pick 1, Zero API)',
            subtitle: isAr
                ? 'بدونه يستخدم التطبيق ML Kit العادي. تثبيت واحد يكفي.'
                : 'Without one, translation falls back to ML Kit.',
            color: accent,
          ),
          const SizedBox(height: BestSpace.sm),
          for (final spec in llmModels) ...[
            _buildModelCard(
              spec,
              isAr: isAr,
              cardColor: cardColor,
              accent: accent,
              caution: false,
            ),
            const SizedBox(height: BestSpace.sm),
          ],
          const SizedBox(height: BestSpace.lg),
          _SectionLabel(
            icon: Icons.extension_outlined,
            label: isAr
                ? 'حزم مساعدة قيد الربط (لا تعمل تلقائياً بعد)'
                : 'Helper Packs Coming Soon (Not Auto-Wired Yet)',
            subtitle: isAr
                ? 'تُضاف هنا للشفافية؛ تنزيلها حالياً لا يغيّر نتيجة الترجمة.'
                : 'Shown transparently; downloading does not affect output yet.',
            color: BestColors.amber,
          ),
          const SizedBox(height: BestSpace.sm),
          for (final spec in unwiredModels) ...[
            _buildModelCard(
              spec,
              isAr: isAr,
              cardColor: cardColor,
              accent: BestColors.amber,
              caution: true,
            ),
            const SizedBox(height: BestSpace.sm),
          ],
          const SizedBox(height: BestSpace.lg),
          _SectionLabel(
            icon: Icons.gavel_rounded,
            label: isAr ? 'حزم اختيارية إضافية' : 'Optional Additional Packs',
            subtitle: isAr
                ? 'غير مدمجة وتخضع لشروط ترخيص خاصة؛ تتطلب موافقتك الصريحة.'
                : 'Never bundled. Each requires explicit licence acknowledgement.',
            color: BestColors.amber,
          ),
          const SizedBox(height: BestSpace.sm),
          for (final spec in NeuralModelCatalog.consentGatedModels) ...[
            _buildModelCard(
              spec,
              isAr: isAr,
              cardColor: cardColor,
              accent: BestColors.amber,
              caution: true,
            ),
            const SizedBox(height: BestSpace.sm),
          ],
        ],
      ),
    );
  }

  Widget _buildModelCard(
    NeuralModelSpec spec, {
    required bool isAr,
    required Color cardColor,
    required Color accent,
    required bool caution,
  }) {
    final badge = _roleBadge(spec, isAr: isAr);
    return _ModelCard(
      spec: spec,
      installed: _installedIds.contains(spec.id),
      busy: _busyIds.contains(spec.id),
      progress: _progressById[spec.id],
      statusNote: _statusById[spec.id],
      roleBadge: badge,
      isActiveNow: badge == 'نشط الآن' || badge == 'Active',
      isAr: isAr,
      cardColor: cardColor,
      accent: accent,
      caution: caution,
      onDownload: () => _download(spec, isAr),
      onVerify: () => _verify(spec, isAr),
      onDelete: () => _delete(spec, isAr),
    );
  }

  Widget _buildPipelineSummaryCard(
    BuildContext context, {
    required bool isAr,
    required Color cardColor,
    required Color accent,
  }) {
    final theme = Theme.of(context);
    final detName = _activeDetectorId == 'ogkalu-detector-int8'
        ? 'RT-DETR-v2 R50VD'
        : _activeDetectorId == 'ogkalu-rtdetr-v4s-int8'
        ? 'RT-DETR v4-S'
        : (isAr ? 'ML Kit (افتراضي)' : 'ML Kit (default)');
    final ocrName = _activePrimaryOcrId == 'ppocr-v6-small-rec'
        ? 'PP-OCRv6 (50 lang)'
        : _activePrimaryOcrId == 'ppocr-v6-manga-rec-fp16'
        ? 'PP-OCRv6 Manga'
        : _activePrimaryOcrId == 'ppocr-v5-en-rec'
        ? 'PP-OCRv5 EN'
        : (isAr ? 'ML Kit (افتراضي)' : 'ML Kit (default)');
    final llmSpec = _activeLlmId == null
        ? null
        : NeuralModelCatalog.byId(_activeLlmId!);
    final llmName = llmSpec != null
        ? (isAr ? llmSpec.nameAr : llmSpec.name)
        : (isAr ? 'ML Kit (لم يُثبّت مترجم AI)' : 'ML Kit (no AI LLM yet)');
    final fullReady =
        _runtime.available &&
        _activeDetectorId != null &&
        _activePrimaryOcrId != null &&
        llmSpec != null;
    final statusColor = fullReady
        ? BestColors.jade
        : (_activeDetectorId != null ? accent : BestColors.amber);

    return Container(
      key: const ValueKey('neural-health-card'),
      padding: const EdgeInsets.all(BestSpace.lg),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: statusColor.withValues(alpha: 0.45)),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [statusColor.withValues(alpha: 0.16), cardColor],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                fullReady
                    ? Icons.verified_rounded
                    : Icons.auto_awesome_outlined,
                color: statusColor,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _loading
                      ? (isAr
                            ? 'جارٍ فحص ما يعمل الآن...'
                            : 'Checking active pipeline...')
                      : fullReady
                      ? (isAr
                            ? 'المسار الكامل يعمل بدون إنترنت ✓'
                            : 'Full offline AI pipeline active ✓')
                      : (isAr
                            ? 'ما يعمل الآن على جهازك'
                            : 'Currently active on your device'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: BestSpace.sm),
          _PipelineRow(
            label: isAr ? '1 · الكاشف' : '1 · Detector',
            value: detName,
            active: _activeDetectorId != null,
          ),
          const SizedBox(height: 6),
          _PipelineRow(
            label: isAr ? '2 · القارئ' : '2 · OCR',
            value: ocrName,
            active: _activePrimaryOcrId != null,
          ),
          const SizedBox(height: 6),
          _PipelineRow(
            label: isAr ? '3 · المترجم' : '3 · Translator',
            value: llmName,
            active: llmSpec != null,
          ),
        ],
      ),
    );
  }

  Widget _buildTenFeaturesCard(
    BuildContext context, {
    required bool isAr,
    required Color cardColor,
    required Color accent,
  }) {
    final theme = Theme.of(context);
    final features = <(String, bool)>[
      (
        isAr ? 'كشف الفقاعات والنصوص الذكي' : 'Smart bubble detection',
        _activeDetectorId != null,
      ),
      (
        isAr ? 'قراءة 50 لغة (EN / ZH / JA)' : '50-language OCR',
        _installedIds.contains('ppocr-v6-small-rec'),
      ),
      (
        isAr ? 'قراءة المانهوا الكورية' : 'Korean manhwa OCR',
        _installedIds.contains('ppocr-v5-ko-rec'),
      ),
      (
        isAr ? 'تصحيح السطور المقلوبة 0°/180°' : 'Textline 0°/180° rotation',
        _installedIds.contains('pplcnet-textline-ori'),
      ),
      (isAr ? 'تقسيم الفقاعات متعددة السطور' : 'Multi-line bubble split', true),
      (
        isAr ? 'إنقاذ النصوص البيضاء والداكنة' : 'Contrast/polarity retry',
        true,
      ),
      (isAr ? 'إعادة قراءة عابرة للغات' : 'Cross-script OCR rescue', true),
      (
        isAr ? 'ترجمة سياقية محلية بلا API' : 'Zero-API local LLM',
        _activeLlmId != null,
      ),
      (isAr ? 'صياغة وترقيم عربي ذكي' : 'Arabic dialogue polish', true),
      (
        isAr ? 'حماية الذاكرة والحرارة تلقائياً' : 'RAM & thermal guard',
        _llmRuntime.supported,
      ),
    ];
    final activeCount = features.where((f) => f.$2).length;

    return Container(
      key: const ValueKey('neural-ten-features-card'),
      padding: const EdgeInsets.all(BestSpace.md),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Material(
        color: Colors.transparent,
        child: Theme(
          data: theme.copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(top: BestSpace.xs),
            leading: Icon(Icons.checklist_rounded, color: accent, size: 20),
            title: Text(
              isAr
                  ? '10 مزايا ذكية تعمل فعلياً ($activeCount / 10)'
                  : '10 Working AI Features ($activeCount / 10)',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 0,
              ),
            ),
            children: [
              for (final (label, enabled) in features)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        enabled
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 17,
                        color: enabled
                            ? BestColors.jade
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: enabled
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: enabled
                                ? theme.colorScheme.onSurface
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProPackBanner(
    BuildContext context, {
    required bool isAr,
    required Color cardColor,
    required Color accent,
  }) {
    final theme = Theme.of(context);
    final packIds = NeuralModelCatalog.proOfflinePackIds(
      totalRamMb: _llmRuntime.totalRamMb,
    ).where((id) => !_unwiredIds.contains(id)).toList(growable: false);
    final tierLabel = NeuralModelCatalog.ramTierLabel(
      _llmRuntime.totalRamMb,
      isAr: isAr,
    );
    final missing = packIds
        .where((id) => !_installedIds.contains(id))
        .map(NeuralModelCatalog.byId)
        .whereType<NeuralModelSpec>()
        .toList(growable: false);
    final complete = missing.isEmpty;
    final missingBytes = missing.fold<int>(0, (sum, s) => sum + s.totalBytes);
    final missingMb = missingBytes / (1024 * 1024);
    final sizeLabel = missingMb >= 1024
        ? '${(missingMb / 1024).toStringAsFixed(2)} GB'
        : '${missingMb.toStringAsFixed(0)} MB';

    return Container(
      key: const ValueKey('pro-offline-pack-banner'),
      padding: const EdgeInsets.all(BestSpace.lg),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(
          color: (complete ? BestColors.jade : accent).withValues(alpha: 0.45),
        ),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            (complete ? BestColors.jade : accent).withValues(alpha: 0.18),
            cardColor,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                complete ? Icons.bolt_rounded : Icons.auto_awesome_rounded,
                color: complete ? BestColors.jade : accent,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr
                      ? 'الحزمة الموصى بها (بلا API وبلا حدود)'
                      : 'Recommended Pack (Zero API · Unlimited)',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isAr
                ? 'ينزّل الناقص فقط لجهازك ($tierLabel): كاشف + قارئ متعدد اللغات + مترجم Apache-2.0 محلي.'
                : 'Downloads only what is missing for your device ($tierLabel): detector + multilingual OCR + local Apache-2.0 LLM.',
            style: BestType.body(context),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: complete || _installingPack || _loading
                    ? null
                    : () => _installProOfflinePack(isAr),
                style: FilledButton.styleFrom(
                  backgroundColor: complete ? BestColors.jade : accent,
                ),
                icon: _installingPack
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        complete
                            ? Icons.check_circle_rounded
                            : Icons.download_for_offline_rounded,
                        size: 18,
                      ),
                label: Text(
                  complete
                      ? (isAr ? 'مفعّلة بالكامل ✓' : 'Installed ✓')
                      : _installingPack
                      ? (isAr ? 'جارٍ التثبيت...' : 'Installing...')
                      : (isAr
                            ? 'تثبيت الناقص (\u2066$sizeLabel\u2069)'
                            : 'Install Missing ($sizeLabel)'),
                ),
              ),
              _TinyTag(tierLabel),
              if (_llmRuntime.supported && _llmRuntime.thermalThrottled)
                _TinyTag(isAr ? 'حرارة مرتفعة: إيقاف N+1' : 'Thermal pause'),
              if (_llmRuntime.supported &&
                  !_llmRuntime.thermalThrottled &&
                  _llmRuntime.canPrefetch)
                _TinyTag(isAr ? 'N+1 جاهز' : 'N+1 Ready'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRuntimeCard(
    BuildContext context, {
    required bool isAr,
    required Color cardColor,
    required Color accent,
  }) {
    final theme = Theme.of(context);
    final statusColor = _runtime.available ? BestColors.jade : BestColors.amber;
    return Container(
      padding: const EdgeInsets.all(BestSpace.lg),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [accent.withValues(alpha: 0.16), cardColor],
        ),
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.memory_rounded, color: accent, size: 20),
              const SizedBox(width: BestSpace.sm),
              Expanded(
                child: Text(
                  isAr
                      ? 'حالة محرك الترجمة المحلي'
                      : 'Local Translation Engine',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(BestRadius.pill),
                  border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  _loading
                      ? (isAr ? 'فحص' : 'Check')
                      : _runtime.available
                      ? (isAr ? 'نشط' : 'Ready')
                      : (isAr ? 'غير متاح' : 'N/A'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: BestSpace.xs),
          Material(
            color: Colors.transparent,
            child: Theme(
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(top: BestSpace.sm),
                title: Text(
                  isAr
                      ? 'التفاصيل التقنية وتفريغ الذاكرة'
                      : 'Technical Details',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                  ),
                ),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _StatChip(
                          label: 'ONNX Runtime',
                          value: _runtime.ortVersion,
                        ),
                        _StatChip(
                          label: isAr ? 'المثبّت' : 'Installed',
                          value: '${_installedIds.length}',
                        ),
                        _StatChip(
                          label: isAr ? 'المساحة الحرة' : 'Free Disk',
                          value: _runtime.formattedFreeSpace,
                        ),
                        _StatChip(
                          label: 'llama.cpp',
                          value: _llmRuntime.supported
                              ? (_llmRuntime.loaded
                                    ? (isAr ? 'محمّل' : 'Loaded')
                                    : (isAr ? 'جاهز' : 'Ready'))
                              : (isAr ? 'غير مدعوم' : 'N/A'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: BestSpace.md),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed:
                              _testingLlm ||
                                  LocalLlmClient.pickInstalledModel(
                                        _installedIds,
                                      ) ==
                                      null
                              ? null
                              : () async {
                                  final spec =
                                      LocalLlmClient.pickInstalledModel(
                                        _installedIds,
                                      );
                                  if (spec == null) return;
                                  setState(() {
                                    _testingLlm = true;
                                    _llmTestResult = null;
                                  });
                                  try {
                                    final out = await widget._localLlm
                                        .translateBatch(
                                          model: spec,
                                          regions: const [
                                            <String, String>{
                                              'region_id': 'r0',
                                              'text': 'Hello, welcome!',
                                            },
                                          ],
                                          sourceLang: 'en',
                                          targetLang: 'ar',
                                        )
                                        .timeout(const Duration(seconds: 45));
                                    final ar = out['r0']?.trim() ?? '';
                                    if (!mounted) return;
                                    setState(() {
                                      _llmTestResult = ar.isNotEmpty
                                          ? 'OK (${spec.id}): $ar'
                                          : 'ERR (${spec.id}): ${LocalLlmClient.lastError ?? 'empty output'}';
                                    });
                                  } catch (e) {
                                    if (!mounted) return;
                                    setState(() {
                                      _llmTestResult = 'ERR (${spec.id}): $e';
                                    });
                                  } finally {
                                    if (mounted) {
                                      setState(() => _testingLlm = false);
                                    }
                                  }
                                },
                          icon: _testingLlm
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.bolt_rounded, size: 16),
                          label: Text(
                            isAr ? 'اختبار المترجم المحلي' : 'Test Translator',
                          ),
                        ),
                        OutlinedButton.icon(
                      onPressed:
                          _unloading ||
                              (_runtime.loadedSessions.isEmpty &&
                                  !_llmRuntime.loaded)
                          ? null
                          : () => _unloadAll(isAr),
                      icon: _unloading
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(
                              Icons.cleaning_services_outlined,
                              size: 16,
                            ),
                      label: Text(
                        isAr ? 'تفريغ الذاكرة' : 'Unload All',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                      ],
                    ),
                  ),
                  if (_llmTestResult != null) ...[
                    const SizedBox(height: BestSpace.sm),
                    SelectableText(
                      _llmTestResult!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: _llmTestResult!.startsWith('OK')
                            ? const Color(0xFF10B981)
                            : theme.colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLayoutSelector(
    BuildContext context, {
    required bool isAr,
    required Color cardColor,
    required Color accent,
  }) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(BestSpace.md),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isAr ? 'نمط العرض الافتراضي للترجمة' : 'Default Layout Mode',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: BestSpace.sm),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mode in NeuralLayoutMode.values)
                ChoiceChip(
                  label: Text(mode.label(arabic: isAr)),
                  selected: _layoutMode == mode,
                  selectedColor: accent.withValues(alpha: 0.24),
                  onSelected: (_) => setState(() => _layoutMode = mode),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PipelineRow extends StatelessWidget {
  const _PipelineRow({
    required this.label,
    required this.value,
    required this.active,
  });

  final String label;
  final String value;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(
          active ? Icons.circle : Icons.circle_outlined,
          size: 10,
          color: active ? BestColors.jade : BestColors.amber,
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: active ? theme.colorScheme.onSurface : BestColors.amber,
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({
    required this.icon,
    required this.label,
    required this.color,
    this.subtitle,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(subtitle!, style: BestType.body(context)),
        ],
      ],
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(BestRadius.md),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 10,
            ),
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              value,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({
    required this.spec,
    required this.installed,
    required this.busy,
    this.progress,
    required this.statusNote,
    required this.roleBadge,
    required this.isActiveNow,
    required this.isAr,
    required this.cardColor,
    required this.accent,
    required this.caution,
    required this.onDownload,
    required this.onVerify,
    required this.onDelete,
  });

  final NeuralModelSpec spec;
  final bool installed;
  final bool busy;
  final NeuralDownloadProgress? progress;
  final String? statusNote;
  final String roleBadge;
  final bool isActiveNow;
  final bool isAr;
  final Color cardColor;
  final Color accent;
  final bool caution;
  final VoidCallback onDownload;
  final VoidCallback onVerify;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badgeColor = isActiveNow
        ? BestColors.jade
        : caution
        ? BestColors.amber
        : accent;
    final borderColor = isActiveNow
        ? BestColors.jade.withValues(alpha: 0.5)
        : caution
        ? BestColors.amber.withValues(alpha: 0.35)
        : theme.colorScheme.outlineVariant;

    return Container(
      padding: const EdgeInsets.all(BestSpace.md),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  isAr ? spec.nameAr : spec.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(BestRadius.pill),
                ),
                child: Text(
                  installed
                      ? (isActiveNow
                            ? '● $roleBadge'
                            : (isAr ? 'مثبّت' : 'Installed'))
                      : roleBadge,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: badgeColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 10.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isAr ? (spec.notesAr ?? '') : (spec.notes ?? ''),
            style: BestType.body(context),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _TinyTag(spec.formattedSize, ltr: true),
              _TinyTag('${spec.minRamMb ~/ 1024}GB+ RAM', ltr: true),
              _TinyTag(spec.quantization, ltr: true),
              _TinyTag(spec.licenseSpdx, ltr: true),
            ],
          ),
          if (statusNote != null && statusNote!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              statusNote!,
              style: theme.textTheme.labelSmall?.copyWith(
                color:
                    statusNote!.contains('failed') ||
                        statusNote!.contains('فشل') ||
                        statusNote!.contains('تالف')
                    ? theme.colorScheme.error
                    : BestColors.jade,
              ),
            ),
          ],
          if (busy) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              minHeight: 3,
              value: (progress != null && progress!.percent >= 0)
                  ? (progress!.percent / 100.0).clamp(0.0, 1.0)
                  : null,
            ),
            if (progress != null && progress!.downloadedBytes > 0) ...[
              const SizedBox(height: 4),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  progress!.totalBytes > 0
                      ? '${progress!.percent.toStringAsFixed(1)}% · ${progress!.downloadedMb.toStringAsFixed(1)} / ${progress!.totalMb.toStringAsFixed(1)} MB · ${progress!.speedMbPerSec.toStringAsFixed(1)} MB/s'
                      : '${progress!.downloadedMb.toStringAsFixed(1)} MB · ${progress!.speedMbPerSec.toStringAsFixed(1)} MB/s',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!installed && spec.downloadable)
                FilledButton.icon(
                  onPressed: busy ? null : onDownload,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: caution ? BestColors.amber : accent,
                  ),
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: Text(isAr ? 'تنزيل وتحقق' : 'Download'),
                ),
              if (installed) ...[
                OutlinedButton.icon(
                  onPressed: busy ? null : onVerify,
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.verified_outlined, size: 16),
                  label: Text(isAr ? 'تحقق \u2066SHA-256\u2069' : 'Verify'),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : onDelete,
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: theme.colorScheme.error,
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: Text(isAr ? 'حذف' : 'Delete'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _TinyTag extends StatelessWidget {
  const _TinyTag(this.text, {this.ltr = false});

  final String text;
  final bool ltr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = Text(
      text,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontSize: 10,
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(BestRadius.sm),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: ltr
          ? Directionality(textDirection: TextDirection.ltr, child: label)
          : label,
    );
  }
}
