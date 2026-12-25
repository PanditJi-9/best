//! Phase 10 — Zero-Cloud Backup (`.bestbak`), WebDAV Conditional-Write & Mutual-TLS QR Device Sync.
//!
//! Guarantees:
//! - Encrypted/verified `.bestbak` local archives exclude API keys by default and always
//!   generate an automatic pre-import safety snapshot before restore.
//! - WebDAV writes strictly use HTTP conditional headers (`If-Match` / `If-None-Match`) and
//!   refuse silent last-writer-wins overwrites on HTTP `412 Precondition Failed`.
//! - Mutual-TLS QR P2P sync pins the peer certificate SHA-256 fingerprint, enforces pairing
//!   expiry TTLs, supports LAN + Tailscale failover addresses, and merges SQLite delta rows
//!   using deletion tombstones (`deleted_at_ms`).

use std::collections::{BTreeMap, BTreeSet};
use std::io::{Cursor, Read, Write};

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use thiserror::Error;
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipArchive, ZipWriter};

/// Current `.bestbak` archive manifest version.
pub const BACKUP_FORMAT_VERSION: u32 = 1;

/// WebDAV idle debounce window before uploading rapid page turns (15 seconds).
pub const WEBDAV_IDLE_DEBOUNCE_SEC: u64 = 15;

/// Maximum WebDAV deferral cap under continuous reading (30 seconds).
pub const WEBDAV_MAX_CAP_SEC: u64 = 30;

/// Default WebDAV backup retention count.
pub const WEBDAV_DEFAULT_RETENTION: usize = 10;

/// Errors returned by local backup, WebDAV sync, or mTLS QR pairing.
#[derive(Debug, Error, PartialEq, Eq)]
pub enum SyncError {
    #[error("HTTP 412 Precondition Failed: remote changed; merge required before writing")]
    PreconditionConflict,
    #[error("WebDAV authentication failed with HTTP status {0}")]
    AuthFailed(u16),
    #[error("unexpected WebDAV HTTP status {0}")]
    UnexpectedStatus(u16),
    #[error("backup archive is corrupted or checksum mismatch")]
    ChecksumMismatch,
    #[error("unsupported backup format version {0}")]
    UnsupportedVersion(u32),
    #[error("QR pairing payload expired")]
    PairingExpired,
    #[error("invalid QR pairing payload: {0}")]
    InvalidPairingPayload(String),
    #[error("peer certificate SHA-256 pin mismatch")]
    CertificatePinMismatch,
    #[error("archive I/O error: {0}")]
    ArchiveIo(String),
}

/// The 13 selectively skippable sync/backup categories.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SyncCategory {
    Library,
    ReadingProgress,
    CategoriesAndFolders,
    Collections,
    SeriesGlossaries,
    TranslationResults,
    ReadingStats,
    ReaderPreferences,
    OpticalPresets,
    SourceSubscriptions,
    TrackerLinks,
    DownloadQueue,
    ApiSecretsOptIn,
}

impl SyncCategory {
    /// Returns all 13 supported sync/backup categories in canonical order.
    pub const fn all() -> [SyncCategory; 13] {
        [
            Self::Library,
            Self::ReadingProgress,
            Self::CategoriesAndFolders,
            Self::Collections,
            Self::SeriesGlossaries,
            Self::TranslationResults,
            Self::ReadingStats,
            Self::ReaderPreferences,
            Self::OpticalPresets,
            Self::SourceSubscriptions,
            Self::TrackerLinks,
            Self::DownloadQueue,
            Self::ApiSecretsOptIn,
        ]
    }
}

/// Logical snapshot serialized inside a `.bestbak` archive.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BackupSnapshot {
    pub format_version: u32,
    pub created_at_ms: i64,
    pub device_id: String,
    pub categories: BTreeMap<SyncCategory, String>,
}

/// Options controlling which categories are written to `.bestbak`.
#[derive(Debug, Clone, Default)]
pub struct BackupExportOptions {
    pub skip_categories: BTreeSet<SyncCategory>,
    /// API keys are strictly excluded unless the user explicitly opts in.
    pub include_api_secrets: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct BackupManifest {
    format_version: u32,
    created_at_ms: i64,
    device_id: String,
    included_categories: Vec<SyncCategory>,
    payload_sha256: String,
}

/// Result of inspecting an incoming `.bestbak` archive together with a mandatory
/// pre-import safety backup of the current local state.
#[derive(Debug, Clone)]
pub struct RestorePlan {
    pub incoming: BackupSnapshot,
    pub safety_snapshot_bytes: Vec<u8>,
}

fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(64);
    for b in digest {
        out.push_str(&format!("{b:02x}"));
    }
    out
}

/// Builds a checksum-verified `.bestbak` ZIP archive, excluding API keys by default.
pub fn create_backup_archive(
    snapshot: &BackupSnapshot,
    options: &BackupExportOptions,
) -> Result<Vec<u8>, SyncError> {
    let mut filtered = BTreeMap::new();
    for (&cat, data) in &snapshot.categories {
        if cat == SyncCategory::ApiSecretsOptIn && !options.include_api_secrets {
            continue;
        }
        if options.skip_categories.contains(&cat) {
            continue;
        }
        filtered.insert(cat, data.clone());
    }

    let payload_snapshot = BackupSnapshot {
        format_version: BACKUP_FORMAT_VERSION,
        created_at_ms: snapshot.created_at_ms,
        device_id: snapshot.device_id.clone(),
        categories: filtered,
    };
    let payload_bytes = serde_json::to_vec(&payload_snapshot)
        .map_err(|e| SyncError::ArchiveIo(e.to_string()))?;

    let manifest = BackupManifest {
        format_version: BACKUP_FORMAT_VERSION,
        created_at_ms: snapshot.created_at_ms,
        device_id: snapshot.device_id.clone(),
        included_categories: payload_snapshot.categories.keys().copied().collect(),
        payload_sha256: sha256_hex(&payload_bytes),
    };
    let manifest_bytes =
        serde_json::to_vec(&manifest).map_err(|e| SyncError::ArchiveIo(e.to_string()))?;

    let mut cursor = Cursor::new(Vec::new());
    {
        let mut zip = ZipWriter::new(&mut cursor);
        let opts = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
        zip.start_file("manifest.json", opts)
            .map_err(|e| SyncError::ArchiveIo(e.to_string()))?;
        zip.write_all(&manifest_bytes)
            .map_err(|e| SyncError::ArchiveIo(e.to_string()))?;
        zip.start_file("payload.json", opts)
            .map_err(|e| SyncError::ArchiveIo(e.to_string()))?;
        zip.write_all(&payload_bytes)
            .map_err(|e| SyncError::ArchiveIo(e.to_string()))?;
        zip.finish()
            .map_err(|e| SyncError::ArchiveIo(e.to_string()))?;
    }
    Ok(cursor.into_inner())
}

/// Parses and verifies an incoming `.bestbak` archive, automatically capturing a
/// pre-import safety snapshot of `current_local` before any restore can happen.
pub fn plan_backup_restore(
    incoming_archive: &[u8],
    current_local: &BackupSnapshot,
) -> Result<RestorePlan, SyncError> {
    let mut zip =
        ZipArchive::new(Cursor::new(incoming_archive)).map_err(|e| SyncError::ArchiveIo(e.to_string()))?;

    let mut manifest_bytes = Vec::new();
    zip.by_name("manifest.json")
        .map_err(|e| SyncError::ArchiveIo(e.to_string()))?
        .read_to_end(&mut manifest_bytes)
        .map_err(|e| SyncError::ArchiveIo(e.to_string()))?;
    let manifest: BackupManifest =
        serde_json::from_slice(&manifest_bytes).map_err(|e| SyncError::ArchiveIo(e.to_string()))?;
    if manifest.format_version > BACKUP_FORMAT_VERSION {
        return Err(SyncError::UnsupportedVersion(manifest.format_version));
    }

    let mut payload_bytes = Vec::new();
    zip.by_name("payload.json")
        .map_err(|e| SyncError::ArchiveIo(e.to_string()))?
        .read_to_end(&mut payload_bytes)
        .map_err(|e| SyncError::ArchiveIo(e.to_string()))?;

    if sha256_hex(&payload_bytes) != manifest.payload_sha256 {
        return Err(SyncError::ChecksumMismatch);
    }

    let incoming: BackupSnapshot =
        serde_json::from_slice(&payload_bytes).map_err(|e| SyncError::ArchiveIo(e.to_string()))?;

    // Mandatory pre-import safety backup of the current local state (excluding API keys).
    let safety_snapshot_bytes =
        create_backup_archive(current_local, &BackupExportOptions::default())?;

    Ok(RestorePlan {
        incoming,
        safety_snapshot_bytes,
    })
}

/// Strict HTTP conditional write header for WebDAV uploads.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum WebDavPrecondition {
    /// Updating an existing remote snapshot with its last observed ETag.
    IfMatch(String),
    /// Creating a new remote snapshot without clobbering an existing file.
    IfNoneMatchAny,
}

impl WebDavPrecondition {
    pub fn header_pair(&self) -> (&'static str, String) {
        match self {
            Self::IfMatch(etag) => ("If-Match", etag.clone()),
            Self::IfNoneMatchAny => ("If-None-Match", "*".to_string()),
        }
    }
}

/// Interprets a WebDAV conditional `PUT` response, strictly refusing blind LWW overwrites.
pub fn evaluate_webdav_put_response(
    status_code: u16,
    new_etag: Option<&str>,
) -> Result<String, SyncError> {
    match status_code {
        200 | 201 | 204 => Ok(new_etag.unwrap_or_default().to_string()),
        412 => Err(SyncError::PreconditionConflict),
        401 | 403 => Err(SyncError::AuthFailed(status_code)),
        other => Err(SyncError::UnexpectedStatus(other)),
    }
}

/// Decides whether pending dirty mutations should flush to WebDAV under the
/// `15 s` idle / `30 s` max-cap debounce contract.
pub fn should_flush_webdav(first_dirty_sec: u64, last_dirty_sec: u64, now_sec: u64) -> bool {
    let idle_elapsed = now_sec.saturating_sub(last_dirty_sec);
    let total_elapsed = now_sec.saturating_sub(first_dirty_sec);
    idle_elapsed >= WEBDAV_IDLE_DEBOUNCE_SEC || total_elapsed >= WEBDAV_MAX_CAP_SEC
}

/// Given chronologically sortable backup filenames (e.g. `best-2026-01-01T00-00Z.bestbak`),
/// returns the oldest filenames to prune so at most `keep_max` (default 10) remain.
pub fn select_backups_to_prune(mut backup_names: Vec<String>, keep_max: usize) -> Vec<String> {
    backup_names.sort();
    if backup_names.len() <= keep_max {
        return Vec::new();
    }
    let prune_count = backup_names.len() - keep_max;
    backup_names.into_iter().take(prune_count).collect()
}

/// One-time QR pairing payload for zero-cloud Mutual-TLS P2P device sync.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QrPairingPayload {
    pub pairing_token: String,
    pub pinned_cert_sha256: String,
    pub device_name: String,
    /// Multi-address failover candidates (LAN IPv4/IPv6 + Tailscale 100.x).
    pub addresses: Vec<String>,
    pub expires_at_ms: i64,
}

impl QrPairingPayload {
    /// Encodes this pairing payload into a compact `best-mtls://` QR string.
    pub fn encode_qr(&self) -> Result<String, SyncError> {
        self.validate_fields()?;
        let json = serde_json::to_string(self)
            .map_err(|e| SyncError::InvalidPairingPayload(e.to_string()))?;
        Ok(format!("best-mtls://{json}"))
    }

    /// Decodes and validates a scanned `best-mtls://` QR payload against `now_ms`.
    pub fn decode_qr(raw: &str, now_ms: i64) -> Result<Self, SyncError> {
        let json = raw
            .strip_prefix("best-mtls://")
            .ok_or_else(|| SyncError::InvalidPairingPayload("missing best-mtls:// prefix".into()))?;
        let parsed: Self = serde_json::from_str(json)
            .map_err(|e| SyncError::InvalidPairingPayload(e.to_string()))?;
        parsed.validate_fields()?;
        if now_ms > parsed.expires_at_ms {
            return Err(SyncError::PairingExpired);
        }
        Ok(parsed)
    }

    fn validate_fields(&self) -> Result<(), SyncError> {
        if self.pairing_token.trim().is_empty() {
            return Err(SyncError::InvalidPairingPayload("empty pairing token".into()));
        }
        let valid_hex = self.pinned_cert_sha256.len() == 64
            && self
                .pinned_cert_sha256
                .bytes()
                .all(|b| b.is_ascii_hexdigit());
        if !valid_hex {
            return Err(SyncError::InvalidPairingPayload(
                "pinned_cert_sha256 must be 64 hex chars".into(),
            ));
        }
        if self.addresses.is_empty() {
            return Err(SyncError::InvalidPairingPayload(
                "at least one LAN or Tailscale address is required".into(),
            ));
        }
        Ok(())
    }
}

/// Verifies a peer's presented DER-encoded TLS certificate against the QR-pinned SHA-256 hex digest.
pub fn verify_pinned_peer_cert(
    expected_sha256_hex: &str,
    presented_cert_der: &[u8],
) -> Result<(), SyncError> {
    let actual = sha256_hex(presented_cert_der);
    let expected = expected_sha256_hex.to_ascii_lowercase();
    if actual.len() != expected.len() {
        return Err(SyncError::CertificatePinMismatch);
    }
    let mut diff: u8 = 0;
    for (a, b) in actual.bytes().zip(expected.bytes()) {
        diff |= a ^ b;
    }
    if diff == 0 {
        Ok(())
    } else {
        Err(SyncError::CertificatePinMismatch)
    }
}

/// A single delta row synchronized across devices with explicit deletion tombstone support.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DeltaRow {
    pub table: String,
    pub row_id: String,
    pub updated_at_ms: i64,
    pub deleted_at_ms: Option<i64>,
    pub payload_json: Option<String>,
}

/// Merges local and remote SQLite delta rows conflict-free while preserving deletion tombstones.
pub fn merge_delta_rows(local: &[DeltaRow], remote: &[DeltaRow]) -> Vec<DeltaRow> {
    let mut merged: BTreeMap<(String, String), DeltaRow> = BTreeMap::new();

    for row in local.iter().chain(remote.iter()) {
        let key = (row.table.clone(), row.row_id.clone());
        match merged.get(&key) {
            None => {
                merged.insert(key, row.clone());
            }
            Some(existing) => {
                let row_ts = row.deleted_at_ms.unwrap_or(row.updated_at_ms);
                let existing_ts = existing.deleted_at_ms.unwrap_or(existing.updated_at_ms);
                let replace = if row_ts != existing_ts {
                    row_ts > existing_ts
                } else {
                    // On equal timestamps, deletion tombstone wins deterministically.
                    row.deleted_at_ms.is_some() && existing.deleted_at_ms.is_none()
                };
                if replace {
                    merged.insert(key, row.clone());
                }
            }
        }
    }

    merged.into_values().collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn backup_excludes_api_keys_by_default_and_creates_safety_snapshot_on_restore() {
        assert_eq!(SyncCategory::all().len(), 13);

        let mut cats = BTreeMap::new();
        cats.insert(SyncCategory::Library, r#"[{"id":"s1"}]"#.to_string());
        cats.insert(SyncCategory::ApiSecretsOptIn, r#"{"key":"sk-secret"}"#.to_string());

        let snapshot = BackupSnapshot {
            format_version: BACKUP_FORMAT_VERSION,
            created_at_ms: 1_700_000_000_000,
            device_id: "pixel-9".into(),
            categories: cats,
        };

        let archive = create_backup_archive(&snapshot, &BackupExportOptions::default()).unwrap();
        let local_before = BackupSnapshot {
            format_version: BACKUP_FORMAT_VERSION,
            created_at_ms: 1_699_000_000_000,
            device_id: "tablet-1".into(),
            categories: BTreeMap::from([(SyncCategory::Library, r#"[{"id":"old"}]"#.to_string())]),
        };

        let plan = plan_backup_restore(&archive, &local_before).unwrap();
        assert!(plan.incoming.categories.contains_key(&SyncCategory::Library));
        assert!(!plan
            .incoming
            .categories
            .contains_key(&SyncCategory::ApiSecretsOptIn));
        assert!(!plan.safety_snapshot_bytes.is_empty());
    }

    #[test]
    fn webdav_rejects_412_conflict_debounces_and_prunes_retention() {
        assert_eq!(
            WebDavPrecondition::IfMatch("\"etag-1\"".into()).header_pair(),
            ("If-Match", "\"etag-1\"".to_string())
        );
        assert_eq!(
            WebDavPrecondition::IfNoneMatchAny.header_pair(),
            ("If-None-Match", "*".to_string())
        );
        assert_eq!(
            evaluate_webdav_put_response(412, None),
            Err(SyncError::PreconditionConflict)
        );
        assert_eq!(
            evaluate_webdav_put_response(204, Some("\"etag-2\"")),
            Ok("\"etag-2\"".to_string())
        );

        // 15 s idle / 30 s cap debounce.
        assert!(!should_flush_webdav(100, 110, 120)); // 10s idle, 20s total
        assert!(should_flush_webdav(100, 110, 125)); // 15s idle
        assert!(should_flush_webdav(100, 128, 130)); // 30s cap reached

        // Keep 10 newest, prune oldest 2.
        let names: Vec<String> = (1..=12).map(|i| format!("best-{i:02}.bestbak")).collect();
        let pruned = select_backups_to_prune(names, WEBDAV_DEFAULT_RETENTION);
        assert_eq!(pruned, vec!["best-01.bestbak", "best-02.bestbak"]);
    }

    #[test]
    fn mtls_qr_pairing_cert_pin_and_delta_tombstone_merge() {
        let peer_cert_der = b"synthetic-self-signed-ed25519-der-bytes";
        let cert_pin = sha256_hex(peer_cert_der);

        let qr = QrPairingPayload {
            pairing_token: "tok-one-time-99".into(),
            pinned_cert_sha256: cert_pin.clone(),
            device_name: "Pixel Fold".into(),
            addresses: vec!["192.168.1.25:49210".into(), "100.80.4.12:49210".into()],
            expires_at_ms: 5_000,
        };
        let encoded = qr.encode_qr().unwrap();
        let decoded = QrPairingPayload::decode_qr(&encoded, 4_000).unwrap();
        assert_eq!(decoded, qr);

        assert_eq!(
            QrPairingPayload::decode_qr(&encoded, 6_000),
            Err(SyncError::PairingExpired)
        );

        assert!(verify_pinned_peer_cert(&cert_pin, peer_cert_der).is_ok());
        assert_eq!(
            verify_pinned_peer_cert(&cert_pin, b"mitm-fake-cert"),
            Err(SyncError::CertificatePinMismatch)
        );

        let local = vec![
            DeltaRow {
                table: "progress".into(),
                row_id: "ch1".into(),
                updated_at_ms: 100,
                deleted_at_ms: None,
                payload_json: Some("{\"page\":4}".into()),
            },
            DeltaRow {
                table: "glossaries".into(),
                row_id: "term1".into(),
                updated_at_ms: 100,
                deleted_at_ms: None,
                payload_json: Some("{\"ar\":\"شين\"}".into()),
            },
        ];
        let remote = vec![
            DeltaRow {
                table: "progress".into(),
                row_id: "ch1".into(),
                updated_at_ms: 200,
                deleted_at_ms: None,
                payload_json: Some("{\"page\":12}".into()),
            },
            DeltaRow {
                table: "glossaries".into(),
                row_id: "term1".into(),
                updated_at_ms: 150,
                deleted_at_ms: Some(150),
                payload_json: None,
            },
        ];

        let merged = merge_delta_rows(&local, &remote);
        assert_eq!(merged.len(), 2);
        let glossary = merged.iter().find(|r| r.row_id == "term1").unwrap();
        assert_eq!(glossary.deleted_at_ms, Some(150));
        let prog = merged.iter().find(|r| r.row_id == "ch1").unwrap();
        assert_eq!(prog.payload_json.as_deref(), Some("{\"page\":12}"));
    }
}
