//! BEST Neural Engine — unified multilingual Manga/Manhwa/Manhua OCR,
//! detection, adaptive tiling, reading order, translation orchestration,
//! scheduler, and SQLite+FTS5 story context crate.

pub mod context;
pub mod detector;
pub mod error;
pub mod model_spec;
pub mod ocr;
pub mod reading_order;
pub mod scheduler;
pub mod segmenter;
pub mod tiling;
pub mod translation;

pub use context::{RetrievedContext, StoryContextStore};
pub use detector::{
    apply_nms, DetectedRegion, DetectionOptions, DetectorCapabilities, PixelRect, PreparedImage,
    RegionCategory, RtDetrV4Config, TextDetector,
};
pub use error::{EngineError, EngineResult, ProcessingIdentity};
pub use model_spec::{
    default_model_packs, sha256_hex, verify_sha256_bytes, ModelPack, ModelRole, ModelSpec,
    RuntimeKind, VerificationStatus,
};
pub use ocr::{
    detect_script_evidence, HayaiBackend, LanguageCode, OcrAlternative, OcrBackend,
    OcrCapabilities, OcrRequest, OcrResponse, OcrRouter, PpOcrCtcDecoder, RouteSelection,
    RoutingDecisionInput, RuntimeConfig, ScriptEvidence,
};
pub use reading_order::{ReadingOrderEngine, SourceReadingDirection};
pub use scheduler::{InferenceScheduler, JobPriority, MemoryMode, ScheduledJob};
pub use segmenter::{BubbleMask, BubblePopLetterbox, BubbleSegmenter};
pub use tiling::{AdaptiveTilingEngine, PageLayoutKind, TileWindow, TilingConfig};
pub use translation::{
    validate_region_mapping, CharacterVoice, CloudOcrProvider, CloudOcrRequest, CloudOcrResponse,
    CloudTranslationProvider, CloudTranslationRequest, CloudTranslationResponse,
    CloudVisionProvider, CloudVisionRequest, CloudVisionResponse, HonorificPolicy,
    MangaPromptBuilder, OrderedTextRegion, SfxPolicy, TranslatedRegion, TranslationBackend,
    TranslationBackendConfig, TranslationCapabilities, TranslationRequest, TranslationResponse,
    TranslationStyle,
};

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;

    #[test]
    fn rtdetr_coordinate_restoration_and_nms() {
        let cfg = RtDetrV4Config::default();
        let rect = cfg.restore_xyxy(160.0, 320.0, 480.0, 480.0, 1280, 1920);
        assert!((rect.x - 320.0).abs() < 0.01);
        assert!((rect.y - 960.0).abs() < 0.01);
        assert!((rect.w - 640.0).abs() < 0.01);
        assert!((rect.h - 480.0).abs() < 0.01);

        let kept = apply_nms(
            vec![
                DetectedRegion {
                    region_id: "r1".into(),
                    category: RegionCategory::TextInsideBubble,
                    rect,
                    confidence: 0.92,
                    polygon: None,
                    reading_order: None,
                    is_vertical: false,
                },
                DetectedRegion {
                    region_id: "r2_dup".into(),
                    category: RegionCategory::TextInsideBubble,
                    rect,
                    confidence: 0.70,
                    polygon: None,
                    reading_order: None,
                    is_vertical: false,
                },
            ],
            &DetectionOptions::default(),
        );
        assert_eq!(kept.len(), 1);
        assert_eq!(kept[0].region_id, "r1");
    }

    #[test]
    fn bubble_pop_letterbox_roundtrip() {
        let lb = BubblePopLetterbox::compute(1000, 2000);
        assert_eq!(lb.canvas_w, 768);
        assert_eq!(lb.canvas_h, 1024);
        assert_eq!(lb.resized_h, 1024);
        assert_eq!(lb.resized_w, 512);
        let (ox, oy) = lb.unpad_point(lb.pad_x as f32 + 256.0, 512.0, 1000, 2000);
        assert!((ox - 500.0).abs() < 1.5);
        assert!((oy - 1000.0).abs() < 1.5);
    }

    #[test]
    fn adaptive_tiling_deduplicates_overlap_without_merging_distinct_bubbles() {
        let cfg = TilingConfig::default();
        assert_eq!(AdaptiveTilingEngine::classify(800, 1200), PageLayoutKind::StandardManga);
        assert_eq!(AdaptiveTilingEngine::classify(1800, 1200), PageLayoutKind::DoubleSpread);
        assert_eq!(AdaptiveTilingEngine::classify(800, 4000), PageLayoutKind::TallWebtoon);

        let tiles = AdaptiveTilingEngine::plan(800, 4000, &cfg);
        assert!(tiles.len() >= 4);
        assert!(tiles[1].y < tiles[0].y + tiles[0].height);

        let r1 = AdaptiveTilingEngine::restore_region(
            DetectedRegion {
                region_id: "t0".into(),
                category: RegionCategory::TextInsideBubble,
                rect: PixelRect { x: 100.0, y: 1100.0, w: 120.0, h: 80.0 },
                confidence: 0.91,
                polygon: None,
                reading_order: None,
                is_vertical: false,
            },
            &tiles[0],
        );
        let r2_dup = DetectedRegion {
            region_id: "t1".into(),
            category: RegionCategory::TextInsideBubble,
            rect: PixelRect { x: 102.0, y: 1102.0, w: 118.0, h: 78.0 },
            confidence: 0.85,
            polygon: None,
            reading_order: None,
            is_vertical: false,
        };
        let r3_distinct = DetectedRegion {
            region_id: "t2".into(),
            category: RegionCategory::TextInsideBubble,
            rect: PixelRect { x: 450.0, y: 1100.0, w: 120.0, h: 80.0 },
            confidence: 0.88,
            polygon: None,
            reading_order: None,
            is_vertical: false,
        };
        let deduped = AdaptiveTilingEngine::deduplicate(vec![r1, r2_dup, r3_distinct], &cfg);
        assert_eq!(deduped.len(), 2);
    }

    #[test]
    fn reading_order_decouples_source_layout_from_arabic_target() {
        let mut regions = vec![
            DetectedRegion {
                region_id: "left".into(),
                category: RegionCategory::TextInsideBubble,
                rect: PixelRect { x: 50.0, y: 100.0, w: 100.0, h: 80.0 },
                confidence: 0.9,
                polygon: None,
                reading_order: None,
                is_vertical: true,
            },
            DetectedRegion {
                region_id: "right".into(),
                category: RegionCategory::TextInsideBubble,
                rect: PixelRect { x: 500.0, y: 105.0, w: 100.0, h: 80.0 },
                confidence: 0.9,
                polygon: None,
                reading_order: None,
                is_vertical: true,
            },
        ];
        ReadingOrderEngine::sort_regions(&mut regions, SourceReadingDirection::RightToLeft);
        assert_eq!(regions[0].region_id, "right");
        assert_eq!(regions[0].reading_order, Some(0));

        ReadingOrderEngine::sort_regions(&mut regions, SourceReadingDirection::LeftToRight);
        assert_eq!(regions[0].region_id, "left");
    }

    #[test]
    fn script_detection_router_and_ctc_decoder() {
        let single_han = detect_script_evidence("人");
        assert_eq!(single_han.resolve(LanguageCode::Unknown), LanguageCode::Unknown);
        assert_eq!(single_han.resolve(LanguageCode::Ja), LanguageCode::Ja);

        let ko = detect_script_evidence("안녕하세요");
        assert_eq!(ko.resolve(LanguageCode::Unknown), LanguageCode::Ko);

        let route = OcrRouter::select(&RoutingDecisionInput {
            chapter_language: LanguageCode::Ja,
            script_evidence: Some(detect_script_evidence("こんにちは")),
            user_override_backend: None,
            installed_backends: vec!["ppocr-v6-manga-rec-fp16".into(), "tiny-manga-ocr-small-int8".into()],
            previous_confidence: Some(0.40),
            low_memory_mode: true,
        })
        .expect("route");
        assert_eq!(route.backend_id, "tiny-manga-ocr-small-int8");
        assert_eq!(route.reason, "low_confidence_fallback");

        let dec = PpOcrCtcDecoder::from_dict_text("あ\nい\nう\n");
        let (txt, conf) = dec.decode_greedy(&[0, 1, 1, 0, 2, 3, 3], Some(&[0.9, 0.9, 0.8, 0.9, 0.8, 0.7, 0.6]));
        assert_eq!(txt, "あいう");
        assert!(conf.unwrap() > 0.7);
    }

    #[test]
    fn sha256_verification_and_translation_mapping_validation() {
        let ok_hash = sha256_hex(b"best-neural");
        assert!(verify_sha256_bytes("m1", b"best-neural", &ok_hash).is_ok());
        assert!(matches!(
            verify_sha256_bytes("m1", b"tampered", &ok_hash),
            Err(EngineError::ChecksumMismatch { .. })
        ));

        let inputs = vec![OrderedTextRegion {
            region_id: "r0".into(),
            source_text: "Hello".into(),
            is_sfx: false,
        }];
        let mut bad = BTreeMap::new();
        bad.insert("r99".into(), "مرحباً".into());
        assert!(matches!(
            validate_region_mapping(&inputs, &bad),
            Err(EngineError::InvalidMapping { .. })
        ));

        let mut good = BTreeMap::new();
        good.insert("r0".into(), "مرحباً".into());
        let ok = validate_region_mapping(&inputs, &good).expect("valid mapping");
        assert_eq!(ok[0].translated_text, "مرحباً");
    }

    #[test]
    fn sqlite_fts5_context_and_generation_scheduler() {
        let store = StoryContextStore::open_in_memory().expect("fts5 store");
        store.upsert_glossary("s1", "Akira", "أكيرا", "name", 10).unwrap();
        store
            .record_translation_memory("s1", "Hello friend", "أهلاً يا صديقي", "en", "ar", true, "qwen3.5", "rev1", 20)
            .unwrap();
        let ctx = store.retrieve("s1", Some("Hello"), 500).expect("retrieve");
        assert_eq!(ctx.glossary.get("Akira").map(String::as_str), Some("أكيرا"));
        assert_eq!(ctx.approved_memory.len(), 1);

        let mut sched = InferenceScheduler::new(MemoryMode::LowMemory, 512);
        let old = ProcessingIdentity::new("s1", "c1", "p1", 1, "v1");
        let fresh = ProcessingIdentity::new("s1", "c1", "p1", 2, "v1");
        sched
            .submit(ScheduledJob {
                identity: old.clone(),
                priority: JobPriority::CurrentVisiblePage,
                model_id: "det".into(),
                estimated_ram_mb: 128,
            })
            .unwrap();
        sched
            .submit(ScheduledJob {
                identity: fresh.clone(),
                priority: JobPriority::NextPage,
                model_id: "det".into(),
                estimated_ram_mb: 128,
            })
            .unwrap();
        assert!(!sched.allow_commit(&old));
        assert!(sched.allow_commit(&fresh));
        let popped = sched.pop_next().expect("fresh job");
        assert_eq!(popped.identity.generation_id, 2);
        assert!(sched.pop_next().is_none(), "stale job must be dropped");
    }
}
