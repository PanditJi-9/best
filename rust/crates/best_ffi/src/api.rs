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

/// Phase 1 entrypoint — opens a zero-copy handle to a local or cached page asset
/// enforcing the 40 MPx header-only guard and blank-gutter seam slicing.
pub fn open_page_handle(
    chapter_id: String,
    page_index: u32,
    viewport_w: u32,
) -> Result<AssetHandle, String> {
    let candidate = PathBuf::from(&chapter_id);
    if candidate.is_file() {
        let cache_dir = PathBuf::from(runtime::health()?.cache_dir);
        let max_tile_h = (viewport_w.max(512) * 2).min(best_image::DEFAULT_MAX_TILE_HEIGHT);
        let ingested = best_image::ingest_and_slice_page(&candidate, &cache_dir, None, max_tile_h)
            .map_err(|e| e.to_string())?;
        return Ok(AssetHandle {
            asset_id: ingested.asset_sha256,
            width: ingested.dims.width,
            height: ingested.dims.height,
            is_webtoon_strip: ingested.is_webtoon_strip,
            slice_count: ingested.tiles.len() as u32,
            local_path: chapter_id,
            texture_id: None,
        });
    }
    Err(format!(
        "Page asset not found locally for chapter `{chapter_id}` page {page_index}"
    ))
}

/// Phase 1 entrypoint — returns disk-cached GPU-safe webtoon slices within `[y_start, y_end]`.
pub fn request_webtoon_tiles(
    asset_id: String,
    y_start: u32,
    y_end: u32,
) -> Result<Vec<TileDescriptor>, String> {
    let cache_dir = PathBuf::from(runtime::health()?.cache_dir);
    let tile_dir = cache_dir.join("tiles").join(&asset_id);
    if !tile_dir.is_dir() {
        return Ok(Vec::new());
    }

    let mut paths: Vec<PathBuf> = std::fs::read_dir(&tile_dir)
        .map_err(|e| e.to_string())?
        .filter_map(|e| e.ok().map(|entry| entry.path()))
        .filter(|p| p.extension().and_then(|s| s.to_str()) == Some("png"))
        .collect();
    paths.sort();

    let mut out = Vec::new();
    let mut y_cursor = 0u32;
    for (idx, p) in paths.into_iter().enumerate() {
        let dims = best_image::probe_dimensions(&p).map_err(|e| e.to_string())?;
        let next_y = y_cursor.saturating_add(dims.height);
        if next_y >= y_start && y_cursor <= y_end {
            out.push(TileDescriptor {
                asset_id: asset_id.clone(),
                slice_index: idx as u32,
                y_offset_px: y_cursor,
                width_px: dims.width,
                height_px: dims.height,
                tile_path: p.to_string_lossy().into_owned(),
            });
        }
        y_cursor = next_y;
    }
    Ok(out)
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
