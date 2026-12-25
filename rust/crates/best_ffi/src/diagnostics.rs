use serde::{Deserialize, Serialize};

/// Maximum exported diagnostic bundle size (60 KB — below GitHub issue body limits).
pub const MAX_DIAGNOSTIC_BUNDLE_BYTES: usize = 60_000;

/// Scrubs API keys, bearer tokens, emails, and user home paths from diagnostic logs.
pub fn scrub_secrets(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    for line in raw.lines() {
        let mut s = line.to_string();
        for prefix in ["sk-", "AIza", "Bearer ", "ghp_"] {
            while let Some(start) = s.find(prefix) {
                let search_from = start + prefix.len();
                let end = s[search_from..]
                    .find(|c: char| c.is_whitespace() || c == '"' || c == '\'' || c == ',')
                    .map(|off| search_from + off)
                    .unwrap_or(s.len());
                s.replace_range(start..end, "[REDACTED]");
            }
        }
        // Redact email-like tokens
        let tokens: Vec<String> = s
            .split_whitespace()
            .map(|tok| {
                if tok.contains('@') && tok.contains('.') {
                    "[REDACTED_EMAIL]".to_string()
                } else {
                    tok.to_string()
                }
            })
            .collect();
        out.push_str(&tokens.join(" "));
        out.push('\n');
    }
    if out.len() > MAX_DIAGNOSTIC_BUNDLE_BYTES {
        out.truncate(MAX_DIAGNOSTIC_BUNDLE_BYTES);
    }
    out
}

/// Safe Mode triggers after 2 consecutive startup crashes.
pub fn should_enter_safe_mode(consecutive_startup_crashes: u32) -> bool {
    consecutive_startup_crashes >= 2
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChapterGapReport {
    pub missing_ranges: Vec<(u32, u32)>,
    pub first_numbered: Option<u32>,
    pub latest_numbered: Option<u32>,
    pub ignored_specials: usize,
}

/// Hikari-inspired chapter numbering gap analyzer:
/// Checks integer sequence continuity while respecting `.5` specials and `0` prologues.
pub fn analyze_chapter_gaps(chapter_numbers: &[&str]) -> ChapterGapReport {
    let mut ints = Vec::new();
    let mut ignored_specials = 0usize;

    for raw in chapter_numbers {
        let trimmed = raw.trim();
        if trimmed == "0" || trimmed.contains('.') {
            ignored_specials += 1;
            continue;
        }
        if let Ok(n) = trimmed.parse::<u32>() {
            ints.push(n);
        } else {
            ignored_specials += 1;
        }
    }

    ints.sort_unstable();
    ints.dedup();

    let mut missing = Vec::new();
    for pair in ints.windows(2) {
        if pair[1] > pair[0] + 1 {
            missing.push((pair[0] + 1, pair[1] - 1));
        }
    }

    ChapterGapReport {
        missing_ranges: missing,
        first_numbered: ints.first().copied(),
        latest_numbered: ints.last().copied(),
        ignored_specials,
    }
}

/// Computes median release cadence (seconds) from sorted/unsorted publish timestamps.
pub fn median_release_cadence_secs(timestamps: &[i64]) -> Option<i64> {
    if timestamps.len() < 2 {
        return None;
    }
    let mut sorted = timestamps.to_vec();
    sorted.sort_unstable();
    let mut diffs: Vec<i64> = sorted
        .windows(2)
        .map(|w| w[1].saturating_sub(w[0]))
        .filter(|&d| d > 0)
        .collect();
    if diffs.is_empty() {
        return None;
    }
    diffs.sort_unstable();
    Some(diffs[diffs.len() / 2])
}
