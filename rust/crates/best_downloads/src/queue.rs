use std::time::{SystemTime, UNIX_EPOCH};

use best_store::Store;
use rusqlite::params;
use serde::{Deserialize, Serialize};

use crate::error::{DownloadError, Result};

/// Default concurrency limits (balanced to protect sources & battery).
pub const DEFAULT_CONCURRENT_SOURCES: usize = 3;
pub const DEFAULT_CONCURRENT_PAGES: usize = 4;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum JobState {
    Queued,
    Running,
    Paused,
    Completed,
    Failed,
    Cancelled,
}

impl JobState {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Queued => "queued",
            Self::Running => "running",
            Self::Paused => "paused",
            Self::Completed => "completed",
            Self::Failed => "failed",
            Self::Cancelled => "cancelled",
        }
    }

    pub fn parse(raw: &str) -> Self {
        match raw {
            "running" => Self::Running,
            "paused" => Self::Paused,
            "completed" => Self::Completed,
            "failed" => Self::Failed,
            "cancelled" => Self::Cancelled,
            _ => Self::Queued,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadJobRecord {
    pub id: String,
    pub chapter_id: String,
    pub priority: i64,
    pub state: JobState,
    pub completed_pages: i64,
    pub total_pages: Option<i64>,
    pub retry_count: i64,
    pub last_error: Option<String>,
}

fn now_epoch() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

pub fn enqueue_download_job(
    store: &Store,
    job_id: &str,
    chapter_id: &str,
    priority: i64,
    total_pages: Option<i64>,
) -> Result<DownloadJobRecord> {
    let now = now_epoch();
    store.connection().execute(
        "INSERT INTO download_jobs
            (id, chapter_id, priority, state, completed_pages, total_pages, retry_count, created_at, updated_at)
         VALUES (?1, ?2, ?3, 'queued', 0, ?4, 0, ?5, ?5)",
        params![job_id, chapter_id, priority, total_pages, now],
    )?;
    Ok(DownloadJobRecord {
        id: job_id.to_string(),
        chapter_id: chapter_id.to_string(),
        priority,
        state: JobState::Queued,
        completed_pages: 0,
        total_pages,
        retry_count: 0,
        last_error: None,
    })
}

pub fn set_download_job_state(store: &Store, job_id: &str, state: JobState) -> Result<()> {
    let changed = store.connection().execute(
        "UPDATE download_jobs SET state = ?2, updated_at = ?3 WHERE id = ?1",
        params![job_id, state.as_str(), now_epoch()],
    )?;
    if changed == 0 {
        return Err(DownloadError::JobNotFound(job_id.to_string()));
    }
    Ok(())
}

pub fn list_download_jobs(store: &Store) -> Result<Vec<DownloadJobRecord>> {
    let mut stmt = store.connection().prepare(
        "SELECT id, chapter_id, priority, state, completed_pages, total_pages, retry_count, last_error
         FROM download_jobs
         ORDER BY priority ASC, created_at ASC",
    )?;
    let rows = stmt.query_map([], |r| {
        let state_raw: String = r.get(3)?;
        Ok(DownloadJobRecord {
            id: r.get(0)?,
            chapter_id: r.get(1)?,
            priority: r.get(2)?,
            state: JobState::parse(&state_raw),
            completed_pages: r.get(4)?,
            total_pages: r.get(5)?,
            retry_count: r.get(6)?,
            last_error: r.get(7)?,
        })
    })?;
    let mut out = Vec::new();
    for row in rows {
        out.push(row?);
    }
    Ok(out)
}
