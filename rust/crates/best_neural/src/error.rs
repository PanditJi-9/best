//! Typed error hierarchy and generation-safe processing identity for BEST Neural Engine.

use serde::{Deserialize, Serialize};
use thiserror::Error;

/// Unified error type propagated cleanly across Rust, FFI, Android, and Flutter.
#[derive(Debug, Error, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum EngineError {
    #[error("model not installed: {model_id}")]
    ModelNotInstalled { model_id: String },

    #[error("model checksum mismatch for {model_id}: expected {expected}, got {actual}")]
    ChecksumMismatch {
        model_id: String,
        expected: String,
        actual: String,
    },

    #[error("unsupported runtime `{runtime}` for model `{model_id}`: {reason}")]
    UnsupportedRuntime {
        model_id: String,
        runtime: String,
        reason: String,
    },

    #[error("backend `{backend}` is not initialized")]
    NotInitialized { backend: String },

    #[error("invalid input: {message}")]
    InvalidInput { message: String },

    #[error("invalid translation mapping: {message}")]
    InvalidMapping { message: String },

    #[error("operation cancelled for generation {generation_id}")]
    Cancelled { generation_id: u64 },

    #[error("memory budget exceeded: required {required_mb} MB > budget {budget_mb} MB")]
    MemoryBudgetExceeded { required_mb: u32, budget_mb: u32 },

    #[error("privacy policy violation: {message}")]
    PrivacyViolation { message: String },

    #[error("storage error: {message}")]
    StorageError { message: String },

    #[error("provider error ({provider}): {message}")]
    ProviderError { provider: String, message: String },

    #[error("runtime error: {message}")]
    RuntimeError { message: String },
}

pub type EngineResult<T> = Result<T, EngineError>;

/// Immutable identity attached to every page/region job so stale async work
/// never overwrites the user's current page or newer pipeline revision.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct ProcessingIdentity {
    pub series_id: String,
    pub chapter_id: String,
    pub page_id: String,
    #[serde(default)]
    pub region_id: Option<String>,
    pub generation_id: u64,
    pub pipeline_revision: String,
}

impl ProcessingIdentity {
    pub fn new(
        series_id: impl Into<String>,
        chapter_id: impl Into<String>,
        page_id: impl Into<String>,
        generation_id: u64,
        pipeline_revision: impl Into<String>,
    ) -> Self {
        Self {
            series_id: series_id.into(),
            chapter_id: chapter_id.into(),
            page_id: page_id.into(),
            region_id: None,
            generation_id,
            pipeline_revision: pipeline_revision.into(),
        }
    }

    pub fn with_region(mut self, region_id: impl Into<String>) -> Self {
        self.region_id = Some(region_id.into());
        self
    }

    /// True if `self` is strictly fresher than (or matches) `active_generation`.
    pub fn is_fresh(&self, active_generation: u64) -> bool {
        self.generation_id >= active_generation
    }
}
