use serde::{Deserialize, Serialize};

/// Opaque zero-copy handle referencing a content-addressed page image.
/// Raw multi-MB RGBA frames are NEVER copied across the FFI boundary.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct AssetHandle {
    pub asset_id: String,
    pub width: u32,
    pub height: u32,
    pub is_webtoon_strip: bool,
    pub slice_count: u32,
    pub local_path: String,
    pub texture_id: Option<i64>,
}

/// Disk-cached GPU-safe slice descriptor for tall webtoon strips.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TileDescriptor {
    pub asset_id: String,
    pub slice_index: u32,
    pub y_offset_px: u32,
    pub width_px: u32,
    pub height_px: u32,
    pub tile_path: String,
}

/// Explicit privacy scope required on every OCR / translation request.
/// Enforces Zero-Silent-Cloud-Fallback structurally.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum PrivacyScope {
    OnDeviceOnly,
    TextOnlyCloud {
        provider_id: String,
    },
    CropImageCloud {
        provider_id: String,
        max_edge_px: u32,
    },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TextRole {
    Dialogue,
    Narration,
    SoundEffect,
    FreeText,
    Title,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EraseTier {
    FlatFill,
    PlaneTelea,
    MaskedNeural,
    Declined,
}

/// Simplified balloon contour room in normalized `0.0..1.0` page coordinates.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct BalloonRoomPolygon {
    pub points_norm: Vec<(f32, f32)>,
    pub anchor_norm: (f32, f32),
    pub angle_deg: f32,
}

/// Live vector typography metadata rendered by Flutter's HarfBuzz/ParagraphBuilder.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TypesetBlock {
    pub block_id: String,
    pub reading_order: u32,
    pub role: TextRole,
    pub erase_tier: EraseTier,
    pub is_rtl: bool,
    pub source_text: String,
    pub translated_text: String,
    pub bbox_norm: [f32; 4],
    pub room: BalloonRoomPolygon,
    pub fill_argb: u32,
    pub stroke_argb: u32,
    pub stroke_ratio: f32,
    pub suggested_font_role: String,
    pub confidence: f32,
    pub locked: bool,
}

/// Hybrid overlay payload: tiny WebP erased-artwork micro-patch + live vector text block.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PageOverlayPatch {
    pub page_hash: String,
    pub patch_path: String,
    pub bbox_norm: [f32; 4],
    pub block: TypesetBlock,
    pub engine_id: String,
    pub series_memory_hash: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PageStatus {
    Translated,
    SkippedNoText,
    SkippedFiltered,
    Failed,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PauseReason {
    UserRequested,
    SevereThermal,
    BatterySaver,
    LowBatteryNoCharger,
    Offline,
    ReaderBusy,
    FatalAuth,
}

/// Streaming event emitted by Rust pipelines to Flutter Riverpod providers.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum PipelineEvent {
    StageStarted {
        page_hash: String,
        stage: String,
    },
    PatchReady {
        patch: Box<PageOverlayPatch>,
    },
    PageCompleted {
        page_hash: String,
        status: PageStatus,
        elapsed_ms: u32,
    },
    PageFailed {
        page_hash: String,
        code: u16,
        localized_reason: String,
        retryable: bool,
    },
    JobPaused {
        job_id: String,
        reason: PauseReason,
    },
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadProgressEvent {
    pub job_id: String,
    pub completed_bytes: u64,
    pub total_bytes: Option<u64>,
    pub state: String,
    pub error_message: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationRequest {
    pub chapter_id: String,
    pub page_hash: String,
    pub source_lang: String,
    pub target_lang: String,
    pub engine_id: String,
    pub privacy_scope: PrivacyScope,
    pub user_consented_cloud: bool,
    pub series_memory_hash: String,
}

/// Compile-time feature flags exposed to the Flutter shell.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct FeatureFlagsSnapshot {
    pub studio: bool,
    pub insights: bool,
    pub sync: bool,
    pub immersion: bool,
    pub novel: bool,
    pub night: bool,
}

impl FeatureFlagsSnapshot {
    pub const fn current() -> Self {
        Self {
            studio: cfg!(feature = "studio"),
            insights: cfg!(feature = "insights"),
            sync: cfg!(feature = "sync"),
            immersion: cfg!(feature = "immersion"),
            novel: cfg!(feature = "novel"),
            night: cfg!(feature = "night"),
        }
    }
}

/// Health snapshot reported by `best_ffi` to the Flutter shell and diagnostics ring buffer.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct HealthSnapshot {
    pub runtime_version: String,
    pub schema_major: u32,
    pub schema_minor: u32,
    pub wal_enabled: bool,
    pub table_count: usize,
    pub cache_dir: String,
    pub features: FeatureFlagsSnapshot,
}
