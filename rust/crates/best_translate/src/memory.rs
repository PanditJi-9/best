use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

/// Maximum series notes length matching `00_MASTER_ARCHITECTURE.md`.
pub const MAX_SERIES_NOTES_CHARS: usize = 500;
/// Maximum fuzzy correction memory entries per scope.
pub const MAX_CORRECTIONS_PER_SCOPE: usize = 2_000;
/// Maximum reply payload cap from any LLM provider (4 MiB).
pub const MAX_LLM_REPLY_BYTES: usize = 4 * 1024 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ArabicRegister {
    LightFusha,
    FormalFusha,
    ModernCasual,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum GenderTag {
    Masc,
    Fem,
    Plural,
    Neutral,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GlossaryEntry {
    pub source_term: String,
    pub target_term: String,
    pub gender_tag: Option<GenderTag>,
    pub pronoun_hint: Option<String>,
}

/// Computes deterministic cache-invalidating `series_memory_hash`.
/// Editing any glossary term, pronoun, gender tag, register, or note immediately
/// invalidates stale cached translations for that series.
pub fn compute_series_memory_hash(
    glossary: &[GlossaryEntry],
    register: ArabicRegister,
    notes: &str,
    prompt_version: &str,
) -> String {
    let mut hasher = Sha256::new();
    hasher.update(prompt_version.as_bytes());
    hasher.update(b"|");
    hasher.update(format!("{register:?}").as_bytes());
    hasher.update(b"|");
    let capped_notes: String = notes.chars().take(MAX_SERIES_NOTES_CHARS).collect();
    hasher.update(capped_notes.as_bytes());
    hasher.update(b"|");

    let mut sorted = glossary.to_vec();
    sorted.sort_by(|a, b| a.source_term.cmp(&b.source_term));
    for g in sorted {
        hasher.update(g.source_term.as_bytes());
        hasher.update(b"=>");
        hasher.update(g.target_term.as_bytes());
        hasher.update(format!(":{:?}:{:?};", g.gender_tag, g.pronoun_hint).as_bytes());
    }

    let digest = hasher.finalize();
    let mut out = String::with_capacity(64);
    for b in digest {
        out.push_str(&format!("{b:02x}"));
    }
    out
}

/// Data-driven retired model ID remapping (from Yakuyomi/audit matrix).
pub fn remap_retired_model_id(model_id: &str) -> &str {
    match model_id.trim() {
        "deepseek-chat" | "deepseek-reasoner" => "deepseek-v4-flash",
        "gemini-2.0-flash" | "gemini-2.0-flash-001" => "gemini-3.6-flash",
        "gemini-2.0-flash-lite" | "gemini-2.0-flash-lite-001" => "gemini-3.5-flash-lite",
        other => other,
    }
}

/// Koharu-grade retry decision taxonomy.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RetryAction {
    FailFastAuthOrMissingModel,
    RetryWithBackoff { delay_secs: u64 },
    RetryWithoutHistory,
    RetryDropOlderHistory,
    RetryHigherTemp { temperature_tenths: u8 },
    GiveUp,
}

pub fn classify_retry(http_status: Option<u16>, attempt: u8, malformed: bool, copied_prev: bool, context_overflow: bool) -> RetryAction {
    if let Some(code) = http_status {
        return match code {
            401 | 403 | 404 => RetryAction::FailFastAuthOrMissingModel,
            408 | 429 | 500 | 502 | 503 | 504 if attempt < 9 => {
                let delay = (1u64 << attempt.min(5)).min(30);
                RetryAction::RetryWithBackoff { delay_secs: delay }
            }
            _ => RetryAction::GiveUp,
        };
    }
    if context_overflow && attempt == 0 {
        RetryAction::RetryDropOlderHistory
    } else if copied_prev && attempt == 0 {
        RetryAction::RetryWithoutHistory
    } else if malformed && attempt == 0 {
        RetryAction::RetryHigherTemp {
            temperature_tenths: 4,
        }
    } else if malformed && attempt == 1 {
        RetryAction::RetryHigherTemp {
            temperature_tenths: 8,
        }
    } else {
        RetryAction::GiveUp
    }
}

/// Computes normalized Levenshtein edit similarity in `0.0..=1.0`.
pub fn edit_similarity(a: &str, b: &str) -> f32 {
    let ac: Vec<char> = a.chars().collect();
    let bc: Vec<char> = b.chars().collect();
    if ac.is_empty() && bc.is_empty() {
        return 1.0;
    }
    let m = ac.len();
    let n = bc.len();
    let mut prev: Vec<usize> = (0..=n).collect();
    let mut curr = vec![0usize; n + 1];

    for i in 1..=m {
        curr[0] = i;
        for j in 1..=n {
            let cost = usize::from(ac[i - 1] != bc[j - 1]);
            curr[j] = (prev[j] + 1).min(curr[j - 1] + 1).min(prev[j - 1] + cost);
        }
        std::mem::swap(&mut prev, &mut curr);
    }

    let max_len = m.max(n) as f32;
    1.0 - (prev[n] as f32 / max_len)
}

/// Recalls a fuzzy correction matching Overlay-translator's thresholds:
/// edit similarity >= 0.90, length ratio >= 0.82, combined >= 0.79.
pub fn recall_fuzzy_correction<'a>(
    query: &str,
    entries: &'a [(String, String)],
) -> Option<&'a str> {
    let q_len = query.chars().count();
    if !(8..=240).contains(&q_len) {
        return None;
    }
    let mut best: Option<(f32, &'a str)> = None;
    for (src, corrected) in entries {
        let s_len = src.chars().count();
        let len_ratio = (q_len.min(s_len) as f32) / (q_len.max(s_len).max(1) as f32);
        if len_ratio < 0.82 {
            continue;
        }
        let sim = edit_similarity(query, src);
        let combined = sim * len_ratio;
        if sim >= 0.90 && combined >= 0.79 && best.is_none_or(|(b, _)| combined > b) {
            best = Some((combined, corrected.as_str()));
        }
    }
    best.map(|(_, val)| val)
}

/// Formats page dialogue blocks using zero-padded keys (`001`, `002`, ...) so JS-based
/// servers (e.g., LM Studio) can never reorder keys.
pub fn format_zero_padded_keys(lines: &[&str]) -> serde_json::Map<String, serde_json::Value> {
    let width = if lines.len() >= 10 { 3 } else { 2 };
    let mut map = serde_json::Map::with_capacity(lines.len());
    for (idx, line) in lines.iter().enumerate() {
        let key = format!("{:0width$}", idx + 1, width = width);
        map.insert(key, serde_json::Value::String((*line).to_string()));
    }
    map
}
