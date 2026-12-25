use thiserror::Error;

/// Errors produced by `best_store`.
#[derive(Debug, Error)]
pub enum StoreError {
    #[error("SQLite error: {0}")]
    Sqlite(#[from] rusqlite::Error),

    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),

    #[error("Serialization error: {0}")]
    Json(#[from] serde_json::Error),

    #[error(
        "Incompatible database schema major version: found {found_major}, supported {supported_major}. Refusing to modify the file."
    )]
    IncompatibleSchemaVersion {
        found_major: u32,
        supported_major: u32,
    },

    #[error("Corrupt schema metadata for key `{key}`: {reason}")]
    CorruptMeta { key: String, reason: String },

    #[error("Asset `{0}` not found in registry")]
    AssetNotFound(String),

    #[error("Invalid SHA-256 hash `{0}`: expected 64 lowercase hexadecimal characters")]
    InvalidSha256(String),
}

pub type Result<T> = std::result::Result<T, StoreError>;
