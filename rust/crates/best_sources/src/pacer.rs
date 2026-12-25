use std::collections::HashSet;

use serde::{Deserialize, Serialize};

use crate::error::{Result, SourceError};

/// Minimum and maximum randomized jitter spacing between background source requests.
pub const MIN_JITTER_MS: u64 = 800;
pub const MAX_JITTER_MS: u64 = 2_200;

/// Deterministic jitter generator bounded strictly inside `[MIN_JITTER_MS, MAX_JITTER_MS]`
/// so background crawls never present a bot-like fixed timer signature.
pub fn jittered_delay_ms(seed: u64, min_ms: u64, max_ms: u64) -> u64 {
    let lo = min_ms.min(max_ms);
    let hi = max_ms.max(min_ms);
    let span = hi.saturating_sub(lo).saturating_add(1);
    // SplitMix64 mixer
    let mut z = seed.wrapping_add(0x9E37_79B9_7F4A_7C15);
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^= z >> 31;
    lo.saturating_add(z % span.max(1))
}

/// Stable chapter metadata returned by any source adapter.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CatalogChapter {
    pub stable_chapter_id: String,
    pub title: String,
    pub number_raw: Option<String>,
}

/// Result of diffing a newly fetched chapter catalog against known IDs.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CatalogUpdateDiff {
    pub new_chapters: Vec<CatalogChapter>,
    pub total_seen: usize,
}

/// VeneraX-inspired stable-chapter-ID update engine:
/// - Rejects empty/incomplete or duplicate-ID responses so prior chapters are preserved.
/// - Never falls back to timestamps on broken catalogs.
/// - Renaming or reordering known chapters produces ZERO false updates.
pub fn diff_stable_chapter_catalog(
    known_ids: &HashSet<String>,
    fetched: &[CatalogChapter],
    is_complete: bool,
) -> Result<CatalogUpdateDiff> {
    if !is_complete || fetched.is_empty() {
        return Err(SourceError::IncompleteCatalog);
    }

    let mut seen_this_batch = HashSet::with_capacity(fetched.len());
    let mut new_chapters = Vec::new();

    for ch in fetched {
        if ch.stable_chapter_id.trim().is_empty()
            || !seen_this_batch.insert(ch.stable_chapter_id.clone())
        {
            return Err(SourceError::IncompleteCatalog);
        }
        if !known_ids.contains(&ch.stable_chapter_id) {
            new_chapters.push(ch.clone());
        }
    }

    Ok(CatalogUpdateDiff {
        new_chapters,
        total_seen: fetched.len(),
    })
}

/// Normalizes Arabic & Latin search queries (strips tashkeel, folds أ/إ/آ -> ا, ة -> ه, ى -> ي).
pub fn normalize_search_query(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        // Skip Arabic harakat/tashkeel and tatweel
        if ('\u{064B}'..='\u{065F}').contains(&ch) || ch == '\u{0670}' || ch == '\u{0640}' {
            continue;
        }
        let mapped = match ch {
            'أ' | 'إ' | 'آ' | 'ٱ' => 'ا',
            'ة' => 'ه',
            'ى' => 'ي',
            other => other,
        };
        for lc in mapped.to_lowercase() {
            out.push(lc);
        }
    }
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}
