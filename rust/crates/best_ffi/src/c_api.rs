//! Real C-ABI entrypoints compiled into `libbest_ffi.so` for Android `dart:ffi`.
//!
//! Every function returning `*mut c_char` allocates a NUL-terminated UTF-8 JSON
//! string that the Dart caller **must** release via `best_ffi_free_string`.

use std::collections::BTreeMap;
use std::ffi::{CStr, CString};
use std::fs;
use std::os::raw::c_char;
use std::path::Path;

use best_downloads::inspect_cbz_bytes;
use best_neural::{
    detect_script_evidence, validate_region_mapping, AdaptiveTilingEngine, DetectedRegion,
    LanguageCode, MangaPromptBuilder, OrderedTextRegion, ReadingOrderEngine,
    SourceReadingDirection, StoryContextStore, TilingConfig, TranslationRequest,
};
use best_novel::parse_epub_bytes;
use serde::Deserialize;
use serde_json::json;

use crate::{api, diagnostics};

fn to_c_string(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| CString::new("{\"ok\":false,\"error\":\"interior nul\"}").unwrap())
        .into_raw()
}

unsafe fn read_c_str(ptr: *const c_char) -> Result<String, String> {
    if ptr.is_null() {
        return Err("null pointer".to_string());
    }
    CStr::from_ptr(ptr)
        .to_str()
        .map(|s| s.to_string())
        .map_err(|e| format!("invalid utf-8: {e}"))
}

/// Frees a `*mut c_char` previously returned by any `best_ffi_*` function.
///
/// # Safety
/// `ptr` must be null or a pointer returned by a `best_ffi_*` function that has
/// not yet been freed.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        drop(CString::from_raw(ptr));
    }
}

/// Returns the compiled Rust core version banner as a C string.
#[no_mangle]
pub extern "C" fn best_ffi_version() -> *mut c_char {
    to_c_string(format!(
        "best_ffi/{} (14 crates, neural)",
        env!("CARGO_PKG_VERSION")
    ))
}

/// Initializes the Rust `best_store` SQLite WAL runtime at `db_path`/`cache_dir`.
///
/// # Safety
/// Both pointers must be valid NUL-terminated UTF-8 C strings.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_init_store(
    db_path: *const c_char,
    cache_dir: *const c_char,
) -> *mut c_char {
    let result = (|| -> Result<String, String> {
        let db = read_c_str(db_path)?;
        let cache = read_c_str(cache_dir)?;
        let snap = api::init_runtime(db, cache)?;
        serde_json::to_string(&json!({ "ok": true, "health": snap }))
            .map_err(|e| e.to_string())
    })();
    match result {
        Ok(s) => to_c_string(s),
        Err(e) => to_c_string(json!({ "ok": false, "error": e }).to_string()),
    }
}

/// Analyzes chapter numbering gaps from a JSON array of chapter number strings
/// (respecting `.5` specials and `0` prologues).
///
/// # Safety
/// `labels_json` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_analyze_gaps(labels_json: *const c_char) -> *mut c_char {
    let result = (|| -> Result<String, String> {
        let raw = read_c_str(labels_json)?;
        let labels: Vec<String> = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        let refs: Vec<&str> = labels.iter().map(String::as_str).collect();
        let report = diagnostics::analyze_chapter_gaps(&refs);
        let missing_count: u32 = report
            .missing_ranges
            .iter()
            .map(|(s, e)| e.saturating_sub(*s) + 1)
            .sum();
        Ok(json!({
            "ok": true,
            "missing_ranges": report.missing_ranges,
            "missing_count": missing_count,
            "ignored_specials": report.ignored_specials,
        })
        .to_string())
    })();
    match result {
        Ok(s) => to_c_string(s),
        Err(e) => to_c_string(json!({ "ok": false, "error": e }).to_string()),
    }
}

/// Computes median release cadence in seconds from a JSON array of epoch seconds.
///
/// # Safety
/// `timestamps_json` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_median_cadence(timestamps_json: *const c_char) -> *mut c_char {
    let result = (|| -> Result<String, String> {
        let raw = read_c_str(timestamps_json)?;
        let ts: Vec<i64> = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        let cadence = diagnostics::median_release_cadence_secs(&ts);
        Ok(json!({ "ok": true, "median_seconds": cadence }).to_string())
    })();
    match result {
        Ok(s) => to_c_string(s),
        Err(e) => to_c_string(json!({ "ok": false, "error": e }).to_string()),
    }
}

/// Scrubs API keys, bearer tokens, and emails from a diagnostics log string.
///
/// # Safety
/// `input` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_scrub_secrets(input: *const c_char) -> *mut c_char {
    match read_c_str(input) {
        Ok(s) => to_c_string(diagnostics::scrub_secrets(&s)),
        Err(_) => to_c_string(String::new()),
    }
}

/// Inspects a local CBZ/ZIP archive at `path` (zip-slip safe + natural sorting + `ComicInfo.xml`).
///
/// # Safety
/// `path` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_inspect_cbz(path: *const c_char) -> *mut c_char {
    let result = (|| -> Result<String, String> {
        let file_path = read_c_str(path)?;
        let bytes = fs::read(&file_path).map_err(|e| format!("read failed: {e}"))?;
        let info = inspect_cbz_bytes(&bytes).map_err(|e| e.to_string())?;
        Ok(json!({
            "ok": true,
            "page_count": info.page_entries.len(),
            "pages": info.page_entries,
            "skipped_junk": info.skipped_junk,
            "series": info.comic_info.as_ref().and_then(|c| c.series.clone()),
            "number": info.comic_info.as_ref().and_then(|c| c.number.clone()),
            "writer": info.comic_info.as_ref().and_then(|c| c.writer.clone()),
        })
        .to_string())
    })();
    match result {
        Ok(s) => to_c_string(s),
        Err(e) => to_c_string(json!({ "ok": false, "error": e }).to_string()),
    }
}

/// Parses a local EPUB archive at `path` into ordered chapters + RTL/LTR metadata.
///
/// # Safety
/// `path` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_parse_epub(path: *const c_char) -> *mut c_char {
    let result = (|| -> Result<String, String> {
        let file_path = read_c_str(path)?;
        let bytes = fs::read(&file_path).map_err(|e| format!("read failed: {e}"))?;
        let vol = parse_epub_bytes(&bytes).map_err(|e| e.to_string())?;
        Ok(json!({
            "ok": true,
            "title": vol.title,
            "author": vol.author,
            "language": vol.language,
            "is_rtl": vol.is_rtl,
            "chapters": vol.chapters,
        })
        .to_string())
    })();
    match result {
        Ok(s) => to_c_string(s),
        Err(e) => to_c_string(json!({ "ok": false, "error": e }).to_string()),
    }
}

#[derive(Deserialize)]
struct PlanTilesRequest {
    width: u32,
    height: u32,
    #[serde(default)]
    config: Option<TilingConfig>,
}

#[derive(Deserialize)]
struct SortOrderRequest {
    regions: Vec<DetectedRegion>,
    direction: SourceReadingDirection,
}

#[derive(Deserialize)]
struct ResolveScriptRequest {
    text: String,
    #[serde(default)]
    hint: Option<String>,
}

#[derive(Deserialize)]
struct ValidateTranslationRequest {
    input_regions: Vec<OrderedTextRegion>,
    output_map: BTreeMap<String, String>,
}

fn default_glossary_category() -> String {
    "term".to_string()
}

#[derive(Deserialize)]
struct ContextUpsertRequest {
    db_path: String,
    series_id: String,
    source_term: String,
    target_term: String,
    #[serde(default = "default_glossary_category")]
    category: String,
    now_sec: i64,
}

#[derive(Deserialize)]
struct ContextQueryRequest {
    db_path: String,
    series_id: String,
    #[serde(default)]
    query: Option<String>,
    max_chars: usize,
}

fn json_err(e: impl std::fmt::Display) -> *mut c_char {
    to_c_string(json!({ "ok": false, "error": e.to_string() }).to_string())
}

/// Plans adaptive overlapping `TileWindow[]` for a manga/spread/webtoon page from
/// `{width, height, config?}`.
///
/// # Safety
/// `json_ptr` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_neural_plan_tiles(json_ptr: *const c_char) -> *mut c_char {
    let result = (|| -> Result<String, String> {
        let raw = read_c_str(json_ptr)?;
        let req: PlanTilesRequest = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        let cfg = req.config.unwrap_or_default();
        let layout = AdaptiveTilingEngine::classify(req.width, req.height);
        let tiles = AdaptiveTilingEngine::plan(req.width, req.height, &cfg);
        Ok(json!({
            "ok": true,
            "layout": layout,
            "tiles": tiles,
        })
        .to_string())
    })();
    match result {
        Ok(s) => to_c_string(s),
        Err(e) => json_err(e),
    }
}

/// Deterministically sorts detected regions and writes `reading_order` indices from
/// `{regions, direction}` without coupling source panel order to target RTL direction.
///
/// # Safety
/// `json_ptr` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_neural_sort_order(json_ptr: *const c_char) -> *mut c_char {
    let result = (|| -> Result<String, String> {
        let raw = read_c_str(json_ptr)?;
        let mut req: SortOrderRequest = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        ReadingOrderEngine::sort_regions(&mut req.regions, req.direction);
        Ok(json!({
            "ok": true,
            "regions": req.regions,
        })
        .to_string())
    })();
    match result {
        Ok(s) => to_c_string(s),
        Err(e) => json_err(e),
    }
}

/// Analyzes Unicode script counts and resolves language code from `{text, hint?}`.
///
/// # Safety
/// `json_ptr` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_neural_resolve_script(json_ptr: *const c_char) -> *mut c_char {
    let result = (|| -> Result<String, String> {
        let raw = read_c_str(json_ptr)?;
        let req: ResolveScriptRequest = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        let hint_lang = req
            .hint
            .as_deref()
            .map(LanguageCode::from_hint)
            .unwrap_or(LanguageCode::Unknown);
        let evidence = detect_script_evidence(&req.text);
        let resolved = evidence.resolve(hint_lang);
        Ok(json!({
            "ok": true,
            "evidence": evidence,
            "resolved_language": resolved.as_str(),
            "resolved_code": resolved,
        })
        .to_string())
    })();
    match result {
        Ok(s) => to_c_string(s),
        Err(e) => json_err(e),
    }
}

/// Strictly validates that `{input_regions, output_map}` preserves every input `region_id`
/// with no fabricated or dropped IDs.
///
/// # Safety
/// `json_ptr` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_neural_validate_translation(
    json_ptr: *const c_char,
) -> *mut c_char {
    let result = (|| -> Result<String, String> {
        let raw = read_c_str(json_ptr)?;
        let req: ValidateTranslationRequest =
            serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        let regions =
            validate_region_mapping(&req.input_regions, &req.output_map).map_err(|e| e.to_string())?;
        Ok(json!({
            "ok": true,
            "regions": regions,
        })
        .to_string())
    })();
    match result {
        Ok(s) => to_c_string(s),
        Err(e) => json_err(e),
    }
}

/// Builds deterministic `{system_prompt, user_prompt}` from a `TranslationRequest` JSON object.
///
/// # Safety
/// `json_ptr` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_neural_build_prompt(json_ptr: *const c_char) -> *mut c_char {
    let result = (|| -> Result<String, String> {
        let raw = read_c_str(json_ptr)?;
        let req: TranslationRequest = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        let system_prompt = MangaPromptBuilder::build_system_prompt(
            req.style,
            req.honorific_policy,
            req.sfx_policy,
            req.target_lang,
        );
        let user_prompt = MangaPromptBuilder::build_user_prompt(&req);
        Ok(json!({
            "ok": true,
            "system_prompt": system_prompt,
            "user_prompt": user_prompt,
        })
        .to_string())
    })();
    match result {
        Ok(s) => to_c_string(s),
        Err(e) => json_err(e),
    }
}

/// Upserts a user-locked glossary entry into SQLite+FTS5 `StoryContextStore` from
/// `{db_path, series_id, source_term, target_term, category?, now_sec}`.
///
/// # Safety
/// `json_ptr` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_neural_context_upsert(json_ptr: *const c_char) -> *mut c_char {
    let result = (|| -> Result<String, String> {
        let raw = read_c_str(json_ptr)?;
        let req: ContextUpsertRequest = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        if req.db_path.trim().is_empty() {
            return Err("db_path must not be empty".to_string());
        }
        let store = StoryContextStore::open(Path::new(&req.db_path)).map_err(|e| e.to_string())?;
        store
            .upsert_glossary(
                &req.series_id,
                &req.source_term,
                &req.target_term,
                &req.category,
                req.now_sec,
            )
            .map_err(|e| e.to_string())?;
        Ok(json!({ "ok": true }).to_string())
    })();
    match result {
        Ok(s) => to_c_string(s),
        Err(e) => json_err(e),
    }
}

/// Queries series context under a strict character budget from SQLite+FTS5 `StoryContextStore`
/// using `{db_path, series_id, query?, max_chars}`.
///
/// # Safety
/// `json_ptr` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn best_ffi_neural_context_query(json_ptr: *const c_char) -> *mut c_char {
    let result = (|| -> Result<String, String> {
        let raw = read_c_str(json_ptr)?;
        let req: ContextQueryRequest = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        if req.db_path.trim().is_empty() {
            return Err("db_path must not be empty".to_string());
        }
        let store = StoryContextStore::open(Path::new(&req.db_path)).map_err(|e| e.to_string())?;
        let context = store
            .retrieve(&req.series_id, req.query.as_deref(), req.max_chars)
            .map_err(|e| e.to_string())?;
        Ok(json!({
            "ok": true,
            "context": context,
        })
        .to_string())
    })();
    match result {
        Ok(s) => to_c_string(s),
        Err(e) => json_err(e),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    unsafe fn call_and_free(
        f: unsafe extern "C" fn(*const c_char) -> *mut c_char,
        input: &str,
    ) -> Value {
        let c_in = CString::new(input).unwrap();
        let ptr = f(c_in.as_ptr());
        assert!(!ptr.is_null());
        let raw = CStr::from_ptr(ptr).to_str().unwrap().to_string();
        best_ffi_free_string(ptr);
        serde_json::from_str(&raw).unwrap_or_else(|e| panic!("invalid json `{raw}`: {e}"))
    }

    #[test]
    fn c_abi_version_gaps_and_scrub_roundtrip() {
        unsafe {
            let v_ptr = best_ffi_version();
            let v = CStr::from_ptr(v_ptr).to_str().unwrap().to_string();
            best_ffi_free_string(v_ptr);
            assert_eq!(v, format!("best_ffi/{} (14 crates, neural)", env!("CARGO_PKG_VERSION")));

            let gap = call_and_free(best_ffi_analyze_gaps, r#"["0","1","2.5","4"]"#);
            assert_eq!(gap["ok"], true);
            assert_eq!(gap["missing_count"], 2);
            assert_eq!(gap["ignored_specials"], 2);

            let sec = CString::new("Bearer abcdefgh123456").unwrap();
            let scrubbed_ptr = best_ffi_scrub_secrets(sec.as_ptr());
            let scrubbed = CStr::from_ptr(scrubbed_ptr).to_str().unwrap().to_string();
            best_ffi_free_string(scrubbed_ptr);
            assert!(!scrubbed.contains("abcdefgh123456"));
        }
    }

    #[test]
    fn c_abi_neural_plan_tiles_and_sort_order() {
        unsafe {
            let tiles = call_and_free(best_ffi_neural_plan_tiles, r#"{"width":800,"height":4000}"#);
            assert_eq!(tiles["ok"], true);
            assert_eq!(tiles["layout"], "TallWebtoon");
            assert!(tiles["tiles"].as_array().unwrap().len() >= 4);

            let sorted = call_and_free(
                best_ffi_neural_sort_order,
                &json!({
                    "direction": "right_to_left",
                    "regions": [
                        {
                            "region_id": "left",
                            "category": "text_inside_bubble",
                            "rect": { "x": 50.0, "y": 100.0, "w": 100.0, "h": 80.0 },
                            "confidence": 0.9,
                            "is_vertical": true
                        },
                        {
                            "region_id": "right",
                            "category": "text_inside_bubble",
                            "rect": { "x": 500.0, "y": 105.0, "w": 100.0, "h": 80.0 },
                            "confidence": 0.9,
                            "is_vertical": true
                        }
                    ]
                })
                .to_string(),
            );
            assert_eq!(sorted["ok"], true);
            assert_eq!(sorted["regions"][0]["region_id"], "right");
            assert_eq!(sorted["regions"][0]["reading_order"], 0);
            assert_eq!(sorted["regions"][1]["region_id"], "left");
            assert_eq!(sorted["regions"][1]["reading_order"], 1);

            let null_ptr = best_ffi_neural_plan_tiles(std::ptr::null());
            let null_raw = CStr::from_ptr(null_ptr).to_str().unwrap().to_string();
            best_ffi_free_string(null_ptr);
            let null_val: Value = serde_json::from_str(&null_raw).unwrap();
            assert_eq!(null_val["ok"], false);
        }
    }

    #[test]
    fn c_abi_neural_script_validation_and_prompt() {
        unsafe {
            let ko = call_and_free(
                best_ffi_neural_resolve_script,
                r#"{"text":"안녕하세요","hint":"ja"}"#,
            );
            assert_eq!(ko["ok"], true);
            assert_eq!(ko["resolved_language"], "ko");
            assert_eq!(ko["evidence"]["hangul_count"], 5);

            let ambig = call_and_free(best_ffi_neural_resolve_script, r#"{"text":"人","hint":"ja"}"#);
            assert_eq!(ambig["ok"], true);
            assert_eq!(ambig["resolved_language"], "ja");

            let bad = call_and_free(
                best_ffi_neural_validate_translation,
                &json!({
                    "input_regions": [{ "region_id": "r0", "source_text": "Hi", "is_sfx": false }],
                    "output_map": { "r99": "مرحبا" }
                })
                .to_string(),
            );
            assert_eq!(bad["ok"], false);
            assert!(bad["error"].as_str().unwrap().contains("r99"));

            let good = call_and_free(
                best_ffi_neural_validate_translation,
                &json!({
                    "input_regions": [{ "region_id": "r0", "source_text": "Hi", "is_sfx": false }],
                    "output_map": { "r0": " مرحباً " }
                })
                .to_string(),
            );
            assert_eq!(good["ok"], true);
            assert_eq!(good["regions"][0]["translated_text"], "مرحباً");

            let prompt = call_and_free(
                best_ffi_neural_build_prompt,
                &json!({
                    "source_lang": "ja",
                    "target_lang": "ar",
                    "regions": [{ "region_id": "r0", "source_text": "こんにちは", "is_sfx": false }],
                    "story_context": "Two friends meet after school.",
                    "glossary": { "Akira": "أكيرا" },
                    "characters": [{ "name": "Akira", "arabic_name": "أكيرا", "speaking_style": "polite" }],
                    "previous_dialogue": [],
                    "style": "simplified_arabic",
                    "honorific_policy": "preserve",
                    "sfx_policy": "translate_inline",
                    "max_context_chars": 1024
                })
                .to_string(),
            );
            assert_eq!(prompt["ok"], true);
            assert!(prompt["system_prompt"].as_str().unwrap().contains("region_id"));
            assert!(prompt["user_prompt"].as_str().unwrap().contains("Akira => أكيرا"));
        }
    }

    #[test]
    fn c_abi_neural_context_upsert_and_query() {
        let dir = tempfile::tempdir().unwrap();
        let db_path = dir.path().join("story_ctx.sqlite");
        let db_str = db_path.to_str().unwrap();

        unsafe {
            let empty_err = call_and_free(
                best_ffi_neural_context_upsert,
                &json!({
                    "db_path": "",
                    "series_id": "s1",
                    "source_term": "Akira",
                    "target_term": "أكيرا",
                    "now_sec": 100
                })
                .to_string(),
            );
            assert_eq!(empty_err["ok"], false);

            let upsert = call_and_free(
                best_ffi_neural_context_upsert,
                &json!({
                    "db_path": db_str,
                    "series_id": "s1",
                    "source_term": "Akira",
                    "target_term": "أكيرا",
                    "category": "name",
                    "now_sec": 100
                })
                .to_string(),
            );
            assert_eq!(upsert["ok"], true);

            // Seed FTS5 translation memory and verify punctuated query does not fail.
            let store = StoryContextStore::open(&db_path).unwrap();
            store
                .record_translation_memory(
                    "s1",
                    "Hello friend?",
                    "أهلاً يا صديقي؟",
                    "en",
                    "ar",
                    true,
                    "qwen3.5",
                    "rev1",
                    120,
                )
                .unwrap();
            drop(store);

            let queried = call_and_free(
                best_ffi_neural_context_query,
                &json!({
                    "db_path": db_str,
                    "series_id": "s1",
                    "query": "Hello?",
                    "max_chars": 500
                })
                .to_string(),
            );
            assert_eq!(queried["ok"], true);
            assert_eq!(queried["context"]["glossary"]["Akira"], "أكيرا");
            assert_eq!(queried["context"]["approved_memory"][0][0], "Hello friend?");
            assert_eq!(queried["context"]["approved_memory"][0][1], "أهلاً يا صديقي؟");
        }
    }
}
