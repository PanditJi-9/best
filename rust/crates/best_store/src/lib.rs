pub mod assets;
pub mod error;
pub mod migrations;
pub mod schema;

use std::path::Path;

use rusqlite::{Connection, OpenFlags};

pub use assets::{AssetKind, AssetRecord, AssetRegistry, NewAsset};
pub use error::{Result, StoreError};
pub use schema::{SchemaVersion, CORE_TABLES, SCHEMA_MAJOR, SCHEMA_MINOR};

/// Unified SQLite WAL database handle with SemVer fail-closed migration guards.
pub struct Store {
    conn: Connection,
    schema_version: SchemaVersion,
    wal_enabled: bool,
}

impl Store {
    /// Opens an on-disk database, refusing to touch files from a newer incompatible major version.
    pub fn open(path: &Path) -> Result<Self> {
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)?;
            }
        }

        // First probe an existing file read-only so an incompatible major version
        // fails closed WITHOUT modifying a single byte or creating WAL/SHM sidecars.
        if path.exists() {
            let probe = Connection::open_with_flags(
                path,
                OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
            )?;
            let _ = migrations::inspect_existing_version(&probe)?;
            drop(probe);
        }

        let mut conn = Connection::open(path)?;
        conn.busy_timeout(std::time::Duration::from_millis(5000))?;
        let journal_mode: String = conn.query_row("PRAGMA journal_mode = WAL;", [], |r| r.get(0))?;
        conn.execute_batch("PRAGMA foreign_keys = ON;")?;
        let schema_version = migrations::run_migrations(&mut conn)?;

        Ok(Self {
            conn,
            schema_version,
            wal_enabled: journal_mode.eq_ignore_ascii_case("wal"),
        })
    }

    /// Opens an isolated in-memory database for fast deterministic unit tests.
    pub fn open_in_memory() -> Result<Self> {
        let mut conn = Connection::open_in_memory()?;
        conn.busy_timeout(std::time::Duration::from_millis(5000))?;
        conn.execute_batch("PRAGMA foreign_keys = ON;")?;
        let schema_version = migrations::run_migrations(&mut conn)?;

        Ok(Self {
            conn,
            schema_version,
            wal_enabled: false,
        })
    }

    pub fn schema_version(&self) -> SchemaVersion {
        self.schema_version
    }

    pub fn wal_enabled(&self) -> bool {
        self.wal_enabled
    }

    pub fn assets(&self) -> AssetRegistry<'_> {
        AssetRegistry::new(&self.conn)
    }

    pub fn connection(&self) -> &Connection {
        &self.conn
    }

    pub fn list_tables(&self) -> Result<Vec<String>> {
        let mut stmt = self
            .conn
            .prepare("SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name ASC")?;
        let rows = stmt.query_map([], |row| row.get(0))?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row?);
        }
        Ok(out)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use sha2::{Digest, Sha256};

    fn sha256_file(path: &Path) -> String {
        let bytes = std::fs::read(path).expect("read db file");
        let digest = Sha256::digest(bytes);
        let mut hex = String::with_capacity(64);
        for b in digest {
            hex.push_str(&format!("{b:02x}"));
        }
        hex
    }

    #[test]
    fn fresh_migration_creates_all_core_tables_and_metadata() {
        let store = Store::open_in_memory().expect("open in-memory store");
        assert_eq!(
            store.schema_version(),
            SchemaVersion {
                major: SCHEMA_MAJOR,
                minor: SCHEMA_MINOR
            }
        );

        let tables = store.list_tables().expect("list tables");
        for expected in CORE_TABLES {
            assert!(
                tables.iter().any(|t| t == expected),
                "missing table `{expected}` in {tables:?}"
            );
        }
    }

    #[test]
    fn reopen_on_disk_enables_wal_and_is_idempotent() {
        let dir = tempfile::tempdir().expect("tempdir");
        let db_path = dir.path().join("best_core.db");

        {
            let store = Store::open(&db_path).expect("initial open");
            assert!(store.wal_enabled());
            assert_eq!(store.schema_version().major, 1);
            assert_eq!(store.schema_version().minor, 0);
        }

        let reopened = Store::open(&db_path).expect("reopen");
        assert!(reopened.wal_enabled());
        assert_eq!(reopened.schema_version().major, 1);
    }

    #[test]
    fn incompatible_future_major_version_fails_closed_without_modifying_bytes() {
        let dir = tempfile::tempdir().expect("tempdir");
        let db_path = dir.path().join("future.db");

        {
            let conn = Connection::open(&db_path).expect("create synthetic future db");
            conn.execute_batch(
                "CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
                 INSERT INTO schema_meta (key, value) VALUES ('schema_major', '2');
                 INSERT INTO schema_meta (key, value) VALUES ('schema_minor', '0');",
            )
            .expect("seed future schema_meta");
        }

        let before_hash = sha256_file(&db_path);
        let err = match Store::open(&db_path) {
            Ok(_) => panic!("expected IncompatibleSchemaVersion error"),
            Err(e) => e,
        };
        let after_hash = sha256_file(&db_path);

        assert!(matches!(
            err,
            StoreError::IncompatibleSchemaVersion {
                found_major: 2,
                supported_major: 1
            }
        ));
        assert_eq!(
            before_hash, after_hash,
            "future schema DB file must remain byte-for-byte untouched"
        );
    }

    #[test]
    fn foreign_keys_are_enforced() {
        let store = Store::open_in_memory().expect("open store");
        let res = store.connection().execute(
            "INSERT INTO chapters (id, series_id, stable_chapter_id, title, fetched_at)
             VALUES ('ch1', 'nonexistent_series', 's1', 'Chapter 1', 100)",
            [],
        );
        assert!(res.is_err(), "FK violation must fail");
    }

    #[test]
    fn asset_registry_promotes_and_excludes_pinned_assets_from_eviction() {
        let store = Store::open_in_memory().expect("open store");
        let hash_a = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
        let hash_b = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";

        let reg = store.assets();
        let a = reg
            .register_asset(&NewAsset {
                sha256: hash_a,
                kind: AssetKind::Page,
                rel_path: "pages/aa/hash_a.webp",
                mime_type: "image/webp",
                byte_size: 120_000,
                width: Some(1200),
                height: Some(1800),
                pinned_by_download: false,
                expires_at: Some(500),
            })
            .expect("register a");
        assert!(!a.pinned_by_download);
        assert_eq!(a.expires_at, Some(500));

        reg.register_asset(&NewAsset {
            sha256: hash_b,
            kind: AssetKind::Page,
            rel_path: "pages/bb/hash_b.webp",
            mime_type: "image/webp",
            byte_size: 90_000,
            width: Some(1200),
            height: Some(1800),
            pinned_by_download: false,
            expires_at: Some(900),
        })
        .expect("register b");

        reg.pin_asset_for_download(hash_a).expect("pin a");
        let a_pinned = reg.get_asset(hash_a).expect("get a").expect("a exists");
        assert!(a_pinned.pinned_by_download);
        assert_eq!(a_pinned.expires_at, None);

        let evictable = reg.list_evictable_assets(10).expect("evictable list");
        assert_eq!(evictable.len(), 1);
        assert_eq!(evictable[0].sha256, hash_b);
    }
}
