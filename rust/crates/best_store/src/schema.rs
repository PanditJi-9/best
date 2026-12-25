/// Current supported SemVer schema version for `best_core.db`.
pub const SCHEMA_MAJOR: u32 = 1;
pub const SCHEMA_MINOR: u32 = 0;

/// Schema version metadata read from `schema_meta`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SchemaVersion {
    pub major: u32,
    pub minor: u32,
}

/// Complete core SQLite DDL (Migration 1.0) matching `00_MASTER_ARCHITECTURE.md` §4.
pub const MIGRATION_V1_0_SQL: &str = r#"
CREATE TABLE IF NOT EXISTS schema_meta (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS assets (
    sha256 TEXT PRIMARY KEY,
    kind TEXT NOT NULL CHECK(kind IN ('page','tile','cover','patch','epub_blob','dict','font','model')),
    rel_path TEXT NOT NULL,
    mime_type TEXT NOT NULL,
    byte_size INTEGER NOT NULL,
    width INTEGER,
    height INTEGER,
    pinned_by_download INTEGER NOT NULL DEFAULT 0,
    ref_count INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    last_accessed_at INTEGER NOT NULL,
    expires_at INTEGER
);
CREATE INDEX IF NOT EXISTS idx_assets_evict
    ON assets(pinned_by_download, expires_at, last_accessed_at);

CREATE TABLE IF NOT EXISTS sources (
    id TEXT PRIMARY KEY,
    tier TEXT NOT NULL CHECK(tier IN ('local','opds','self_hosted','wasm_connector','web_lens')),
    name TEXT NOT NULL,
    base_url TEXT,
    signing_fingerprint TEXT,
    allowed_domains_json TEXT,
    update_mode TEXT NOT NULL DEFAULT 'chapter_id' CHECK(update_mode IN ('chapter_id','timestamp')),
    min_interval_ms INTEGER NOT NULL DEFAULT 1200,
    enabled INTEGER NOT NULL DEFAULT 1,
    pinned INTEGER NOT NULL DEFAULT 0,
    incognito INTEGER NOT NULL DEFAULT 0,
    trusted_at INTEGER
);

CREATE TABLE IF NOT EXISTS source_anchors (
    source_id TEXT PRIMARY KEY REFERENCES sources(id) ON DELETE CASCADE,
    last_series_id TEXT NOT NULL,
    last_chapter_marker TEXT,
    resume_cursor TEXT,
    updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS source_snapshots (
    id TEXT PRIMARY KEY,
    source_id TEXT NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
    feed_kind TEXT NOT NULL,
    payload_json TEXT NOT NULL,
    trimmed_to_anchor INTEGER NOT NULL DEFAULT 0,
    captured_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS series (
    id TEXT PRIMARY KEY,
    source_id TEXT NOT NULL REFERENCES sources(id),
    remote_id TEXT NOT NULL,
    title TEXT NOT NULL,
    alt_titles_json TEXT,
    author TEXT,
    artist TEXT,
    description TEXT,
    status TEXT NOT NULL DEFAULT 'unknown',
    cover_sha256 TEXT REFERENCES assets(sha256),
    media_kind TEXT NOT NULL DEFAULT 'manga' CHECK(media_kind IN ('manga','manhwa','comic','novel')),
    reading_mode TEXT NOT NULL DEFAULT 'adaptive',
    source_lang TEXT,
    target_lang TEXT,
    scoped_settings_json TEXT,
    in_library INTEGER NOT NULL DEFAULT 0,
    predicted_next_update_at INTEGER,
    median_cadence_sec INTEGER,
    last_checked_at INTEGER,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    UNIQUE(source_id, remote_id)
);

CREATE TABLE IF NOT EXISTS chapters (
    id TEXT PRIMARY KEY,
    series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    stable_chapter_id TEXT NOT NULL,
    title TEXT NOT NULL,
    number_raw TEXT,
    number_sort REAL,
    is_special INTEGER NOT NULL DEFAULT 0,
    is_downloaded INTEGER NOT NULL DEFAULT 0,
    page_count INTEGER,
    published_at INTEGER,
    fetched_at INTEGER NOT NULL,
    UNIQUE(series_id, stable_chapter_id)
);

CREATE TABLE IF NOT EXISTS reading_progress (
    chapter_id TEXT PRIMARY KEY REFERENCES chapters(id) ON DELETE CASCADE,
    series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    page_index INTEGER NOT NULL DEFAULT 0,
    scroll_offset_norm REAL NOT NULL DEFAULT 0.0,
    is_read INTEGER NOT NULL DEFAULT 0,
    is_bookmarked INTEGER NOT NULL DEFAULT 0,
    last_read_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS categories (
    id TEXT PRIMARY KEY,
    parent_id TEXT REFERENCES categories(id) ON DELETE SET NULL,
    name TEXT NOT NULL COLLATE NOCASE,
    sort_order INTEGER NOT NULL DEFAULT 0,
    sort_rule TEXT NOT NULL DEFAULT 'last_read_desc',
    hidden INTEGER NOT NULL DEFAULT 0,
    include_in_updates INTEGER NOT NULL DEFAULT 1,
    UNIQUE(parent_id, name)
);

CREATE TABLE IF NOT EXISTS series_categories (
    series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
    PRIMARY KEY(series_id, category_id)
);

CREATE TABLE IF NOT EXISTS collections (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    layout_mode TEXT NOT NULL DEFAULT 'merged' CHECK(layout_mode IN ('merged','tabbed')),
    cover_sha256 TEXT REFERENCES assets(sha256),
    updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS collection_members (
    collection_id TEXT NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
    series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    position INTEGER NOT NULL,
    PRIMARY KEY(collection_id, series_id)
);

CREATE TABLE IF NOT EXISTS download_jobs (
    id TEXT PRIMARY KEY,
    chapter_id TEXT NOT NULL REFERENCES chapters(id) ON DELETE CASCADE,
    priority INTEGER NOT NULL DEFAULT 100,
    state TEXT NOT NULL CHECK(state IN ('queued','running','paused','completed','failed','cancelled')),
    completed_pages INTEGER NOT NULL DEFAULT 0,
    total_pages INTEGER,
    retry_count INTEGER NOT NULL DEFAULT 0,
    last_error TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS translation_jobs (
    id TEXT PRIMARY KEY,
    chapter_id TEXT NOT NULL REFERENCES chapters(id) ON DELETE CASCADE,
    job_kind TEXT NOT NULL DEFAULT 'translate' CHECK(job_kind IN ('translate','ocr_only','night_read','export_clean')),
    scope_json TEXT NOT NULL,
    privacy_scope TEXT NOT NULL,
    priority INTEGER NOT NULL DEFAULT 100,
    state TEXT NOT NULL CHECK(state IN ('queued','running','paused','completed','failed','cancelled')),
    pause_reason TEXT,
    engine_id TEXT,
    completed_pages INTEGER NOT NULL DEFAULT 0,
    total_pages INTEGER,
    failed_pages INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS ocr_pages (
    page_hash TEXT NOT NULL,
    detector_ver TEXT NOT NULL,
    ocr_model_id TEXT NOT NULL,
    image_w INTEGER NOT NULL,
    image_h INTEGER NOT NULL,
    block_count INTEGER NOT NULL,
    created_at INTEGER NOT NULL,
    PRIMARY KEY(page_hash, detector_ver, ocr_model_id)
);

CREATE TABLE IF NOT EXISTS ocr_blocks (
    id TEXT PRIMARY KEY,
    page_hash TEXT NOT NULL,
    detector_ver TEXT NOT NULL,
    ocr_model_id TEXT NOT NULL,
    reading_order INTEGER NOT NULL,
    role TEXT NOT NULL CHECK(role IN ('dialogue','narration','sfx','free','title')),
    erase_tier TEXT NOT NULL CHECK(erase_tier IN ('flat_fill','plane_telea','masked_neural','declined')),
    bbox_json TEXT NOT NULL,
    room_polygon_json TEXT NOT NULL,
    angle_deg REAL NOT NULL DEFAULT 0.0,
    is_vertical INTEGER NOT NULL DEFAULT 0,
    source_text TEXT NOT NULL,
    confidence REAL NOT NULL,
    fill_argb INTEGER,
    stroke_argb INTEGER,
    locked INTEGER NOT NULL DEFAULT 0,
    dismissed_not_text INTEGER NOT NULL DEFAULT 0,
    FOREIGN KEY(page_hash, detector_ver, ocr_model_id)
        REFERENCES ocr_pages(page_hash, detector_ver, ocr_model_id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS translation_results (
    page_hash TEXT NOT NULL,
    source_lang TEXT NOT NULL,
    target_lang TEXT NOT NULL,
    engine_id TEXT NOT NULL,
    series_memory_hash TEXT NOT NULL,
    prompt_ver TEXT NOT NULL,
    blocks_json TEXT NOT NULL,
    status TEXT NOT NULL CHECK(status IN ('translated','skipped','failed')),
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    PRIMARY KEY(page_hash, source_lang, target_lang, engine_id, series_memory_hash, prompt_ver)
);

CREATE TABLE IF NOT EXISTS series_glossary (
    id TEXT PRIMARY KEY,
    scope_series_id TEXT REFERENCES series(id) ON DELETE CASCADE,
    shared_group_id TEXT,
    source_term TEXT NOT NULL,
    target_term TEXT NOT NULL,
    source_lang TEXT NOT NULL,
    target_lang TEXT NOT NULL,
    gender_tag TEXT CHECK(gender_tag IN ('masc','fem','plural','neutral')),
    pronoun_hint TEXT,
    category TEXT NOT NULL DEFAULT 'name',
    case_sensitive INTEGER NOT NULL DEFAULT 0,
    enabled INTEGER NOT NULL DEFAULT 1,
    updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS series_notes (
    series_id TEXT PRIMARY KEY REFERENCES series(id) ON DELETE CASCADE,
    register TEXT NOT NULL DEFAULT 'light_fusha' CHECK(register IN ('light_fusha','formal_fusha','modern_casual')),
    notes_text TEXT NOT NULL DEFAULT '',
    updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS correction_memory (
    id TEXT PRIMARY KEY,
    scope_id TEXT NOT NULL,
    source_text TEXT NOT NULL,
    corrected_text TEXT NOT NULL,
    source_lang TEXT NOT NULL,
    target_lang TEXT NOT NULL,
    hit_count INTEGER NOT NULL DEFAULT 1,
    updated_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_corr_scope ON correction_memory(scope_id, updated_at DESC);

CREATE TABLE IF NOT EXISTS reading_sessions (
    id TEXT PRIMARY KEY,
    series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    chapter_id TEXT NOT NULL REFERENCES chapters(id) ON DELETE CASCADE,
    started_at INTEGER NOT NULL,
    ended_at INTEGER NOT NULL,
    duration_sec INTEGER NOT NULL,
    pages_read INTEGER NOT NULL,
    estimated_chars INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS daily_stats (
    day_key TEXT NOT NULL,
    provider_id TEXT NOT NULL DEFAULT '',
    reading_sec INTEGER NOT NULL DEFAULT 0,
    chapters_read INTEGER NOT NULL DEFAULT 0,
    pages_read INTEGER NOT NULL DEFAULT 0,
    pages_translated INTEGER NOT NULL DEFAULT 0,
    prompt_tokens INTEGER NOT NULL DEFAULT 0,
    completion_tokens INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY(day_key, provider_id)
);

CREATE TABLE IF NOT EXISTS trackers (
    id TEXT PRIMARY KEY,
    series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    service TEXT NOT NULL CHECK(service IN ('anilist','mal','kitsu','mangaupdates','shikimori','local')),
    remote_media_id TEXT NOT NULL,
    status TEXT,
    score REAL,
    last_synced_chapter REAL,
    last_error TEXT,
    updated_at INTEGER NOT NULL,
    UNIQUE(series_id, service)
);

CREATE TABLE IF NOT EXISTS sync_state (
    peer_id TEXT PRIMARY KEY,
    mode TEXT NOT NULL CHECK(mode IN ('webdav','mtls_p2p')),
    remote_etag TEXT,
    last_synced_at INTEGER,
    skip_categories_json TEXT,
    pinned_cert_sha256 TEXT,
    paired_addresses_json TEXT
);

CREATE TABLE IF NOT EXISTS installed_models (
    id TEXT PRIMARY KEY,
    publisher TEXT NOT NULL,
    revision TEXT NOT NULL,
    sha256 TEXT NOT NULL,
    byte_size INTEGER NOT NULL,
    license_tag TEXT NOT NULL CHECK(license_tag IN ('SAFE_COMMERCIAL','CHECK_MODEL_LICENSE')),
    spdx TEXT NOT NULL,
    dataset_notice TEXT,
    role TEXT NOT NULL,
    local_path TEXT NOT NULL,
    ref_count INTEGER NOT NULL DEFAULT 1,
    verified_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS installed_fonts (
    id TEXT PRIMARY KEY,
    family_name TEXT NOT NULL,
    script_coverage_json TEXT NOT NULL,
    sha256 TEXT NOT NULL,
    spdx TEXT NOT NULL,
    role TEXT NOT NULL CHECK(role IN ('ui','dialogue','narration','sfx','user_import')),
    local_path TEXT NOT NULL,
    is_bundled INTEGER NOT NULL DEFAULT 0
);
"#;

/// All 26 core table names expected after Migration 1.0.
pub const CORE_TABLES: &[&str] = &[
    "schema_meta",
    "assets",
    "sources",
    "source_anchors",
    "source_snapshots",
    "series",
    "chapters",
    "reading_progress",
    "categories",
    "series_categories",
    "collections",
    "collection_members",
    "download_jobs",
    "translation_jobs",
    "ocr_pages",
    "ocr_blocks",
    "translation_results",
    "series_glossary",
    "series_notes",
    "correction_memory",
    "reading_sessions",
    "daily_stats",
    "trackers",
    "sync_state",
    "installed_models",
    "installed_fonts",
];
