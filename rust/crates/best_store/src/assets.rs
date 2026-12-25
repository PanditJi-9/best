use std::time::{SystemTime, UNIX_EPOCH};

use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};

use crate::error::{Result, StoreError};

/// Validated asset categories stored in the unified content-addressed registry.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AssetKind {
    Page,
    Tile,
    Cover,
    Patch,
    EpubBlob,
    Dict,
    Font,
    Model,
}

impl AssetKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Page => "page",
            Self::Tile => "tile",
            Self::Cover => "cover",
            Self::Patch => "patch",
            Self::EpubBlob => "epub_blob",
            Self::Dict => "dict",
            Self::Font => "font",
            Self::Model => "model",
        }
    }

    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "page" => Some(Self::Page),
            "tile" => Some(Self::Tile),
            "cover" => Some(Self::Cover),
            "patch" => Some(Self::Patch),
            "epub_blob" => Some(Self::EpubBlob),
            "dict" => Some(Self::Dict),
            "font" => Some(Self::Font),
            "model" => Some(Self::Model),
            _ => None,
        }
    }
}

/// Content-addressed record in the `assets` table.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AssetRecord {
    pub sha256: String,
    pub kind: AssetKind,
    pub rel_path: String,
    pub mime_type: String,
    pub byte_size: i64,
    pub width: Option<u32>,
    pub height: Option<u32>,
    pub pinned_by_download: bool,
    pub ref_count: i64,
    pub created_at: i64,
    pub last_accessed_at: i64,
    pub expires_at: Option<i64>,
}

/// Parameters to insert or touch an asset in the registry.
#[derive(Debug, Clone)]
pub struct NewAsset<'a> {
    pub sha256: &'a str,
    pub kind: AssetKind,
    pub rel_path: &'a str,
    pub mime_type: &'a str,
    pub byte_size: i64,
    pub width: Option<u32>,
    pub height: Option<u32>,
    pub pinned_by_download: bool,
    pub expires_at: Option<i64>,
}

fn validate_sha256(hash: &str) -> Result<()> {
    let valid = hash.len() == 64
        && hash
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b));
    if !valid {
        return Err(StoreError::InvalidSha256(hash.to_string()));
    }
    Ok(())
}

fn now_epoch_secs() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

fn map_asset_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<AssetRecord> {
    let kind_raw: String = row.get(1)?;
    let kind = AssetKind::parse(&kind_raw).unwrap_or(AssetKind::Page);
    Ok(AssetRecord {
        sha256: row.get(0)?,
        kind,
        rel_path: row.get(2)?,
        mime_type: row.get(3)?,
        byte_size: row.get(4)?,
        width: row.get::<_, Option<i64>>(5)?.map(|v| v as u32),
        height: row.get::<_, Option<i64>>(6)?.map(|v| v as u32),
        pinned_by_download: row.get::<_, i64>(7)? != 0,
        ref_count: row.get(8)?,
        created_at: row.get(9)?,
        last_accessed_at: row.get(10)?,
        expires_at: row.get(11)?,
    })
}

/// Content-addressed asset operations shared by Reader, Preloader, Downloads, OCR, and Studio.
pub struct AssetRegistry<'a> {
    conn: &'a Connection,
}

impl<'a> AssetRegistry<'a> {
    pub fn new(conn: &'a Connection) -> Self {
        Self { conn }
    }

    pub fn register_asset(&self, asset: &NewAsset<'_>) -> Result<AssetRecord> {
        validate_sha256(asset.sha256)?;
        let now = now_epoch_secs();
        let expires_at = if asset.pinned_by_download {
            None
        } else {
            asset.expires_at
        };

        self.conn.execute(
            "INSERT INTO assets (
                sha256, kind, rel_path, mime_type, byte_size, width, height,
                pinned_by_download, ref_count, created_at, last_accessed_at, expires_at
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, 1, ?9, ?9, ?10)
             ON CONFLICT(sha256) DO UPDATE SET
                last_accessed_at = excluded.last_accessed_at,
                pinned_by_download = CASE
                    WHEN excluded.pinned_by_download = 1 THEN 1
                    ELSE assets.pinned_by_download
                END,
                expires_at = CASE
                    WHEN excluded.pinned_by_download = 1 OR assets.pinned_by_download = 1 THEN NULL
                    ELSE COALESCE(excluded.expires_at, assets.expires_at)
                END",
            params![
                asset.sha256,
                asset.kind.as_str(),
                asset.rel_path,
                asset.mime_type,
                asset.byte_size,
                asset.width.map(i64::from),
                asset.height.map(i64::from),
                i64::from(asset.pinned_by_download),
                now,
                expires_at,
            ],
        )?;

        self.get_asset(asset.sha256)?
            .ok_or_else(|| StoreError::AssetNotFound(asset.sha256.to_string()))
    }

    pub fn get_asset(&self, sha256: &str) -> Result<Option<AssetRecord>> {
        let record = self
            .conn
            .query_row(
                "SELECT sha256, kind, rel_path, mime_type, byte_size, width, height,
                        pinned_by_download, ref_count, created_at, last_accessed_at, expires_at
                 FROM assets WHERE sha256 = ?1",
                params![sha256],
                map_asset_row,
            )
            .optional()?;
        Ok(record)
    }

    /// Zero-copy online-to-offline promotion: marks an existing cached asset immune to TTL eviction.
    pub fn pin_asset_for_download(&self, sha256: &str) -> Result<()> {
        validate_sha256(sha256)?;
        let now = now_epoch_secs();
        let changed = self.conn.execute(
            "UPDATE assets
             SET pinned_by_download = 1, expires_at = NULL, last_accessed_at = ?2
             WHERE sha256 = ?1",
            params![sha256, now],
        )?;
        if changed == 0 {
            return Err(StoreError::AssetNotFound(sha256.to_string()));
        }
        Ok(())
    }

    /// Refreshes LRU timestamp (and optional rolling TTL) on read.
    pub fn touch_asset(&self, sha256: &str, new_expires_at: Option<i64>) -> Result<()> {
        validate_sha256(sha256)?;
        let now = now_epoch_secs();
        let changed = self.conn.execute(
            "UPDATE assets
             SET last_accessed_at = ?2,
                 expires_at = CASE
                     WHEN pinned_by_download = 1 THEN NULL
                     ELSE COALESCE(?3, expires_at)
                 END
             WHERE sha256 = ?1",
            params![sha256, now, new_expires_at],
        )?;
        if changed == 0 {
            return Err(StoreError::AssetNotFound(sha256.to_string()));
        }
        Ok(())
    }

    /// Returns unpinned assets ordered by expiration then least-recently-used.
    pub fn list_evictable_assets(&self, limit: usize) -> Result<Vec<AssetRecord>> {
        let mut stmt = self.conn.prepare(
            "SELECT sha256, kind, rel_path, mime_type, byte_size, width, height,
                    pinned_by_download, ref_count, created_at, last_accessed_at, expires_at
             FROM assets
             WHERE pinned_by_download = 0
             ORDER BY COALESCE(expires_at, 9223372036854775807) ASC, last_accessed_at ASC
             LIMIT ?1",
        )?;
        let rows = stmt.query_map(params![limit as i64], map_asset_row)?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row?);
        }
        Ok(out)
    }
}
