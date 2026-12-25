use thiserror::Error;

#[derive(Debug, Error)]
pub enum SourceError {
    #[error("Invalid URL `{0}`: {1}")]
    InvalidUrl(String, String),

    #[error("Cleartext HTTP blocked for non-LAN host `{0}` (HTTPS-only policy)")]
    CleartextBlocked(String),

    #[error("Domain `{host}` is not declared in connector allowlist")]
    DomainNotAllowed { host: String },

    #[error("Connector Ed25519 signature verification failed")]
    InvalidSignature,

    #[error("Connector memory budget exceeded ({requested_bytes} bytes > {limit_bytes} bytes)")]
    SandboxMemoryExceeded {
        requested_bytes: usize,
        limit_bytes: usize,
    },

    #[error("Incomplete or duplicate chapter catalog rejected; existing chapters preserved")]
    IncompleteCatalog,

    #[error("Store error: {0}")]
    Store(#[from] best_store::StoreError),

    #[error("JSON error: {0}")]
    Json(#[from] serde_json::Error),
}

pub type Result<T> = std::result::Result<T, SourceError>;
