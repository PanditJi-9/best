# Stage 3 — Engineering Architecture (`Midad` / `best` Clean-Room Core)

> Synthesized from Stage 1 ([`01_EXPERTISE_AND_FLAW_MATRIX.md`](01_EXPERTISE_AND_FLAW_MATRIX.md)) and Stage 2 ([`02_IDENTITY_AND_PRODUCT.md`](02_IDENTITY_AND_PRODUCT.md)), aligned directly to the live repository's **14-crate Rust workspace**, **Flutter app (`apps/best_app`)**, and **Android Kotlin + ONNX Runtime `1.32.0` host**.

---

## 1. Three-Layer Responsibility Matrix

| Concern | Layer 1 — Flutter / Dart (`apps/best_app`, `packages/best_*`) | Layer 2 — Rust (`best_neural`, `best_ffi`, 12 domain crates) | Layer 3 — Native Android Kotlin (`tool/android/kotlin/...`) |
|---------|---------------------------------------------------------------|--------------------------------------------------------------|--------------------------------------------------------------|
| **UI, Navigation & State** | Riverpod 3 (no codegen), `go_router`, `StatefulShellRoute`, `gen-l10n` (`ar`/`en`), Midnight Cobalt palettes, animations, narrow-phone `320 dp` layout | None | None (except system PiP/biometric prompt/SAF pickers) |
| **Domain & Storage** | Pure `best_domain` entities (`Media`, `MediaUnit`, `UnitProgress.merge`), `best_data` SQLite WAL v4, `MemoryLibraryRepository` fallback, `SourceAdapter` | `best_store`, `best_novel` (EPUB), `best_downloads` (zip-slip safe CBZ), `best_insights` (Gap Radar), `best_sync` (AES-256-GCM / WebDAV), `best_neural::context` (SQLite + FTS5) | Android SAF `app.best/files`, `DownloadWorker` (WorkManager) |
| **Image Processing** | `PageImageCache` (160 MB disk + 24 RAM LRU), Optical Comfort GPU/ColorFilter split preview, `BubbleOverlayWidget` rendering | `best_image` seam-slicer, `best_neural::tiling` (adaptive overlap planner & dedup), `best_night` luminance heuristics, outer-ring erase classifier | `WebtoonDecoder.kt` (sub-sampled tile decode, pre-decode MPx guard), `Bitmap` RGB/grayscale tensor packing |
| **ML Inference & Runtime** | `NeuralEngineClient` (`MethodChannel('app.best/neural')`), `ModelManagerScreen` (consent modals, verify/delete), `OcrClient` orchestration | `best_neural::model_spec` (SHA-256 pinning, pack specs), `detector` config/NMS, `segmenter` letterbox math, `ocr` CTC decoder & `OcrRouter`, `reading_order`, `translation` prompt/validation, `scheduler` | **`NeuralEngineHost.kt` + ONNX Runtime `1.32.0`** (`com.microsoft.onnxruntime:onnxruntime-android:1.32.0`), off-heap file-path `OrtSession`, FP16/INT8 buffer packing, `OcrHost.kt` (opt-in ML Kit fallback) |
| **Cloud BYOK** | `CloudTranslationClient` (explicit user consent, zero API key logs, OpenAI-compat HTTP, no-redirect client, 4 MB cap) | `best_neural::translation` (`MangaPromptBuilder`, `validate_region_mapping`, error taxonomy) | OkHttp TLS stack & Android **Keystore AES-GCM** key storage |
| **Security & Privacy** | Consent gates, zero silent fallback, redacted crash/log UI | `best_ffi` secret scrubbing, SHA-256 verifier, `best_sync` PBKDF2 + AES-256-GCM | `BiometricHost.kt`, `AndroidKeyStore`, `ExtensionHost.kt` (isolated/optional, never core) |

### Live Verified 14-Crate Rust Workspace
`best_downloads`, `best_ffi`, `best_image`, `best_immersion`, `best_insights`, `best_neural`, `best_night`, `best_novel`, `best_sources`, `best_store`, `best_studio`, `best_sync`, `best_translate`, `best_vision`.

### Live Verified ONNX Runtime `1.32.0` Tensor Contracts (ARM64 Measured)

| Model ID | Artifact | License Tier | Input Tensor(s) | Output Tensor(s) |
|----------|----------|--------------|-----------------|------------------|
| `ogkalu-rtdetr-v4s-int8` | `detector-v4-s_int8.onnx` (`11,119,359 B`) | `SAFE_COMMERCIAL` (`default_catalog`) | `images: [B,3,640,640] float32` (`rgb/255.0` NCHW, `do_normalize: false`), `orig_target_sizes: [B,2] int64` (**`[orig_w, orig_h]`** empirically verified!) | `labels: [1,300] int64` (`0=bubble, 1=text_bubble, 2=text_free`), `boxes: [B,300,4] float32`, `scores: [1,300] float32` |
| `bubble-pop-fp16` | `model_fp16.onnx` (`1,904,999 B`) | `SAFE_COMMERCIAL` (`default_catalog`) | `image: [1,1024,768,1] float16` (NHWC grayscale letterbox `(x/255-0.449)/0.226`) | `logits: [1,1024,768,3] float16` (**3 independent sigmoid channels `(mask, boundary, confidence)`** — NOT 3-class softmax!) |
| `ppocr-v5-en-rec` | `rec.onnx` (`7,830,888 B`) | `SAFE_COMMERCIAL` (`default_catalog`) | `x: [B,3,48,W] float32` | `fetch_name_0: [B,T,438] float32` (live ARM64 verified: `HELLO WORLD`, `HOW ARE YOU?`, `CHAPTER ONE`) |
| `ppocr-v5-ko-rec` | `rec.onnx` (`13,401,252 B`) | `SAFE_COMMERCIAL` (`default_catalog`) | `x: [B,3,48,W] float32` | `fetch_name_0: [B,T,11947] float32` (live ARM64 verified: `안녕하세요`) |
| `ppocr-v6-manga-rec-fp16` | `manga_rec_fp16.onnx` (`10,715,828 B`) | **`CHECK_MODEL_LICENSE`** (`opt_in_gated_catalog`, `Manga109-s`) | `x: [B,3,48,W] float16` | `fetch_name_0: [B,T,19055] float16` (live ARM64 verified; note: companion `det/manga_det_fp16.onnx` overflows to **100% NaN** on CPU — use FP32 `det/manga_det.onnx`!) |

*(Exact SHA-256 hashes and pinned commit SHAs are single-sourced in [`assets/manifests/models.json`](../assets/manifests/models.json) and verified by `scripts/verify_licenses.py` — never hand-copied into prose!)*

---

## 2. Zero-Copy FFI & Handle Contracts

### 2.1 Control Plane (`best_ffi` JSON C-ABI — Live Today)
All 7 `best_neural` entrypoints exposed by `libbest_ffi.so` (`rust/crates/best_ffi/src/c_api.rs`):
1. `best_ffi_neural_plan_tiles(json_ptr)` → `TileWindow[]`
2. `best_ffi_neural_sort_order(json_ptr)` → regions with `reading_order` indices
3. `best_ffi_neural_resolve_script(json_ptr)` → Unicode `ScriptEvidence` + resolved `LanguageCode`
4. `best_ffi_neural_validate_translation(json_ptr)` → strict `region_id`-verified `TranslatedRegion[]`
5. `best_ffi_neural_build_prompt(json_ptr)` → `{system_prompt, user_prompt}`
6. `best_ffi_neural_context_upsert(json_ptr)` → SQLite FTS5 glossary / approved memory write
7. `best_ffi_neural_context_query(json_ptr)` → budget-capped `RetrievedContext`

**Ownership & Safety Invariants (Non-Negotiable):**
- Every input `*const c_char` is borrowed **only for the duration of the call**; Rust never stores the raw pointer or frees caller memory.
- Every returned `*mut c_char` is allocated via `CString::into_raw()` and **MUST** be freed exactly once by Dart via `best_ffi_free_string(ptr)` inside a `try { ... } finally { ... }` block.
- Every `extern "C"` entrypoint wraps its body in `std::panic::catch_unwind`; **zero Rust panics may cross the C-ABI**. Failures return deterministic JSON error envelopes `{"ok": false, "error": "..."}` (and successes return `{"ok": true, ...}`; `best_ffi_version()` returns `best_ffi/0.1.0 (14 crates, neural)`).
- Headless Dart tests automatically use pure-Dart fallbacks inside `BestRustBridge` when `libbest_ffi.so` is absent on host CI.

### 2.2 Binary Data Plane & Zero-Copy Handle Contract (Pixel & Tensor Path)
JSON is **strictly forbidden** for raw image pixels, masks, or model weights!
1. **Model Weights:** Passed **exclusively as verified app-private filesystem paths** to `OrtEnvironment.createSession(path)` (off-heap `mmap`/native buffers). JVM heap never reads a `.onnx` or `.gguf` byte array.
2. **Decoded Image Buffers (Kotlin ↔ ORT / Rust):**
   - **Preferred Path:** Direct `java.nio.ByteBuffer.allocateDirect(...)` / `FloatBuffer` / `ShortBuffer` (native order) reused from a bounded scratch pool — zero JVM GC churn, zero Base64 serialization.
   - **Dart ↔ Rust Heavy Pixels (Future Tile/Mask Ops):** Pass opaque struct handle (`*mut BestBufferHandle`) or shared direct pointer + `(len, width, height, stride, format)` with explicit `best_ffi_buffer_free(handle)` — `copy-count = 0` inside Dart heap.
   - **Dart ↔ Kotlin `MethodChannel` Large Images:** Pass **cached file path / content-addressed key** (or read-only fd) rather than pushing 12 MB+ `Uint8List` copies over Binder (`TransactionTooLargeException` hits at **1 MB**!).
3. **Opaque Lifecycle Handles:**
   - `SessionHandle` owns one loaded `OrtSession` + mutex + warmup flag + `last_used_epoch_ms`.
   - `ProcessingIdentity { series_id, chapter_id, page_id, generation_id, model_rev }` travels end-to-end with every job and gates commits (`allow_commit()` returns `false` if `generation_id < active_generation`).

```mermaid
flowchart LR
    UI["Flutter UI & State\n(Riverpod + BubbleOverlay)"]
    DART_FFI["BestRustBridge\n(dart:ffi JSON Control Plane)"]
    RUST["libbest_ffi.so\n(14 Crates + best_neural)"]
    CHAN["MethodChannel('app.best/neural')\n(File-Path / Metadata Plane)"]
    KT["NeuralEngineHost.kt\n(Kotlin + ORT 1.32.0)"]
    DISK["App-Private Storage\n(Models SHA-256 + SQLite WAL)"]

    UI <--> DART_FFI
    DART_FFI <-->|"JSON + best_ffi_free_string\ncatch_unwind"| RUST
    UI <--> CHAN
    CHAN <--> KT
    KT <-->|"Off-heap mmap path\nDirect Float/ShortBuffer"| DISK
    RUST <-->|"SQLite FTS5 + File Locks"| DISK
```

---

## 3. All 12 Engineering Pillars

### Pillar 1 — Image Processing
- **Pre-decode Header Guard:** Inspect dimensions via header-only decode BEFORE allocating pixels. Hard ceiling: **40 MPx** for raw reader decode (`40 MPx ARGB ≈ 160 MB`); oversized imports downsample once safely or stream via tiled `BitmapRegionDecoder`.
- **Color Normalization:** Normalize non-sRGB ICC profiles cleanly where present; preserve byte-for-byte original downloaded files on disk.
- **Webtoon Seam-Slicer:** `best_image` + `WebtoonDecoder.kt` slice extreme vertical strips at blank panel gaps so GPU textures never hit hardware `maxTextureSize` limits.
- **Adaptive Tiling (`best_neural::tiling`):** Standard (`H/W <= 2.2`, `W <= 1.15×H`) → 1 tile; Double Spread (`W > 1.15×H`) → 2 overlapping halves (right half prioritized first for manga); Tall Webtoon (`H/W > 2.2`) → tiles sized `1.55× width` capped at `1600 px`, `25%` overlap, deduplicated at `IoU >= 0.45` or containment `>= 0.78`.
- **Tiered Bubble Erasure Strategy:** (1) Analytic outer-ring (`8–12 px`) median flat fill → (2) Plane-removed smooth gradient fill → (3) Optional BubblePop FP16 mask (`bubble-pop-fp16`) → (4) Optional future cleared inpaint model (`LaMa Manga INT8` once pinned/verified). If variance stays noisy, **decline erase and draw legible outlined/badged overlay** rather than smearing artwork.

### Pillar 2 — AI Pipeline
- **Dual-Path Stages:**
  1. `Plan Tiles` (Rust `best_ffi_neural_plan_tiles`)
  2. `Detect Regions` (Kotlin ORT `detector-v4-s_int8.onnx` → `bubble`, `text_bubble`, `text_free` + perimeter color sample)
  3. `Segment Masks` (optional Kotlin ORT `bubble-pop-fp16` when Bubble Clean enabled)
  4. `Sort Reading Order` (Rust `best_ffi_neural_sort_order` decoupled from Arabic target)
  5. `Resolve Script & Route OCR` (Rust `best_ffi_neural_resolve_script` + `OcrRouter` → `ppocr-v5-en-rec`, `ppocr-v5-ko-rec`, consent-gated `ppocr-v6-manga-rec-fp16`, or opt-in ML Kit fallback)
  6. `Retrieve Story Context` (Rust `best_ffi_neural_context_query` → SQLite FTS5 glossary + approved memory)
  7. `Translate` (Local zero-key default path OR consented BYOK OpenAI-compat using `best_ffi_neural_build_prompt`)
  8. `Validate Mapping` (Rust `best_ffi_neural_validate_translation` enforcing exact `region_id` parity)
  9. `Polish Arabic & Render Overlay` (Arabic polisher + transliteration + idioms → non-destructive `BubbleOverlayWidget`)
- **Warm-Up & Serialization:** First inference after cold `OrtSession` load runs single-threaded to eliminate native race crashes; thread count caps to big cores (`<=6`, default `1` for background thermal safety).
- **Asymmetric Overlap (Slice 3):** CPU bubble cleanup runs concurrently while network BYOK LLM request is in flight; `page N+1` detection prepares behind `page N`'s LLM wait (bounded to `<=2` pages CPU / `<=4` pages fast flat-fill).

### Pillar 3 — Error Handling
- **Total Typed Errors (`EngineError`):** `InvalidInput`, `ChecksumMismatch`, `ModelMissing`, `MemoryBudgetExceeded`, `Cancelled { generation_id }`, `InvalidMapping`, `NetworkTransient`, `AuthFatal`, `QuotaExhausted`, `CaptivePortalNonJson`, `CorruptArchive`, `ThermalPaused`.
- **Retry & Fail-Fast Matrix:**
  - `401 / 403 / 404` / invalid model / missing API key: **Fail fast immediately** (never burn retries across 20 pages!).
  - `408 / 429 / 500 / 502 / 503 / 504`: **Retry up to 3×** (`2 s → 4 s → 8 s` with jitter, honoring `Retry-After` capped at `120 s`).
  - `4 MB` max HTTP reply body; `50 s` live-reader watchdog (`180 s` background chapter run); `30 s` default connect/read on fast endpoints.
  - Non-JSON reply (Wi-Fi captive portal): typed `CaptivePortalNonJson`, never silent crash.
- **Core Invariant:** **Never destroy or overwrite the original page image.** Untranslated/failed regions keep original artwork + clean retry badge + plain Arabic/English diagnostic message.

### Pillar 4 — Edge Cases (6 Concrete Stress State Machines)

#### (a) Network Disconnect Mid-Flow
```mermaid
stateDiagram-v2
    [*] --> Ready
    Ready --> Fetching: Start Download / Cloud BYOK
    Fetching --> Retrying: IO Timeout / 408 / 429 / 5xx
    Retrying --> Fetching: Backoff Elapsed (attempt <= 3)
    Retrying --> OfflinePaused: Retries Exhausted / No Connectivity
    Fetching --> FatalError: 401 / 403 / 404 / Quota / RedirectBlocked
    Fetching --> AtomicVerify: Stream Complete (bytes == expected)
    AtomicVerify --> Committed: SHA-256 Match (rename .part -> final)
    AtomicVerify --> CorruptDiscarded: SHA-256 Mismatch (delete .part)
    OfflinePaused --> Fetching: Connectivity Restored + User/Queue Resume
    FatalError --> Ready: User Fixes Key / Switches to Local Path
    CorruptDiscarded --> Ready: Retry Clean
    Committed --> [*]
```
*Invariant:* Partial `.part` downloads keep byte offsets for HTTP `Range` resume (`If-Range`/ETag mismatch restarts cleanly at `0`); cloud translation disconnect leaves original manga page untouched and never silently routes to a different cloud vendor.

#### (b) RAM / OOM Stress & Thermal Throttling
```mermaid
stateDiagram-v2
    [*] --> Normal
    Normal --> Constrained: onTrimMemory(MODERATE) or RSS > 75% Budget
    Normal --> ThermalPause: PowerManager.THERMAL_STATUS_SEVERE or Battery < 15% (unplugged)
    Constrained --> Normal: Pressure Cleared + Idle 10s
    Constrained --> EmergencyRelease: onTrimMemory(CRITICAL / RUNNING_LOW)
    EmergencyRelease --> LowMemMode: Unload Idle ORT Sessions + Drop Prefetch + Cap LRU 24MB
    LowMemMode --> Constrained: Next User Page Request (1 Heavy Model Max)
    ThermalPause --> Normal: Thermal < MODERATE or Charger Attached / User Override
    EmergencyRelease --> SkippedGuard: Image > 40MPx Header Check
```
*Invariant:* `MemoryMode::LowMemory` enforces `max_concurrent_heavy_models = 1` and `prefetch_ahead_pages = 1`; idle sessions unload immediately on background (`UI hidden`), active ones `5 s` after completing last generation.

#### (c) OCR Failure / Hallucination / Script Ambiguity
```mermaid
stateDiagram-v2
    [*] --> CropReady
    CropReady --> ScriptResolve: best_ffi_neural_resolve_script(text, chapter_hint)
    ScriptResolve --> PrimaryOcr: Unambiguous Script / Installed Backend
    ScriptResolve --> ChapterHintFallback: Ambiguous (e.g., lone Han)
    ChapterHintFallback --> PrimaryOcr: Hint Present
    ChapterHintFallback --> KeepOriginal: Still Unknown (Ask User Language)
    PrimaryOcr --> ConfidenceGate: CTC Decode + Mean Token Conf
    ConfidenceGate --> Accepted: Conf >= 0.65 & No Repeat Loop & Not Lone Artifact
    ConfidenceGate --> ContrastRetry: Empty / Conf < 0.65 (Otsu Invert + 2x Upscale)
    ContrastRetry --> ConfidenceGate: Second Pass Complete
    ConfidenceGate --> SecondaryLocalFallback: Still < 0.65 & Alternate Local Installed
    SecondaryLocalFallback --> Accepted: Alt Conf >= 0.65
    SecondaryLocalFallback --> MarkUncertain: Alt Also Low / Missing
    MarkUncertain --> KeepOriginal: Badge "SFX / Unreadable" (No Cloud Auto-Fallback!)
    Accepted --> [*]
```
*Invariant:* Low confidence **never** triggers silent Google Lens upload; hallucinated repeat loops collapse cleanly or degrade to `MarkUncertain` (tap-to-edit).

#### (d) Text Over Complex Artwork / Screentones / Vertical SFX
```mermaid
stateDiagram-v2
    [*] --> AnalyzeOuterRing
    AnalyzeOuterRing --> FlatFill: Ring Var Low & High Lum (Plain Balloon)
    AnalyzeOuterRing --> SolidCaptionFill: Ring Var Low & Mid/Dark Lum (Caption Box)
    AnalyzeOuterRing --> DeclineEraseCheck: Ring Var High (Screentone / Art / Gradient)
    DeclineEraseCheck --> BubblePopMask: Bubble Clean Enabled & Model Installed
    DeclineEraseCheck --> OutlinedOverlayOnly: No Model / Residual Too High / SFX Keep Mode
    BubblePopMask --> MaskQualityCheck: Evaluate Coverage & Perimeter Continuity
    MaskQualityCheck --> MaskedCleanRender: Clean Separation Verified
    MaskQualityCheck --> OutlinedOverlayOnly: Noisy Edge (Never Smear Artwork!)
    FlatFill --> TypesetArabic: Zero-Tracking Cairo/Amiri + Auto-Fit
    SolidCaptionFill --> TypesetArabic
    MaskedCleanRender --> TypesetArabic
    OutlinedOverlayOnly --> TypesetArabic: 0.16 Contrast Stroke + Semi-Opaque Pill
    TypesetArabic --> [*]
```
*Invariant:* User can always tap/hold any region to reveal the untouched source pixels immediately.

#### (e) Pinch-Zoom / Pan / Scroll During Active Translation
```mermaid
stateDiagram-v2
    [*] --> IdleViewing
    IdleViewing --> TranslatingGenN: Viewport Settled (450ms) -> submit(gen=N)
    TranslatingGenN --> GestureActive: Pinch / Pan / Fast Scroll Detected
    GestureActive --> CancelCheck: Keep Existing Patches Anchored in Image Coords
    CancelCheck --> GestureActive: Frame Rendering @ 60/120fps (Zero Blocking!)
    GestureActive --> IdleViewing: Gesture Settled -> bump(gen=N+1)
    TranslatingGenN --> CommitGate: Inference Finished for gen=N
    CommitGate --> PatchCommitted: scheduler.allow_commit(gen=N) == true
    CommitGate --> DroppedStale: gen=N < active_gen (Discard Quietly!)
    PatchCommitted --> IdleViewing: Fade In 180ms (No Layout Shift)
```
*Invariant:* Overlays live in **normalized image-space `[0..1]`** transformed inside the exact same matrix as the page `Image` — zero drift during 1×–8× zoom! Old async results can *never* flash onto a newly scrolled page.

#### (f) Crash / Process Death / Restart Recovery
```mermaid
stateDiagram-v2
    [*] --> RunningJob
    RunningJob --> DurableCheckpoint: Commit SQLite WAL After Every Page / Byte Range
    DurableCheckpoint --> ProcessKilled: OS Kill / Crash / Battery Loss
    ProcessKilled --> ColdStart: User Reopens App
    ColdStart --> IntegritySweep: Scan SQLite WAL + .part Files + Download Rows
    IntegritySweep --> ResumeQueued: Reset "running" Rows -> "queued" (Keep Completed Pages!)
    IntegritySweep --> PruneCorrupt: Delete Corrupt/Truncated .part + Orphan Temp Files
    IntegritySweep --> SafeModePrompt: >=3 Consecutive Launch Crashes (Disable Auto-Translate)
    ResumeQueued --> RunningJob: Foreground Resume / User Confirmation
    SafeModePrompt --> RunningJob: User Recovers / Exports Sanitized Crash Log
```
*Invariant:* Corrupt DB opens fall back gracefully to `MemoryLibraryRepository` for the session rather than white-screening or overwriting the user's file.

---

### Pillar 5 — Security & Privacy
- **Hardware Keystore:** All BYOK API keys, WebDAV passwords, and biometric guards use Android `Keystore` AES-GCM; keys decrypt strictly for request execution and are zeroized/dropped immediately after.
- **Transport Hardening:** HTTPS-only globally (loopback `127.0.0.1` allowed solely for local LAN/dev testing when explicitly selected by user); **HTTP redirects DISABLED** on API-key requests; `4 MB` max response body cap.
- **Zero-Secret Guarantees:** `best_ffi` scrubs secrets/tokens from diagnostic logs; backups (`.bestbak`) use **AES-256-GCM + PBKDF2-HMAC-SHA256 (150,000 iterations)** and **never** embed device API keys; server holds ciphertext only.
- **Archive & Input Defense:** `best_downloads` rejects zip-slip (`../`), absolute paths, symlinks, decompression bombs (`>200 MB` entry / `>256 MB` archive ratio checks), and validates magic bytes rather than file extensions.
- **Permission Minimalism:** No `MANAGE_EXTERNAL_STORAGE`, no `AD_ID`, no `REQUEST_INSTALL_PACKAGES`, no accessibility service abuse, no remote JS execution. Biometric lock hides covers/titles on lock screen.

### Pillar 6 — Offline-First
- **SQLite WAL First:** Library, chapters, progress, activity, downloads, and FTS5 story context live locally; `FileResource` sealed union lets the reader treat offline files identically to network pages without asking the network.
- **Atomic Model Packs:** `NeuralEngineHost.kt` downloads to `<id>.part` via HTTP `Range`, verifies byte size + pinned 64-char SHA-256, atomically renames on success, deletes on mismatch. Once installed, zero network calls occur during reading or local translation.
- **Offline Proof:** Dedicated CI/widget test mode executes reader + OCR/bridge fallback with mock offline clients proving zero hidden outbound calls.

### Pillar 7 — Scalability
- **Batched Queue Writes:** Adopt the verified batched SQLite transaction pattern (cuts 300-row queue inserts by ~25×!).
- **Indexed Search & Context:** FTS5 virtual tables for series glossary/memory; normalized fold column for instant library search across 10,000+ titles.
- **Bounded Memory/Disk:** `PageImageCache` (`160 MB` disk + `24` RAM LRU); live translation patch pruning beyond `3 viewports` (`96 MB` cap during full-page scans); split-per-ABI APKs (`arm64-v8a`, `armeabi-v7a`, `x86_64` + universal) keeping base APK lean with zero bundled heavy models.

### Pillar 8 — Maintainability
- **Strict Dependency DAG:** `best_app` → `best_ui` / `best_data` → `best_domain` (zero Flutter, zero I/O in `best_domain` and `best_data`!).
- **Single-Source Manifests:** `assets/manifests/models.json` + `fonts.json` generate `THIRD_PARTY_NOTICES.md` and `notices.generated.json`.
- **Additive SQLite Migrations:** Every schema version bump (`v1→v2→v3→v4...`) is strictly additive and unit-tested against older snapshots.
- **Small Focused Contracts:** `SourceAdapter` stays 5 methods; `NeuralEngineHost` stays focused on lifecycle + 3 inference primitives (`detectRegions`, `recognizeRegion`, `segmentBubble`).

### Pillar 9 — Testing
- **Rust Workspace:** `cargo check --workspace`, `cargo test --workspace` (unit + FTS5 + C-ABI `c_api.rs` round-trip + panic safety + golden coordinate/CTC fixtures), `cargo clippy --workspace --all-targets -- -D warnings`.
- **Dart / Flutter:** `best_domain` pure invariants, `best_data` in-memory `sqflite_common_ffi` migrations & merge proofs, `best_app` widget tests (`ar` RTL + `en` LTR + `320 dp` narrow phone + offline reader + mock HTTP BYOK).
- **License & Tooling Gates:** `python3 scripts/verify_licenses.py --self-test && python3 scripts/verify_licenses.py && python3 scripts/gen_third_party_notices.py --check && python3 -m unittest discover -s tool/tests -v`.
- **Real ARM64 Inference Bench:** `scripts/benchmark_neural_engine.py` executes real ONNX Runtime `1.32.0` inference on synthetic multilingual comic pages recording cold load, warm latency, peak RSS, and overlay output PNGs.
- **CI Release Build:** GitHub Actions runs `flutter analyze`, `flutter test`, `cargo-ndk`, and builds/uploads 4 signed split-ABI APK artifacts. Physical-device benchmarks (e.g., mid-range POCO X7 Pro) remain explicitly labeled `NOT TESTED` until executed on real hardware.

### Pillar 10 — Technical Debt Prevention
1. Zero hand-edited generated notices (`gen_third_party_notices.py --check` fails CI).
2. Zero duplicated test/font counts in marketing docs (read counts from CI output/manifests).
3. Zero unpinned model URLs (every manifest entry requires 40-char commit SHA + byte size + 64-char SHA-256).
4. Data-driven retired-model table tested so no preset default references a shut-down model ID.
5. Quarterly ADR expiry check: every `NOT TESTED` / `PARTIAL` item tracked in `docs/neural_engine/STATUS.md`.
6. Never let pure-Dart fallbacks diverge silently from Rust C-ABI contracts (shared JSON fixture tests).

### Pillar 11 — Anti-Patterns Ledger
All 20 cross-project anti-patterns (`AP-01` through `AP-20`) defined in [`01_EXPERTISE_AND_FLAW_MATRIX.md` §5](01_EXPERTISE_AND_FLAW_MATRIX.md#5-anti-patterns-permanently-rejected) apply here as hard architectural prohibitions. Summary of CI/Code-Review enforcement:
- `AP-01` (silent cloud OCR) → code review + offline mock HTTP assertion test.
- `AP-02/03/04/05/06` (JS exec, XOR, cleartext, redirects, secret leaks) → static grep + unit tests + `best_ffi` secret scrubber.
- `AP-08/20` (GPL/unpinned weights) → hard fail in `scripts/verify_licenses.py`.
- `AP-11` (all-neural bubble erase) → analytic outer-ring classifier precedes `segmentBubble` / inpaint.
- `AP-12` (LTR-only Arabic) → widget test asserting `Directionality.rtl` + `letterSpacing == 0` for Arabic.
- `AP-17` (JVM heap weight loading) → `NeuralEngineHost` accepts `File` paths only, never `ByteArray` weights.

### Pillar 12 — Architectural Decision Records (ADRs)

| ADR | Decision | Context & Alternatives Rejected | Consequences | Status |
|-----|----------|---------------------------------|--------------|--------|
| **ADR-001** | Hybrid **Flutter + Rust + narrow Kotlin host** | Rejected pure Kotlin Mihon fork (Android-only, merge churn) and pure Electron/WebView (heavy RAM). | Single UI for Android + future iOS; pure compute/crypto in 14 Rust crates; narrow Kotlin platform hooks. | Accepted |
| **ADR-002** | **ONNX Runtime `1.32.0` (MIT)** for neural inference | Rejected NCNN (`Yakuyomi-engine` GPL-3.0, Adreno Vulkan miscompute, dynamic-width issues) and bundled libtorch (huge desktop footprint). | Apache/MIT clean licensing, ARM64 XNNPACK/NNAPI evolution, exact tensor contracts verified locally. | Accepted |
| **ADR-003** | **Strict Default-Local Privacy Boundary** | Rejected `Chimahon`/`Mangatan` silent Google Lens auto-cascade. | Trust moat; zero surprise uploads; local failure never auto-routes to cloud. | Accepted |
| **ADR-004** | **Dual-Path Translation (Zero-Key Local + Opt-In BYOK)** | Rejected cloud-only (`Yakuyomi`) and multi-GB LLM-default (`Panelglass` early). | Works out of the box with zero API keys; power users connect any OpenAI-compat model. | Accepted |
| **ADR-005** | **Single OpenAI-Compatible BYOK Protocol** | Rejected implementing 15 vendor-specific SDKs (`Overlay`). | Minimal attack/maintenance surface; covers OpenAI, DeepSeek, Gemini compat, Groq, OpenRouter, Ollama, LM Studio. | Accepted |
| **ADR-006** | **Two-Tier CI-Enforced Model License Firewall** | Rejected bundling `Manga109-s`/AGPL/CC-BY-NC-SA weights inside default catalog (`LemonMTL`, `Koharu`). | `default_catalog` = `SAFE_COMMERCIAL` only; `opt_in_gated_catalog` requires consent modal. | Accepted |
| **ADR-007** | **SQLite FTS5 Series Glossary & Approved Memory** | Rejected stateless 1-page translation (`Yakuyomi`, `LemonMTL`). | Fixes name/pronoun drift across chapters; user corrections permanently improve future pages. | Accepted |
| **ADR-008** | **Adaptive Tiling + Monotonic `generation_id` Fencing** | Rejected squashing webtoons to `640×640` and racing async callbacks on scroll. | Crisp bubble OCR on tall strips + zero overlay flicker during pinch-zoom/scroll. | Accepted |
| **ADR-009** | **Declarative HTTPS JSON Source Packs** | Rejected arbitrary APK DEX (`Mihon`) and remote JS (`Hikari`, `VeneraX`). | Eliminates in-process RCE supply-chain risk while keeping extensible catalogs. | Accepted |
| **ADR-010** | **Deferred Brand Cutover (`best` → `Midad`, `app.midad.reader`)** | Rejected mid-sprint rename breaking active CI/tests/signing paths. | Execute cleanly in dedicated Slice 0 commit with DB/backup migration compatibility once owner signs off. | Proposed |
