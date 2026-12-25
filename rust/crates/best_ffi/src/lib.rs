pub mod api;
pub mod c_api;
pub mod contracts;
pub mod diagnostics;
pub mod runtime;

pub use api::{
    health_snapshot, init_runtime, open_page_handle, request_webtoon_tiles, shutdown_runtime,
    start_page_translation, trim_memory, EventSink,
};
pub use contracts::{
    AssetHandle, BalloonRoomPolygon, DownloadProgressEvent, EraseTier, FeatureFlagsSnapshot,
    HealthSnapshot, PageOverlayPatch, PageStatus, PauseReason, PipelineEvent, PrivacyScope,
    TextRole, TileDescriptor, TranslationRequest, TypesetBlock,
};

#[cfg(test)]
mod tests {
    use super::*;

    struct NullSink;
    impl EventSink<PipelineEvent> for NullSink {
        fn add(&self, _event: PipelineEvent) -> Result<(), String> {
            Ok(())
        }
    }

    #[test]
    fn runtime_initializes_store_and_reports_health() {
        let dir = tempfile::tempdir().expect("tempdir");
        let db = dir.path().join("best_core.db");
        let cache = dir.path().join("cache");

        let snap = init_runtime(
            db.to_string_lossy().into_owned(),
            cache.to_string_lossy().into_owned(),
        )
        .expect("init runtime");

        assert_eq!(snap.schema_major, 1);
        assert_eq!(snap.schema_minor, 0);
        assert!(snap.wal_enabled);
        assert!(snap.table_count >= 26);

        let queried = health_snapshot().expect("health snapshot");
        assert_eq!(queried, snap);

        trim_memory(2).expect("trim memory");
        shutdown_runtime().expect("shutdown");
    }

    #[test]
    fn zero_silent_cloud_fallback_rejects_unconsented_cloud_request() {
        let sink = NullSink;
        let req = TranslationRequest {
            chapter_id: "ch1".to_string(),
            page_hash: "0".repeat(64),
            source_lang: "ja".to_string(),
            target_lang: "ar".to_string(),
            engine_id: "openai".to_string(),
            privacy_scope: PrivacyScope::TextOnlyCloud {
                provider_id: "openai".to_string(),
            },
            user_consented_cloud: false,
            series_memory_hash: "1".repeat(64),
        };
        let err = start_page_translation(req, &sink).expect_err("must reject unconsented cloud");
        assert!(err.contains("PrivacyGuardViolation"), "unexpected error: {err}");
    }

    #[test]
    fn zero_copy_contracts_roundtrip_json() {
        let handle = AssetHandle {
            asset_id: "a".repeat(64),
            width: 1080,
            height: 12000,
            is_webtoon_strip: true,
            slice_count: 6,
            local_path: "/data/cache/pages/aa.webp".to_string(),
            texture_id: Some(42),
        };
        let json = serde_json::to_string(&handle).expect("serialize handle");
        let parsed: AssetHandle = serde_json::from_str(&json).expect("deserialize handle");
        assert_eq!(parsed, handle);

        let patch = PageOverlayPatch {
            page_hash: "b".repeat(64),
            patch_path: "/data/cache/patches/bb.webp".to_string(),
            bbox_norm: [0.1, 0.2, 0.3, 0.15],
            block: TypesetBlock {
                block_id: "blk_1".to_string(),
                reading_order: 1,
                role: TextRole::Dialogue,
                erase_tier: EraseTier::FlatFill,
                is_rtl: true,
                source_text: "こんにちは".to_string(),
                translated_text: "مرحباً".to_string(),
                bbox_norm: [0.1, 0.2, 0.3, 0.15],
                room: BalloonRoomPolygon {
                    points_norm: vec![(0.1, 0.2), (0.4, 0.2), (0.4, 0.35), (0.1, 0.35)],
                    anchor_norm: (0.25, 0.275),
                    angle_deg: 0.0,
                },
                fill_argb: 0xFF111111,
                stroke_argb: 0xFFFFFFFF,
                stroke_ratio: 0.06,
                suggested_font_role: "dialogue".to_string(),
                confidence: 0.96,
                locked: false,
            },
            engine_id: "ppocr-v5".to_string(),
            series_memory_hash: "c".repeat(64),
        };
        let ev = PipelineEvent::PatchReady {
            patch: Box::new(patch),
        };
        let ev_json = serde_json::to_string(&ev).expect("serialize event");
        let ev_parsed: PipelineEvent = serde_json::from_str(&ev_json).expect("deserialize event");
        assert_eq!(ev_parsed, ev);
    }

    #[test]
    fn diagnostics_scrub_secrets_and_gap_analyzer_ignores_specials() {
        let scrubbed = diagnostics::scrub_secrets(
            "api_key=sk-1234567890abcdef Bearer secret_tok user=alice@example.com",
        );
        assert!(!scrubbed.contains("sk-1234567890abcdef"));
        assert!(!scrubbed.contains("secret_tok"));
        assert!(!scrubbed.contains("alice@example.com"));
        assert!(diagnostics::should_enter_safe_mode(2));
        assert!(!diagnostics::should_enter_safe_mode(1));

        let report = diagnostics::analyze_chapter_gaps(&["0", "1", "2", "2.5", "5"]);
        assert_eq!(report.missing_ranges, vec![(3, 4)]);
        assert_eq!(report.ignored_specials, 2);

        let cadence = diagnostics::median_release_cadence_secs(&[0, 604_800, 1_209_600]);
        assert_eq!(cadence, Some(604_800));
    }
}
