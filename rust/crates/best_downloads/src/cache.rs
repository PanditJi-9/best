use std::path::Path;

use best_store::Store;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::error::{DownloadError, Result};

/// Default disk cache cap: 2 GiB (configurable 512 MiB – 10 GiB).
pub const DEFAULT_CACHE_LIMIT_BYTES: u64 = 2 * 1024 * 1024 * 1024;
/// Minimum free space reserve required before any import, download, or export write.
pub const MIN_FREE_SPACE_RESERVE_BYTES: u64 = 64 * 1024 * 1024;
/// Generic cached page TTL: 7 days.
pub const PAGE_CACHE_TTL_SECS: i64 = 7 * 24 * 60 * 60;
/// Cached cover TTL: 90 days.
pub const COVER_CACHE_TTL_SECS: i64 = 90 * 24 * 60 * 60;

/// Checks the 64 MiB free-space reserve invariant.
pub fn enforce_free_space_reserve(available_bytes: u64) -> Result<()> {
    if available_bytes < MIN_FREE_SPACE_RESERVE_BYTES {
        return Err(DownloadError::InsufficientFreeSpace {
            available_bytes,
            reserve_bytes: MIN_FREE_SPACE_RESERVE_BYTES,
        });
    }
    Ok(())
}

/// Computes lowercase SHA-256 hex digest for download/asset verification.
pub fn verify_sha256(bytes: &[u8], expected_hex: &str) -> Result<String> {
    let digest = Sha256::digest(bytes);
    let mut actual = String::with_capacity(64);
    for b in digest {
        actual.push_str(&format!("{b:02x}"));
    }
    if !expected_hex.is_empty() && !actual.eq_ignore_ascii_case(expected_hex) {
        return Err(DownloadError::ChecksumMismatch {
            expected: expected_hex.to_string(),
            actual,
        });
    }
    Ok(actual)
}

/// Atomically writes bytes via a `.part` temp file and renames into place.
pub fn atomic_write_verified(
    dest: &Path,
    bytes: &[u8],
    expected_sha256: Option<&str>,
) -> Result<String> {
    let hash = verify_sha256(bytes, expected_sha256.unwrap_or(""))?;
    if let Some(parent) = dest.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let part_path = dest.with_extension("part");
    std::fs::write(&part_path, bytes)?;
    std::fs::rename(&part_path, dest)?;
    Ok(hash)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct StorageSummary {
    pub total_bytes: u64,
    pub pinned_bytes: u64,
    pub evictable_bytes: u64,
    pub asset_count: u64,
    pub cache_limit_bytes: u64,
    pub reserve_bytes: u64,
}

/// Summarizes content-addressed storage usage in `best_store`.
pub fn storage_summary(store: &Store, cache_limit_bytes: u64) -> Result<StorageSummary> {
    let (pinned, evictable, count): (i64, i64, i64) = store.connection().query_row(
        "SELECT
            COALESCE(SUM(CASE WHEN pinned_by_download = 1 THEN byte_size ELSE 0 END), 0),
            COALESCE(SUM(CASE WHEN pinned_by_download = 0 THEN byte_size ELSE 0 END), 0),
            COUNT(*)
         FROM assets",
        [],
        |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
    )?;
    let pinned_u = pinned.max(0) as u64;
    let evictable_u = evictable.max(0) as u64;
    Ok(StorageSummary {
        total_bytes: pinned_u + evictable_u,
        pinned_bytes: pinned_u,
        evictable_bytes: evictable_u,
        asset_count: count.max(0) as u64,
        cache_limit_bytes,
        reserve_bytes: MIN_FREE_SPACE_RESERVE_BYTES,
    })
}

/// Zero-copy online-to-offline promotion: marks already-cached SHA-256 page hashes
/// as pinned so pressing "Download" copies zero already-fetched bytes.
pub fn promote_cached_pages(store: &Store, page_hashes: &[String]) -> Result<usize> {
    let reg = store.assets();
    let mut promoted = 0usize;
    for hash in page_hashes {
        if reg.get_asset(hash)?.is_some() {
            reg.pin_asset_for_download(hash)?;
            promoted += 1;
        }
    }
    Ok(promoted)
}
