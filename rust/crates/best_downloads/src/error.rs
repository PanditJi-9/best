use thiserror::Error;

#[derive(Debug, Error)]
pub enum DownloadError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),

    #[error("Store error: {0}")]
    Store(#[from] best_store::StoreError),

    #[error("SQLite error: {0}")]
    Sqlite(#[from] rusqlite::Error),

    #[error("ZIP archive error: {0}")]
    Zip(#[from] zip::result::ZipError),

    #[error("Insufficient free storage: available {available_bytes} bytes < required reserve {reserve_bytes} bytes")]
    InsufficientFreeSpace {
        available_bytes: u64,
        reserve_bytes: u64,
    },

    #[error("Unsafe archive path rejected (zip-slip protection): `{0}`")]
    UnsafeArchivePath(String),

    #[error("Archive entry `{name}` exceeds decompression-bomb limit ({size_bytes} bytes)")]
    DecompressionBomb { name: String, size_bytes: u64 },

    #[error("Archive exceeds maximum supported size ({size_bytes} bytes > {max_bytes} bytes)")]
    ArchiveTooLarge { size_bytes: u64, max_bytes: u64 },

    #[error("SHA-256 verification failed: expected `{expected}`, got `{actual}`")]
    ChecksumMismatch { expected: String, actual: String },

    #[error("Job `{0}` not found")]
    JobNotFound(String),
}

pub type Result<T> = std::result::Result<T, DownloadError>;
