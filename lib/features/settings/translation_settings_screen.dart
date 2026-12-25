import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/engine_interfaces.dart';
import '../translate_overlay/translation_service.dart';

/// Real BYOK Translation & Privacy Settings screen supporting BOTH:
/// - Path A: On-Device ML Kit OCR -> Text-Only Cloud LLM (DeepSeek, OpenAI, Gemini, OpenRouter)
/// - Path B: Multimodal Vision (Gemini, OpenAI, OpenRouter)
class TranslationSettingsScreen extends ConsumerStatefulWidget {
  const TranslationSettingsScreen({super.key});

  @override
  ConsumerState<TranslationSettingsScreen> createState() =>
      _TranslationSettingsScreenState();
}

class _TranslationSettingsScreenState
    extends ConsumerState<TranslationSettingsScreen> {
  final TextEditingController _keyCtrl = TextEditingController();
  final TextEditingController _modelCtrl = TextEditingController();
  final TextEditingController _urlCtrl = TextEditingController();
  TranslationProviderKind _provider = TranslationProviderKind.deepseek;
  TranslationPathMode _pathMode = TranslationPathMode.ocrPlusTextLlm;
  String _ocrScript = 'latin';
  bool _cloudConsent = false;
  bool _hydrated = false;

  @override
  void dispose() {
    _keyCtrl.dispose();
    _modelCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  void _hydrate(TranslationConfig cfg) {
    if (_hydrated) return;
    _hydrated = true;
    _provider = cfg.provider;
    _pathMode = cfg.pathMode;
    _ocrScript = cfg.ocrScript;
    _cloudConsent = cfg.cloudConsentGranted;
    _keyCtrl.text = cfg.apiKey;
    _modelCtrl.text = cfg.model;
    _urlCtrl.text = cfg.customBaseUrl;
  }

  Future<void> _save() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final TranslationConfig cfg = TranslationConfig(
      provider: _provider,
      pathMode: _pathMode,
      ocrScript: _ocrScript,
      model: _modelCtrl.text.trim().isEmpty
          ? DualPathTranslationEngine.defaultModel(_provider)
          : _modelCtrl.text.trim(),
      customBaseUrl: _urlCtrl.text.trim(),
      apiKey: _keyCtrl.text.trim(),
      targetLanguage: 'ar',
      cloudConsentGranted: _cloudConsent,
    );
    await ref.read(translationConfigProvider.notifier).save(cfg);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          l10n.isArabic
              ? 'تم حفظ إعدادات الترجمة.'
              : 'Translation settings saved.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<TranslationConfig> asyncCfg = ref.watch(
      translationConfigProvider,
    );
    asyncCfg.whenData(_hydrate);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.isArabic ? 'الترجمة والخصوصية (BYOK)' : 'Translation & Privacy',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            child: ListTile(
              leading: Icon(
                _pathMode == TranslationPathMode.ocrPlusTextLlm
                    ? Icons.text_fields
                    : Icons.image_search,
              ),
              title: Text(
                _pathMode == TranslationPathMode.ocrPlusTextLlm
                    ? (l10n.isArabic
                          ? 'شارة الخصوصية: OCR محلي ← نص فقط للسحابة'
                          : 'Privacy Badge: [On-Device OCR → Text-Only Cloud]')
                    : (l10n.isArabic
                          ? 'شارة الخصوصية: إرسال صورة الصفحة للسحابة (Vision)'
                          : 'Privacy Badge: [Page Image Cloud (Vision)]'),
              ),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<TranslationPathMode>(
            value: _pathMode,
            decoration: InputDecoration(
              labelText: l10n.isArabic ? 'مسار الترجمة' : 'Translation Path',
              border: const OutlineInputBorder(),
            ),
            items: <DropdownMenuItem<TranslationPathMode>>[
              DropdownMenuItem<TranslationPathMode>(
                value: TranslationPathMode.ocrPlusTextLlm,
                child: Text(
                  l10n.isArabic
                      ? 'OCR محلي + نموذج نصي (DeepSeek / OpenAI / Gemini)'
                      : 'On-Device OCR + Text LLM (DeepSeek/OpenAI/Gemini)',
                ),
              ),
              DropdownMenuItem<TranslationPathMode>(
                value: TranslationPathMode.multimodalVision,
                child: Text(
                  l10n.isArabic
                      ? 'Multimodal Vision (Gemini / OpenAI / OpenRouter)'
                      : 'Multimodal Vision (Gemini/OpenAI/OpenRouter)',
                ),
              ),
            ],
            onChanged: (TranslationPathMode? v) {
              if (v != null) setState(() => _pathMode = v);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<TranslationProviderKind>(
            value: _provider,
            decoration: InputDecoration(
              labelText: l10n.isArabic ? 'المزوّد' : 'Provider',
              border: const OutlineInputBorder(),
            ),
            items: TranslationProviderKind.values
                .map(
                  (TranslationProviderKind k) =>
                      DropdownMenuItem<TranslationProviderKind>(
                        value: k,
                        child: Text(k.name.toUpperCase()),
                      ),
                )
                .toList(growable: false),
            onChanged: (TranslationProviderKind? v) {
              if (v == null) return;
              setState(() {
                _provider = v;
                _modelCtrl.text = DualPathTranslationEngine.defaultModel(v);
              });
            },
          ),
          const SizedBox(height: 12),
          if (_pathMode == TranslationPathMode.ocrPlusTextLlm) ...<Widget>[
            DropdownButtonFormField<String>(
              value: _ocrScript,
              decoration: InputDecoration(
                labelText: l10n.isArabic ? 'لغة نص الصفحة (OCR)' : 'OCR Script',
                border: const OutlineInputBorder(),
              ),
              items: const <DropdownMenuItem<String>>[
                DropdownMenuItem<String>(
                  value: 'latin',
                  child: Text('English / Latin'),
                ),
                DropdownMenuItem<String>(
                  value: 'japanese',
                  child: Text('Japanese (日本語)'),
                ),
                DropdownMenuItem<String>(
                  value: 'korean',
                  child: Text('Korean (한국어)'),
                ),
              ],
              onChanged: (String? v) {
                if (v != null) setState(() => _ocrScript = v);
              },
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _modelCtrl,
            decoration: InputDecoration(
              labelText: l10n.isArabic ? 'اسم النموذج' : 'Model',
              border: const OutlineInputBorder(),
            ),
          ),
          if (_provider == TranslationProviderKind.custom) ...<Widget>[
            const SizedBox(height: 12),
            TextField(
              controller: _urlCtrl,
              decoration: const InputDecoration(
                labelText: 'Custom OpenAI-Compatible Base URL',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _keyCtrl,
            obscureText: true,
            decoration: InputDecoration(
              labelText: l10n.isArabic
                  ? 'مفتاح API (يُحفظ في Android Keystore)'
                  : 'API Key (stored in Android Keystore)',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              l10n.isArabic
                  ? 'أوافق صراحةً على إرسال النص/الصورة للمزوّد المحدد عند الضغط على ترجمة'
                  : 'Explicitly allow sending page text/image when I tap Translate',
            ),
            value: _cloudConsent,
            onChanged: (bool v) => setState(() => _cloudConsent = v),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(l10n.isArabic ? 'حفظ الإعدادات' : 'Save Settings'),
          ),
        ],
      ),
    );
  }
}
