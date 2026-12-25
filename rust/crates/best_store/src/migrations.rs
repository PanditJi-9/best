use std::time::{SystemTime, UNIX_EPOCH};

use rusqlite::{params, Connection, OptionalExtension};

use crate::error::{Result, StoreError};
use crate::schema::{SchemaVersion, MIGRATION_V1_0_SQL, SCHEMA_MAJOR, SCHEMA_MINOR};

const KEY_MAJOR: &str = "schema_major";
const KEY_MINOR: &str = "schema_minor";
const KEY_APP_VERSION: &str = "app_version";
const KEY_CREATED_AT: &str = "created_at";

fn now_epoch_secs() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

fn table_exists(conn: &Connection, name: &str) -> Result<bool> {
    let exists: Option<i64> = conn
        .query_row(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?1 LIMIT 1",
            params![name],
            |row| row.get(0),
        )
        .optional()?;
    Ok(exists.is_some())
}

fn read_u32_meta(conn: &Connection, key: &str) -> Result<Option<u32>> {
    let raw: Option<String> = conn
        .query_row(
            "SELECT value FROM schema_meta WHERE key = ?1",
            params![key],
            |row| row.get(0),
        )
        .optional()?;

    match raw {
        None => Ok(None),
        Some(value) => value
            .trim()
            .parse::<u32>()
            .map(Some)
            .map_err(|_| StoreError::CorruptMeta {
                key: key.to_string(),
                reason: format!("expected non-negative integer, got `{value}`"),
            }),
    }
}

/// Checks `schema_meta` **before** executing any write pragma or migration.
/// Returns `Ok(None)` for a brand-new database without touching a single byte.
pub fn inspect_existing_version(conn: &Connection) -> Result<Option<SchemaVersion>> {
    if !table_exists(conn, "schema_meta")? {
        return Ok(None);
    }

    let major = read_u32_meta(conn, KEY_MAJOR)?;
    let minor = read_u32_meta(conn, KEY_MINOR)?;

    match (major, minor) {
        (Some(major), Some(minor)) => {
            if major > SCHEMA_MAJOR {
                return Err(StoreError::IncompatibleSchemaVersion {
                    found_major: major,
                    supported_major: SCHEMA_MAJOR,
                });
            }
            Ok(Some(SchemaVersion { major, minor }))
        }
        (None, None) => Ok(None),
        _ => Err(StoreError::CorruptMeta {
            key: KEY_MAJOR.to_string(),
            reason: "schema_major and schema_minor must both be present".to_string(),
        }),
    }
}

/// Applies all pending forward migrations atomically inside a transaction.
pub fn run_migrations(conn: &mut Connection) -> Result<SchemaVersion> {
    let existing = inspect_existing_version(conn)?;
    match existing {
        None => {
            let tx = conn.transaction()?;
            tx.execute_batch(MIGRATION_V1_0_SQL)?;
            tx.execute(
                "INSERT INTO schema_meta (key, value) VALUES (?1, ?2)",
                params![KEY_MAJOR, SCHEMA_MAJOR.to_string()],
            )?;
            tx.execute(
                "INSERT INTO schema_meta (key, value) VALUES (?1, ?2)",
                params![KEY_MINOR, SCHEMA_MINOR.to_string()],
            )?;
            tx.execute(
                "INSERT INTO schema_meta (key, value) VALUES (?1, ?2)",
                params![KEY_APP_VERSION, env!("CARGO_PKG_VERSION")],
            )?;
            tx.execute(
                "INSERT INTO schema_meta (key, value) VALUES (?1, ?2)",
                params![KEY_CREATED_AT, now_epoch_secs().to_string()],
            )?;
            tx.commit()?;
            Ok(SchemaVersion {
                major: SCHEMA_MAJOR,
                minor: SCHEMA_MINOR,
            })
        }
        Some(ver) if ver.major == SCHEMA_MAJOR && ver.minor == SCHEMA_MINOR => Ok(ver),
        Some(ver) => Ok(ver),
    }
}
