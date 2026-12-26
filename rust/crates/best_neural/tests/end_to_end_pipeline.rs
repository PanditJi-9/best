use std::collections::BTreeMap;

use best_neural::{
    apply_nms, detect_script_evidence, validate_region_mapping, AdaptiveTilingEngine,
    DetectedRegion, DetectionOptions, HonorificPolicy, InferenceScheduler, JobPriority,
    LanguageCode, MangaPromptBuilder, MemoryMode, OcrRouter, OrderedTextRegion, PageLayoutKind,
    PixelRect, ProcessingIdentity, ReadingOrderEngine, RegionCategory, RoutingDecisionInput,
    RtDetrV4Config, ScheduledJob, SfxPolicy, SourceReadingDirection, StoryContextStore,
    TilingConfig, TranslationRequest, TranslationStyle,
};
use tempfile::tempdir;

#[test]
fn end_to_end_webtoon_neural_pipeline() {
    // 1. Adaptive webtoon tiling for a tall strip (800 x 3600).
    let page_w = 800;
    let page_h = 3600;
    assert_eq!(
        AdaptiveTilingEngine::classify(page_w, page_h),
        PageLayoutKind::TallWebtoon
    );
    let tiling_cfg = TilingConfig::default();
    let tiles = AdaptiveTilingEngine::plan(page_w, page_h, &tiling_cfg);
    assert!(tiles.len() >= 3);
    assert!(tiles[0].visible_priority);

    // 2. RT-DETR coordinate restoration + per-tile NMS.
    let det_cfg = RtDetrV4Config::default();
    let t0_rect_a = det_cfg.restore_xyxy(80.0, 120.0, 320.0, 220.0, tiles[0].width, tiles[0].height);
    let t0_rect_b = det_cfg.restore_xyxy(82.0, 122.0, 318.0, 218.0, tiles[0].width, tiles[0].height);
    let tile0_regions = apply_nms(
        vec![
            DetectedRegion {
                region_id: "r_top_right".into(),
                category: RegionCategory::TextInsideBubble,
                rect: t0_rect_a,
                confidence: 0.94,
                polygon: None,
                reading_order: None,
                is_vertical: false,
            },
            DetectedRegion {
                region_id: "r_top_right_nms_dup".into(),
                category: RegionCategory::TextInsideBubble,
                rect: t0_rect_b,
                confidence: 0.62,
                polygon: None,
                reading_order: None,
                is_vertical: false,
            },
        ],
        &DetectionOptions::default(),
    );
    assert_eq!(tile0_regions.len(), 1);
    assert_eq!(tile0_regions[0].region_id, "r_top_right");

    // 3. Cross-tile overlap restoration & deduplication.
    let seam_from_t0 = AdaptiveTilingEngine::restore_region(
        DetectedRegion {
            region_id: "seam_t0".into(),
            category: RegionCategory::TextInsideBubble,
            rect: PixelRect {
                x: 420.0,
                y: (tiles[0].height - 160) as f32,
                w: 220.0,
                h: 90.0,
            },
            confidence: 0.91,
            polygon: None,
            reading_order: None,
            is_vertical: false,
        },
        &tiles[0],
    );
    let seam_local_y = seam_from_t0.rect.y - tiles[1].y as f32;
    let seam_from_t1_dup = AdaptiveTilingEngine::restore_region(
        DetectedRegion {
            region_id: "seam_t1_dup".into(),
            category: RegionCategory::TextInsideBubble,
            rect: PixelRect {
                x: 422.0,
                y: seam_local_y + 2.0,
                w: 218.0,
                h: 88.0,
            },
            confidence: 0.80,
            polygon: None,
            reading_order: None,
            is_vertical: false,
        },
        &tiles[1],
    );
    let mut regions = AdaptiveTilingEngine::deduplicate(
        vec![
            AdaptiveTilingEngine::restore_region(tile0_regions[0].clone(), &tiles[0]),
            seam_from_t0,
            seam_from_t1_dup,
        ],
        &tiling_cfg,
    );
    assert_eq!(regions.len(), 2, "cross-tile duplicate must collapse to 1");

    // 4. Script-aware reading order (vertical scroll).
    ReadingOrderEngine::sort_regions(&mut regions, SourceReadingDirection::VerticalScroll);
    assert_eq!(regions[0].region_id, "r_top_right");
    assert_eq!(regions[0].reading_order, Some(0));
    assert_eq!(regions[1].region_id, "seam_t0");
    assert_eq!(regions[1].reading_order, Some(1));

    // 5. Unicode script resolution & OCR routing.
    let evidence = detect_script_evidence("안녕하세요");
    assert_eq!(evidence.resolve(LanguageCode::Unknown), LanguageCode::Ko);
    let route = OcrRouter::select(&RoutingDecisionInput {
        chapter_language: LanguageCode::Ko,
        script_evidence: Some(evidence),
        user_override_backend: None,
        installed_backends: vec!["ppocr-v5-ko-rec".into(), "ppocr-v5-en-rec".into()],
        previous_confidence: None,
        low_memory_mode: false,
    })
    .expect("OCR route for Korean");
    assert_eq!(route.backend_id, "ppocr-v5-ko-rec");

    // 6. On-disk WAL SQLite+FTS5 StoryContextStore.
    let dir = tempdir().expect("tempdir");
    let db_path = dir.path().join("story_context.db");
    let store = StoryContextStore::open(&db_path).expect("open on-disk WAL store");
    store
        .upsert_glossary("series-1", "Jinwoo", "جينوو", "name", 100)
        .expect("upsert glossary");
    store
        .record_translation_memory(
            "series-1",
            "Wait for me",
            "انتظرني",
            "en",
            "ar",
            true,
            "qwen3.5",
            "rev-1",
            101,
        )
        .expect("record TM");
    let retrieved = store
        .retrieve("series-1", Some("Wait"), 800)
        .expect("retrieve context");
    assert_eq!(retrieved.glossary.get("Jinwoo").map(String::as_str), Some("جينوو"));
    assert_eq!(retrieved.approved_memory.len(), 1);
    assert!(retrieved.used_chars <= 800);

    // 7. Manga prompt builder.
    let input_regions = vec![
        OrderedTextRegion {
            region_id: regions[0].region_id.clone(),
            source_text: "Wait for me".into(),
            is_sfx: false,
        },
        OrderedTextRegion {
            region_id: regions[1].region_id.clone(),
            source_text: "Jinwoo!".into(),
            is_sfx: false,
        },
    ];
    let req = TranslationRequest {
        source_lang: LanguageCode::En,
        target_lang: LanguageCode::Ar,
        regions: input_regions.clone(),
        story_context: retrieved.summary_snippet,
        glossary: retrieved.glossary,
        characters: vec![],
        previous_dialogue: vec![],
        style: TranslationStyle::SimplifiedArabic,
        honorific_policy: HonorificPolicy::Preserve,
        sfx_policy: SfxPolicy::TranslateInline,
        max_context_chars: 1024,
    };
    let sys_prompt = MangaPromptBuilder::build_system_prompt(
        req.style,
        req.honorific_policy,
        req.sfx_policy,
        req.target_lang,
    );
    let user_prompt = MangaPromptBuilder::build_user_prompt(&req);
    assert!(sys_prompt.contains("region_id"));
    assert!(user_prompt.contains("Jinwoo => جينوو"));
    assert!(user_prompt.contains("r_top_right"));

    // 8. Strict region_id validation.
    let mut bad_output = BTreeMap::new();
    bad_output.insert("r_top_right".into(), "انتظرني".into());
    bad_output.insert("invented_id".into(), "مختلق".into());
    assert!(validate_region_mapping(&input_regions, &bad_output).is_err());

    let mut good_output = BTreeMap::new();
    good_output.insert("r_top_right".into(), "انتظرني".into());
    good_output.insert("seam_t0".into(), "جينوو!".into());
    let validated = validate_region_mapping(&input_regions, &good_output).expect("valid map");
    assert_eq!(validated.len(), 2);
    assert_eq!(validated[0].translated_text, "انتظرني");
    assert_eq!(validated[1].translated_text, "جينوو!");

    // 9. Generation-ID scheduler cancellation.
    let mut scheduler = InferenceScheduler::new(MemoryMode::LowMemory, 512);
    let stale_id = ProcessingIdentity::new("series-1", "ch-1", "p-1", 1, "rev-1");
    let fresh_id = ProcessingIdentity::new("series-1", "ch-1", "p-1", 2, "rev-1");
    scheduler
        .submit(ScheduledJob {
            identity: stale_id.clone(),
            priority: JobPriority::CurrentVisiblePage,
            model_id: "ogkalu-rtdetr-v4s-int8".into(),
            estimated_ram_mb: 128,
        })
        .expect("submit stale");
    scheduler
        .submit(ScheduledJob {
            identity: fresh_id.clone(),
            priority: JobPriority::NextPage,
            model_id: "ogkalu-rtdetr-v4s-int8".into(),
            estimated_ram_mb: 128,
        })
        .expect("submit fresh");
    assert!(!scheduler.allow_commit(&stale_id));
    assert!(scheduler.allow_commit(&fresh_id));
    let popped = scheduler.pop_next().expect("pop fresh");
    assert_eq!(popped.identity.generation_id, 2);
    assert!(scheduler.pop_next().is_none(), "stale job must be cancelled");
}
