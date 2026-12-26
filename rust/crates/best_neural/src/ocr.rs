//! Model-independent OCR contracts, Unicode script resolver, smart router, CTC decoder,
//! and explicit `HayaiBackend` extension point.

use serde::{Deserialize, Serialize};

use crate::error::{EngineError, EngineResult};
use crate::model_spec::{ModelSpec, RuntimeKind};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum LanguageCode {
    Ja,
    Ko,
    Zh,
    En,
    Ar,
    Unknown,
}

impl LanguageCode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Ja => "ja",
            Self::Ko => "ko",
            Self::Zh => "zh",
            Self::En => "en",
            Self::Ar => "ar",
            Self::Unknown => "und",
        }
    }

    pub fn from_hint(raw: &str) -> Self {
        match raw.trim().to_ascii_lowercase().as_str() {
            "ja" | "jp" | "jpn" | "japanese" => Self::Ja,
            "ko" | "kr" | "kor" | "korean" => Self::Ko,
            "zh" | "cn" | "zho" | "zh-cn" | "zh-tw" | "chinese" | "manhua" => Self::Zh,
            "en" | "eng" | "english" => Self::En,
            "ar" | "ara" | "arabic" => Self::Ar,
            _ => Self::Unknown,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ScriptEvidence {
    pub hangul_count: usize,
    pub kana_count: usize,
    pub han_count: usize,
    pub latin_count: usize,
    pub arabic_count: usize,
}

impl ScriptEvidence {
    /// Resolves language cautiously: a single Han character alone is ambiguous between JA and ZH.
    pub fn resolve(&self, chapter_hint: LanguageCode) -> LanguageCode {
        if self.hangul_count > 0 && self.hangul_count >= self.kana_count {
            return LanguageCode::Ko;
        }
        if self.kana_count > 0 {
            return LanguageCode::Ja;
        }
        if self.arabic_count > 0 && self.arabic_count >= self.latin_count {
            return LanguageCode::Ar;
        }
        if self.han_count > 0 {
            return match chapter_hint {
                LanguageCode::Ja => LanguageCode::Ja,
                LanguageCode::Zh => LanguageCode::Zh,
                _ => {
                    if self.han_count >= 2 {
                        LanguageCode::Zh
                    } else {
                        LanguageCode::Unknown
                    }
                }
            };
        }
        if self.latin_count > 0 {
            return LanguageCode::En;
        }
        chapter_hint
    }
}

/// Counts Unicode script ranges without misclassifying isolated Han characters.
pub fn detect_script_evidence(text: &str) -> ScriptEvidence {
    let mut ev = ScriptEvidence {
        hangul_count: 0,
        kana_count: 0,
        han_count: 0,
        latin_count: 0,
        arabic_count: 0,
    };
    for ch in text.chars() {
        let u = ch as u32;
        match u {
            0xAC00..=0xD7AF | 0x1100..=0x11FF | 0x3130..=0x318F => ev.hangul_count += 1,
            0x3040..=0x30FF | 0x31F0..=0x31FF => ev.kana_count += 1,
            0x4E00..=0x9FFF | 0x3400..=0x4DBF => ev.han_count += 1,
            0x0600..=0x06FF | 0x0750..=0x077F | 0x08A0..=0x08FF => ev.arabic_count += 1,
            b if (b'A' as u32..=b'Z' as u32).contains(&b)
                || (b'a' as u32..=b'z' as u32).contains(&b) =>
            {
                ev.latin_count += 1;
            }
            _ => {}
        }
    }
    ev
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct OcrAlternative {
    pub text: String,
    pub confidence: Option<f32>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct OcrRequest {
    pub region_id: String,
    pub crop_png_or_raw: Vec<u8>,
    pub width: u32,
    pub height: u32,
    pub language_hint: LanguageCode,
    pub is_vertical: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct OcrResponse {
    pub region_id: String,
    pub text: String,
    pub language: Option<LanguageCode>,
    pub confidence: Option<f32>,
    pub alternatives: Vec<OcrAlternative>,
    pub backend_id: String,
    pub model_revision: String,
    pub processing_time_ms: Option<u64>,
    pub truncated: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct OcrCapabilities {
    pub supports_batch: bool,
    pub supports_vertical: bool,
    pub emits_confidence: bool,
    pub max_sequence_len: Option<u32>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct RuntimeConfig {
    pub intra_threads: u8,
    pub use_cpu_only: bool,
    pub max_memory_mb: u32,
}

impl Default for RuntimeConfig {
    fn default() -> Self {
        Self {
            intra_threads: 4,
            use_cpu_only: true,
            max_memory_mb: 512,
        }
    }
}

pub trait OcrBackend: Send {
    fn id(&self) -> &str;

    fn initialize(&mut self, model: &ModelSpec, runtime: &RuntimeConfig) -> EngineResult<()>;

    fn recognize(&mut self, request: &OcrRequest) -> EngineResult<OcrResponse>;

    fn supported_languages(&self) -> &[LanguageCode];

    fn capabilities(&self) -> OcrCapabilities;

    fn unload(&mut self) -> EngineResult<()>;
}

/// Verified PaddleOCR CTC greedy decoder (`vocab = ["blank"] + dict_lines + [" "]`).
/// Preserves exact character ordering and NEVER silently truncates output.
pub struct PpOcrCtcDecoder {
    vocab: Vec<String>,
}

impl PpOcrCtcDecoder {
    pub fn from_dict_text(dict_text: &str) -> Self {
        let mut vocab = Vec::with_capacity(dict_text.lines().count() + 2);
        vocab.push(String::new()); // index 0 = CTC blank
        for line in dict_text.lines() {
            let clean = line.trim_end_matches('\r');
            vocab.push(clean.to_string());
        }
        vocab.push(" ".to_string());
        Self { vocab }
    }

    /// Decodes frame logits `(time_steps, vocab_size)` flattened row-major into text + mean prob.
    pub fn decode_greedy(&self, token_ids: &[usize], token_probs: Option<&[f32]>) -> (String, Option<f32>) {
        let mut text = String::new();
        let mut prev: Option<usize> = None;
        let mut prob_sum = 0.0_f32;
        let mut prob_count = 0usize;

        for (i, &idx) in token_ids.iter().enumerate() {
            if idx != 0 && prev != Some(idx) {
                if let Some(tok) = self.vocab.get(idx) {
                    text.push_str(tok);
                    if let Some(probs) = token_probs.and_then(|p| p.get(i)) {
                        prob_sum += *probs;
                        prob_count += 1;
                    }
                }
            }
            prev = Some(idx);
        }

        let mean_conf = if prob_count > 0 {
            Some(prob_sum / (prob_count as f32))
        } else {
            None
        };
        (text, mean_conf)
    }

    pub fn vocab_len(&self) -> usize {
        self.vocab.len()
    }
}

/// Routing input context for choosing the best installed OCR backend without loading all models.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RoutingDecisionInput {
    pub chapter_language: LanguageCode,
    pub script_evidence: Option<ScriptEvidence>,
    pub user_override_backend: Option<String>,
    pub installed_backends: Vec<String>,
    pub previous_confidence: Option<f32>,
    pub low_memory_mode: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RouteSelection {
    pub backend_id: String,
    pub resolved_language: LanguageCode,
    pub reason: String,
}

pub struct OcrRouter;

impl OcrRouter {
    /// Selects primary or secondary OCR backend based on language, script evidence, availability,
    /// confidence retry, and memory constraints.
    pub fn select(input: &RoutingDecisionInput) -> Option<RouteSelection> {
        if let Some(override_id) = &input.user_override_backend {
            if input.installed_backends.iter().any(|b| b == override_id) {
                return Some(RouteSelection {
                    backend_id: override_id.clone(),
                    resolved_language: input.chapter_language,
                    reason: "user_override".into(),
                });
            }
        }

        let resolved = match &input.script_evidence {
            Some(ev) => ev.resolve(input.chapter_language),
            None => input.chapter_language,
        };

        let is_retry = input.previous_confidence.is_some_and(|c| c < 0.55);

        let candidates: &[&str] = match resolved {
            LanguageCode::Ja => {
                if is_retry {
                    &["tiny-manga-ocr-small-int8", "ppocr-v6-manga-rec-fp16", "mlkit-ja"]
                } else {
                    &["ppocr-v6-manga-rec-fp16", "tiny-manga-ocr-small-int8", "mlkit-ja"]
                }
            }
            LanguageCode::Zh => &["ppocr-v6-manga-rec-fp16", "hayai-v2.7-supernova"],
            LanguageCode::Ko => &["ppocr-v5-ko-rec", "hayai-v2.7-supernova", "mlkit-ko"],
            LanguageCode::En => &["ppocr-v5-en-rec", "mlkit-en", "hayai-v2.7-supernova"],
            LanguageCode::Ar => &["ppocr-v5-ar-rec", "cloud-ocr"],
            LanguageCode::Unknown => {
                if input.low_memory_mode {
                    &["ppocr-v5-en-rec", "ppocr-v6-manga-rec-fp16", "mlkit-en"]
                } else {
                    &["ppocr-v6-manga-rec-fp16", "ppocr-v5-ko-rec", "ppocr-v5-en-rec", "mlkit-en"]
                }
            }
        };

        for cand in candidates {
            if input.installed_backends.iter().any(|b| b == cand) {
                return Some(RouteSelection {
                    backend_id: (*cand).to_string(),
                    resolved_language: resolved,
                    reason: if is_retry {
                        "low_confidence_fallback".into()
                    } else {
                        "primary_script_route".into()
                    },
                });
            }
        }

        input.installed_backends.first().map(|first| RouteSelection {
            backend_id: first.clone(),
            resolved_language: resolved,
            reason: "first_available_fallback".into(),
        })
    }
}

/// Honest extension point for `JustANormalTinkerer/hayai-ocr-v2.7-supernova` (~157M SigLIP2 NaFlex).
/// Upstream distributes Safetensors + Python/Transformers only — NO official Android ONNX artifact.
pub struct HayaiBackend;

impl OcrBackend for HayaiBackend {
    fn id(&self) -> &str {
        "hayai-v2.7-supernova"
    }

    fn initialize(&mut self, model: &ModelSpec, _runtime: &RuntimeConfig) -> EngineResult<()> {
        Err(EngineError::UnsupportedRuntime {
            model_id: model.id.clone(),
            runtime: format!("{:?}", RuntimeKind::OnnxRuntime),
            reason: "Upstream distributes safetensors (~633 MB, 157M params SigLIP2 NaFlex) with no official Android ONNX export yet.".into(),
        })
    }

    fn recognize(&mut self, _request: &OcrRequest) -> EngineResult<OcrResponse> {
        Err(EngineError::NotInitialized {
            backend: self.id().to_string(),
        })
    }

    fn supported_languages(&self) -> &[LanguageCode] {
        &[
            LanguageCode::Ja,
            LanguageCode::Ko,
            LanguageCode::Zh,
            LanguageCode::En,
        ]
    }

    fn capabilities(&self) -> OcrCapabilities {
        OcrCapabilities {
            supports_batch: false,
            supports_vertical: true,
            emits_confidence: false,
            max_sequence_len: None,
        }
    }

    fn unload(&mut self) -> EngineResult<()> {
        Ok(())
    }
}
