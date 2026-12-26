//! Translation backend contracts, cloud provider traits, manga prompt builder,
//! and strict region-ID response validation.

use std::collections::{BTreeMap, HashSet};

use serde::{Deserialize, Serialize};

use crate::error::{EngineError, EngineResult};
use crate::ocr::LanguageCode;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TranslationStyle {
    Literal,
    Balanced,
    Natural,
    Literary,
    FormalArabic,
    SimplifiedArabic,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum HonorificPolicy {
    Preserve,
    Adapt,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SfxPolicy {
    TranslateInline,
    KeepWithNote,
    Skip,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct OrderedTextRegion {
    pub region_id: String,
    pub source_text: String,
    pub is_sfx: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CharacterVoice {
    pub name: String,
    pub arabic_name: String,
    pub speaking_style: String,
    #[serde(default)]
    pub gender_hint: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationRequest {
    pub source_lang: LanguageCode,
    pub target_lang: LanguageCode,
    pub regions: Vec<OrderedTextRegion>,
    pub story_context: String,
    pub glossary: BTreeMap<String, String>,
    pub characters: Vec<CharacterVoice>,
    pub previous_dialogue: Vec<String>,
    pub style: TranslationStyle,
    pub honorific_policy: HonorificPolicy,
    pub sfx_policy: SfxPolicy,
    pub max_context_chars: usize,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TranslatedRegion {
    pub region_id: String,
    pub source_text: String,
    pub translated_text: String,
    pub confidence: Option<f32>,
    #[serde(default)]
    pub uncertain: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TranslationResponse {
    pub regions: Vec<TranslatedRegion>,
    pub backend_id: String,
    pub model_revision: String,
    pub error: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationCapabilities {
    pub supports_local_offline: bool,
    pub supports_glossary: bool,
    pub supports_structured_json: bool,
    pub max_context_tokens: u32,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationBackendConfig {
    pub model_path: Option<String>,
    pub endpoint_url: Option<String>,
    pub allow_cloud_text: bool,
    pub allow_cloud_images: bool,
}

pub trait TranslationBackend: Send {
    fn id(&self) -> &str;
    fn initialize(&mut self, config: &TranslationBackendConfig) -> EngineResult<()>;
    fn translate(&mut self, request: &TranslationRequest) -> EngineResult<TranslationResponse>;
    fn capabilities(&self) -> TranslationCapabilities;
    fn unload(&mut self) -> EngineResult<()>;
}

// --- Independent Cloud Provider Contracts (never auto-invoked without explicit consent) ---

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CloudOcrRequest {
    pub provider_id: String,
    pub image_bytes: Vec<u8>,
    pub language_hint: LanguageCode,
    pub user_consented_upload: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CloudOcrResponse {
    pub text: String,
    pub confidence: Option<f32>,
    pub provider_id: String,
}

pub trait CloudOcrProvider: Send + Sync {
    fn recognize(&self, request: CloudOcrRequest) -> EngineResult<CloudOcrResponse>;
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CloudTranslationRequest {
    pub provider_id: String,
    pub model: String,
    pub payload: TranslationRequest,
    pub user_consented_text: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CloudTranslationResponse {
    pub translation: TranslationResponse,
    pub provider_id: String,
}

pub trait CloudTranslationProvider: Send + Sync {
    fn translate(&self, request: CloudTranslationRequest) -> EngineResult<CloudTranslationResponse>;
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CloudVisionRequest {
    pub provider_id: String,
    pub model: String,
    pub image_bytes: Vec<u8>,
    pub prompt: String,
    pub user_consented_upload: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CloudVisionResponse {
    pub text: String,
    pub provider_id: String,
}

pub trait CloudVisionProvider: Send + Sync {
    fn understand(&self, request: CloudVisionRequest) -> EngineResult<CloudVisionResponse>;
}

/// Validates that an LLM response preserves EXACT input region identifiers:
/// rejects fabricated IDs, duplicates, and silent omissions before rendering.
pub fn validate_region_mapping(
    input_regions: &[OrderedTextRegion],
    output_map: &BTreeMap<String, String>,
) -> EngineResult<Vec<TranslatedRegion>> {
    let expected_ids: HashSet<&str> = input_regions.iter().map(|r| r.region_id.as_str()).collect();
    for out_id in output_map.keys() {
        if !expected_ids.contains(out_id.as_str()) {
            return Err(EngineError::InvalidMapping {
                message: format!("model invented unknown region_id `{out_id}`"),
            });
        }
    }

    let mut out = Vec::with_capacity(input_regions.len());
    for reg in input_regions {
        let translated = output_map.get(&reg.region_id).ok_or_else(|| {
            EngineError::InvalidMapping {
                message: format!("missing translation for region_id `{}`", reg.region_id),
            }
        })?;
        out.push(TranslatedRegion {
            region_id: reg.region_id.clone(),
            source_text: reg.source_text.clone(),
            translated_text: translated.trim().to_string(),
            confidence: None,
            uncertain: translated.trim().is_empty() && !reg.source_text.trim().is_empty(),
        });
    }
    Ok(out)
}

/// Builds a compact, deterministic manga-specific system + user prompt under a character budget.
pub struct MangaPromptBuilder;

impl MangaPromptBuilder {
    pub fn build_system_prompt(
        style: TranslationStyle,
        honorific_policy: HonorificPolicy,
        sfx_policy: SfxPolicy,
        target_lang: LanguageCode,
    ) -> String {
        let style_rule = match style {
            TranslationStyle::Literal => "Translate closely and literally.",
            TranslationStyle::Balanced => "Balance fidelity and natural target-language phrasing.",
            TranslationStyle::Natural => "Produce natural, idiomatic dialogue that sounds spoken.",
            TranslationStyle::Literary => "Use expressive literary phrasing matching dramatic tone.",
            TranslationStyle::FormalArabic => "Use clean Formal Modern Standard Arabic (الفصحى).",
            TranslationStyle::SimplifiedArabic => {
                "Use crisp, accessible simplified Arabic suited for speech bubbles."
            }
        };
        let honorific_rule = match honorific_policy {
            HonorificPolicy::Preserve => "Preserve source honorifics (san/kun/chan/sama/oppa/hyung) accurately.",
            HonorificPolicy::Adapt => "Adapt honorifics naturally into target-language respectful phrasing.",
        };
        let sfx_rule = match sfx_policy {
            SfxPolicy::TranslateInline => "Translate SFX concisely.",
            SfxPolicy::KeepWithNote => "Keep SFX short and preserve its emotional sound.",
            SfxPolicy::Skip => "Leave SFX regions unchanged.",
        };

        format!(
            "You are a professional comic translator translating into {}. \
             Rules: {style_rule} {honorific_rule} {sfx_rule} \
             Preserve character identity, emotional tone, and dialogue order. \
             Do NOT explain translations, do NOT invent missing dialogue, do NOT merge unrelated speakers, \
             do NOT add Markdown fences, and do NOT invent, rename, or drop any region_id. \
             Return ONLY a valid JSON object mapping each exact input region_id to its translated string.",
            target_lang.as_str()
        )
    }

    pub fn build_user_prompt(req: &TranslationRequest) -> String {
        let mut buf = String::new();
        let budget = req.max_context_chars.max(256);

        if !req.glossary.is_empty() {
            buf.push_str("Glossary:\n");
            for (k, v) in &req.glossary {
                let line = format!("- {k} => {v}\n");
                if buf.len() + line.len() > budget / 2 {
                    break;
                }
                buf.push_str(&line);
            }
        }
        if !req.characters.is_empty() && buf.len() < budget * 3 / 4 {
            buf.push_str("Characters:\n");
            for ch in &req.characters {
                let gender = ch.gender_hint.as_deref().unwrap_or("unspecified");
                let line = format!(
                    "- {} -> {} (style: {}, gender: {})\n",
                    ch.name, ch.arabic_name, ch.speaking_style, gender
                );
                if buf.len() + line.len() > budget * 3 / 4 {
                    break;
                }
                buf.push_str(&line);
            }
        }
        if !req.story_context.trim().is_empty() && buf.len() < budget * 7 / 8 {
            let remaining = (budget * 7 / 8).saturating_sub(buf.len());
            let snippet: String = req.story_context.chars().take(remaining).collect();
            buf.push_str("Context:\n");
            buf.push_str(&snippet);
            buf.push('\n');
        }

        let payload = serde_json::json!({
            "source_lang": req.source_lang.as_str(),
            "target_lang": req.target_lang.as_str(),
            "regions": req.regions,
        });
        buf.push_str("Input JSON:\n");
        buf.push_str(&payload.to_string());
        buf
    }
}
