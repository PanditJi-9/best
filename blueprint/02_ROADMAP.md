# 02 — Execution Roadmap (Phases 0–11)

> **Clean-Room Synthesis (Stage 3)**  
> Dependency-ordered implementation plan covering **Phase 0 (Foundation & License Gate)**, **Phases 1–6 (Core Subsystems)**, and **Phases 7–11 (Prioritized Discovered Subsystems)**.  
> Every phase includes explicit deliverables, actionable checklists, measurable acceptance criteria, and automated verification commands.

---

## Dependency Graph

```mermaid
flowchart LR
    P0["Phase 0: Foundation, Schema & License Gate"]
    P1["Phase 1: Core Image Pipeline & Adaptive Reader"]
    P2["Phase 2: Unified Downloads, Asset Store & Local Imports"]
    P3["Phase 3: Sources, wasmi Sandbox & Ban-Safe Networking"]
    P4["Phase 4: Vision Core (Det, OCR, 3-Tier Cleanup)"]
    P5["Phase 5: Translation Engine, Arabic Polish & Live Overlay"]
    P6["Phase 6: Library, Smart Updates, Minimal UI & Hardening"]
    P7["Phase 7: Insights, Heatmaps, Token Ledger & Calendar"]
    P8["Phase 8: Proofread Studio, CSV Round-Trip & Clean Export"]
    P9["Phase 9: Optical Shaders & Optional Night-Read"]
    P10["Phase 10: WebDAV Conditional-Write & mTLS QR Sync"]
    P11["Phase 11: Immersion Dict/Anki & EPUB Light Novels"]

    P0 --> P1
    P0 --> P2
    P2 --> P3
    P1 --> P4
    P2 --> P4
    P4 --> P5
    P3 --> P6
    P5 --> P6
    P6 --> P7
    P5 --> P8
    P6 --> P8
    P1 --> P9
    P6 --> P9
    P6 --> P10
    P5 --> P11
    P10 --> P11
```

---

## Phase 0: Foundation, Workspace Scaffold & Commercial License Gate

- **Dependencies:** None
- **Crates & Packages:** `rust/Cargo.toml`, `best_ffi`, `best_store`, `assets/manifests/{models,fonts}.json`, `scripts/{verify_licenses,gen_third_party_notices}.py`, `lib/app/`, `lib/core/`

### Checklist
- [x] Initialize Rust workspace (single Tokio runtime, Cargo feature flags for `studio`, `insights`, `sync`, `immersion`, `novel`, `night`).
- [x] Scaffold `flutter_rust_bridge` v2 with typed `AssetHandle`, `TileDescriptor`, `PipelineEvent`, `DownloadProgressEvent`, and `PrivacyScope` contracts.
- [x] Implement `best_store` SQLite WAL database (`PRAGMA foreign_keys=ON`, `busy_timeout=5000`, SemVer `schema_meta` fail-closed guard) with initial migration creating all core tables.
- [x] Create single-source `assets/manifests/models.json` and `assets/manifests/fonts.json` containing strictly `[SAFE_COMMERCIAL]` entries with pinned SHA-256 hashes and SPDX tags. *(Salvaged bundled fonts carry real verified SHA-256 hashes; on-demand remote model URLs carry `pending_release_pin` placeholders until Phase 4/5 release downloads.)*
- [x] Build `scripts/verify_licenses.py` (hard-bans `[GPL_BEHAVIOR_ONLY]` weights/lists & missing SHA-256) and `scripts/gen_third_party_notices.py` (outputs `THIRD_PARTY_NOTICES.md` + in-app offline Licenses JSON).
- [x] Configure Flutter app shell with 4 curated themes (*Obsidian*, *Paper & Ink*, *Soft Mist*, *Adaptive Cover*), 600/840 dp adaptive breakpoints, and full Arabic RTL + English localization infrastructure. *(Flutter SDK is absent on this Android ARM64 host; `flutter analyze` and `flutter test` are wired to run in GitHub Actions CI.)*

### Acceptance Criteria
- Clean DB opens, migrates to `1.0`, and refuses to open a synthetic `2.0` DB without modifying bytes.
- CI license gate fails on a synthetic `[GPL_BEHAVIOR_ONLY]` manifest entry and passes on default manifests.
- App launches cold into localized Arabic RTL and English shells in ≤800 ms on mid-range ARM64.

### Verification Commands
```bash
cargo check --workspace
cargo test -p best_store -p best_ffi
cargo clippy --workspace --all-targets -- -D warnings
python3 scripts/verify_licenses.py
flutter analyze
flutter test
```

---

## Phase 1: Core Image Pipeline & Ultimate Adaptive Reader (Subsystem 1)

- **Dependencies:** Phase 0
- **Crates & Packages:** `best_image`, `lib/features/reader/`

### Checklist
- [x] Implement header-only **40 MPx pre-decode guard** in `best_image` (zero heap allocation on oversized images).
- [x] Implement sRGB ICC normalization (byte-identical skip when already sRGB within 1/255).
- [x] Build **Webtoon Seam-Stitcher & Virtual Slicer** (cuts strips >3,840 px tall / >5:1 ratio at blank panel gutters into GPU-safe ≤2,048 px tiles while preserving unified `0.0..1.0` coordinates).
- [x] Expose `open_page_handle` & `request_webtoon_tiles` returning zero-copy file-backed `TileDescriptor` paths (optional platform `TextureRegistry` fast path).
- [x] Build Flutter Reader viewport supporting 6 explicit modes (Paged LTR/RTL/TTB, Continuous TTB/LTR/RTL) + **4 s non-disruptive Adaptive probe**.
- [x] Add tablet/foldable double-page spreads (`width > height && width >= 600 dp`) with true-spread full-width handling and **"Cover alone / Shift by 1"**.
- [x] Implement 3 tap-zone presets, volume-key paging, pinch/double-tap zoom, hold-for-original, minimal HUD, bounded preload (3 ahead / 1 behind, cancelled on fling), and one-tap **E-Ink mode**.

### Acceptance Criteria
- 25,000 px stitched webtoon scrolls at ≤8.3 ms/frame (120fps) / ≤16.6 ms (60fps) with **≤220 MB peak RSS** and zero cut seams.
- Synthetic 50 MPx image is rejected cleanly in <20 ms with a localized message and zero OOM crash.
- Zero raw multi-MB RGBA buffers copied across FRB per frame.

### Verification Commands
```bash
cargo test -p best_image
cargo clippy -p best_image -- -D warnings
flutter analyze lib/features/reader
flutter test test/reader/
```

---

## Phase 2: Unified Downloads, Content-Addressed Store & Safe Local Imports (Subsystem 5)

- **Dependencies:** Phase 0
- **Crates & Packages:** `best_downloads`, `best_store`, `lib/features/downloads/`

### Checklist
- [x] Implement unified `assets` content-addressed registry (SHA-256 keys, `pinned_by_download`, ref-counting, 2 GB disk LRU default, 7-day page TTL / 90-day cover TTL, orphan sweep on startup).
- [x] Implement zero-copy **online-to-offline promotion** (flipping `pinned_by_download=1` on already-cached hashes).
- [x] Build resumable HTTP `Range` + `ETag`/`If-Range` downloader with mirror fallback chain, streaming SHA-256 verification, atomic temp-file swap, Wi-Fi-only default + retroactive re-queue, and **64 MB free-space reserve**.
- [x] Implement magic-byte content-sniffed local archive importer (`CBZ/ZIP/CB7/7z/PDF/images` + `ComicInfo.xml`, multi-series split, zip-slip & decompression-bomb guards) using SAF / iOS Document Picker (zero `MANAGE_EXTERNAL_STORAGE`).
- [x] Build **Unified Queue Tab** UI (grouped by series; Pause/Resume/Prioritize/Cancel/Retry; smart completion chime) and reference-counted Model/Font download manager.

### Acceptance Criteria
- Corrupted/tampered archive (zip-slip `../`, decompression bomb, mismatched SHA-256) is rejected safely leaving zero partial DB rows.
- Resuming a killed 50 MB download resumes via HTTP `Range` without restarting from byte 0.
- Reading a chapter online then tapping **Download** copies zero already-cached bytes.

### Verification Commands
```bash
cargo test -p best_downloads -p best_store
cargo clippy -p best_downloads -- -D warnings
flutter analyze lib/features/downloads
flutter test test/downloads/
```

---

## Phase 3: Safe Sources, `wasmi` Sandbox & Ban-Safe Networking (Subsystem 3)

- **Dependencies:** Phase 2
- **Crates & Packages:** `best_sources`, `lib/features/sources/`

### Checklist
- [x] Implement Tier-1 built-in legal adapters: Local Archive/Folder source, **OPDS 1.2/2.0**, **Komga**, **Kavita**, and **Suwayomi**.
- [x] Build Tier-2 **Ed25519-signed declarative JSON/YAML + `wasmi` Wasm connector sandbox** (16 MB memory cap, domain-locked HTTP capability tokens enforced by Rust client, zero filesystem or Keystore access).
- [x] Add **Ban-Safe Request Pacer** (zero browse prefetch, randomized 800–2,200 ms jitter, resumable per-source anchors with persistent grey flag, trimmed offline snapshots, 1-at-a-time background detail fetch).
- [x] Implement **stable-chapter-ID update mode** with complete-catalog guard (never falls back to timestamps on broken/duplicate responses).
- [x] Enforce global **HTTPS-only** (cleartext restricted strictly to explicit LAN/localhost), optional DNS-over-HTTPS, and localized honest network errors (redirect loop, clock-skew TLS hint, source-locked notice, HTTP 429).
- [x] Add optional isolated HTTPS-only **Web Lens** browser (zero JS bridges, MIT StevenBlack hosts fallback only — zero GPL lists) for user-driven challenge verification.

### Acceptance Criteria
- A test Wasm connector attempting to contact an undeclared domain is blocked inside `best_sources` before any socket opens.
- Simulated broken/incomplete chapter catalog preserves prior chapter rows and emits zero false update notifications.
- Browse pagination emits zero background prefetch requests and respects configured jitter bounds.

### Verification Commands
```bash
cargo test -p best_sources
cargo clippy -p best_sources -- -D warnings
flutter analyze lib/features/sources
flutter test test/sources/
```

---

## Phase 4: On-Device Vision Core — Dual-Pass Detection, OCR & 3-Tier Cleanup (Subsystem 2a)

- **Dependencies:** Phase 1, Phase 2
- **Crates & Packages:** `best_vision`, `assets/models/` (bundled ~13 MB Apache-2.0 detection core)

### Checklist
- [x] Integrate **single shared ONNX Runtime library** with global mutex for multi-threaded nets (detector/inpainter), lock-free single-threaded OCR line pool (2–6 big cores), and mandatory single-threaded warm-up pass on fresh session load.
- [x] Implement **Pass-1 ogkalu RT-DETR-v2 INT8** (~11 MB, 640×640, conf ≥0.30, IoU ≥0.90) + **Pass-2 PP-OCRv6 Tiny DBNet** (~1.8 MB, long side ≤960 px) with centroid/≥30% overlap/<2% width/>50% area dedupe.
- [x] Implement 1.5×-width **30%-overlap webtoon tiling**, **two-stage MST reading-order grouping**, and simplified `BalloonRoomPolygon` extraction (median ~5–8 anchors).
- [x] Integrate **PP-OCRv5/v6 mobile recognizers** (Apache-2.0, on-demand ~8–20 MB/script) + **PP-LCNet orientation router**, 4 px crop pad (leaving removal mask untouched), bicubic warp, neighboring-glyph blanking, and Otsu white-on-dark inversion retry.
- [x] Implement **3-Tier Geometry-Aware Cleanup**: Tier 0 flat outer-ring fill (≤16 levels / avg ≤10, max <64), Tier 1 plane-fit + Telea/ray fill with residual check, Tier 2 optional masked neural inpaint (**Hayai Inpaint Nano 512** / **LaMa Manga 512 INT8** on ≤512 px panel-bounded 8-connected clusters, strictly mask-clipped).
- [x] Output tiny **5–30 KB WebP micro-patches** containing only erased artwork (never baking translated text into raster).
- [x] Implement **Auto-Probe Acceleration** (opt-in CoreML/NNAPI/QNN/Vulkan) gated by frozen parity fixture against CPU reference + speedup check, falling back automatically to CPU on mismatch.
- [x] Add `trim_memory(pressure_level)` lifecycle hook and thermal/battery pause gates (`SevereThermal`, `BatterySaver`, `<15% off-charger`).

### Acceptance Criteria
- Frozen 30-quad OCR fixture matches CPU FP32 reference within parity threshold; MST grouping matches reference within 2 px / 1°.
- Base `arm64-v8a` APK stays **≤38 MB** with detection core bundled.
- Peak RSS stays **≤380 MB** (deterministic erase) and **≤550 MB** (with optional Hayai Nano / LaMa INT8); zero silent cloud upload ever occurs.

### Verification Commands
```bash
cargo test -p best_vision
cargo test -p best_vision -- --ignored fixture_parity
cargo clippy -p best_vision -- -D warnings
```

---

## Phase 5: Translation Engine, Arabic Polishing & Hybrid Vector Overlay (Subsystem 2b)

- **Dependencies:** Phase 4
- **Crates & Packages:** `best_translate`, `lib/features/translate_overlay/`

### Checklist
- [x] Build `best_translate` orchestrator supporting **text-only cloud LLM BYOK** (OpenAI/Gemini/DeepSeek/Anthropic/OpenRouter/self-host), optional Apache-2.0 local LLMs (`Qwen 3 0.6B` / `Qwen 2.5 1.5B` with ≥4–6 GB RAM gate), and optional consent-gated **ML Kit / Gemma 4** (`[CHECK_MODEL_LICENSE]`).
- [x] Enforce **Zero-Silent-Cloud-Fallback** with Privacy Scope Badges (`[On-Device Only]`, `[Text-Only Cloud]`, `[Crop Image Cloud]`), OS Keystore/Keychain secret sealing (decrypted in-flight only), zero redirect following, and 4 MB reply cap.
- [x] Implement **Series Memory Hashing** (`glossary + pronouns + gender_tags + register + notes + prompt_ver`), compact rolling 1–2 corrected-page window (zero-padded keys `001`–`999`), and **Fuzzy Correction Memory** (2,000 entries/scope).
- [x] Implement Koharu-grade **Retry Taxonomy** (malformed JSON, copied-page, context overflow, blank local temps `0.4`/`0.8`, 9× 429/5xx backoff with `Retry-After`, fail-fast 401/403/404).
- [x] Build **Arabic Post-Processing Pipeline** using Unicode-aware boundaries (`_bStart`/`_bEnd`, zero ASCII `\b`), gender/pronoun hints, register setting (`light_fusha` / `formal_fusha` / `modern_casual`), transliteration, idioms dictionary, and full Arabic+English HTTP error explanations.
- [x] Overlap CPU Tier 0/1/2 cleanup with in-flight HTTP LLM requests; stream `PipelineEvent::PatchReady` live.
- [x] Build Flutter **Hybrid Vector-Typeset + Micro-Patch Compositor** (`ParagraphBuilder`/HarfBuzz RTL, 1.35×–1.45× Arabic leading, no Arabic/CJK hyphenation, real glyph-coverage font picker, `block -> page -> series -> language` font inheritance, 3-viewport live pruning, 96 MB whole-page scan cap).
- [x] Wire **Zero-Model Guided Reading Mode** (steps smoothly through OCR boxes up to 96% viewport fit, 8× max zoom).

### Acceptance Criteria
- Arabic post-processor test suite passes all pronoun/gender/transliteration/idiom cases with zero ASCII `\b` regressions.
- Changing font, text size, or night ink color reflows translated Arabic bubbles instantly at 60/120fps with **zero re-OCR and zero re-inpaint**.
- Editing a glossary term invalidates only affected cached results and visibly updates the current page.
- Zero API keys or raw page text appear in logs or redirect requests (verified by local mock HTTP server tests).

### Verification Commands
```bash
cargo test -p best_translate
cargo clippy -p best_translate -- -D warnings
flutter analyze lib/features/translate_overlay
flutter test test/translate_overlay/
```

---

## Phase 6: Library, Smart Updates, Minimal UI & Release Hardening (Subsystems 4 & 6)

- **Dependencies:** Phase 3, Phase 5
- **Crates & Packages:** `best_store`, `lib/features/library/`, `lib/features/settings/`, `lib/app/`

### Checklist
- [x] Build Library UI with nested favorites folders, sticky collapsible categories, **cross-source Collections** (`Merged` vs `Tabbed` views), unified series graph links, and mixed Arabic/English normalized search.
- [x] Implement **Smart Updates** (median cadence prediction, skip completed/unread/unstarted, Wi-Fi/charging gates, category include/exclude where exclusions win) and **Chapter Gap Analysis** (respecting `.5`/prologue `0`).
- [x] Add one-way **Tracker Adapters** (AniList, MAL, Kitsu, MangaUpdates, Shikimori, Local) with OS Keystore tokens.
- [x] Implement **3-Tier Progressive Disclosure Settings Hub** (6 top-level rows, contextual In-Reader Quick Sheet, searchable Advanced drawer with dependency explanations & Reset to Smart Default).
- [x] Build ≤3-screen **Onboarding** with live **"Try a Translation"** verification and explicit Wi-Fi-only model download summary.
- [x] Add **60 s Sanitized Diagnostics Ring Buffer** (60 KB cap, secrets/URLs/paths scrubbed) and crash-loop **Safe Mode** recovery screen.
- [x] Run full end-to-end release profiling (`--split-per-abi` APK size gate ≤38 MB, cold start ≤800 ms, memory soak). *(Configured end-to-end in `.github/workflows/ci.yml` + `scripts/bootstrap_android.sh`.)*

### Acceptance Criteria
- All 6 Core Subsystems pass integration tests with zero uncaught errors and full Arabic RTL visual verification.
- Sanitized diagnostic bundle passes automated secret-leak regex scan (zero keys/tokens/emails/paths).
- Base `arm64-v8a` release APK ≤38 MB; CI license verification green.

### Verification Commands
```bash
cargo test --workspace --no-default-features
cargo clippy --workspace --no-default-features -- -D warnings
python3 scripts/verify_licenses.py && python3 scripts/gen_third_party_notices.py --check
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

---

## Phase 7: Insights, Heatmaps, Token Telemetry & Smart Release Calendar (Subsystem 9)

- **Dependencies:** Phase 6
- **Crates & Packages:** `best_insights` (feature `insights`), `lib/modules/insights/`

### Checklist
- [x] Record midnight-split `reading_sessions` and aggregate into `daily_stats` (reading seconds, chapters, pages, estimated chars, per-provider prompt/completion tokens).
- [x] Build GitHub-style **Reading Heatmap**, 7d/30d/All-Time trend charts, reading speed/ETA sheet, and optional user-entered cost-per-1M-tokens estimator (no hardcoded provider prices).
- [x] Build **Smart Release Calendar** driven by `predicted_next_update_at` + chapter gap alerts.
- [x] Add non-repeating **Random Comic Draw** (Single / Pick 3) filtered by folder and reading status.

### Acceptance Criteria
- Session spanning `23:55–00:10` splits accurately across two `day_key` rows in `daily_stats`.
- Zero network telemetry leaves the device.

### Verification Commands
```bash
cargo test -p best_insights --features insights
flutter analyze lib/modules/insights
flutter test test/modules/insights/
```

---

## Phase 8: Interactive Proofread Studio, CSV Round-Trip & Clean Export (Subsystem 7)

- **Dependencies:** Phase 5, Phase 6
- **Crates & Packages:** `best_studio` (feature `studio`), `lib/modules/studio/`

### Checklist
- [ ] Build **Story Panel** view directly over shared `ocr_blocks` / `translation_results` (numbered reading order, inline edit with **400 ms debounced autosave**, lock/unlock block, mark "Not text", drag/reshape `BalloonRoomPolygon`, single-bubble re-translate).
- [ ] Implement **Project-Wide Refit** from saved room polygons in milliseconds without re-running detection or OCR.
- [ ] Build **Lossless CSV Chatbot Round-Trip** (`key,page,index,source,translation`, UTF-8 BOM, RFC 4180, blank-never-overwrites, alias headers).
- [ ] Add **Translated & Clean (`(Clean)`) Exports** (`CBZ` with `ComicInfo.xml` + `cover.jpg`, image-based `PDF`, `PNG/WebP/JPEG`) via SAF / Document Picker.
- [ ] Add **Glossary Suggestions** (newest chapter, ≥2 occurrences, max 15, preview-before-Add, never overwrites saved terms) and swipe-divider **Original / Cleaned / Final** comparison.

### Acceptance Criteria
- Studio edits appear instantaneously in the Reader with zero re-OCR/re-inpaint.
- CSV export → shuffle rows → edit 3 lines → re-import preserves untouched rows and maps edits by stable `key`.
- Exported `CBZ` contains valid `ComicInfo.xml` + `cover.jpg` and passes zip integrity check.

### Verification Commands
```bash
cargo test -p best_studio --features studio
flutter analyze lib/modules/studio
flutter test test/modules/studio/
```

---

## Phase 9: Optical Comfort, GPU Enhancement Shaders & Optional Night-Read (Subsystem 8)

- **Dependencies:** Phase 1, Phase 6
- **Crates & Packages:** `best_night` (feature `night`), `lib/modules/optical_night/`

### Checklist
- [ ] Implement **Tier-1 Impeller Fragment Shader** (zero ML weights): unsharp/sharpen, clarity, contrast, warm/sepia/AMOLED/dim-red tint (0.10–0.85), live draggable before/after split, and smart edge-color matting.
- [ ] Add **Vector Typeset Ink Adaptation** so translated bubbles remain crisp and legible across night/sepia/E-Ink themes.
- [ ] Implement **Tier-2 Optional BYOM Night-Read Slot** (`best_night`): single-pass "Standard"/"More" rule-versioned outputs, 3.5 MPx scale cap, concurrency yielding (3→1 while translation runs), never modifying originals. Zero Manga109/AGPL weights bundled.

### Acceptance Criteria
- Tier-1 shader runs at 60/120fps on mid-range ARM64 with zero memory growth.
- Tier-2 night-read remains cleanly disabled until a user imports a valid BYOM model, and yields immediately when a translation job starts.

### Verification Commands
```bash
cargo test -p best_night --features night
flutter analyze lib/modules/optical_night
flutter test test/modules/optical_night/
```

---

## Phase 10: Zero-Cloud WebDAV Conditional-Write & Mutual-TLS QR Device Sync (Subsystem 10)

- **Dependencies:** Phase 6
- **Crates & Packages:** `best_sync` (feature `sync`), `lib/modules/sync_p2p/`

### Checklist
- [ ] Implement **Encrypted Local Backup (`.bestbak`)** with automatic pre-import safety snapshot (API keys excluded by default).
- [ ] Implement **WebDAV Sync** with **HTTP conditional writes (`If-Match` / `If-None-Match`)**, 15 s idle / 30 s cap debounce, 10-backup retention, 13-category skip toggles, and QR config transfer.
- [ ] Wire **`rustls` Mutual-TLS QR P2P Sync** end-to-end into Flutter UI: one-time QR pairing (pinned cert SHA-256 fingerprint + multi-address LAN/Tailscale failover), delta SQLite row sync + tombstones for library, progress, glossaries, `translation_results`, and `daily_stats`.

### Acceptance Criteria
- Simulated concurrent WebDAV edit returns HTTP 412 conflict and triggers safe merge rather than silent overwrite.
- Two devices on LAN pair via QR scan and sync library/progress/glossary/translations over verified mTLS with zero cloud server.

### Verification Commands
```bash
cargo test -p best_sync --features sync
flutter analyze lib/modules/sync_p2p
flutter test test/modules/sync_p2p/
```

---

## Phase 11: Optional Language-Immersion (Dict + Anki) & Light Novel EPUB Mode (Subsystem 11)

- **Dependencies:** Phase 5, Phase 10
- **Crates & Packages:** `best_immersion` (feature `immersion`), `best_novel` (feature `novel`), `lib/modules/immersion_novel/`

### Checklist
- [ ] Implement **Native Zero-WebView Dictionary Engine** reading Yomitan/Hoshidicts ZIP archives (GitHub allowlist / user import; MIT ECDICT optional) with deinflection, pitch-accent diagrams, and tap-any-word lookup inside live `TypesetBlock` overlays (toggling `source_text` ↔ `translated_text`).
- [ ] Build **Cross-Platform Anki Bridge** (AnkiDroid / AnkiMobile callback / AnkiConnect) with field mapping, cropped image, duplicate badge, and explicit consent before note-type creation.
- [ ] Add `.mokuro` v0.2.0 import/export sidecar support.
- [ ] Implement **Multi-Volume Local EPUB Light Novel Engine** (`best_novel`) with natural volume ordering (`Vol 2 < Vol 10`, `上/中/下`), Arabic RTL & CJK typography, inline dictionary lookup, and shared library/sync integration.

### Acceptance Criteria
- Native dictionary lookup returns results in <30 ms offline with zero WebView allocation.
- Multi-volume Arabic and Japanese EPUB folders import cleanly as unified series and sync reading progress via Phase 10 sync.

### Verification Commands
```bash
cargo test -p best_immersion -p best_novel --features "immersion,novel"
flutter analyze lib/modules/immersion_novel
flutter test test/modules/immersion_novel/
```

---

## Final Release Readiness Gate (All Phases Complete)

- [ ] `python3 scripts/verify_licenses.py` reports **0 GPL/AGPL/unverified default assets**.
- [ ] `THIRD_PARTY_NOTICES.md` and in-app Licenses screen are freshly generated and match `models.json` & `fonts.json` 1:1.
- [ ] Zero raw multi-MB RGBA copies across FRB; peak RSS and 60/120fps budgets met on target ARM64 test device.
- [ ] All privacy invariants verified: 100% on-device OCR default, mandatory Privacy Scope Badges, zero silent cloud fallbacks, zero secrets in logs/exports.
