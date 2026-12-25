# 00 — Master Architecture Blueprint

> **Clean-Room Synthesis (Stages 2 & 3)**  
> **Target Product:** Proprietary, closed-source commercial Manga, Manhwa & Live-Translation App (first-class Arabic/RTL alongside English/CJK)  
> **Stack:** Flutter (Dart, Impeller 60/120fps) ↔ `flutter_rust_bridge` v2 ↔ Rust Workspace (async Tokio, SQLite WAL, unified tile/asset pipeline, on-device vision/OCR/inpainting/translation orchestration)  
> **Inputs:** Strictly derived from the 14 clean-room audit files under `./blueprint/audits/` (`_INDEX.md`, `_PROGRESS.md`, `_SIGNAL_MATRIX.md`, and audits #1–#10). No third-party source code was inspected or copied.

---

## 1. System Vision & Clean-Room Boundary

### 1.1 Architectural Pillars

1. **Native 60/120fps Reading First:** Flutter owns UI, gestures, animations, Impeller shaders, and live HarfBuzz vector typography; Rust owns I/O, decoding, tiling, seam-stitching, SQLite, networking, ML inference, and sync. No GPU is required to open, browse, or read content.
2. **Zero-Silent-Cloud-Fallback Privacy Invariant:** Default OCR and deterministic bubble cleanup run **100% on-device**. Any network call that leaves the device requires explicit user opt-in and displays a mandatory Privacy Scope Badge (`[On-Device Only]`, `[Text-Only Cloud]`, `[Crop Image Cloud]`). Automatic silent fallback from local OCR to remote vision (e.g., Google Lens) is structurally prohibited.
3. **Strict Commercial License Gate:** Bundled and recommended defaults are strictly `[SAFE_COMMERCIAL]` (Apache-2.0 / MIT / BSD-3-Clause / SIL OFL 1.1), SHA-256 pinned in single-source JSON manifests (`assets/manifests/models.json`, `assets/manifests/fonts.json`). `[CHECK_MODEL_LICENSE]` assets are opt-in/BYOM behind explicit consent gates. `[GPL_BEHAVIOR_ONLY]` code, weights, and runtime filter lists are hard-banned by CI.
4. **Arabic-First & Global Quality:** First-class RTL shaping (`UAX #9` via Flutter/HarfBuzz), 1.35×–1.45× Arabic leading (zero tashkeel clipping), hyphenation disabled for Arabic/CJK, SIL OFL 1.1 Arabic comic font pack screened by real glyph coverage, grammatical gender/pronoun tagging in series glossaries, register control (`light_fusha` / `formal_fusha` / `modern_casual`), Unicode-aware word boundaries (never ASCII `\b`), and localized Arabic + English error explanations.
5. **Single Content-Addressed Asset Pipeline:** Reader, Preloader, Offline Downloads, OCR, and Studio all address pages via a single opaque `AssetHandle` backed by Rust (`best_store` + `best_downloads`). Reading online promotes already-cached bytes to offline downloads with zero re-fetch, and OCR/translation caches survive online-to-offline transitions.

### 1.2 High-Level System Architecture

```mermaid
flowchart TB
    subgraph Flutter["Flutter Client (60/120fps Impeller UI)"]
        UI["Minimalist OEM UI & Adaptive Breakpoints (600/840 dp)"]
        READER["Reader Viewport (Slivers, Gestures, Pinch/Zoom, E-Ink)"]
        TYPESET["Vector Typesetting Overlay (HarfBuzz RTL/CJK ParagraphBuilder)"]
        STATE["Riverpod State & Stream Providers"]
        MODULES_UI["Optional Feature Packages (Studio, Insights, Sync, Immersion, Novel)"]
    end

    subgraph Bridge["flutter_rust_bridge v2 (Zero-Copy Handle & Stream Layer)"]
        FFI_HANDLE["Opaque AssetHandle & TileDescriptor RPC"]
        FFI_STREAM["StreamSink<PipelineEvent | DownloadProgressEvent>"]
        TEX["Platform TextureRegistry (SurfaceTexture / CVPixelBuffer) + Micro-Patch Files"]
    end

    subgraph Core["Rust Core Workspace (Single Tokio Runtime)"]
        STORE["best_store (SQLite WAL, SemVer Migrations, Content-Addressed Registry)"]
        IMG["best_image (40 MPx Guard, Webtoon Seam-Stitch, Tiling, sRGB)"]
        VISION["best_vision (ONNX Runtime CPU/Auto-Probe, Dual-Pass Det, OCR, 3-Tier Erase)"]
        TRANS["best_translate (Series Memory, Cache Hashing, Retry Taxonomy, Arabic Polisher)"]
        SRC["best_sources (Local/OPDS/Komga/Kavita, Ed25519 Wasm Sandbox, Ban-Safe Pacer)"]
        DL["best_downloads (Unified Queue, Model/Font SHA-256 Mirror Manager, Delta Updater)"]
    end

    subgraph Optional["Modular Plugin Crates (Cargo Feature Flags — Subsystems 7–11)"]
        STUDIO["best_studio (Proofread, Clean Export, CSV Round-Trip)"]
        INSIGHTS["best_insights (Heatmaps, Token Telemetry, Release Calendar)"]
        SYNC["best_sync (WebDAV Conditional Writes, mTLS QR P2P Sync)"]
        IMMERSION["best_immersion (Native Yomitan Dict, Anki Bridge, .mokuro)"]
        NOVEL["best_novel (Multi-Volume EPUB Engine & Progress Sync)"]
        NIGHT["best_night (Shader Presets & Optional BYOM Night-Read)"]
    end

    UI --> STATE
    READER --> TYPESET
    READER --> STATE
    MODULES_UI --> STATE
    STATE <--> FFI_HANDLE
    FFI_STREAM --> STATE
    READER -.-> TEX
    TYPESET -.-> TEX

    FFI_HANDLE --> STORE
    FFI_HANDLE --> IMG
    FFI_HANDLE --> VISION
    FFI_HANDLE --> TRANS
    FFI_HANDLE --> SRC
    FFI_HANDLE --> DL
    FFI_HANDLE -.-> STUDIO
    FFI_HANDLE -.-> INSIGHTS
    FFI_HANDLE -.-> SYNC
    FFI_HANDLE -.-> IMMERSION
    FFI_HANDLE -.-> NOVEL
    FFI_HANDLE -.-> NIGHT

    VISION --> IMG
    TRANS --> STORE
    DL --> STORE
    SRC --> DL
    IMG --> STORE
```

---

## 2. Complete Resolution Table — All 17 Contradictions (+ Deepening Items #18–#22)

Every contradiction identified in `_SIGNAL_MATRIX.md` Section E is resolved below into one unambiguous architectural stance.

| # | Contradiction | Competing Audit Positions | Single Architectural Decision | Rationale & Owning Layer |
|---|---|---|---|---|
| **1** | **`manga-ocr` licence conflict** | Panelglass/VeneraX list Apache-2.0 (with Manga109-s/CC-100 caveats); overlay-translator states no declared ONNX model card and warns against redistribution. | Classify **`[CHECK_MODEL_LICENSE]`**. Optional/BYOM download only with explicit Manga109-s/CC-100 provenance prompt. Default commercial OCR is **PP-OCRv5 mobile / PP-OCRv6 RapidOCR** (Apache-2.0) + **PP-LCNet orientation** (Apache-2.0). | Eliminates redistribution exposure while keeping Japanese manga power-users able to opt in with informed consent. (`best_vision`, `models.json`) |
| **2** | **`LaMa` licence & role conflict** | Panelglass lists LaMa ONNX Apache-2.0; LemonMTL lists LaMa Manga 512 INT8 MIT/Apache-2.0; Koharu pairs LaMa with diffusion models; Yakuyomi retired LaMa for GPL AOT-GAN. | **3-tier deterministic cleanup FIRST.** Optional neural tier supports **Hayai Inpaint Nano 512 ONNX** (~9.2 MB, Apache-2.0) and **LaMa Manga 512 INT8 ONNX** (~59 MB, MIT weights / Apache-2.0 export, pinned SHA-256, 4 GB+ RAM suggestion). Output strictly clipped to dilated text mask. Ban GPL AOT-GAN and heavy desktop diffusion models. | Gives fast, artifact-free bubble erasing by default and permissive neural reconstruction only where artwork warrants it. (`best_vision`) |
| **3** | **`Gemma 4` licence split** | Overlay-translator notes Apache-2.0 for QAT GGUF; Panelglass ships Gemma 4 E2B under Gemma Terms of Use; Koharu flags "check model card." | Conservatively classify **`[CHECK_MODEL_LICENSE]`** (Gemma Terms of Use). Never bundled or default. Optional gated download (≥8 GB RAM + explicit terms acceptance). `[SAFE_COMMERCIAL]` optional local LLM tier is **Qwen 3 0.6B** (~639 MB) / **Qwen 2.5 1.5B Instruct** (~1.6 GB, Apache-2.0, card pinned). | Protects commercial distribution from Terms-of-Use prohibited-use or license ambiguity. (`best_translate`, `models.json`) |
| **4** | **`Hayai OCR` licensing/size conflict** | LemonMTL treats Hayai OCR v2.7 Supernova (~191 MB) as Apache-2.0; Koharu says verify each model card; Hayai Inpaint Nano (~9 MB) is separately Apache-2.0. | Split strictly by artifact: **Hayai Inpaint Nano 512** = **`[SAFE_COMMERCIAL]`** (Apache-2.0, pinned SHA-256). **Hayai OCR v2.7 Supernova + ~2 MB tokenizer** = **`[CHECK_MODEL_LICENSE]`** until upstream card/dataset terms are legally cleared. Default OCR stays PP-OCRv5/v6 Apache-2.0. | Prevents bundling an unverified ~2 MB tokenizer or ~191 MB OCR weight while benefiting from the fast 9 MB inpainter. (`best_vision`, `models.json`) |
| **5** | **Remote OCR privacy stance** | Mangatan "Automatic" silently falls back to Google Lens; Chimahon defaults to Lens; Yomihon mixes online/local behind a toggle; Panelglass/VeneraX isolate local vs cloud. | **Hard Zero-Silent-Cloud-Fallback rule.** OCR defaults 100% on-device. Cloud OCR/vision requires explicit per-engine opt-in with Privacy Scope Badge (`[On-Device Only]` / `[Text-Only Cloud]` / `[Crop Image Cloud]`). Failures yield typed errors + one-tap manual action, never silent upload. | Trust and commercial compliance for private/local libraries and sensitive user content. (`best_vision`, `best_translate`, Flutter UI) |
| **6** | **Performance & device claims** | LemonMTL claims ~5 s/page (37 MB defaults); Panelglass measures 5–15 s/screen and 1.7–3.4 GB PSS for local LLMs; Koharu requires GPU; Yakuyomi runs CPU-only + cloud LLM. | **Device-tiered honest profiles:** (a) On-device vision runs on all 64-bit phones (~0.8–2.0 s/page); (b) Translation defaults to cheap text-only cloud LLM (BYOK or optional managed credit pool); (c) Optional local small LLMs gated to ≥6–8 GB RAM with visible RAM/speed tags; (d) Optional 512 px crop vision mode. Reading never requires a GPU or ML model. | Matches real mobile thermal/RAM physics without locking out mid-range devices. (`best_vision`, `best_translate`, onboarding UI) |
| **7** | **GPU / NPU acceleration** | Overlay-translator calls Vulkan experimental; Yakuyomi found Vulkan miscomputed AOT-GAN on Adreno; Panelglass uses Adreno FP32 exception & CPU default; Koharu uses unified GPU. | **CPU-First** via ONNX Runtime CPU/XNNPACK/MLAS pinned to fast big-core pool (2–6 threads, off-heap). Opt-in **Auto-Probe Acceleration** (CoreML/NNAPI/QNN/Vulkan) runs a frozen parity fixture against CPU reference (catches Adreno FP16 corruption) + speedup check before enabling; automatic silent fallback to CPU on mismatch/error. Per-layer precision pinned (never blind all-FP16 on CTC/transformer heads). | Eliminates silent garbage outputs and driver crashes while capturing acceleration where verified safe. (`best_vision`) |
| **8** | **Inpainting strategy** | Koharu uses tiered flat→Telea→model under masks; LemonMTL has zero flat-fill fallback; Yakuyomi toggles flat vs AOT-GAN; Panelglass floods/rays with optional LaMa; VeneraX is model-free. | **3-Tier Geometry-Aware Cleanup:** Tier 0 flat outer-ring fill (all ring pixels ≤16 levels from median, or avg ≤10 and max <64 — speech bubbles **never** enter neural inpaint); Tier 1 smooth plane-fit + Telea/ray fill with residual check; Tier 2 optional masked neural inpaint on ≤512 px panel-bounded 8-connected clusters (never crossing panel gutters), clipped strictly under dilated mask. Graceful backdrop-patch fallback when no model is installed. | Fastest, lowest-heat, highest-fidelity cleanup on mobile; avoids neural halos on clean white bubbles. (`best_vision`, `best_image`) |
| **9** | **Detection architecture** | Single detectors (DBNet in Yakuyomi, YOLO26n in Yomihon/Chimahon/Mangatan) vs Panelglass dual-pass (RT-DETR-v2 + PP-OCRv6 DBNet + ML Kit backstop). | **Adaptive Dual-Pass Cascade (100% Apache-2.0):** Pass 1 = bundled **ogkalu RT-DETR-v2 INT8** (~10.6–11.1 MB, 640×640) for balloons & dialogue. Pass 2 (enabled in "All Text + SFX" mode) = bundled **PP-OCRv6 Tiny / PP-OCRv5 mobile DBNet** (~1.8–4.8 MB) for brush SFX, deduplicated via centroid-inside / ≥30% overlap / <2% width / >50% page-area rules. Tall webtoons (>2× width) tiled at 1.5× width with 30% overlap; reading order via two-stage MST grouping. | Delivers strong brush-SFX recall without heavy GPL/AGPL layout models or mandatory ML Kit backstop. (`best_vision`) |
| **10** | **Translation context philosophy** | Koharu feeds corrected prior pages + retry taxonomy; Panelglass hashes glossary/pronouns/notes into cache keys; Yakuyomi sends 1 page stateless; LemonMTL uses instruction profiles/CSV. | **Series Memory + Bounded Rolling Window:** Per-series SQLite Glossary (with Arabic gender/pronoun tags) + Series Notes (≤500 chars) + Fuzzy Correction Memory (2,000 entries/scope), hashed directly into the translation cache key; plus compact rolling window of last 1–2 corrected pages (zero-padded keys `001`–`999`, dropped on small local models or context-overflow retry). | Preserves character voice and Arabic gender agreement across chapters while preventing prompt bloat and stale caches. (`best_translate`, `best_store`) |
| **11** | **Extension / source trust** | Yomihon/Chimahon use signed APK extensions; VeneraX runs arbitrary JS scripts; Mangatan mixes Dart/JS/Wasm; Koharu hardcodes 16 sites; Panelglass uses WebView. | **Three-Tier Safe Source Model:** Tier 1 built-in legal local archives (`CBZ/ZIP/PDF/7z/EPUB` + `ComicInfo.xml`), OPDS 1.2/2.0, Komga/Kavita/Suwayomi, WebDAV; Tier 2 **Ed25519-signed declarative JSON/YAML or `wasmi`-sandboxed Wasm connectors** with manifest-enforced domain allowlist (zero arbitrary APK or in-process JS execution); Tier 3 optional isolated HTTPS-only Web Lens browser (zero JS bridges). Zero automated Cloudflare/DRM bypass. | Strong supply-chain safety, iOS/Android/Desktop parity, and App Store compliance without forfeiting extensibility. (`best_sources`) |
| **12** | **Storage / permission philosophy** | LemonMTL requests all-files access (`MANAGE_EXTERNAL_STORAGE`); Panelglass keeps data app-private; Koharu uses single SQLite file; VeneraX supports portable desktop mode. | **App-Private Content-Addressed Store + Scoped Storage (SAF / iOS Document Picker)** for local libraries, imports, backups, and exports with a 64 MB free-space reserve. Zero `MANAGE_EXTERNAL_STORAGE`. Optional Desktop Portable Mode beside the executable. | Complies with Android/iOS scoped-storage rules and prevents silent gallery pollution or fragile path assumptions. (`best_store`, `best_downloads`) |
| **13** | **Sync scope** | Hikari uses proprietary Supabase; VeneraX uses WebDAV; Mangatan has unwired mTLS QR sync + wired Chimahon cloud sync; Koharu/Yomihon/LemonMTL are local-file only. | **3-Layer Zero-Lock-In Sync:** (1) Encrypted local backup archive (`.bestbak`, pre-import safety snapshot, API keys excluded by default); (2) **WebDAV Sync** with **HTTP conditional writes (`If-Match` / `If-None-Match`)**, 15 s idle / 30 s cap debounce, 13-category skip toggles, and QR config transfer; (3) Optional **Mutual-TLS QR P2P Sync** (`rustls` pinned certs over LAN/Tailscale, fully wired in UI in Phase 10). | Gives true multi-device parity with zero vendor server dependency and no blind last-writer-wins corruption. (`best_sync`) |
| **14** | **Reader-engine assumptions** | Koharu requires desktop GPU; Yakuyomi adds tablet/foldable spreads; VeneraX probes webtoon/paged + e-ink; Panelglass mirrors WebView; LemonMTL/overlay have no reader. | **Native Flutter 60/120fps Adaptive Reader** backed by Rust tile/decode pipeline (zero GPU requirement to open or read); 6 explicit modes + 4 s adaptive webtoon/paged probing; responsive phone/tablet/foldable double-page spreads with cover-alone shift; one-tap E-Ink mode. | Delivers best-in-class mobile/tablet ergonomics on every hardware tier. (Flutter `reader`, `best_image`) |
| **15** | **Security / legal posture** | Hikari allows cleartext globally, fail-open integrity, XOR obfuscation, `REQUEST_INSTALL_PACKAGES`; Panelglass fetches GPL-3.0 ad lists; others store plaintext keys in backups. | **Defense-in-Depth Baseline:** HTTPS-only globally (cleartext restricted strictly to explicit LAN/localhost hosts); OS Keystore/Keychain AES-GCM for secrets (decrypted only in-flight, never logged or included in default backups); zero redirect following on LLM APIs; 4 MB reply cap; zip-slip & decompression-bomb guards; CI license gate banning GPL weights and GPL ad-block lists (MIT StevenBlack fallback only if Web Lens is enabled). | Hardens commercial IP, user credentials, and distribution compliance against all audited security flaws. (Workspace-wide) |
| **16** | **Local-vs-cloud translation economics** | Yakuyomi cites ~$0.20 per 5,000 pages (~$0.001/chapter) via cheap cloud LLM vs 10–40× slower local LLMs; Panelglass ships 1.6–2.6 GB local LLMs; Koharu is local-first. | **Hybrid Economics:** Recommend low-cost **text-only cloud LLM** (BYOK or optional managed credit pool) for literary Arabic quality, near-zero heat, and ~$0.001–$0.003/chapter; offer optional Apache-2.0 local LLMs (Qwen 3 0.6B / Qwen 2.5 1.5B) and opt-in ML Kit for offline; preserve CSV external-chatbot round-trip inside Studio (Phase 8). | Balances unit economics, device battery/heat, and translation quality honestly for global and Arabic readers. (`best_translate`, `best_studio`) |
| **17** | **Preloading / network-privacy** | Yakuyomi bans prefetch and uses randomized jitter; Yomihon preloads next chapter within 5 pages; VeneraX auto-preloads and pre-translates chapters; Panelglass warms 3 viewports. | **Ban-Safe Default:** Zero browse-list prefetching; randomized jitter (800–2,200 ms) on background updates/detail fetches; offline snapshots + resumable per-source anchors; bounded in-chapter reader preload (3 pages ahead, 1 behind, cancelled immediately on fling); cross-chapter preload strictly Wi-Fi-only opt-in; thermal/battery pause gates (pause local inference on severe thermal, Battery Saver, or <15% off-charger). | Protects users from source IP bans and avoids wasting cellular data or draining battery. (`best_sources`, `best_downloads`, `best_image`) |

### 2.1 Deepening Pass Discrepancies (#18–#22)

| # | Item | Resolution |
|---|---|---|
| **18** | Cloud-first OCR defaults (Chimahon/Mangatan) vs on-device-first | Enforced by Decision #5: 100% on-device OCR default; remote vision/OCR is strictly explicit opt-in with Privacy Scope Badge. |
| **19** | Panelglass font inventory drift (21 overview vs 20 manifest) | Single-source `assets/manifests/fonts.json` generates bundled asset list, in-app font picker count, `THIRD_PARTY_NOTICES.md`, and CI checks. Zero hand-maintained prose counts. |
| **20** | Panelglass test-count drift (879 stale doc vs 962 actual) | CI publishes test counts and coverage artifacts directly from `cargo nextest` / `flutter test --machine` output; never hardcode counts in hand-written docs. |
| **21** | LemonMTL stale documentation (LaMa bundle claim, removed QuickCSV, Gemini-only image attach) | Model/capability metadata lives in typed Rust structs (`EngineCapabilities { supports_vision, supports_system_prompt, privacy_scope }`) driving both UI disable states and generated docs. |
| **22** | Mangatan unwired mTLS sync docs vs active UI | Phase-gated feature flags strictly hide unimplemented modules from production builds and user-facing docs; Phase 10 ships mTLS QR P2P sync only when end-to-end Flutter UI + integration tests pass. |

---

## 3. Flutter vs. Rust Responsibility Boundaries & `flutter_rust_bridge` FFI Contracts

### 3.1 Boundary Allocation

| Responsibility | Owner | Rationale |
|---|---|---|
| Adaptive Material/OEM UI, navigation, animations, sheets, theming | **Flutter** | Native 60/120fps Impeller rendering, RTL mirroring, single codebase across Android/iOS/Desktop. |
| Reader viewport scroll physics, pinch-zoom, double-tap, tap zones, E-Ink flash | **Flutter** | Zero-latency gesture arena and frame-accurate vsync scheduling. |
| Vector translated typography (`ParagraphBuilder`, HarfBuzz RTL, outlines, ruby) | **Flutter** | Crisp at 8× zoom, instant live reflow when changing font/size/glossary without re-OCR/re-inpaint. |
| Impeller fragment shaders (sharpening, clarity, warm/red/AMOLED tint) | **Flutter** | Single-pass GPU post-processing with live before/after split preview. |
| Header-only 40 MPx image guard, decoding, sRGB normalize, webtoon seam-stitch & tiling | **Rust (`best_image`)** | Off-Dart-heap memory control, predictable deterministic eviction, parallel worker pool. |
| ONNX Runtime vision (RT-DETR-v2, PP-OCRv6 DBNet, PP-OCRv5/v6 rec), 3-tier cleanup | **Rust (`best_vision`)** | Off-heap native weights, strict single-copy runtime, global lock discipline, zero GC pauses. |
| LLM orchestration, rolling context, series memory hash, retry taxonomy, Arabic polisher | **Rust (`best_translate`)** | Shared across foreground reader, background queue, and Studio; zero Dart isolate serialization overhead. |
| Local archives (`CBZ/7z/PDF/EPUB`), OPDS/Komga/Kavita, `wasmi` connectors, ban-safe pacer | **Rust (`best_sources`)** | Memory-safe parsing, strict domain-locked sandboxing, shared TLS/HTTP client. |
| SQLite WAL, content-addressed asset registry, resumable downloads, SHA-256 verification | **Rust (`best_store`, `best_downloads`)** | Single source of truth for durability, atomic writes, and cache budgets. |
| WebDAV conditional-write sync, `rustls` mTLS QR P2P sync, encrypted backups | **Rust (`best_sync`)** | Cryptographic hygiene, pinned certificates, background-safe networking. |
| Keystore/Keychain secret sealing, SAF/Document Picker, background foreground service, thermal API | **Flutter Platform Channel (thin)** | Native OS APIs invoked only on demand; secrets never logged or cached in Dart heap. |

### 3.2 Zero-Copy Media & Tile FFI Contracts

**Rule:** Raw multi-MB RGBA `Vec<u8>` page buffers are **never** copied across `flutter_rust_bridge` per frame. Flutter receives only opaque handles, geometric metadata, file-backed compressed WebP tile/micro-patch paths (5–30 KB per bubble), or platform GPU `TextureRegistry` IDs (`SurfaceTexture`/`HardwareBuffer` on Android, `CVPixelBuffer` on iOS).

```rust
// rust/crates/best_ffi/src/contracts.rs — Clean-room FFI contract specification

#[derive(Clone, Debug)]
pub struct AssetHandle {
    pub asset_id: String,         // SHA-256 content hash
    pub width: u32,
    pub height: u32,
    pub is_webtoon_strip: bool,
    pub slice_count: u32,
    pub local_path: String,       // App-private file-backed cache path (zero byte copy)
    pub texture_id: Option<i64>,  // Optional zero-copy GPU texture handle
}

#[derive(Clone, Debug)]
pub struct TileDescriptor {
    pub asset_id: String,
    pub slice_index: u32,
    pub y_offset_px: u32,
    pub width_px: u32,
    pub height_px: u32,
    pub tile_path: String,        // Disk-cached WebP/RAW-aligned tile
}

#[derive(Clone, Debug)]
pub enum PrivacyScope {
    OnDeviceOnly,
    TextOnlyCloud { provider_id: String },
    CropImageCloud { provider_id: String, max_edge_px: u32 },
}

#[derive(Clone, Debug)]
pub enum TextRole { Dialogue, Narration, SoundEffect, FreeText, Title }

#[derive(Clone, Debug)]
pub enum EraseTier { FlatFill, PlaneTelea, MaskedNeural, Declined }

#[derive(Clone, Debug)]
pub struct BalloonRoomPolygon {
    pub points_norm: Vec<(f32, f32)>, // Normalized 0.0..1.0 page coords (simplified contour)
    pub anchor_norm: (f32, f32),
    pub angle_deg: f32,
}

#[derive(Clone, Debug)]
pub struct TypesetBlock {
    pub block_id: String,
    pub reading_order: u32,
    pub role: TextRole,
    pub erase_tier: EraseTier,
    pub is_rtl: bool,
    pub source_text: String,
    pub translated_text: String,
    pub bbox_norm: [f32; 4],            // [x, y, w, h]
    pub room: BalloonRoomPolygon,       // Multi-text split room for live Flutter layout
    pub fill_argb: u32,
    pub stroke_argb: u32,
    pub stroke_ratio: f32,              // 0.0..0.125 em
    pub suggested_font_role: String,    // "dialogue" | "narration" | "sfx"
    pub confidence: f32,
    pub locked: bool,
}

#[derive(Clone, Debug)]
pub struct PageOverlayPatch {
    pub page_hash: String,
    pub patch_path: String,             // Tiny 5–30 KB WebP micro-patch containing ONLY erased artwork
    pub bbox_norm: [f32; 4],
    pub block: TypesetBlock,            // Flutter draws crisp vector text LIVE over patch_path
    pub engine_id: String,
    pub series_memory_hash: String,
}

#[derive(Clone, Debug)]
pub enum PipelineEvent {
    StageStarted { page_hash: String, stage: String },
    PatchReady { patch: PageOverlayPatch },           // Streamed live as each bubble finishes
    PageCompleted { page_hash: String, status: PageStatus, elapsed_ms: u32 },
    PageFailed { page_hash: String, code: u16, localized_reason: String, retryable: bool },
    JobPaused { job_id: String, reason: PauseReason },
}

#[derive(Clone, Debug)]
pub enum PageStatus { Translated, SkippedNoText, SkippedFiltered, Failed }

#[derive(Clone, Debug)]
pub enum PauseReason { UserRequested, SevereThermal, BatterySaver, LowBatteryNoCharger, Offline, ReaderBusy, FatalAuth }

#[derive(Clone, Debug)]
pub struct DownloadProgressEvent {
    pub job_id: String,
    pub completed_bytes: u64,
    pub total_bytes: Option<u64>,
    pub state: String,
    pub error_message: Option<String>,
}

// Primary async RPC entrypoints
// fn open_page_handle(chapter_id: String, page_index: u32, viewport_w: u32) -> Result<AssetHandle>;
// fn request_webtoon_tiles(asset_id: String, y_start: u32, y_end: u32) -> Result<Vec<TileDescriptor>>;
// fn start_page_translation(req: TranslationRequest, sink: StreamSink<PipelineEvent>) -> Result<String>;
// fn refit_page_blocks(page_hash: String, series_memory_hash: String) -> Result<Vec<TypesetBlock>>;
// fn enqueue_download(chapter_id: String, priority: u8, sink: StreamSink<DownloadProgressEvent>) -> Result<String>;
// fn trim_memory(pressure_level: u8) -> Result<()>; // Releases idle OCR/inpaint/LLM sessions
```

### 3.3 Concurrency, Threading & Native Safety Discipline

- **Single Tokio runtime** initialized once in Rust; UI thread never blocks on SQLite, image decode, or network I/O.
- **Single shared ONNX Runtime dynamic library** linked across the workspace (prevents duplicate thread pools and symbol collisions).
- **Locking model (informed by `yakuyomi-engine` lessons):**
  - A global async/blocking mutex guards multi-threaded native calls (RT-DETR-v2, PP-OCRv6 DBNet, neural inpainting) to prevent concurrent OpenMP team aborts.
  - Single-threaded OCR line-recognition nets bypass the global lock and execute concurrently across the big-core worker pool (2–6 threads, capped to fast performance cores; default 2 on mid-range).
  - HTTP cloud LLM calls run fully asynchronously on Tokio — **overlapping local CPU Tier 0/1/2 cleanup with in-flight network translation** so wall time ≈ `max(cleanup, llm)` rather than their sum.
  - **Mandatory single-threaded warm-up pass** runs on the first inference after loading a fresh native session to eliminate cold-session concurrent crashes.
- **Lifecycle & memory trim:** `trim_memory(level)` immediately unloads idle neural inpainting/OCR/LLM sessions on OS memory pressure; moving the app to background unloads an idle local LLM immediately and a busy one 5 s after its current generation finishes.

---

## 4. Unified SQLite Data Schema (WAL Mode, SemVer Migrations)

Single app-private database `best_core.db` opened with `PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000;`. Opening a DB with a higher `schema_major` fails closed without modifying the file.

```sql
-- 1. Schema versioning (SemVer, fail-closed on incompatible major)
CREATE TABLE schema_meta (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
-- Keys: schema_major (e.g. '1'), schema_minor (e.g. '0'), app_version, created_at

-- 2. Unified Content-Addressed Asset Registry (shared by Reader, Preloader, Downloads, OCR, Studio)
CREATE TABLE assets (
    sha256 TEXT PRIMARY KEY,
    kind TEXT NOT NULL CHECK(kind IN ('page','tile','cover','patch','epub_blob','dict','font','model')),
    rel_path TEXT NOT NULL,
    mime_type TEXT NOT NULL,
    byte_size INTEGER NOT NULL,
    width INTEGER,
    height INTEGER,
    pinned_by_download INTEGER NOT NULL DEFAULT 0, -- 1 = immune to TTL LRU eviction
    ref_count INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    last_accessed_at INTEGER NOT NULL,
    expires_at INTEGER                              -- NULL when pinned
);
CREATE INDEX idx_assets_evict ON assets(pinned_by_download, expires_at, last_accessed_at);

-- 3. Sources, Trust, Anchors & Offline Snapshots
CREATE TABLE sources (
    id TEXT PRIMARY KEY,
    tier TEXT NOT NULL CHECK(tier IN ('local','opds','self_hosted','wasm_connector','web_lens')),
    name TEXT NOT NULL,
    base_url TEXT,
    signing_fingerprint TEXT,       -- Ed25519 key fingerprint for Wasm/declarative connectors
    allowed_domains_json TEXT,      -- Strict domain allowlist enforced by Rust HTTP client
    update_mode TEXT NOT NULL DEFAULT 'chapter_id' CHECK(update_mode IN ('chapter_id','timestamp')),
    min_interval_ms INTEGER NOT NULL DEFAULT 1200,
    enabled INTEGER NOT NULL DEFAULT 1,
    pinned INTEGER NOT NULL DEFAULT 0,
    incognito INTEGER NOT NULL DEFAULT 0,
    trusted_at INTEGER
);

CREATE TABLE source_anchors (
    source_id TEXT PRIMARY KEY REFERENCES sources(id) ON DELETE CASCADE,
    last_series_id TEXT NOT NULL,
    last_chapter_marker TEXT,
    resume_cursor TEXT,
    updated_at INTEGER NOT NULL
);

CREATE TABLE source_snapshots (
    id TEXT PRIMARY KEY,
    source_id TEXT NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
    feed_kind TEXT NOT NULL,
    payload_json TEXT NOT NULL,
    trimmed_to_anchor INTEGER NOT NULL DEFAULT 0,
    captured_at INTEGER NOT NULL
);

-- 4. Unified Series Graph, Chapters, Categories & Collections
CREATE TABLE series (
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
    scoped_settings_json TEXT,      -- Per-series overrides (inherits device -> global)
    in_library INTEGER NOT NULL DEFAULT 0,
    predicted_next_update_at INTEGER,
    median_cadence_sec INTEGER,
    last_checked_at INTEGER,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,             -- Tombstone for sync
    UNIQUE(source_id, remote_id)
);

CREATE TABLE chapters (
    id TEXT PRIMARY KEY,
    series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    stable_chapter_id TEXT NOT NULL, -- Never falls back to timestamp on bad catalogs
    title TEXT NOT NULL,
    number_raw TEXT,                 -- Preserves '0', '12.5', extras
    number_sort REAL,
    is_special INTEGER NOT NULL DEFAULT 0,
    is_downloaded INTEGER NOT NULL DEFAULT 0,
    page_count INTEGER,
    published_at INTEGER,
    fetched_at INTEGER NOT NULL,
    UNIQUE(series_id, stable_chapter_id)
);

CREATE TABLE reading_progress (
    chapter_id TEXT PRIMARY KEY REFERENCES chapters(id) ON DELETE CASCADE,
    series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    page_index INTEGER NOT NULL DEFAULT 0,
    scroll_offset_norm REAL NOT NULL DEFAULT 0.0,
    is_read INTEGER NOT NULL DEFAULT 0,
    is_bookmarked INTEGER NOT NULL DEFAULT 0,
    last_read_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

CREATE TABLE categories (
    id TEXT PRIMARY KEY,
    parent_id TEXT REFERENCES categories(id) ON DELETE SET NULL, -- Nested folders
    name TEXT NOT NULL COLLATE NOCASE,
    sort_order INTEGER NOT NULL DEFAULT 0,
    sort_rule TEXT NOT NULL DEFAULT 'last_read_desc',
    hidden INTEGER NOT NULL DEFAULT 0,
    include_in_updates INTEGER NOT NULL DEFAULT 1,
    UNIQUE(parent_id, name)
);

CREATE TABLE series_categories (
    series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
    PRIMARY KEY(series_id, category_id)
);

CREATE TABLE collections (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    layout_mode TEXT NOT NULL DEFAULT 'merged' CHECK(layout_mode IN ('merged','tabbed')),
    cover_sha256 TEXT REFERENCES assets(sha256),
    updated_at INTEGER NOT NULL
);

CREATE TABLE collection_members (
    collection_id TEXT NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
    series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    position INTEGER NOT NULL,
    PRIMARY KEY(collection_id, series_id)
);

-- 5. Persisted Unified Queues (Downloads, Translation, Night-Read)
CREATE TABLE download_jobs (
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

CREATE TABLE translation_jobs (
    id TEXT PRIMARY KEY,
    chapter_id TEXT NOT NULL REFERENCES chapters(id) ON DELETE CASCADE,
    job_kind TEXT NOT NULL DEFAULT 'translate' CHECK(job_kind IN ('translate','ocr_only','night_read','export_clean')),
    scope_json TEXT NOT NULL,       -- Selected stages & pages
    privacy_scope TEXT NOT NULL,    -- 'on_device_only' | 'text_only_cloud' | 'crop_image_cloud'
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

-- 6. OCR Geometry Cache & Permanent Translation Results
CREATE TABLE ocr_pages (
    page_hash TEXT NOT NULL,
    detector_ver TEXT NOT NULL,
    ocr_model_id TEXT NOT NULL,
    image_w INTEGER NOT NULL,
    image_h INTEGER NOT NULL,
    block_count INTEGER NOT NULL,
    created_at INTEGER NOT NULL,
    PRIMARY KEY(page_hash, detector_ver, ocr_model_id)
);

CREATE TABLE ocr_blocks (
    id TEXT PRIMARY KEY,
    page_hash TEXT NOT NULL,
    detector_ver TEXT NOT NULL,
    ocr_model_id TEXT NOT NULL,
    reading_order INTEGER NOT NULL,
    role TEXT NOT NULL CHECK(role IN ('dialogue','narration','sfx','free','title')),
    erase_tier TEXT NOT NULL CHECK(erase_tier IN ('flat_fill','plane_telea','masked_neural','declined')),
    bbox_json TEXT NOT NULL,         -- Normalized [x,y,w,h]
    room_polygon_json TEXT NOT NULL, -- Simplified contour polygon for live reflow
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

CREATE TABLE translation_results (
    page_hash TEXT NOT NULL,
    source_lang TEXT NOT NULL,
    target_lang TEXT NOT NULL,
    engine_id TEXT NOT NULL,
    series_memory_hash TEXT NOT NULL, -- Hash of glossary + pronouns + notes + register
    prompt_ver TEXT NOT NULL,
    blocks_json TEXT NOT NULL,        -- Array of TypesetBlock translations + font overrides
    status TEXT NOT NULL CHECK(status IN ('translated','skipped','failed')),
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,               -- Sync tombstone
    PRIMARY KEY(page_hash, source_lang, target_lang, engine_id, series_memory_hash, prompt_ver)
);

-- 7. Series Memory, Arabic Gender/Pronoun Glossary & Fuzzy Correction Memory
CREATE TABLE series_glossary (
    id TEXT PRIMARY KEY,
    scope_series_id TEXT REFERENCES series(id) ON DELETE CASCADE, -- NULL = global/shared
    shared_group_id TEXT,
    source_term TEXT NOT NULL,
    target_term TEXT NOT NULL,
    source_lang TEXT NOT NULL,
    target_lang TEXT NOT NULL,
    gender_tag TEXT CHECK(gender_tag IN ('masc','fem','plural','neutral')), -- Arabic verb/adj agreement
    pronoun_hint TEXT,               -- 'he' | 'she' | 'they' | 'هو' | 'هي' | 'هم'
    category TEXT NOT NULL DEFAULT 'name',
    case_sensitive INTEGER NOT NULL DEFAULT 0,
    enabled INTEGER NOT NULL DEFAULT 1,
    updated_at INTEGER NOT NULL
);

CREATE TABLE series_notes (
    series_id TEXT PRIMARY KEY REFERENCES series(id) ON DELETE CASCADE,
    register TEXT NOT NULL DEFAULT 'light_fusha' CHECK(register IN ('light_fusha','formal_fusha','modern_casual')),
    notes_text TEXT NOT NULL DEFAULT '', -- Capped 500 chars
    updated_at INTEGER NOT NULL
);

CREATE TABLE correction_memory (
    id TEXT PRIMARY KEY,
    scope_id TEXT NOT NULL,          -- series_id or 'global' (capped 2,000/scope)
    source_text TEXT NOT NULL,
    corrected_text TEXT NOT NULL,
    source_lang TEXT NOT NULL,
    target_lang TEXT NOT NULL,
    hit_count INTEGER NOT NULL DEFAULT 1,
    updated_at INTEGER NOT NULL
);
CREATE INDEX idx_corr_scope ON correction_memory(scope_id, updated_at DESC);

-- 8. Reading Statistics, Token Telemetry & Insights
CREATE TABLE reading_sessions (
    id TEXT PRIMARY KEY,
    series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    chapter_id TEXT NOT NULL REFERENCES chapters(id) ON DELETE CASCADE,
    started_at INTEGER NOT NULL,
    ended_at INTEGER NOT NULL,
    duration_sec INTEGER NOT NULL,
    pages_read INTEGER NOT NULL,
    estimated_chars INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE daily_stats (
    day_key TEXT NOT NULL,           -- YYYY-MM-DD (split across midnight)
    provider_id TEXT NOT NULL DEFAULT '',
    reading_sec INTEGER NOT NULL DEFAULT 0,
    chapters_read INTEGER NOT NULL DEFAULT 0,
    pages_read INTEGER NOT NULL DEFAULT 0,
    pages_translated INTEGER NOT NULL DEFAULT 0,
    prompt_tokens INTEGER NOT NULL DEFAULT 0,
    completion_tokens INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY(day_key, provider_id)
);

-- 9. External Trackers & Sync State (WebDAV Conditional Writes + mTLS Peers)
CREATE TABLE trackers (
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

CREATE TABLE sync_state (
    peer_id TEXT PRIMARY KEY,        -- WebDAV URL hash or mTLS cert SHA-256 fingerprint
    mode TEXT NOT NULL CHECK(mode IN ('webdav','mtls_p2p')),
    remote_etag TEXT,                -- Strict If-Match / If-None-Match precondition
    last_synced_at INTEGER,
    skip_categories_json TEXT,       -- 13-category skip toggles
    pinned_cert_sha256 TEXT,
    paired_addresses_json TEXT       -- LAN / Tailscale multi-address list
);

-- 10. Verified Installed Models & Fonts (Driven by Single-Source Manifest)
CREATE TABLE installed_models (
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

CREATE TABLE installed_fonts (
    id TEXT PRIMARY KEY,
    family_name TEXT NOT NULL,
    script_coverage_json TEXT NOT NULL, -- Real HarfBuzz glyph coverage flags
    sha256 TEXT NOT NULL,
    spdx TEXT NOT NULL,
    role TEXT NOT NULL CHECK(role IN ('ui','dialogue','narration','sfx','user_import')),
    local_path TEXT NOT NULL,
    is_bundled INTEGER NOT NULL DEFAULT 0
);
```

---

## 5. Modular Workspace Structure (`lib/` + `rust/crates/*`)

```text
best/
├── assets/
│   ├── manifests/
│   │   ├── models.json                 # Single-source pinned model catalog + SHA-256 + SPDX
│   │   └── fonts.json                  # Single-source curated SIL OFL / Apache-2.0 fonts
│   ├── fonts/                          # Bundled minimal Arabic/Latin UI + comic fonts
│   └── models/                         # Bundled ~13 MB Apache-2.0 detection core (RT-DETR-v2 + DBNet Tiny + PP-LCNet)
├── scripts/
│   ├── verify_licenses.py              # CI hard-ban check for [GPL_BEHAVIOR_ONLY] & notice drift
│   └── gen_third_party_notices.py      # Auto-generates THIRD_PARTY_NOTICES.md + in-app Licenses JSON
├── THIRD_PARTY_NOTICES.md              # Generated — never hand-edited
├── lib/                                # Flutter Client (60/120fps Impeller UI)
│   ├── main.dart
│   ├── app/                            # Adaptive shell (600/840 dp), themes, RTL locale routing
│   ├── core/                           # FRB bindings, Riverpod providers, design tokens, diagnostics
│   ├── features/                       # Core Subsystems (Phases 1–6)
│   │   ├── reader/                     # Adaptive viewport, seam-stitched webtoon, gestures, E-Ink
│   │   ├── translate_overlay/          # Hybrid vector-typeset + micro-patch compositor, Privacy Badge
│   │   ├── sources/                    # Local/OPDS/Komga/Kavita, signed connector trust, Web Lens
│   │   ├── library/                    # Nested folders, Collections, smart updates, trackers
│   │   ├── downloads/                  # Unified Queue tab (Downloads + Translation + Night), storage
│   │   └── settings/                   # 3-tier progressive disclosure hub, searchable Advanced, Safe Mode
│   └── modules/                        # Discovered Subsystems (Phases 7–11, lazy/feature-flagged)
│       ├── insights/                   # Subsystem 9: Heatmaps, token telemetry, release calendar
│       ├── studio/                     # Subsystem 7: Proofread Story panel, clean export, CSV round-trip
│       ├── optical_night/              # Subsystem 8: Live Impeller shader preview + optional night-read
│       ├── sync_p2p/                   # Subsystem 10: WebDAV conditional-write & mTLS QR pairing UI
│       └── immersion_novel/            # Subsystem 11: Native dict lookup, Anki bridge, EPUB reader
└── rust/
    ├── Cargo.toml                      # Workspace root with feature flags per discovered module
    └── crates/
        ├── best_ffi/                   # flutter_rust_bridge v2 entrypoint & StreamSink wiring
        ├── best_store/                 # SQLite WAL, SemVer migrations, content-addressed AssetRegistry
        ├── best_image/                 # 40 MPx header guard, sRGB normalize, seam-stitching, WebP tiling
        ├── best_vision/                # Single ONNX Runtime, dual-pass det, OCR, 3-tier erase, auto-probe
        ├── best_translate/             # Series memory hash, rolling window, retry taxonomy, Arabic polisher
        ├── best_sources/               # Archives, OPDS/Komga/Kavita, wasmi sandbox, ban-safe pacer
        ├── best_downloads/             # Unified queue, mirror/SHA-256 fetcher, delta updater
        ├── best_studio/                # [feat: studio] CSV round-trip, ComicInfo.xml clean CBZ/PDF export
        ├── best_insights/              # [feat: insights] Midnight-split stats, cadence radar, gap analysis
        ├── best_sync/                  # [feat: sync] WebDAV If-Match/If-None-Match + rustls mTLS QR P2P
        ├── best_immersion/             # [feat: immersion] Native Yomitan dict parser, Anki client, .mokuro
        ├── best_novel/                 # [feat: novel] Multi-volume EPUB parser & progress sync
        └── best_night/                 # [feat: night] Optional BYOM night-read rule engine
```

---

## 6. State, Stream & Cache Contracts

1. **Reactive Stream Ownership:** Rust emits immutable deltas over `StreamSink<PipelineEvent>` and `StreamSink<DownloadProgressEvent>`. Riverpod `StreamNotifier`s update only the affected page/row (`select` scoping) so streaming a translated bubble never rebuilds the entire reader tree.
2. **Unified Asset Resolution:** Every page load calls `open_page_handle(chapter_id, page_index, viewport_w)`:
   - Checks `assets` (`pinned_by_download=1`) → checks live disk LRU cache → checks active download stream → fetches via `best_sources` with ban-safe jitter.
   - Pressing "Download Chapter" promotes existing `assets` rows by setting `pinned_by_download=1` and copying zero bytes already verified by SHA-256.
3. **Cache Budgets & Eviction Rules:**
   - **Pre-decode guard:** Images >40 MPx are rejected via header-only dimension probe before allocation (prevents ~160 MB single-bitmap OOM).
   - **Live translation patch cache:** Keep patches within **3 viewport heights** of current scroll position in RAM; during whole-page scan, switch to a strict **96 MB** decoded-bitmap cap evicting farthest patches first.
   - **Disk LRU cache:** **2 GB default cap** (user-configurable 512 MB–10 GB); generic pages expire after **7 days** (refreshed on access), covers after **90 days**. Unmanaged/orphan files swept at startup.
   - **Free-space reserve:** Maintain **64 MB minimum free storage** before any import, export, or download write.

---

## 7. Mobile Performance, Memory, Battery & APK Size Budgets

| Metric | Target Budget | Measurement Gate |
|---|---|---|
| **Scroll frame time (webtoon fling)** | ≤8.3 ms (120fps) / ≤16.6 ms (60fps), <1% janky frames | Flutter DevTools raster/UI profile on mid-range ARM64 |
| **Cold start to interactive Library** | ≤800 ms | Android release macrobenchmark / iOS Instruments |
| **Peak RSS — normal webtoon reading** | ≤220 MB | Native memory profiler on 25,000 px stitched strip |
| **Peak RSS — local OCR + deterministic erase** | ≤380 MB | End-to-end 10-page chapter benchmark |
| **Peak RSS — optional Hayai Nano / LaMa INT8** | ≤550 MB (LaMa auto-suggested only on ≥4 GB RAM) | Automated device soak test |
| **Optional local LLM RAM gating** | Qwen 3 0.6B: ≥4 GB RAM; Qwen 2.5 1.5B: ≥6 GB RAM; Gemma 4 (opt-in): ≥8 GB RAM | Runtime device-RAM check before enabling download |
| **Base APK size (`arm64-v8a` split)** | **≤38 MB** (Flutter engine + Rust core + ~13 MB Apache-2.0 detection core + curated SIL OFL Arabic/Latin fonts) | CI bundle-size gate (`--split-per-abi`) |
| **On-demand OCR recognizer packs** | ~8–20 MB per script (Wi-Fi-only default, SHA-256 verified) | Download manifest assertion |
| **Idle battery & thermal** | Zero background polling when closed; pause local inference on severe thermal, Battery Saver, or <15% off-charger; 5 s idle LLM unload on background | OS power/thermal mock integration tests |

---

## 8. Final Commercial Licensing & Model Weights Compliance Matrix

### Table A — `[SAFE_COMMERCIAL]` Default Bundled & Recommended Catalog

| Asset / Runtime | SPDX / License | Bundled or On-Demand | Role & Notes |
|---|---|---|---|
| **ogkalu RT-DETR-v2 INT8 ONNX** (~10.6–11.1 MB) | Apache-2.0 | **Bundled** | Pass-1 comic balloon & dialogue detector. SHA-256 pinned; dataset acknowledgement retained. |
| **PP-OCRv6 Tiny DBNet ONNX** (~1.8 MB) / **PP-OCRv5 mobile det** (~4.8 MB) | Apache-2.0 | **Bundled** | Pass-2 brush-SFX & general text detector. SHA-256 pinned. |
| **PP-LCNet textline orientation ONNX** | Apache-2.0 | **Bundled** | Rotated/vertical textline routing. |
| **PaddleOCR PP-OCRv5/v6 mobile recognizers** (EN, ZH, KO, East Slavic, Latin, Cyrillic, Thai) + dictionaries | Apache-2.0 | On-demand (~8–20 MB/script) | Primary commercial OCR engine family; RapidOCR conversions pinned by SHA-256. |
| **PP-OCRv3 English / Korean mobile v2.0** | Apache-2.0 | On-demand (~8–9 MB) | Fast lightweight fallback recognizers. |
| **Hayai Inpaint Nano 512 ONNX** (~9.2 MB) | Apache-2.0 | On-demand | Fast optional Tier-2 masked neural inpainter. Verify exact upstream model card SHA-256. |
| **LaMa Manga 512 INT8 ONNX** (~59 MB) | MIT weights / Apache-2.0 export | On-demand (≥4 GB RAM) | High-quality optional Tier-2 screentone/line-art inpainter. Confirm per-conversion card. |
| **Qwen 3 0.6B GGUF** (~639 MB) & **Qwen 2.5 1.5B Instruct** (~1.6 GB) | Apache-2.0 | On-demand (opt-in) | Only default-listed local LLM options; verify exact model card before pinning. |
| **Silero VAD ONNX** | MIT | Optional (future) | Not bundled unless voice feature added. |
| **ECDICT** | MIT | On-demand (Phase 11) | Offline English lookup dictionary pack. |
| **StevenBlack hosts fallback** | MIT | Runtime fetch (Phase 3 Web Lens) | Only blocklist allowed if optional Web Lens browser is enabled. |
| **Curated UI & Comic Font Pack** (Arabic: `Cairo`, `Alexandria`, `Amiri`, `Noto Naskh Arabic`, `Lalezar`, `Marhey`, `Changa`; Latin/CJK: Panelglass OFL/Apache subset) | SIL OFL 1.1 / Apache-2.0 | Core bundled / extended on-demand | Screened by real HarfBuzz glyph coverage. Retain SIL OFL reserved-name notices. |
| **ONNX Runtime, `llama.cpp`/`ggml`, `wasmi`, `rustls`, Rust/Flutter crates** | MIT / Apache-2.0 / BSD-3-Clause | Bundled | Tracked automatically in `THIRD_PARTY_NOTICES.md`. |

**Single-Source Manifest Contract (`assets/manifests/models.json`):** Every entry MUST declare `id`, `publisher`, `revision`, `url`, `mirrors[]`, `sha256`, `byte_size`, `spdx`, `license_tag`, `dataset_notice`, `min_ram_mb`, and `role`. CI runs `scripts/verify_licenses.py` and fails the build if any bundled/recommended entry lacks `SAFE_COMMERCIAL`, misses a pinned SHA-256, or drifts from `THIRD_PARTY_NOTICES.md`.

### Table B — `[CHECK_MODEL_LICENSE]` Optional / User-Configured / Legal-Review-Gated Items

| Asset / Service | Known Terms / Conflict | Required UI & Legal Gate |
|---|---|---|
| **`manga-ocr` ONNX / TFLite** | Apache-2.0 claimed vs missing card metadata; Manga109-s & CC-100 caveats | BYOM / opt-in download only with Manga109-s & CC-100 acknowledgement modal. Never bundled. |
| **Gemma 4 E2B/E4B** | Apache-2.0 vs Gemma Terms of Use split across audits | Optional download (≥8 GB RAM) gated by Gemma Terms acceptance dialog. Never default. |
| **Google ML Kit (OCR / Translate / LangID)** | Proprietary SDK; non-content diagnostics sent to Google | Optional toggle with explicit Google data-processing disclosure. Never silent default. |
| **Hayai OCR v2.7 Supernova + tokenizer** | Card/tokenizer provenance needs legal sign-off | Held out of default catalog until cleared by legal review. |
| **YOLO26n panel detector / night-read segmenters (YOLO11-seg, CartoonSeg)** | Manga109 / AGPL training stack / unclear ONNX card | **Never bundled.** Mangatan-style OCR-box navigation covers panel zoom with zero extra weights; Night-read Tier 2 accepts BYOM only with explicit notice. |
| **BYOK Cloud LLM / OCR APIs** (DeepSeek, OpenAI, Gemini, Anthropic, OpenRouter, self-host) | Provider ToS, per-token billing, data upload | User supplies key in OS Keystore; Privacy Scope Badge mandatory; zero redirects; 4 MB reply cap. |
| **Yomitan / Hoshidicts dictionaries & Lapis Anki template** | Mixed CC BY-SA / community terms | User-imported or GitHub-allowlisted downloads with per-dict license display. |
| **User-imported TTF/OTF/TTC fonts** | User responsibility | App displays warning that redistribution is user-scoped; excluded from shared backups unless opted in. |

### Table C — `[GPL_BEHAVIOR_ONLY]` Hard-Banned Assets (CI-Enforced)

- **Yakuyomi weights:** DBNet ResNet34 (~153 MB), 48px CTC OCR (~83 MB), AOT-GAN (~11 MB) — GPL-3.0.
- **Koharu AGPL layout & restricted generative models:** RF-DETR 2XL TFLite (AGPL-3.0), FLUX.3/Qwen-Image 2.1 Research/Uncensored, Ideogram 4.6 dev (NC/revenue cap), non-commercial desktop-pet fan art.
- **LemonMTL restricted defaults & font collection:** AnimeText YOLO12 (GPL-3.0), CharSpot (CC BY-NC-SA 4.0), 1,019-face commercial font library (Comicraft/Blambot/Adobe).
- **Overlay-translator non-commercial weights:** Sakura-1.5B (CC BY-NC-SA 4.0).
- **Panelglass GPL filter lists:** AdGuard DNS filter & HaGeZi pop-up lists (GPL-3.0).
- **Hikari proprietary APK assets:** Entire binary, fonts, scripts, XOR secrets.
