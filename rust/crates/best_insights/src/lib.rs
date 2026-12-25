use best_store::Store;
use rusqlite::params;
use serde::{Deserialize, Serialize};
use thiserror::Error;

const SECS_PER_DAY: i64 = 86_400;

#[derive(Debug, Error)]
pub enum InsightsError {
    #[error("SQLite error: {0}")]
    Sqlite(#[from] rusqlite::Error),

    #[error("Invalid session range: ended_at ({ended_at}) < started_at ({started_at})")]
    InvalidSessionRange { started_at: i64, ended_at: i64 },
}

pub type Result<T> = std::result::Result<T, InsightsError>;

/// Converts UTC epoch seconds to `YYYY-MM-DD` using Howard Hinnant's civil-from-days algorithm.
pub fn epoch_secs_to_day_key(epoch_secs: i64) -> String {
    let days = epoch_secs.div_euclid(SECS_PER_DAY);
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = y + i64::from(m <= 2);
    format!("{year:04}-{m:02}-{d:02}")
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DailySessionSlice {
    pub day_key: String,
    pub reading_sec: i64,
    pub pages_read: i64,
}

/// Splits a reading session cleanly across UTC midnight boundaries.
pub fn split_session_across_midnight(
    started_at: i64,
    ended_at: i64,
    pages_read: i64,
) -> Result<Vec<DailySessionSlice>> {
    if ended_at < started_at {
        return Err(InsightsError::InvalidSessionRange {
            started_at,
            ended_at,
        });
    }
    let total_sec = (ended_at - started_at).max(1);
    let mut slices = Vec::new();
    let mut cursor = started_at;
    let mut remaining_pages = pages_read.max(0);

    while cursor < ended_at {
        let day_start = cursor.div_euclid(SECS_PER_DAY) * SECS_PER_DAY;
        let next_midnight = day_start + SECS_PER_DAY;
        let seg_end = ended_at.min(next_midnight);
        let seg_sec = seg_end - cursor;

        let seg_pages = if seg_end == ended_at {
            remaining_pages
        } else {
            let prop = ((pages_read.max(0) * seg_sec) / total_sec).min(remaining_pages);
            remaining_pages -= prop;
            prop
        };

        slices.push(DailySessionSlice {
            day_key: epoch_secs_to_day_key(cursor),
            reading_sec: seg_sec,
            pages_read: seg_pages,
        });
        cursor = seg_end;
    }

    if slices.is_empty() {
        slices.push(DailySessionSlice {
            day_key: epoch_secs_to_day_key(started_at),
            reading_sec: 0,
            pages_read: pages_read.max(0),
        });
    }
    Ok(slices)
}

/// Persists a midnight-split reading session into `daily_stats`.
pub fn record_reading_session(
    store: &Store,
    started_at: i64,
    ended_at: i64,
    pages_read: i64,
    chapters_delta: i64,
) -> Result<Vec<DailySessionSlice>> {
    let slices = split_session_across_midnight(started_at, ended_at, pages_read)?;
    for (idx, slice) in slices.iter().enumerate() {
        let ch = if idx == slices.len() - 1 {
            chapters_delta.max(0)
        } else {
            0
        };
        store.connection().execute(
            "INSERT INTO daily_stats (day_key, provider_id, reading_sec, chapters_read, pages_read)
             VALUES (?1, '', ?2, ?3, ?4)
             ON CONFLICT(day_key, provider_id) DO UPDATE SET
                reading_sec = reading_sec + excluded.reading_sec,
                chapters_read = chapters_read + excluded.chapters_read,
                pages_read = pages_read + excluded.pages_read",
            params![slice.day_key, slice.reading_sec, ch, slice.pages_read],
        )?;
    }
    Ok(slices)
}

/// Records LLM token accounting per provider (zero hardcoded vendor prices).
pub fn record_token_usage(
    store: &Store,
    day_key: &str,
    provider_id: &str,
    pages_translated: i64,
    prompt_tokens: i64,
    completion_tokens: i64,
) -> Result<()> {
    store.connection().execute(
        "INSERT INTO daily_stats (day_key, provider_id, pages_translated, prompt_tokens, completion_tokens)
         VALUES (?1, ?2, ?3, ?4, ?5)
         ON CONFLICT(day_key, provider_id) DO UPDATE SET
            pages_translated = pages_translated + excluded.pages_translated,
            prompt_tokens = prompt_tokens + excluded.prompt_tokens,
            completion_tokens = completion_tokens + excluded.completion_tokens",
        params![
            day_key,
            provider_id,
            pages_translated.max(0),
            prompt_tokens.max(0),
            completion_tokens.max(0)
        ],
    )?;
    Ok(())
}

/// Estimates cost strictly from user-supplied rates per 1M tokens (never hardcoded).
pub fn estimate_cost_usd(
    prompt_tokens: u64,
    completion_tokens: u64,
    input_usd_per_1m: f64,
    output_usd_per_1m: f64,
) -> f64 {
    let in_cost = (prompt_tokens as f64 / 1_000_000.0) * input_usd_per_1m.max(0.0);
    let out_cost = (completion_tokens as f64 / 1_000_000.0) * output_usd_per_1m.max(0.0);
    in_cost + out_cost
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReleaseCalendarEntry {
    pub series_id: String,
    pub title: String,
    pub predicted_at: i64,
    pub has_gap: bool,
}

/// Orders upcoming predicted releases chronologically.
pub fn build_release_calendar(mut items: Vec<ReleaseCalendarEntry>) -> Vec<ReleaseCalendarEntry> {
    items.sort_by_key(|e| (e.predicted_at, e.title.clone()));
    items
}

/// Deterministic non-repeating Random Comic Draw (Single or Pick 3) within a round.
pub struct RandomComicDrawer {
    pool: Vec<String>,
    drawn_indices: Vec<usize>,
    state: u64,
}

impl RandomComicDrawer {
    pub fn new(pool: Vec<String>, seed: u64) -> Self {
        Self {
            pool,
            drawn_indices: Vec::new(),
            state: seed.wrapping_add(0x9E37_79B9_7F4A_7C15),
        }
    }

    fn next_u64(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    /// Draws up to `count` unique items without repeating until the pool is exhausted.
    pub fn draw(&mut self, count: usize) -> Vec<String> {
        let mut out = Vec::new();
        for _ in 0..count {
            let remaining: Vec<usize> = (0..self.pool.len())
                .filter(|idx| !self.drawn_indices.contains(idx))
                .collect();
            if remaining.is_empty() {
                break;
            }
            let pick = remaining[(self.next_u64() as usize) % remaining.len()];
            self.drawn_indices.push(pick);
            out.push(self.pool[pick].clone());
        }
        out
    }

    pub fn reset_round(&mut self) {
        self.drawn_indices.clear();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn splits_session_spanning_midnight_into_two_day_keys() {
        // 2026-12-25 23:55:00 UTC -> 2026-12-26 00:10:00 UTC (15 minutes total)
        let start = 1_798_242_900; // 2026-12-25T23:55:00Z
        let end = start + 15 * 60; // 2026-12-26T00:10:00Z
        assert_eq!(epoch_secs_to_day_key(start), "2026-12-25");
        assert_eq!(epoch_secs_to_day_key(end), "2026-12-26");

        let store = Store::open_in_memory().expect("store");
        let slices = record_reading_session(&store, start, end, 30, 1).expect("record");
        assert_eq!(slices.len(), 2);
        assert_eq!(slices[0].day_key, "2026-12-25");
        assert_eq!(slices[0].reading_sec, 300);
        assert_eq!(slices[1].day_key, "2026-12-26");
        assert_eq!(slices[1].reading_sec, 600);
        assert_eq!(slices[0].pages_read + slices[1].pages_read, 30);

        let rows: i64 = store
            .connection()
            .query_row("SELECT COUNT(*) FROM daily_stats", [], |r| r.get(0))
            .expect("count");
        assert_eq!(rows, 2);
    }

    #[test]
    fn token_ledger_and_custom_cost_estimator() {
        let store = Store::open_in_memory().expect("store");
        record_token_usage(&store, "2026-12-25", "deepseek", 12, 100_000, 50_000).expect("tok");
        record_token_usage(&store, "2026-12-25", "deepseek", 8, 50_000, 25_000).expect("tok2");

        let (pages, prompt, completion): (i64, i64, i64) = store
            .connection()
            .query_row(
                "SELECT pages_translated, prompt_tokens, completion_tokens
                 FROM daily_stats WHERE day_key = '2026-12-25' AND provider_id = 'deepseek'",
                [],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .expect("query");
        assert_eq!((pages, prompt, completion), (20, 150_000, 75_000));

        let usd = estimate_cost_usd(1_000_000, 500_000, 0.14, 0.28);
        assert!((usd - 0.28).abs() < 1e-6);
    }

    #[test]
    fn random_comic_drawer_never_repeats_within_round() {
        let pool = vec!["A".into(), "B".into(), "C".into(), "D".into()];
        let mut drawer = RandomComicDrawer::new(pool, 42);
        let first_three = drawer.draw(3);
        let last_one = drawer.draw(3);
        assert_eq!(first_three.len(), 3);
        assert_eq!(last_one.len(), 1);

        let mut all = first_three;
        all.extend(last_one);
        all.sort();
        assert_eq!(all, vec!["A", "B", "C", "D"]);
    }
}
