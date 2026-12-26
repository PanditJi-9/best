//! Authoritative SQLite + FTS5 Story Context & Translation Memory store.
//! Enforces strict retrieval precedence:
//!   1. Explicit user glossary
//!   2. User-corrected character names / approved translations
//!   3. Character profiles & speech styles
//!   4. Chapter/series summaries retrieved under a strict character/token budget.

use std::collections::BTreeMap;
use std::path::Path;

use rusqlite::{params, Connection};
use serde::{Deserialize, Serialize};

use crate::error::{EngineError, EngineResult};

const STORY_SCHEMA_SQL: &str = r#"
CREATE TABLE IF NOT EXISTS story_series (
    series_id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    summary TEXT NOT NULL DEFAULT '',
    updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS story_characters (
    id TEXT PRIMARY KEY,
    series_id TEXT NOT NULL,
    name TEXT NOT NULL,
    arabic_name TEXT NOT NULL,
    speaking_style TEXT NOT NULL DEFAULT '',
    gender_hint TEXT,
    relationships TEXT NOT NULL DEFAULT '',
    updated_at INTEGER NOT NULL,
    UNIQUE(series_id, name)
);

CREATE TABLE IF NOT EXISTS story_character_aliases (
    series_id TEXT NOT NULL,
    alias TEXT NOT NULL,
    canonical_name TEXT NOT NULL,
    PRIMARY KEY(series_id, alias)
);

CREATE TABLE IF NOT EXISTS story_glossary (
    series_id TEXT NOT NULL,
    source_term TEXT NOT NULL,
    target_term TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'term',
    user_locked INTEGER NOT NULL DEFAULT 1,
    updated_at INTEGER NOT NULL,
    PRIMARY KEY(series_id, source_term)
);

CREATE TABLE IF NOT EXISTS story_translation_memory (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    series_id TEXT NOT NULL,
    source_text TEXT NOT NULL,
    target_text TEXT NOT NULL,
    source_lang TEXT NOT NULL,
    target_lang TEXT NOT NULL,
    user_corrected INTEGER NOT NULL DEFAULT 0,
    backend_id TEXT NOT NULL,
    model_revision TEXT NOT NULL,
    updated_at INTEGER NOT NULL
);

CREATE VIRTUAL TABLE IF NOT EXISTS story_memory_fts USING fts5(
    series_id UNINDEXED,
    source_text,
    target_text,
    content='story_translation_memory',
    content_rowid='id'
);

CREATE TRIGGER IF NOT EXISTS story_tm_ai AFTER INSERT ON story_translation_memory BEGIN
    INSERT INTO story_memory_fts(rowid, series_id, source_text, target_text)
    VALUES (new.id, new.series_id, new.source_text, new.target_text);
END;

CREATE TABLE IF NOT EXISTS story_chapter_summaries (
    series_id TEXT NOT NULL,
    chapter_id TEXT NOT NULL,
    summary TEXT NOT NULL,
    updated_at INTEGER NOT NULL,
    PRIMARY KEY(series_id, chapter_id)
);

CREATE TABLE IF NOT EXISTS story_region_provenance (
    region_id TEXT NOT NULL,
    page_id TEXT NOT NULL,
    series_id TEXT NOT NULL,
    ocr_backend TEXT NOT NULL,
    ocr_revision TEXT NOT NULL,
    translation_backend TEXT NOT NULL,
    translation_revision TEXT NOT NULL,
    source_text TEXT NOT NULL,
    target_text TEXT NOT NULL,
    confidence REAL,
    user_edited INTEGER NOT NULL DEFAULT 0,
    updated_at INTEGER NOT NULL,
    PRIMARY KEY(page_id, region_id)
);
"#;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RetrievedContext {
    pub glossary: BTreeMap<String, String>,
    pub approved_memory: Vec<(String, String)>,
    pub character_lines: Vec<String>,
    pub summary_snippet: String,
    pub used_chars: usize,
}

pub struct StoryContextStore {
    conn: Connection,
}

impl StoryContextStore {
    pub fn open(path: &Path) -> EngineResult<Self> {
        let conn = Connection::open(path).map_err(|e| EngineError::StorageError {
            message: e.to_string(),
        })?;
        conn.execute_batch("PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;")
            .map_err(|e| EngineError::StorageError {
                message: e.to_string(),
            })?;
        conn.execute_batch(STORY_SCHEMA_SQL)
            .map_err(|e| EngineError::StorageError {
                message: e.to_string(),
            })?;
        Ok(Self { conn })
    }

    pub fn open_in_memory() -> EngineResult<Self> {
        let conn = Connection::open_in_memory().map_err(|e| EngineError::StorageError {
            message: e.to_string(),
        })?;
        conn.execute_batch(STORY_SCHEMA_SQL)
            .map_err(|e| EngineError::StorageError {
                message: e.to_string(),
            })?;
        Ok(Self { conn })
    }

    pub fn upsert_glossary(
        &self,
        series_id: &str,
        source_term: &str,
        target_term: &str,
        category: &str,
        now_sec: i64,
    ) -> EngineResult<()> {
        self.conn
            .execute(
                "INSERT INTO story_glossary(series_id, source_term, target_term, category, user_locked, updated_at)
                 VALUES (?1, ?2, ?3, ?4, 1, ?5)
                 ON CONFLICT(series_id, source_term) DO UPDATE SET
                   target_term = excluded.target_term,
                   category = excluded.category,
                   updated_at = excluded.updated_at",
                params![series_id, source_term, target_term, category, now_sec],
            )
            .map_err(|e| EngineError::StorageError {
                message: e.to_string(),
            })?;
        Ok(())
    }

    #[allow(clippy::too_many_arguments)]
    pub fn record_translation_memory(
        &self,
        series_id: &str,
        source_text: &str,
        target_text: &str,
        source_lang: &str,
        target_lang: &str,
        user_corrected: bool,
        backend_id: &str,
        model_revision: &str,
        now_sec: i64,
    ) -> EngineResult<()> {
        self.conn
            .execute(
                "INSERT INTO story_translation_memory(
                    series_id, source_text, target_text, source_lang, target_lang,
                    user_corrected, backend_id, model_revision, updated_at
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
                params![
                    series_id,
                    source_text,
                    target_text,
                    source_lang,
                    target_lang,
                    i32::from(user_corrected),
                    backend_id,
                    model_revision,
                    now_sec
                ],
            )
            .map_err(|e| EngineError::StorageError {
                message: e.to_string(),
            })?;
        Ok(())
    }

    /// Retrieves relevant series context strictly bounded by `max_chars`, prioritizing
    /// user glossary and user-corrected translation memory over generated history.
    pub fn retrieve(
        &self,
        series_id: &str,
        fts_query: Option<&str>,
        max_chars: usize,
    ) -> EngineResult<RetrievedContext> {
        let mut glossary = BTreeMap::new();
        let mut used = 0usize;

        {
            let mut stmt = self
                .conn
                .prepare(
                    "SELECT source_term, target_term FROM story_glossary
                     WHERE series_id = ?1 ORDER BY user_locked DESC, updated_at DESC",
                )
                .map_err(|e| EngineError::StorageError {
                    message: e.to_string(),
                })?;
            let rows = stmt
                .query_map(params![series_id], |r| {
                    Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                })
                .map_err(|e| EngineError::StorageError {
                    message: e.to_string(),
                })?;
            for row in rows.flatten() {
                let cost = row.0.len() + row.1.len() + 6;
                if used + cost > max_chars {
                    break;
                }
                used += cost;
                glossary.insert(row.0, row.1);
            }
        }

        let mut approved_memory = Vec::new();
        if let Some(q) = fts_query.filter(|s| !s.trim().is_empty()) {
            let safe_q = q
                .split_whitespace()
                .map(|tok| tok.replace('"', ""))
                .filter(|tok| !tok.is_empty())
                .map(|tok| format!("\"{tok}\""))
                .collect::<Vec<_>>()
                .join(" ");
            if !safe_q.is_empty() {
                let mut stmt = self
                    .conn
                    .prepare(
                        "SELECT m.source_text, m.target_text
                         FROM story_memory_fts f
                         JOIN story_translation_memory m ON m.id = f.rowid
                         WHERE f.series_id = ?1 AND story_memory_fts MATCH ?2
                         ORDER BY m.user_corrected DESC, m.updated_at DESC
                         LIMIT 8",
                    )
                    .map_err(|e| EngineError::StorageError {
                        message: e.to_string(),
                    })?;
                if let Ok(rows) = stmt.query_map(params![series_id, safe_q], |r| {
                    Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                }) {
                    for row in rows.flatten() {
                        let cost = row.0.len() + row.1.len() + 6;
                        if used + cost > max_chars {
                            break;
                        }
                        used += cost;
                        approved_memory.push(row);
                    }
                };
            }
        } else {
            let mut stmt = self
                .conn
                .prepare(
                    "SELECT source_text, target_text FROM story_translation_memory
                     WHERE series_id = ?1
                     ORDER BY user_corrected DESC, updated_at DESC
                     LIMIT 6",
                )
                .map_err(|e| EngineError::StorageError {
                    message: e.to_string(),
                })?;
            let rows = stmt
                .query_map(params![series_id], |r| {
                    Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                })
                .map_err(|e| EngineError::StorageError {
                    message: e.to_string(),
                })?;
            for row in rows.flatten() {
                let cost = row.0.len() + row.1.len() + 6;
                if used + cost > max_chars {
                    break;
                }
                used += cost;
                approved_memory.push(row);
            }
        }

        let mut character_lines = Vec::new();
        {
            let mut stmt = self
                .conn
                .prepare(
                    "SELECT name, arabic_name, speaking_style FROM story_characters
                     WHERE series_id = ?1 ORDER BY updated_at DESC LIMIT 8",
                )
                .map_err(|e| EngineError::StorageError {
                    message: e.to_string(),
                })?;
            let rows = stmt
                .query_map(params![series_id], |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, String>(2)?,
                    ))
                })
                .map_err(|e| EngineError::StorageError {
                    message: e.to_string(),
                })?;
            for row in rows.flatten() {
                let line = format!("{} -> {} ({})", row.0, row.1, row.2);
                if used + line.len() > max_chars {
                    break;
                }
                used += line.len();
                character_lines.push(line);
            }
        }

        let mut summary_snippet = String::new();
        if used < max_chars {
            if let Ok(summary) = self.conn.query_row(
                "SELECT summary FROM story_series WHERE series_id = ?1",
                params![series_id],
                |r| r.get::<_, String>(0),
            ) {
                let remaining = max_chars.saturating_sub(used);
                summary_snippet = summary.chars().take(remaining).collect();
                used += summary_snippet.len();
            }
        }

        Ok(RetrievedContext {
            glossary,
            approved_memory,
            character_lines,
            summary_snippet,
            used_chars: used,
        })
    }
}
