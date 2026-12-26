//! Model specifications, runtime adapters, pack definitions, and SHA-256 verification.

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::error::{EngineError, EngineResult};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RuntimeKind {
    OnnxRuntime,
    LlamaCpp,
    LiteRt,
    NativeAndroid,
    Cloud,
    Custom(String),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ModelRole {
    Detector,
    Segmenter,
    Ocr,
    Orientation,
    LocalTranslation,
    Inpainting,
    CloudOcr,
    CloudTranslation,
    CloudVision,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum VerificationStatus {
    Complete,
    Partial,
    Blocked,
    NotTested,
    Optional,
    Rejected,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ModelSpec {
    pub id: String,
    pub display_name: String,
    pub role: ModelRole,
    pub runtime: RuntimeKind,
    pub artifact_filename: String,
    pub download_url: String,
    pub revision: String,
    pub sha256: String,
    pub byte_size: u64,
    pub quantization: String,
    pub supported_languages: Vec<String>,
    pub license: String,
    pub license_tag: String,
    pub min_runtime_version: String,
    pub input_contract: String,
    pub output_contract: String,
    pub estimated_ram_mb: u32,
    pub requires_consent: bool,
    pub verification_status: VerificationStatus,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ModelPack {
    pub id: String,
    pub display_name: String,
    pub description: String,
    pub model_ids: Vec<String>,
}

/// Computes lowercase hex SHA-256 digest of a byte buffer.
pub fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(64);
    for b in digest {
        out.push_str(&format!("{b:02x}"));
    }
    out
}

/// Verifies downloaded bytes against a pinned 64-char hex SHA-256 checksum.
pub fn verify_sha256_bytes(model_id: &str, bytes: &[u8], expected_hex: &str) -> EngineResult<()> {
    let expected = expected_hex.trim().to_ascii_lowercase();
    if expected.len() != 64 || !expected.chars().all(|c| c.is_ascii_hexdigit()) {
        return Err(EngineError::InvalidInput {
            message: format!("invalid sha256 pin for `{model_id}`"),
        });
    }
    let actual = sha256_hex(bytes);
    if actual != expected {
        return Err(EngineError::ChecksumMismatch {
            model_id: model_id.to_string(),
            expected,
            actual,
        });
    }
    Ok(())
}

/// Canonical on-demand model packs (never bundled inside the APK).
pub fn default_model_packs() -> Vec<ModelPack> {
    vec![
        ModelPack {
            id: "ocr_lite".into(),
            display_name: "OCR Lite".into(),
            description: "RT-DETR v4-S INT8 detector + English/Korean/Japanese on-demand OCR.".into(),
            model_ids: vec![
                "ogkalu-rtdetr-v4s-int8".into(),
                "ppocr-v5-en-rec".into(),
                "ppocr-v5-ko-rec".into(),
                "ppocr-v6-manga-rec-fp16".into(),
            ],
        },
        ModelPack {
            id: "bubble_clean".into(),
            display_name: "Bubble Clean".into(),
            description: "Optional BubblePop FP16 speech-bubble segmentation masks.".into(),
            model_ids: vec!["bubble-pop-fp16".into()],
        },
        ModelPack {
            id: "offline_translation_lite".into(),
            display_name: "Offline Translation Lite".into(),
            description: "Lightweight local Arabic translation model (Qwen3.5-2B Q4_K_M).".into(),
            model_ids: vec!["qwen3.5-2b-q4km-gguf".into()],
        },
        ModelPack {
            id: "offline_quality".into(),
            display_name: "Offline Quality".into(),
            description: "High-precision Qwen3-1.7B Q8_0 comparison baseline (Apache-2.0).".into(),
            model_ids: vec!["qwen3-1.7b-q8-gguf".into()],
        },
    ]
}
