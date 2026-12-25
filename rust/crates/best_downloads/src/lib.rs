pub mod cache;
pub mod error;
pub mod importer;
pub mod queue;

pub use cache::{
    atomic_write_verified, enforce_free_space_reserve, promote_cached_pages, storage_summary,
    verify_sha256, StorageSummary, COVER_CACHE_TTL_SECS, DEFAULT_CACHE_LIMIT_BYTES,
    MIN_FREE_SPACE_RESERVE_BYTES, PAGE_CACHE_TTL_SECS,
};
pub use error::{DownloadError, Result};
pub use importer::{
    inspect_cbz_bytes, natural_cmp, parse_comic_info_xml, sniff_magic_format,
    validate_safe_archive_path, ComicInfo, InspectedArchive, SniffedFormat, MAX_ARCHIVE_BYTES,
    MAX_ARCHIVE_ENTRY_BYTES, MAX_EXPANSION_RATIO,
};
pub use queue::{
    enqueue_download_job, list_download_jobs, set_download_job_state, DownloadJobRecord, JobState,
    DEFAULT_CONCURRENT_PAGES, DEFAULT_CONCURRENT_SOURCES,
};

#[cfg(test)]
mod tests {
    use super::*;
    use best_store::{AssetKind, NewAsset, Store};
    use std::io::Write;
    use zip::write::SimpleFileOptions;
    use zip::ZipWriter;

    fn make_cbz(entries: &[(&str, &[u8])]) -> Vec<u8> {
        let mut buf = Vec::new();
        {
            let mut zip = ZipWriter::new(std::io::Cursor::new(&mut buf));
            for (name, data) in entries {
                zip.start_file(*name, SimpleFileOptions::default())
                    .expect("start file");
                zip.write_all(data).expect("write data");
            }
            zip.finish().expect("finish zip");
        }
        buf
    }

    #[test]
    fn rejects_zip_slip_paths() {
        assert!(validate_safe_archive_path("../evil.png").is_err());
        assert!(validate_safe_archive_path("sub/../../evil.png").is_err());
        assert!(validate_safe_archive_path("/etc/passwd").is_err());
        assert!(validate_safe_archive_path("chapter1/001.png").is_ok());
    }

    #[test]
    fn natural_sorting_handles_latin_and_arabic_digits() {
        let mut names = vec!["page10.png", "page2.png", "page1.png"];
        names.sort_by(|a, b| natural_cmp(a, b));
        assert_eq!(names, vec!["page1.png", "page2.png", "page10.png"]);

        let mut ar_names = vec!["الفصل ١٠.png", "الفصل ٢.png", "الفصل ١.png"];
        ar_names.sort_by(|a, b| natural_cmp(a, b));
        assert_eq!(ar_names, vec!["الفصل ١.png", "الفصل ٢.png", "الفصل ١٠.png"]);
    }

    #[test]
    fn inspects_cbz_and_parses_comic_info() {
        let xml = br#"<ComicInfo><Series>Solo Hero</Series><Number>12.5</Number><Writer>Author A</Writer></ComicInfo>"#;
        let bytes = make_cbz(&[
            ("page10.png", b"img10"),
            ("page2.png", b"img2"),
            ("ComicInfo.xml", xml),
            ("__MACOSX/junk.png", b"junk"),
        ]);

        let info = inspect_cbz_bytes(&bytes).expect("inspect cbz");
        assert_eq!(info.page_entries, vec!["page2.png", "page10.png"]);
        assert_eq!(info.skipped_junk, 1);
        let ci = info.comic_info.expect("comic info");
        assert_eq!(ci.series.as_deref(), Some("Solo Hero"));
        assert_eq!(ci.number.as_deref(), Some("12.5"));
    }

    #[test]
    fn rejects_checksum_mismatch_and_low_disk_space() {
        assert!(verify_sha256(b"hello", "0".repeat(64).as_str()).is_err());
        assert!(enforce_free_space_reserve(10 * 1024 * 1024).is_err());
        assert!(enforce_free_space_reserve(MIN_FREE_SPACE_RESERVE_BYTES).is_ok());
    }

    #[test]
    fn zero_copy_promotion_and_queue_persistence() {
        let store = Store::open_in_memory().expect("store");
        let h = "1".repeat(64);
        store
            .assets()
            .register_asset(&NewAsset {
                sha256: &h,
                kind: AssetKind::Page,
                rel_path: "pages/11/1.webp",
                mime_type: "image/webp",
                byte_size: 40_000,
                width: Some(800),
                height: Some(1200),
                pinned_by_download: false,
                expires_at: Some(9999),
            })
            .expect("register");

        let count = promote_cached_pages(&store, std::slice::from_ref(&h)).expect("promote");
        assert_eq!(count, 1);
        let sum = storage_summary(&store, DEFAULT_CACHE_LIMIT_BYTES).expect("summary");
        assert_eq!(sum.pinned_bytes, 40_000);
        assert_eq!(sum.evictable_bytes, 0);

        store
            .connection()
            .execute_batch(
                "INSERT INTO sources (id, tier, name) VALUES ('local', 'local', 'Local');
                 INSERT INTO series (id, source_id, remote_id, title, updated_at) VALUES ('s1', 'local', 'r1', 'Demo', 1);
                 INSERT INTO chapters (id, series_id, stable_chapter_id, title, fetched_at) VALUES ('ch1', 's1', 'c1', 'Ch 1', 1);",
            )
            .expect("seed");

        enqueue_download_job(&store, "job1", "ch1", 10, Some(20)).expect("enqueue");
        set_download_job_state(&store, "job1", JobState::Paused).expect("pause");
        let jobs = list_download_jobs(&store).expect("list");
        assert_eq!(jobs.len(), 1);
        assert_eq!(jobs[0].state, JobState::Paused);
    }
}
