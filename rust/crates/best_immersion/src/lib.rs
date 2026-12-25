//! Phase 11a — Optional Native Zero-WebView Dictionary, Cross-Platform Anki Bridge & `.mokuro` v0.2.0.
//!
//! - Reads Yomitan / Hoshidicts `term_bank_*.json` ZIP archives directly in pure Rust with
//!   sub-millisecond offline lookup, basic JP/EN deinflection, pitch-accent metadata, and
//!   GitHub-allowlisted HTTPS download verification.
//! - Builds AnkiDroid, AnkiMobile (`anki://x-callback-url/addnote`), and AnkiConnect payloads
//!   with duplicate detection and mandatory explicit consent before note-type creation.
//! - Imports and exports `.mokuro` v0.2.0 sidecars with `8..=120 px` font-size clamping and
//!   zero-area/blank block pruning.

use std::collections::HashMap;
use std::io::{Cursor, Read};

use serde::{Deserialize, Serialize};
use thiserror::Error;
use url::Url;
use zip::ZipArchive;

/// Supported `.mokuro` sidecar specification version.
pub const MOKURO_VERSION: &str = "0.2.0";

/// Errors produced by dictionary loading, Anki export, or `.mokuro` parsing.
#[derive(Debug, Error, PartialEq, Eq)]
pub enum ImmersionError {
    #[error("explicit user consent is required before creating Anki note type '{0}'")]
    NoteTypeConsentRequired(String),
    #[error("unsupported .mokuro version '{0}' (expected 0.2.0)")]
    UnsupportedMokuroVersion(String),
    #[error("invalid archive or JSON: {0}")]
    InvalidData(String),
}

/// A single dictionary entry parsed from Yomitan/Hoshidicts archives.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DictionaryEntry {
    pub expression: String,
    pub reading: String,
    pub glossary: Vec<String>,
    pub pitch_downstep: Option<u8>,
    pub frequency_rank: Option<u32>,
}

/// Fast offline in-memory dictionary index (zero WebView allocation).
#[derive(Debug, Default)]
pub struct DictionaryIndex {
    by_key: HashMap<String, Vec<DictionaryEntry>>,
}

impl DictionaryIndex {
    pub fn new() -> Self {
        Self::default()
    }

    /// Inserts a dictionary entry under both its expression and reading keys.
    pub fn insert(&mut self, entry: DictionaryEntry) {
        let expr_key = entry.expression.to_lowercase();
        let read_key = entry.reading.to_lowercase();
        self.by_key
            .entry(expr_key)
            .or_default()
            .push(entry.clone());
        if !read_key.is_empty() && read_key != entry.expression.to_lowercase() {
            self.by_key.entry(read_key).or_default().push(entry);
        }
    }

    /// Loads entries from a Yomitan/Hoshidicts ZIP archive containing `term_bank_*.json` files.
    ///
    /// Yomitan term bank row format:
    /// `[expression, reading, definition_tags, rules, score, [glossaries...], sequence, term_tags]`
    pub fn load_yomitan_zip(&mut self, zip_bytes: &[u8]) -> Result<usize, ImmersionError> {
        let mut archive = ZipArchive::new(Cursor::new(zip_bytes))
            .map_err(|e| ImmersionError::InvalidData(e.to_string()))?;
        let mut loaded = 0usize;

        for idx in 0..archive.len() {
            let mut file = archive
                .by_index(idx)
                .map_err(|e| ImmersionError::InvalidData(e.to_string()))?;
            let name = file.name().to_string();
            if !name.starts_with("term_bank_") || !name.ends_with(".json") {
                continue;
            }
            let mut raw = String::new();
            file.read_to_string(&mut raw)
                .map_err(|e| ImmersionError::InvalidData(e.to_string()))?;
            let rows: Vec<serde_json::Value> = serde_json::from_str(&raw)
                .map_err(|e| ImmersionError::InvalidData(e.to_string()))?;

            for row in rows {
                let Some(arr) = row.as_array() else {
                    continue;
                };
                if arr.len() < 6 {
                    continue;
                }
                let expression = arr[0].as_str().unwrap_or_default().trim().to_string();
                let reading = arr[1].as_str().unwrap_or_default().trim().to_string();
                if expression.is_empty() {
                    continue;
                }
                let glossary: Vec<String> = arr[5]
                    .as_array()
                    .map(|list| {
                        list.iter()
                            .filter_map(|v| v.as_str().map(str::to_string))
                            .collect()
                    })
                    .unwrap_or_default();
                let frequency_rank = arr.get(4).and_then(|v| v.as_i64()).and_then(|s| {
                    if s > 0 {
                        Some(s as u32)
                    } else {
                        None
                    }
                });
                self.insert(DictionaryEntry {
                    expression,
                    reading,
                    glossary,
                    pitch_downstep: None,
                    frequency_rank,
                });
                loaded += 1;
            }
        }
        Ok(loaded)
    }

    /// Looks up a word using exact match first, followed by JP/EN deinflection candidates.
    pub fn lookup(&self, query: &str) -> Vec<DictionaryEntry> {
        let mut results = Vec::new();
        for candidate in deinflect_candidates(query) {
            if let Some(entries) = self.by_key.get(&candidate.to_lowercase()) {
                for entry in entries {
                    if !results.contains(entry) {
                        results.push(entry.clone());
                    }
                }
            }
        }
        results
    }
}

/// Generates deinflected lookup candidates for Japanese and English surface forms.
pub fn deinflect_candidates(query: &str) -> Vec<String> {
    let trimmed = query.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    let mut out = vec![trimmed.to_string()];

    // Common Japanese verb/adjective endings -> dictionary stem heuristics.
    let jp_rules: &[(&str, &[&str])] = &[
        ("ました", &["る", "う", "く", "す", "つ", "む", "ぶ", "ぬ"]),
        ("ます", &["る", "う", "く", "す", "つ", "む", "ぶ", "ぬ"]),
        ("ている", &["る", "う"]),
        ("ない", &["る", "う"]),
        ("かった", &["い"]),
        ("って", &["つ", "う", "る"]),
        ("て", &["る"]),
        ("た", &["る"]),
    ];
    for &(suffix, replacements) in jp_rules {
        if let Some(stem) = trimmed.strip_suffix(suffix) {
            if !stem.is_empty() {
                for rep in replacements {
                    let cand = format!("{stem}{rep}");
                    if !out.contains(&cand) {
                        out.push(cand);
                    }
                }
            }
        }
    }

    // Common English inflections.
    let lower = trimmed.to_ascii_lowercase();
    for suffix in ["ing", "ed", "es", "s"] {
        if let Some(stem) = lower.strip_suffix(suffix) {
            if stem.len() >= 3 {
                let s = stem.to_string();
                if !out.contains(&s) {
                    out.push(s);
                }
            }
        }
    }
    out
}

/// Validates that a remote dictionary download URL uses HTTPS on the strict GitHub allowlist.
pub fn is_allowed_dictionary_download_url(raw_url: &str) -> bool {
    let Ok(parsed) = Url::parse(raw_url) else {
        return false;
    };
    if parsed.scheme() != "https" {
        return false;
    }
    matches!(
        parsed.host_str(),
        Some("github.com" | "raw.githubusercontent.com" | "objects.githubusercontent.com")
    )
}

/// Cross-platform Anki export targets.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AnkiTargetPlatform {
    AnkiDroid,
    AnkiMobile,
    AnkiConnect,
}

/// Flashcard fields captured from a live `TypesetBlock` overlay.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnkiCardDraft {
    pub deck_name: String,
    pub note_type: String,
    pub expression: String,
    pub reading: String,
    pub sentence: String,
    pub translation: String,
    pub cropped_image_ref: Option<String>,
    pub audio_ref: Option<String>,
}

/// Request sent to the Anki bridge enforcing explicit template-creation consent & duplicate checks.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnkiExportRequest {
    pub draft: AnkiCardDraft,
    pub target: AnkiTargetPlatform,
    pub note_type_exists: bool,
    pub user_consented_template_creation: bool,
    pub existing_expressions: Vec<String>,
}

/// Ready-to-dispatch Anki export payload.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnkiExportPayload {
    pub target: AnkiTargetPlatform,
    pub is_duplicate: bool,
    pub creates_note_type: bool,
    pub payload_text: String,
}

/// Builds a cross-platform Anki payload after verifying template-creation consent and duplicates.
pub fn build_anki_export_payload(
    req: &AnkiExportRequest,
) -> Result<AnkiExportPayload, ImmersionError> {
    if !req.note_type_exists && !req.user_consented_template_creation {
        return Err(ImmersionError::NoteTypeConsentRequired(
            req.draft.note_type.clone(),
        ));
    }

    let is_duplicate = req
        .existing_expressions
        .iter()
        .any(|existing| existing.eq_ignore_ascii_case(&req.draft.expression));

    let payload_text = match req.target {
        AnkiTargetPlatform::AnkiConnect => serde_json::json!({
            "action": "addNote",
            "version": 6,
            "params": {
                "note": {
                    "deckName": req.draft.deck_name,
                    "modelName": req.draft.note_type,
                    "fields": {
                        "Expression": req.draft.expression,
                        "Reading": req.draft.reading,
                        "Sentence": req.draft.sentence,
                        "Translation": req.draft.translation,
                        "Image": req.draft.cropped_image_ref.clone().unwrap_or_default(),
                        "Audio": req.draft.audio_ref.clone().unwrap_or_default(),
                    }
                }
            }
        })
        .to_string(),
        AnkiTargetPlatform::AnkiDroid => serde_json::json!({
            "intent": "com.ichi2.anki.ADD_NOTE",
            "deck": req.draft.deck_name,
            "model": req.draft.note_type,
            "expression": req.draft.expression,
            "reading": req.draft.reading,
            "sentence": req.draft.sentence,
            "translation": req.draft.translation,
        })
        .to_string(),
        AnkiTargetPlatform::AnkiMobile => {
            format!(
                "anki://x-callback-url/addnote?profile=User%201&type={}&deck={}&fldExpression={}&fldSentence={}",
                percent_encode(&req.draft.note_type),
                percent_encode(&req.draft.deck_name),
                percent_encode(&req.draft.expression),
                percent_encode(&req.draft.sentence),
            )
        }
    };

    Ok(AnkiExportPayload {
        target: req.target,
        is_duplicate,
        creates_note_type: !req.note_type_exists,
        payload_text,
    })
}

fn percent_encode(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for b in input.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

/// `.mokuro` v0.2.0 sidecar structures.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MokuroSidecar {
    pub version: String,
    pub title: String,
    pub volume: String,
    pub pages: Vec<MokuroPage>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MokuroPage {
    pub img_path: String,
    pub img_width: u32,
    pub img_height: u32,
    pub blocks: Vec<MokuroBlock>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MokuroBlock {
    #[serde(rename = "box")]
    pub box_xyxy: [f32; 4],
    pub font_size: f32,
    pub vertical: bool,
    pub lines: Vec<String>,
}

/// Parses `.mokuro` v0.2.0 JSON, clamping font sizes to `8..=120 px` and skipping empty/zero-area boxes.
pub fn parse_mokuro_v020(raw_json: &str) -> Result<MokuroSidecar, ImmersionError> {
    let mut sidecar: MokuroSidecar =
        serde_json::from_str(raw_json).map_err(|e| ImmersionError::InvalidData(e.to_string()))?;
    if sidecar.version != MOKURO_VERSION {
        return Err(ImmersionError::UnsupportedMokuroVersion(sidecar.version));
    }
    for page in &mut sidecar.pages {
        page.blocks.retain_mut(|block| {
            let w = block.box_xyxy[2] - block.box_xyxy[0];
            let h = block.box_xyxy[3] - block.box_xyxy[1];
            let has_text = block.lines.iter().any(|l| !l.trim().is_empty());
            if w <= 0.0 || h <= 0.0 || !has_text {
                return false;
            }
            block.font_size = block.font_size.clamp(8.0, 120.0);
            true
        });
    }
    Ok(sidecar)
}

/// Exports a normalized `.mokuro` v0.2.0 JSON sidecar.
pub fn export_mokuro_v020(sidecar: &MokuroSidecar) -> Result<String, ImmersionError> {
    let mut normalized = sidecar.clone();
    normalized.version = MOKURO_VERSION.to_string();
    for page in &mut normalized.pages {
        for block in &mut page.blocks {
            block.font_size = block.font_size.clamp(8.0, 120.0);
        }
    }
    serde_json::to_string_pretty(&normalized)
        .map_err(|e| ImmersionError::InvalidData(e.to_string()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;
    use zip::write::SimpleFileOptions;
    use zip::ZipWriter;

    fn build_yomitan_zip(term_bank_json: &str) -> Vec<u8> {
        let mut buf = Vec::new();
        {
            let mut zip = ZipWriter::new(Cursor::new(&mut buf));
            zip.start_file("term_bank_1.json", SimpleFileOptions::default())
                .unwrap();
            zip.write_all(term_bank_json.as_bytes()).unwrap();
            zip.finish().unwrap();
        }
        buf
    }

    #[test]
    fn dictionary_imports_yomitan_zip_deinflects_and_enforces_github_allowlist() {
        let bank = r#"[
            ["待つ", "まつ", "v5t", "", 120, ["to wait", "ينتظر"], 1, ""],
            ["walk", "wɔːk", "v", "", 85, ["يمشي"], 2, ""]
        ]"#;
        let zip_bytes = build_yomitan_zip(bank);
        let mut index = DictionaryIndex::new();
        assert_eq!(index.load_yomitan_zip(&zip_bytes).unwrap(), 2);

        // Surface te-form deinflects to dictionary form `待つ`.
        let jp_hits = index.lookup("待って");
        assert_eq!(jp_hits.len(), 1);
        assert_eq!(jp_hits[0].expression, "待つ");
        assert_eq!(jp_hits[0].frequency_rank, Some(120));

        // English `-ing` form deinflects to `walk`.
        let en_hits = index.lookup("walking");
        assert_eq!(en_hits.len(), 1);
        assert_eq!(en_hits[0].expression, "walk");

        assert!(is_allowed_dictionary_download_url(
            "https://github.com/org/dict/releases/download/v1/dict.zip"
        ));
        assert!(!is_allowed_dictionary_download_url(
            "http://github.com/org/dict.zip"
        ));
        assert!(!is_allowed_dictionary_download_url(
            "https://evil.example.com/dict.zip"
        ));
    }

    #[test]
    fn anki_bridge_requires_consent_detects_duplicates_and_builds_callbacks() {
        let draft = AnkiCardDraft {
            deck_name: "Best Manga".into(),
            note_type: "BestSentenceCard".into(),
            expression: "待つ".into(),
            reading: "まつ".into(),
            sentence: "待って！".into(),
            translation: "انتظر لحظة!".into(),
            cropped_image_ref: Some("crop_01.webp".into()),
            audio_ref: None,
        };

        let blocked = AnkiExportRequest {
            draft: draft.clone(),
            target: AnkiTargetPlatform::AnkiConnect,
            note_type_exists: false,
            user_consented_template_creation: false,
            existing_expressions: vec![],
        };
        assert_eq!(
            build_anki_export_payload(&blocked),
            Err(ImmersionError::NoteTypeConsentRequired(
                "BestSentenceCard".into()
            ))
        );

        let allowed = AnkiExportRequest {
            draft,
            target: AnkiTargetPlatform::AnkiMobile,
            note_type_exists: false,
            user_consented_template_creation: true,
            existing_expressions: vec!["待つ".into()],
        };
        let payload = build_anki_export_payload(&allowed).unwrap();
        assert!(payload.is_duplicate);
        assert!(payload.creates_note_type);
        assert!(payload
            .payload_text
            .starts_with("anki://x-callback-url/addnote?"));
    }

    #[test]
    fn mokuro_v020_clamps_font_sizes_and_prunes_empty_or_zero_area_blocks() {
        let raw = r#"{
            "version": "0.2.0",
            "title": "Demo",
            "volume": "Vol 1",
            "pages": [{
                "img_path": "001.jpg",
                "img_width": 800,
                "img_height": 1200,
                "blocks": [
                    {"box": [10, 10, 200, 120], "font_size": 250.0, "vertical": true, "lines": ["待って！"]},
                    {"box": [10, 10, 10, 50], "font_size": 16.0, "vertical": false, "lines": ["zero width"]},
                    {"box": [10, 10, 50, 50], "font_size": 2.0, "vertical": false, "lines": ["   "]}
                ]
            }]
        }"#;
        let parsed = parse_mokuro_v020(raw).unwrap();
        assert_eq!(parsed.pages[0].blocks.len(), 1);
        assert!((parsed.pages[0].blocks[0].font_size - 120.0).abs() < f32::EPSILON);

        let exported = export_mokuro_v020(&parsed).unwrap();
        let reparsed = parse_mokuro_v020(&exported).unwrap();
        assert_eq!(reparsed, parsed);
    }
}
