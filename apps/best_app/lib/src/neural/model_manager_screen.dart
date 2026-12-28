import 'dart:async';

import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';

import 'neural_engine_client.dart';

/// On-demand ONNX model manager styled in Midnight Cobalt with Arabic/English copy.
/// Separates `SAFE_COMMERCIAL` packs from consent-gated `CHECK_MODEL_LICENSE` packs.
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
  bool _installingPack = false;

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

  Future<void> _installProOfflinePack(bool isAr) async {
    if (_installingPack) return;
    final ids = NeuralModelCatalog.proOfflinePackIds(
      totalRamMb: _llmRuntime.totalRamMb,
    );
    final missing = ids
        .where((id) => !_installedIds.contains(id))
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
              Text(
                '${spec.licenseTag} · ${spec.licenseSpdx} · ${spec.formattedSize}',
                style: Theme.of(ctx).textTheme.labelSmall,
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
          ? 'جارٍ التنزيل والتحقق من SHA-256...'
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
        setState(() {
          _busyIds.remove(spec.id);
          _progressById.remove(spec.id);
        });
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
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _buildHealthCard(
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
            icon: Icons.verified_rounded,
            label: isAr
                ? 'الحزم الأساسية للترجمة المحلية'
                : 'Core On-Device Translation Packs',
            color: BestColors.teal,
          ),
          const SizedBox(height: BestSpace.sm),
          for (final spec in NeuralModelCatalog.defaultModels) ...[
            _ModelCard(
              spec: spec,
              installed: _installedIds.contains(spec.id),
              busy: _busyIds.contains(spec.id),
              progress: _progressById[spec.id],
              statusNote: _statusById[spec.id],
              isAr: isAr,
              cardColor: cardColor,
              accent: accent,
              caution: false,
              onDownload: () => _download(spec, isAr),
              onVerify: () => _verify(spec, isAr),
              onDelete: () => _delete(spec, isAr),
            ),
            const SizedBox(height: BestSpace.sm),
          ],
          const SizedBox(height: BestSpace.lg),
          _SectionLabel(
            icon: Icons.gavel_rounded,
            label: isAr ? 'حزم اختيارية إضافية' : 'Optional Additional Packs',
            color: BestColors.amber,
          ),
          const SizedBox(height: BestSpace.xs),
          Text(
            isAr
                ? 'هذه النماذج غير مدمجة وتخضع لشروط ترخيص أو بيانات تدريب خاصة؛ تتطلب موافقتك الصريحة قبل التنزيل.'
                : 'Never bundled. Each requires explicit licence acknowledgement before download.',
            style: BestType.body(context),
          ),
          const SizedBox(height: BestSpace.sm),
          for (final spec in NeuralModelCatalog.consentGatedModels) ...[
            _ModelCard(
              spec: spec,
              installed: _installedIds.contains(spec.id),
              busy: _busyIds.contains(spec.id),
              progress: _progressById[spec.id],
              statusNote: _statusById[spec.id],
              isAr: isAr,
              cardColor: cardColor,
              accent: BestColors.amber,
              caution: true,
              onDownload: () => _download(spec, isAr),
              onVerify: () => _verify(spec, isAr),
              onDelete: () => _delete(spec, isAr),
            ),
            const SizedBox(height: BestSpace.sm),
          ],
        ],
      ),
    );
  }

  Widget _buildHealthCard(
    BuildContext context, {
    required bool isAr,
    required Color cardColor,
    required Color accent,
  }) {
    final theme = Theme.of(context);
    final hasPack = NeuralModelCatalog.defaultModels.any(
      (spec) => _installedIds.contains(spec.id),
    );
    final ready = _runtime.available && hasPack;
    final statusColor = ready ? BestColors.jade : BestColors.amber;
    final title = _loading
        ? (isAr
              ? 'جارٍ فحص جاهزية المحرك...'
              : 'Checking translation engine...')
        : ready
        ? (isAr
              ? 'جاهز للترجمة بدون إنترنت ✓'
              : 'Ready for offline translation ✓')
        : (isAr
              ? 'يلزم تنزيل حزمة الترجمة'
              : 'Translation pack download required');
    final subtitle = ready
        ? (isAr
              ? 'كل الصفحات تُترجم محلياً على جهازك دون اتصال.'
              : 'All pages translate locally on your device offline.')
        : (isAr
              ? 'نزّل إحدى الحزم الأساسية بالأسفل لتفعيل الترجمة الفورية.'
              : 'Download a core pack below to enable instant translation.');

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
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: statusColor.withValues(alpha: 0.18),
            ),
            child: Icon(
              ready
                  ? Icons.check_circle_rounded
                  : Icons.cloud_download_outlined,
              color: statusColor,
              size: 24,
            ),
          ),
          const SizedBox(width: BestSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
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
    );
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
                      ? 'الحزمة الاحترافية (بلا API وبلا حدود)'
                      : 'Pro Offline Pack (Zero API · Unlimited)',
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
                ? 'الحزمة الموصى بها لجهازك ($tierLabel): كاشف فقاعات RT-DETR + كاشف مؤثرات PP-OCRv6 + قارئ متعدد اللغات + مترجم محلي Apache-2.0 — تعمل 100% على جهازك بدون API أو اشتراك.'
                : 'Recommended for your device ($tierLabel): RT-DETR detector + PP-OCRv6 Pass-2 SFX + multilingual OCR + pure Apache-2.0 local LLM — 100% on-device, zero API keys.',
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
                            ? 'تثبيت الكل ($sizeLabel)'
                            : 'Install All ($sizeLabel)'),
                ),
              ),
              _TinyTag(
                _llmRuntime.supported
                    ? (isAr ? 'llama.cpp ARM64 جاهز' : 'llama.cpp ARM64')
                    : (isAr ? 'OCR فقط على هذا المعالج' : 'OCR-only ABI'),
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
          colors: [accent.withValues(alpha: 0.22), cardColor],
        ),
        borderRadius: BorderRadius.circular(BestRadius.lg),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.memory_rounded, color: accent, size: 22),
              const SizedBox(width: BestSpace.sm),
              Expanded(
                child: Text(
                  isAr
                      ? 'حالة محرك الترجمة المحلي'
                      : 'Local Translation Engine',
                  style: theme.textTheme.titleMedium?.copyWith(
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
                      ? (isAr ? 'جارٍ الفحص' : 'Checking')
                      : _runtime.available
                      ? (isAr ? 'نشط' : 'Ready')
                      : (isAr ? 'غير متاح' : 'Unavailable'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: BestSpace.sm),
          Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: BestSpace.sm),
              title: Text(
                isAr ? 'التفاصيل التقنية' : 'Technical Details',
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
                        label: isAr ? 'الإصدار' : 'ORT',
                        value: _runtime.ortVersion,
                      ),
                      _StatChip(
                        label: isAr ? 'الجلسات' : 'Sessions',
                        value: '${_runtime.loadedSessions.length}',
                      ),
                      _StatChip(
                        label: isAr ? 'المثبت' : 'Installed',
                        value: '${_installedIds.length}',
                      ),
                      _StatChip(
                        label: isAr ? 'المساحة المتاحة' : 'Free Disk',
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
                  child: OutlinedButton.icon(
                    onPressed: _unloading || _runtime.loadedSessions.isEmpty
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
                ),
              ],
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

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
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
          Text(
            value,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w800,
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
    final borderColor = installed
        ? BestColors.jade.withValues(alpha: 0.45)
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
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: (installed ? BestColors.jade : accent).withValues(
                    alpha: 0.16,
                  ),
                  borderRadius: BorderRadius.circular(BestRadius.pill),
                ),
                child: Text(
                  installed
                      ? (isAr ? 'مثبت' : 'Installed')
                      : spec.downloadable
                      ? spec.formattedSize
                      : (isAr ? 'قريباً' : 'Pending'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: installed ? BestColors.jade : accent,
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
              _TinyTag(spec.quantization),
              _TinyTag(spec.licenseSpdx),
              _TinyTag('${spec.minRamMb ~/ 1024}GB+ RAM'),
              _TinyTag(spec.formattedSize),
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
              Text(
                progress!.totalBytes > 0
                    ? '${progress!.percent.toStringAsFixed(1)}% · ${progress!.downloadedMb.toStringAsFixed(1)} / ${progress!.totalMb.toStringAsFixed(1)} MB · ${progress!.speedMbPerSec.toStringAsFixed(1)} MB/s'
                    : '${progress!.downloadedMb.toStringAsFixed(1)} MB · ${progress!.speedMbPerSec.toStringAsFixed(1)} MB/s',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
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
                  label: Text(isAr ? 'تحقق SHA-256' : 'Verify'),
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
  const _TinyTag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(BestRadius.sm),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontSize: 10,
        ),
      ),
    );
  }
}
