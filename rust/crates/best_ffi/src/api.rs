use std::path::PathBuf;

use crate::contracts::{
    AssetHandle, HealthSnapshot, PipelineEvent, PrivacyScope, TileDescriptor, TranslationRequest,
};
use crate::runtime;

/// Abstraction matching `flutter_rust_bridge` v2 `StreamSink<T>`.
pub trait EventSink<T> {
    fn add(&self, event: T) -> Result<(), String>;
}

/// Initializes the single Tokio runtime and opens `best_core.db` in WAL mode.
pub fn init_runtime(db_path: String, cache_dir: String) -> Result<HealthSnapshot, String> {
    runtime::init(&PathBuf::from(db_path), cache_dir)
}

/// Returns current runtime health, SQLite schema version, and compiled feature flags.
pub fn health_snapshot() -> Result<HealthSnapshot, String> {
    runtime::health()
}

/// Phase 1 entrypoint — opens a zero-copy handle to a page asset.
pub fn open_page_handle(
    _chapter_id: String,
    _page_index: u32,
    _viewport_w: u32,
) -> Result<AssetHandle, String> {
    Err("NotImplementedInPhase0: best_image lands in Phase 1".to_string())
}

/// Phase 1 entrypoint — returns disk-cached GPU-safe webtoon slices.
pub fn request_webtoon_tiles(
    _asset_id: String,
    _y_start: u32,
    _y_end: u32,
) -> Result<Vec<TileDescriptor>, String> {
    Err("NotImplementedInPhase0: webtoon seam-stitching lands in Phase 1".to_string())
}

/// Phase 5 entrypoint — validates Zero-Silent-Cloud-Fallback policy right in Phase 0.
pub fn start_page_translation(
    req: TranslationRequest,
    _sink: &dyn EventSink<PipelineEvent>,
) -> Result<String, String> {
    match req.privacy_scope {
        PrivacyScope::OnDeviceOnly => {}
        PrivacyScope::TextOnlyCloud { .. } | PrivacyScope::CropImageCloud { .. } => {
            if !req.user_consented_cloud {
                return Err(
                    "PrivacyGuardViolation: cloud translation requires explicit user consent."
                        .to_string(),
                );
            }
        }
    }
    Err("NotImplementedInPhase0: translation pipeline lands in Phase 5".to_string())
}

/// Releases idle native inference/cache sessions according to OS memory pressure level.
pub fn trim_memory(pressure_level: u8) -> Result<(), String> {
    runtime::trim_memory(pressure_level)
}

/// Cleanly drops the runtime and SQLite handle.
pub fn shutdown_runtime() -> Result<(), String> {
    runtime::shutdown()
}
