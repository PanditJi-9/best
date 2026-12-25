//! Real C-ABI entrypoints compiled into `libbest_ffi.so` for Android `dart:ffi`.
//!
//! Every function returning `*mut c_char` allocates a NUL-terminated UTF-8 JSON
//! string that the Dart caller **must** release via `best_ffi_free_string`.

use std::ffi::{CStr, CString};
use std::fs;
use std::os::raw::c_char;

use best_downloads::inspect_cbz_bytes;
use best_novel::parse_epub_bytes;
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
    to_c_string(format!("best_ffi/{} (13 crates)", env!("CARGO_PKG_VERSION")))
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn c_abi_version_gaps_and_scrub_roundtrip() {
        unsafe {
            let v_ptr = best_ffi_version();
            let v = CStr::from_ptr(v_ptr).to_str().unwrap().to_string();
            best_ffi_free_string(v_ptr);
            assert!(v.contains("best_ffi/"));

            let input = CString::new(r#"["0","1","2.5","4"]"#).unwrap();
            let gap_ptr = best_ffi_analyze_gaps(input.as_ptr());
            let gap_json = CStr::from_ptr(gap_ptr).to_str().unwrap().to_string();
            best_ffi_free_string(gap_ptr);
            assert!(gap_json.contains("\"missing_count\":2"));
            assert!(gap_json.contains("\"ignored_specials\":2"));

            let sec = CString::new("Bearer abcdefgh123456").unwrap();
            let scrubbed_ptr = best_ffi_scrub_secrets(sec.as_ptr());
            let scrubbed = CStr::from_ptr(scrubbed_ptr).to_str().unwrap().to_string();
            best_ffi_free_string(scrubbed_ptr);
            assert!(!scrubbed.contains("abcdefgh123456"));
        }
    }
}
