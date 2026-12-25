# 01 — Subsystem Specifications ("Best-of-the-Best" Arena + Open Discovery)

> **Clean-Room Synthesis (Stages 2 & 3)**  
> Synthesizes the strongest complementary mechanisms across all 10 completed audit reports (`hikari-re`, `koharu`, `yomihon`, `overlay-translator`, `lemonmtl`, `panelglass`, `yakuyomi` + `yakuyomi-engine`, `chimahon`, `venerax`, `mangatan`).  
> Zero third-party source code, identifiers, GPL weights, or proprietary assets are included.

---

# Part I — Core Baseline Subsystems (1–6)

---

## Subsystem 1: Ultimate Reader Engine

### (a) Audit Comparison — Best Ideas Across All 11 Audits

| Mechanism | Winner(s) | Key Behavioral Insight |
|---|---|---|
| **Adaptive webtoon vs. paged detection** | **VeneraX** | Skip cover, probe up to 5 body pages (2 parallel, 4 s timeout); ≥80% height/width ≥2.4 or shallow slices (≤0.45, widths within 10%) → vertical strip. Never switches an already-open reader late. |
| **Six explicit modes + seamless chapters** | **VeneraX, Yomihon** | Paged (LTR, RTL, TTB) + Continuous (TTB, LTR, RTL), seamless chapter transition, optional cover-alone spread shift. |
| **Webtoon seam-stitching & bitmap slicing** | **Koharu, Hikari-re** | Cut/re-join long strips at blank panel gaps so fixed-height site slices never cut through dialogue bubbles or exhaust GPU texture limits. |
| **Foldable / tablet double-page spreads** | **Yakuyomi, Koharu, VeneraX** | Auto-switch to double-page spread on wide/landscape viewports; wide/true-spread pages render alone full-width; manual "Cover alone / Shift by 1" fixes misaligned spreads. |
| **40 MPx pre-decode memory guard** | **Yakuyomi** | Header-only dimension probe rejects pages >40 MPx before decoding (~160 MB ARGB alone), keeping the original untouched instead of OOM-crashing. |
| **Zero-model panel-by-panel zoom** | **Mangatan** (vs Yomihon/Chimahon) | OCR-box reading-order navigation gives guided zoom & tap-to-advance with **zero Manga109-trained panel-detector weight**. |
| **Minimal HUD & optical extras** | **Koharu, VeneraX, Mangatan** | Auto-hiding minimal HUD (tap/hover), smart edge-color page background, optional E-Ink one-tap mode (grayscale + white theme + flash refresh). |

### (b) Merged Best-of-the-Best Specification

- **Reading Modes:** 6 explicit modes (Paged LTR/RTL/TTB, Continuous TTB/LTR/RTL) + **Adaptive (default)** running VeneraX's 4 s non-disruptive probe (per-series override always wins).
- **Double-Page & Foldables:** Automatically pairs two pages on landscape/tablet/foldable windows (`width > height && width >= 600 dp`), respecting reading direction (RTL places `page+1` on the left). True landscape/spread pages span full width automatically. One-tap **"Shift by 1 / Cover alone"** toggles spread pairing live.
- **Pre-Decode Guard & sRGB Color Normalization (`best_image`):** Every image runs a header-only probe; >40 MPx pages emit a safe placeholder with localized reason. Embedded ICC profiles normalize to sRGB once at ingest/decode (byte-identical skip when already sRGB within 1/255).
- **Guided Reading Navigation (No Extra Model):** Tapping forward in **Guided Mode** steps through detected OCR text/bubble regions in reading order (smoothing pinch-zoom up to 96% viewport fit, max 8× clamp), then turns the page. Requires zero Manga109 weights; works identically on translated and untranslated chapters.
- **Controls & Minimal HUD:** Configurable 3-preset tap zones (`Default`, `L-Shaped`, `Edge`), volume-key paging, double-tap zoom, pinch zoom, long-press hold for **"Show Original"**, keep-screen-on toggle, and minimal chrome showing `4–5 / 21`, privacy badge, and live translation toggle.
- **Preloading:** Bounded in-chapter preload (3 pages ahead, 1 behind) **cancelled immediately on fling**; cross-chapter preload strictly Wi-Fi-only opt-in.

### (c) Rejected Bloat & Anti-Patterns

- Requiring a working GPU just to open or view a page (**Koharu** desktop assumption).
- Shipping Manga109-trained YOLO26n panel detectors by default when OCR boxes already cover guided reading (**Yomihon/Chimahon**).
- Uncurated walls of 25+ tap-zone/flash/scale/inversion knobs on the main reader sheet (**Yomihon**).
- Rendering 25,000 px webtoons as a single GPU bitmap (OOM/blank-texture bug on mobile).

### (d) Arabic-First & Global Quality Details

- Default reading direction for Arabic-localized manga/manhwa is **RTL** (matching Japanese manga conventions) unless the series is a Western comic (LTR) or webtoon (TTB).
- Reader chrome, progress scrubbers, chapter drawers, and spread-shift icons automatically mirror cleanly under `Directionality.rtl`.
- Page indicator uses locale-aware digits (configurable Western `0–9` vs Arabic-Indic `٠–٩`).

### (e) Next-Level Native Upgrade: Rust Zero-Copy Adaptive Seam-Stitched Virtual Canvas

Instead of passing raw images to Flutter `Image.memory`, **`best_image`** transparently joins multi-slice webtoon strips, detects horizontal blank panel gutters (variance threshold across full width), and re-slices strips into GPU-safe tiles (`height <= 2048 px`) **while maintaining a single unified virtual page coordinate space (`0.0..1.0`)**. Flutter renders these via a lazy `CustomScrollView` sliver with `TileDescriptor` file paths/GPU textures. Result: **zero visible seams, zero cut dialogue bubbles, constant ≤220 MB RSS on 25,000+ px strips, and unbroken live pinch-zoom + OCR-box navigation across slice boundaries.**

---

## Subsystem 2: Native Integrated Translation, OCR & Inpainting Layer

### (a) Audit Comparison — Best Ideas Across All 11 Audits

| Stage | Winner(s) | Key Behavioral Insight |
|---|---|---|
| **Detection cascade** | **Panelglass** | Dual-pass RT-DETR-v2 INT8 (bubbles/dialogue) + PP-OCRv6 Tiny DBNet (brush SFX, 1/8 → 7/8 recall gain) with exact centroid/≥30% overlap/<2% width/>50% area dedupe + 1.5×-width 30%-overlap webtoon tiling. |
| **OCR & privacy** | **VeneraX, Mangatan, Yakuyomi** | On-device PP-OCRv5/v6 (Apache-2.0) default; PP-LCNet orientation routing; zero silent cloud fallback; honest Privacy Scope Table naming what leaves the device. |
| **Cleanup / inpainting** | **Koharu, Panelglass, LemonMTL** | Tier 0 flat outer-ring fill (bubbles NEVER enter neural inpaint) → Tier 1 plane-fit + Telea/ray fill → Tier 2 optional masked neural inpaint on ≤512 px panel-bounded 8-connected clusters, clipped under dilated mask. |
| **Typesetting** | **Koharu, Panelglass** | Balloon contour tracing simplified to editable rooms; one consistent dialogue size per page (median of room fits); margin narrowing; real glyph-coverage font picker; `block -> page -> series -> language` font inheritance. |
| **Pipeline overlap** | **Yakuyomi** | Overlap local CPU inpainting with in-flight cloud LLM call; typed `Translated / Skipped / Failed` result contract (never overwrite originals on failure). |
| **Context, memory & retries** | **Koharu, Panelglass, Overlay-translator** | Series glossary + pronouns + notes hashed into cache key; corrected prior-page rolling context (zero-padded keys); fuzzy correction memory (2,000/scope); precise retry taxonomy (malformed, copied-page, overflow, blank temps 0.4/0.8, 9× rate-limit backoff). |
| **Arabic post-processing** | **Hikari-re** | Arabic translation polisher, name transliteration, idioms dictionary, and full HTTP-status-to-Arabic-explanation map. |

### (b) Merged Best-of-the-Best Specification

1. **Dual-Pass Detection (`best_vision`):**
   - Pass 1 (always): Bundled **ogkalu RT-DETR-v2 INT8** (~10.6–11.1 MB, 640×640, confidence ≥0.30, IoU ≥0.90 dedupe).
   - Pass 2 ("All Text + SFX" mode): Bundled **PP-OCRv6 Tiny DBNet** (~1.8 MB, long side ≤960 px, prob ≥0.3, mean ≥0.6, unclip `area*1.5/perim`), filtered out if center inside RT-DETR box, ≥30% covered, <2% page width, or >50% page area.
   - Tall strips (`height > 2 * width`) tile into `1.5 * width` bands with 30% overlap, resolving cut boxes by edge proximity (3 px) and merging duplicates.
   - Reading order computed via **two-stage MST grouping** (permissive connect → minimum-spanning-tree split to stop dense bubbles from merging) + recursive X-Y panel cut (RTL for manga, LTR for comics/webtoons).
2. **OCR Engine & Pre-Processing:**
   - Default `[SAFE_COMMERCIAL]`: **PP-OCRv5/v6 mobile recognizers** (~8–20 MB/script, downloaded lazily) + **PP-LCNet orientation router**. 4 px crop padding (moves OCR crop only, never removal mask), bicubic warp, unsharp mask, neighboring-glyph blanking in median color, Otsu inversion retry for white-on-dark lettering.
   - Optional `[CHECK_MODEL_LICENSE]`: `manga-ocr` (with Manga109-s/CC-100 modal) and ML Kit (with Google disclosure).
   - Zero silent fallback to cloud OCR.
3. **3-Tier Geometry-Aware Cleanup:**
   - **Tier 0 (`FlatFill`):** Sample 8–12 px outer ring inside balloon/panel. If every pixel is within 16 levels of median (or mean ≤10 and max <64), fill with median color. Instant (~ms); **speech bubbles never enter neural inpainting.**
   - **Tier 1 (`PlaneTelea`):** Fit plane to ring; if residual meets flat test, fill with Telea/ray marching. On-art tilted/high-variance SFX uses luminance-checked ray fill; if variance exceeds safe threshold, decline erase (`Declined`) rather than smearing art.
   - **Tier 2 (`MaskedNeural`, optional):** Only for uncleaned on-art text clusters. Group 8-connected masks into ≤512 px tiles **never crossing panel boundaries**. Run **Hayai Inpaint Nano 512** (~9.2 MB, Apache-2.0) or **LaMa Manga 512 INT8** (~59 MB, MIT/Apache-2.0, ≥4 GB RAM) and composite **strictly inside the dilated mask**.
4. **Translation Orchestration (`best_translate`):**
   - **Default quality path:** Text-only cloud LLM (BYOK or optional managed credit pool; OpenAI/Gemini/DeepSeek/Anthropic/OpenRouter/self-host), framed with untrusted page text isolation and strict zero-padded JSON keys (`001`, `002`, ...).
   - **Optional offline paths:** Apache-2.0 **Qwen 3 0.6B** / **Qwen 2.5 1.5B Instruct** (≥4–6 GB RAM), or consent-gated **ML Kit** / **Gemma 4** (`[CHECK_MODEL_LICENSE]`).
   - **Overlapping Execution:** Immediately after OCR + grouping completes, Rust dispatches Tier 0/1/2 cleanup concurrently with the async LLM HTTP call. Each finished bubble streams to Flutter via `StreamSink<PipelineEvent::PatchReady>`.
   - **Series Memory Hashing:** `series_memory_hash = sha256(glossary + pronouns + gender_tags + register + notes + prompt_ver)`. Editing any term invalidates only visible patches immediately and triggers crisp retranslation.
   - **Retry Taxonomy:** Malformed JSON → 1 retry naming the issue; copied previous page → 1 retry without history; context overflow → drop oldest half of history; blank local output → retry at temps `0.4`, then `0.8`; 429/5xx → up to 9 retries honoring `Retry-After` / reset headers (1–30 s backoff, ~2.5 min cap); 401/403/404 → **fail fast** across the entire job.
5. **Memory Pruning & Lifecycle:** Live reader retains patches within **3 viewport heights**; whole-page auto scan (70% step / 30% overlap / 700 ms settle / 120-step cap / returns to start) enforces a **96 MB decoded-bitmap cap** evicting farthest patches first.

### (c) Rejected Bloat & Anti-Patterns

- Heavy 2–5 GB local LLMs as default experience (**Panelglass/Koharu**).
- Silent cloud fallback from local OCR to Google Lens (**Mangatan/Chimahon**).
- Always running a neural inpainter on flat white bubbles (**LemonMTL**).
- GPL weights (Yakuyomi DBNet/CTC/AOT-GAN, AnimeText YOLO12, RF-DETR 2XL AGPL) or diffusion models (FLUX/Qwen-Image/Ideogram) on mobile.
- Sending API keys through redirects or logging raw page text/URLs.

### (d) Arabic-First & Global Quality Details

- **Arabic Post-Processing Pipeline (Rust):** Runs deterministically after LLM output (using Unicode-aware boundaries `_bStart`/`_bEnd`, **never ASCII `\b`**):
  1. Applies **gender/pronoun agreement hints** from `series_glossary` (`masc`/`fem`/`plural`).
  2. Enforces selected **register** (`light_fusha` default, `formal_fusha`, or `modern_casual`).
  3. Consistent proper-noun **transliteration** & **idioms lookup** (e.g., naturalizing literal English/Japanese idioms).
  4. Strips echoed source prefixes, stray Latin/CJK artifacts, and bare-digit hallucinations.
- **Arabic Typography Rules (Flutter):**
  - Native HarfBuzz RTL shaping (`TextDirection.rtl`, `UAX #9`), handling embedded Latin/numbers cleanly.
  - **1.35×–1.45× leading** (prevents diacritic/tashkeel clipping).
  - **Hyphenation strictly disabled** for Arabic and CJK (enabled only for Latin words ≥6 chars).
  - Curated SIL OFL 1.1 Arabic font roles: Dialogue (`Cairo` / `Alexandria`), Narration (`Amiri` / `Noto Naskh Arabic`), Shouts/SFX (`Lalezar` / `Marhey` / `Changa`).
- **Localized Error Taxonomy:** Full Arabic & English status map explaining `400`, `401`, `403`, `404` (deleted/renamed model ID), `408`, `429` (minute/day quota vs balance exhausted), `500/502/503/504`, TLS clock-skew hint, and region/geo blocks with one-tap remediation.

### (e) Next-Level Native Upgrade: Impeller Hybrid Vector-Typeset + Micro-Patch Compositor

Every audited mobile app either bakes translated text into static raster WebP overlays (**Panelglass**, blurring on zoom and requiring full re-render on font change) or uses heavy desktop GPU scenes (**Koharu**). Our architecture splits them cleanly:
- **Rust** writes only a **5–30 KB WebP micro-patch** containing the cleaned background artwork under each text mask.
- **Flutter** renders live **HarfBuzz vector typography** computed-on-draw directly inside the `BalloonRoomPolygon` above that micro-patch.
- **Benefits:** Razor-sharp text at **8× zoom**, **zero re-OCR / zero re-inpaint** when swapping Arabic fonts, scaling text size, toggling dark/e-ink ink inversion, or editing a glossary term, **instant tap-to-edit / tap-to-lookup** on every word, and **>80% smaller patch cache** on disk.

---

## Subsystem 3: Sources, Extensions & Ban-Safe Network Resilience

### (a) Audit Comparison — Best Ideas Across All 11 Audits

| Mechanism | Winner(s) | Key Behavioral Insight |
|---|---|---|
| **Ban-safe pacing & offline snapshots** | **Yakuyomi** | Zero browse-list prefetch, randomized jitter (800–2,200 ms), resumable per-source anchor crawl with grey flag, saved offline list snapshots, 1-at-a-time background detail fetch. |
| **Trust verification & DoH** | **Yomihon** | Explicit signing-fingerprint approval before trusting external source packages; optional DNS-over-HTTPS (Cloudflare, Quad9, Mullvad, etc.). |
| **Stable-ID update semantics** | **VeneraX** | Per-source "By new chapters" uses stable chapter IDs with complete-catalog guard; never falls back to unreliable timestamps on broken responses. |
| **Zero-bypass honesty & HTTPS-only** | **Panelglass, Hikari-re (warnings)** | Strict HTTPS-only (cleartext LAN-only); user-driven Cloudflare WebView verification only when user interacts; honest "source locked in official app" and clock-skew error messages. |

### (b) Merged Best-of-the-Best Specification

- **Three-Tier Safe Source Architecture (`best_sources`):**
  - **Tier 1 (Built-in, Zero Risk):** Local files/folders (`CBZ/ZIP/CB7/7z/PDF/EPUB` + `ComicInfo.xml`), OPDS 1.2/2.0 catalogs, self-hosted **Komga / Kavita / Suwayomi**, and WebDAV comic libraries.
  - **Tier 2 (Extensible & Sandboxed):** **Ed25519-signed declarative JSON/YAML** or **`wasmi`-sandboxed WebAssembly connectors**. Connectors must declare an explicit `allowed_domains[]` allowlist enforced by Rust's HTTP client; zero filesystem access, zero access to user API keys, and zero native/APK code execution.
  - **Tier 3 (Optional Isolated Web Lens):** HTTPS-only embedded browser with **zero JS bridges**, mixed-content blocked, and optional **MIT StevenBlack hosts blocklist** fallback (zero GPL filter lists). User can manually verify a Cloudflare challenge in-view; zero automated bypass logic.
- **Ban-Safe Request Pacer:** Token-bucket rate limiter per source host with **randomized jitter (800–2,200 ms)**, zero browse-list prefetching, resumable **per-source anchor** keeping a persistent grey marker even when global filters hide the entry, and **Offline Snapshots** of fetched lists trimmed to the anchor.
- **Honest Network Failures:** Distinct localized states for redirect loops, TLS cert errors (with "check device date/time" hint), source-locked chapters, empty/moved works, and HTTP 429 rate-limits.

### (c) Rejected Bloat & Anti-Patterns

- Executing untrusted remote JavaScript in-process (**Hikari-re, VeneraX**) or loading arbitrary third-party APKs (**Yomihon/Chimahon**).
- Automated Cloudflare/anti-bot circumvention scripts (**Hikari-re**).
- Globally allowing cleartext HTTP or fetching GPL-3.0 AdGuard/HaGeZi filter lists.

### (d) Arabic-First & Global Quality Details

- Multi-source search normalizes Arabic hamza/tashkeel/alef variants (`أ/إ/آ → ا`, `ة/ه`, diacritic stripping) so Arabic titles match cleanly across sources regardless of spelling inconsistency.
- All source failure cards show actionable Arabic & English guidance (never raw stack traces).

### (e) Next-Level Native Upgrade: Capability-Sandboxed `wasmi` Connectors with Domain-Locked Tokens

Replaces platform-specific APK/JS extension runtimes with **cross-platform (Android, iOS, Desktop) Ed25519-signed `.bext` Wasm/declarative packages** running inside a metered `wasmi` sandbox with strict memory caps (16 MB) and Rust-mediated domain-locked HTTP capabilities. One connector package runs identically on iPhone, Android, Windows, macOS, and Linux with zero remote-code-execution risk.

---

## Subsystem 4: Library, Smart Updates & Tracking

### (a) Audit Comparison — Best Ideas Across All 11 Audits

| Mechanism | Winner(s) | Key Behavioral Insight |
|---|---|---|
| **Nested folders & cross-source Collections** | **VeneraX** | Nested favorites folders; Collections merge volumes/seasons across multiple sources with switchable `Merged List` vs `Per-Source Tabs` layout. |
| **Collapsible sticky categories & cover tint** | **Yakuyomi** | Single-list collapsible categories with sticky headers, drag-to-reorder, and optional cover-derived theme accent. |
| **Smart updates & cadence prediction** | **Yomihon, Yakuyomi, VeneraX** | Skip completed/unread/unstarted titles; derive median release cadence per series to predict next update; category include/exclude where exclusions win; Wi-Fi/charging gates. |
| **Chapter numbering gap analysis** | **Hikari-re** | Detects missing numbered chapters while respecting `.5` fractional and `0` prologue chapters. |
| **Scoped settings inheritance** | **VeneraX** | Clean `series -> device -> global` cascade with one-tap "Reset to inherited value". |
| **Trackers** | **Yomihon, Mangatan** | One-way progress sync to AniList, MyAnimeList, Kitsu, MangaUpdates, Shikimori, plus local no-account tracker. |

### (b) Merged Best-of-the-Best Specification

- **Library Organization:** Separate views for **Library** (with nested folders + sticky collapsible categories + smart filters: unread/downloaded/translated/in-progress) and **Collections** (cross-source series merging with unified reading progress).
- **Smart Update Engine:** Scheduled updates default to **Wi-Fi-only**, skip completed/unread/unstarted titles, and use **per-series median release cadence** so weekly series aren't polled hourly. Uses stable chapter IDs; displays unread badge count + subtle chapter-gap indicator ignoring `.5`/prologue `0`.
- **Tracking:** Clean one-way sync adapter trait supporting **AniList, MyAnimeList, Kitsu, MangaUpdates, Shikimori**, and **Local Tracker**, storing tokens in OS Keystore with clear per-tracker failure messages.
- **Scoped Settings:** Every reading/translation override resolves `series -> device -> global` with a visual indicator when overridden.

### (c) Rejected Bloat & Anti-Patterns

- Massive social/gamification layers (coins, rewarded-ad gifts, top-100 leaderboards, comment threads) (**Hikari-re**).
- Silent overwriting of local progress from trackers without confirmation.

### (d) Arabic-First & Global Quality Details

- Mixed Arabic/English search matching ignores Arabic diacritics, normalizes `ة/ه` and `أ/إ/آ`, and matches `alt_titles_json` (Japanese romaji / English / Arabic localized names) simultaneously.
- Chapter gap warnings render clearly in Arabic (e.g., `"يوجد فصل مفقود بين 12 و 14 (تجاهل الفصل الخاص 12.5)"`).

### (e) Next-Level Native Upgrade: Unified Cross-Source Series Graph & Smart Cadence Radar

A single library card can link an **online source, a local CBZ volume, and a Komga/Kavita server entry** as mirror nodes inside the same graph node—sharing one cover, reading progress, series glossary, and tracker link while letting the user switch sources seamlessly when one goes down. Paired with median-cadence scheduling, background update checks drop by **>70%**.

---

## Subsystem 5: Unified Downloads, Cache & Offline Storage

### (a) Audit Comparison — Best Ideas Across All 11 Audits

| Mechanism | Winner(s) | Key Behavioral Insight |
|---|---|---|
| **Lean dependency-aware model manager** | **LemonMTL, Panelglass** | Reference-counted shared dictionaries/models; fetch only needed stages; SHA-256 + mirror fallback (HF / mirror / GitHub); Wi-Fi-only retroactive re-queue; retired-model cleanup. |
| **Content-sniffed safe archive import** | **Panelglass** | Magic-byte sniffing (7z named `.cbz` still opens), `ComicInfo.xml` metadata, multi-series split, zip-slip/decompression-bomb guards, 64 MB free-space reserve. |
| **Unified Queue & atomic writes** | **Yakuyomi** | Downloads, translation, and optional night-read jobs share one Queue tab with pause/resume/prioritize/cancel; temp-file atomic swap prevents corrupted pages. |
| **Bounded TTL disk cache & delta updates** | **VeneraX** | 2 GB default cap, 7-day page TTL / 90-day cover TTL, orphan sweep at startup; SHA-256 verified binary delta updates (≥20% smaller) off the UI isolate. |

### (b) Merged Best-of-the-Best Specification

- **Single Content-Addressed Asset Pipeline (`best_store` + `best_downloads`):** All media lives in app-private storage indexed by SHA-256 in the `assets` table.
  - Reading online caches pages with a 7-day TTL (`pinned_by_download=0`).
  - Pressing **Download** flips `pinned_by_download=1` on already-cached hashes and downloads only missing pages (default concurrency: 3 sources / 4 pages, Wi-Fi-only toggle).
  - Export to CBZ/PDF/Images writes via **SAF / iOS Document Picker** (never requests `MANAGE_EXTERNAL_STORAGE`) with `ComicInfo.xml` and `cover.jpg` so Kavita/Komga/other readers display covers cleanly.
- **Unified Queue Tab:** Single persisted screen grouping **Downloads**, **Translation / OCR**, and **Optional Night-Read** jobs by series, with **Pause / Resume / Prioritize Next / Cancel / Retry Failed**, thermal/battery pause badges (`SevereThermal`, `BatterySaver`, `<15% off-charger`), and smart completion chime (silent for ≤5 s visible successes, always chimes on failure or long background completion).
- **Resumable Model & Font Downloads:** HTTP `Range` + `ETag`/`If-Range` resume, mirror fallback chain, streaming SHA-256 verification, reference-counted shared dictionaries (deleting one Paddle tier never deletes a dictionary still used by another).

### (c) Rejected Bloat & Anti-Patterns

- Requiring `MANAGE_EXTERNAL_STORAGE` / all-files access (**LemonMTL**).
- Separate non-communicating caches for Reader vs Downloads vs OCR (**Hikari-re**).
- Unbounded disk cache growth with zero TTL/LRU eviction (**Koharu/LemonMTL**).

### (d) Arabic-First & Global Quality Details

- Natural filename sorting handles mixed Arabic/Latin digits and localized volume markers (`المجلد 2` before `المجلد 10`, `الفصل 0`, `الفصل 12.5`).
- Free-space reserve warnings and skipped archive entry reports are fully localized with exact file names and reasons.

### (e) Next-Level Native Upgrade: Zero-Copy Online-to-Offline Promotion

Because Reader, Preloader, Downloader, OCR, and Studio share one SHA-256-keyed `AssetRegistry`, **zero bytes are ever downloaded twice** and **zero OCR/translation work is lost** when switching between streaming online, downloading offline, or exporting a local CBZ backup.

---

## Subsystem 6: Minimalist UI, Motion & Anti-Bloat Settings

### (a) Audit Comparison — Best Ideas Across All 11 Audits

| Mechanism | Winner(s) | Key Behavioral Insight |
|---|---|---|
| **Curated themes & adaptive layout** | **Panelglass** | 4 cohesive themes (incl. Paper & Ink), phone/tablet/foldable breakpoints at `600 dp` & `840 dp`, 16-locale RTL polish, TalkBack/a11y labels. |
| **One-handed navigation & minimal chrome** | **Yakuyomi, Koharu** | Floating bottom search pill collapsing on scroll; minimal 80 px/tap HUD; hold-for-original; "Try a translation" onboarding verification. |
| **Searchable settings & sanitized diagnostics** | **VeneraX, Overlay-translator** | Dependency-explaining settings search; 60 s ring-buffer sanitized diagnostics (60 KB cap, secrets/URLs/paths scrubbed); startup Safe Mode after repeated crashes. |

### (b) Merged Best-of-the-Best Specification

- **4 Curated Themes:** *Obsidian* (AMOLED dark), *Paper & Ink* (high-contrast warm light / E-Ink friendly), *Soft Mist* (neutral dark), and *Adaptive Cover* (subtle accent tint pulled from current series cover).
- **Onboarding (≤3 Screens):** (1) UI language (Arabic/English/etc.) + Reading Mode preference; (2) Privacy & Translation choice (`On-Device Only` vs `Text-Only Cloud BYOK` with live Privacy Scope Badge); (3) Optional **"Try a Translation"** quick check + Wi-Fi-only model download summary showing exact MB before downloading anything.
- **Diagnostics & Safe Mode:** In-memory 60 s ring buffer sampling RSS, tile cache size, active queue counts, and frame drops every 5 s (optional 10 min detailed trace). Export strictly scrubs API keys, emails, tokens, and user paths (max 5 files kept, 60 KB cap). Two consecutive startup crashes trigger **Safe Mode** offering cache reset and read-only diagnostics export.

### (c) Rejected Bloat & Anti-Patterns

- 148–150 flat setting rows (**Overlay-translator**), desktop-pet overlays (**Koharu**), and scattered developer knobs in main menus (**Yakuyomi/LemonMTL**).

### (d) Arabic-First & Global Quality Details

- Full RTL mirroring across every scaffold, rail, drawer, slider, and chart (except LTR media timelines/code).
- Dynamic Arabic typography uses `Cairo`/`Alexandria` for clean OEM-grade UI legibility with balanced line heights and proper Arabic pluralization rules (`zero/one/two/few/many/other`).

### (e) Next-Level Native Upgrade: 3-Tier Progressive Disclosure Control Surface

- **Tier 1 (Default — 90% of users):** Only **6 top-level settings** (`Reading & Layout`, `Translation & Privacy`, `Models & Storage`, `Sources`, `Sync & Backup`, `Appearance & Diagnostics`) driven by smart defaults.
- **Tier 2 (Contextual In-Reader Quick Sheet):** Only controls relevant to what is on screen right now (`Translate Toggle`, `Privacy Badge`, `Show Original`, `Font/Size`, `Night/E-Ink`, `Guided Mode`).
- **Tier 3 (Searchable "Advanced" Drawer):** Power-user tuning (thread caps, Auto-Probe GPU/NPU, custom OpenAI-compatible URL, DoH, tile cache cap) with **dependency explanations** and a one-tap **"Reset to Smart Default"** action.

---

# Part II — Open Discovery: High-Value Bonus Subsystems (7–11)

Scanning all 10 audits uncovered high-leverage capabilities outside the core 6. Each is cleanly isolated as an optional Cargo crate / Flutter module so the core reader remains ultra-lean and fast.

### Master Ranking Matrix — Discovered Subsystems

| Rank | Subsystem | Audit Origins | User Impact | Eng. Complexity | Target Phase |
|---|---|---|---|---|---|
| **1** | **Subsystem 9: Reading Statistics, Heatmaps, Token Telemetry & Smart Release Calendar** | VeneraX, Yakuyomi, Mangatan, Yomihon, Hikari-re | **High** | **Low** | **Phase 7** |
| **2** | **Subsystem 7: Interactive Page Review, Proofread & Clean-Export Studio** | Koharu, Panelglass, LemonMTL | **Very High** | **Medium-High** | **Phase 8** |
| **3** | **Subsystem 8: Optical Comfort, GPU Image Enhancement & Optional Night-Read** | VeneraX, Mangatan, Yakuyomi | **High** | **Low (Tier 1) / Med-High (Tier 2)** | **Phase 9** |
| **4** | **Subsystem 10: Zero-Cloud Mutual-TLS QR Device Sync (+ WebDAV)** | Mangatan, VeneraX | **High** | **Medium** | **Phase 10** |
| **5** | **Subsystem 11: Optional Language-Immersion (Dict + Anki) & Light Novel EPUB Mode** | Chimahon, Yomihon, Mangatan, Hikari-re | **High (Power/Niche)** | **Medium-High** | **Phase 11** |

---

## Subsystem 9: Reading Statistics, Heatmaps, Token Telemetry & Smart Release Calendar *(Phase 7)*

- **Audit Origins:** VeneraX (calendar/trends/Random Comic Draw), Yakuyomi (daily prompt/completion token accounting without hardcoded pricing), Mangatan (reading speed/ETA), Yomihon (cadence prediction), Hikari-re (gap radar).
- **Merged Design:**
  - Midnight-split `reading_sessions` feeding `daily_stats`: GitHub-style **Reading Heatmap**, 7-day/30-day/All-Time trends, per-series time, pages/min speed, and estimated time remaining.
  - **Token Telemetry Ledger:** Tracks exact prompt/completion tokens per provider/model (never hardcoding stale prices — optional user-entered rate per 1M tokens).
  - **Smart Release Calendar:** Weekly timeline showing predicted upcoming chapters derived from each series' `median_cadence_sec` + missing-chapter gap alerts.
  - **Random Comic Draw:** "Single" or "Pick 3" random selector from favorites/unread/local library (uniform, non-repeating within a round).
- **Rejected Bloat:** Global leaderboards, coins, streak-guilt push notifications (**Hikari-re**).
- **Next-Level Native Upgrade:** Contextually links **Token Spend vs. Reading Time** ("You translated 180 Arabic pages this week using ~92k tokens") directly inside the Insights card with zero cloud analytics.

---

## Subsystem 7: Interactive Page Review, Proofread & Clean-Export Studio *(Phase 8)*

- **Audit Origins:** Koharu (Story panel, reading-order numbers, find/replace, locked blocks, Show Original), Panelglass (400 ms autosave preserving font, bubble reshape, "Not text" dismiss, clean-page export, glossary suggestions ≥2 occurrences / max 15), LemonMTL (lossless stable-key CSV round-trip for external chatbots, saved 100% bubble-frame refit without re-detection).
- **Merged Design:**
  - Optional **Studio Tab** operating directly on the same `AssetHandle`, `ocr_blocks`, and `translation_results` tables (zero separate database!).
  - **Story View:** Numbered bubble list in reading order with inline Arabic/global editing, **400 ms debounced autosave**, lock/unlock block, mark false detection "Not text", drag/reshape `BalloonRoomPolygon`, and one-tap **Re-translate single bubble**.
  - **Project-Wide Refit:** Change dialogue scale or font and refit every bubble from saved room polygons in **milliseconds** without re-running detection or OCR.
  - **Lossless CSV Chatbot Round-Trip:** Export/import `key,page,index,source,translation` (UTF-8 BOM, RFC 4180, blank-never-overwrites) so power users can polish entire volumes in any external LLM/spreadsheet.
  - **Clean & Translated Exports:** Export `CBZ` (with `ComicInfo.xml` + `cover.jpg`), `PDF` (image-based), or `PNG/WebP/JPEG` — offering separate **"Translated"** and **"(Clean — Text Removed)"** suffixes.
  - **Glossary Suggestions:** Scans newest chapter for recurring proper nouns (≥2 occurrences, max 15 suggestions, never overwrites saved terms, preview before Add).
- **Rejected Bloat:** Photoshop-scale 14-tool raster painting suite, clone stamp, perspective skew, desktop MCP server, and layered PSD export on phones (**Koharu**).
- **Next-Level Native Upgrade:** Because typography is **live vector HarfBuzz**, Studio edits appear **instantaneously in the Reader** with zero re-baking, and toggling "Compare Original / Cleaned / Final" is a zero-latency 120fps swipe divider.

---

## Subsystem 8: Optical Comfort, GPU Image Enhancement & Optional Night-Read *(Phase 9)*

- **Audit Origins:** VeneraX (live GPU shader unsharp/clarity/contrast/vibrance + warm/black/dim-red tint + E-Ink refresh), Mangatan (smart edge-color page background), Yakuyomi (single-pass 2-level character-protected night-read with rule-version stamps and concurrency yielding).
- **Merged Design:**
  - **Tier 1 (Zero ML Weights — 100% Default Safe):** Custom **Impeller Fragment Shader** running at 120fps with live draggable before/after split: subtle scan **Unsharp/Sharpen**, **Clarity**, **Contrast**, **Warm/Sepia/AMOLED/Dim-Red Night Tint** (intensity 0.10–0.85), **Smart Edge-Color Matting** (fills sidebars with page edge tone), and one-tap **E-Ink Mode**.
  - **Tier 2 (Optional Character-Protected Night-Read):** Architectural slot (`best_night`) implementing Yakuyomi's single-pass **"Standard" / "More"** rule-versioned darkening (`3.5 MPx` scale cap, yields concurrency from 3→1 while translation runs, never modifies originals). Strictly gated behind **clean-room/BYOM model import** — **zero Manga109/AGPL segmenter weights are ever bundled.**
- **Rejected Bloat:** Bundling research-only YOLO11-seg / CartoonSegmentation weights (**Yakuyomi**).
- **Next-Level Native Upgrade:** Combines Tier-1 Impeller shader tinting with **Vector Typeset Ink Adaptation** — automatically switching translated Arabic/English bubble text between crisp black and soft warm off-white so night reading stays sharp without washing out bubbles.

---

## Subsystem 10: Zero-Cloud Mutual-TLS QR Device Sync (+ WebDAV) *(Phase 10)*

- **Audit Origins:** Mangatan (`rustls` mutual-TLS + pinned self-signed certs + one-time QR pairing + multi-address LAN/Tailscale — present in code, **unwired** in its UI), VeneraX (WebDAV conditional-write safety, 15 s idle / 30 s cap debounce, 10-backup retention, 13-category skip toggles, QR WebDAV config transfer).
- **Merged Design:**
  - **WebDAV Sync (First-Class):** Uses strict HTTP conditional writes (`If-Match` / `If-None-Match`), refusing blind last-writer-wins overwrites, batching rapid page turns (15 s idle / 30 s cap), syncing **13 selectively skippable categories** (API keys excluded by default), and transferring server config via QR.
  - **Mutual-TLS QR P2P Sync (Fully Wired UI):** Pairing two devices scans a single one-time QR containing pairing token, pinned cert SHA-256 fingerprint, and multi-address candidates (LAN + Tailscale). Transfers only delta SQLite rows + tombstones (`library`, `progress`, `glossaries`, `translation_results`, `daily_stats`) over encrypted `rustls` mTLS — **zero cloud server, zero subscription, zero third-party privacy exposure.**
  - **Encrypted Local Backup (`.bestbak`):** Safety pre-import snapshot automatically created before any merge/restore.
- **Rejected Bloat:** Mandatory proprietary cloud backend (Supabase) or storing plaintext API keys in synced backups (**Hikari-re, VeneraX**).
- **Next-Level Native Upgrade:** Wires mutual-TLS QR P2P directly into a 2-tap Flutter pairing flow with **conflict-free delta tombstones** and automatic LAN ↔ Tailscale address failover.

---

## Subsystem 11: Optional Language-Immersion (Dict + Anki) & Light Novel EPUB Mode *(Phase 11)*

- **Audit Origins:** Chimahon/Yomihon/Mangatan (native zero-WebView Yomitan/Hoshidicts dictionary lookup, pitch accent, deinflection, cross-platform AnkiConnect/AnkiDroid/AnkiMobile card export, `.mokuro` 0.2.0 import/export), Chimahon/Hikari-re (multi-volume local EPUB Light Novel series with natural ordering, inline lookup, sepia/AMOLED themes).
- **Merged Design (Strictly Modular & Opt-In):**
  - **Native Dictionary Engine (`best_immersion`):** Zero-WebView native renderer reading Yomitan/Hoshidicts ZIP archives (GitHub-allowlisted or user-imported; MIT **ECDICT** available on-demand) with deinflection, pitch-accent diagrams, frequency badges, and tap-any-word lookup directly on our **live vector typeset blocks** or OCR overlays.
  - **Cross-Platform Anki Bridge:** Single card-creation sheet supporting AnkiDroid (Android), AnkiMobile callback (iOS), and AnkiConnect (Desktop), mapping expression/reading/sentence/cropped-image/audio with duplicate badges and **explicit user consent** before creating note types.
  - **`.mokuro` Support:** Native import/export of format v0.2.0 sidecars.
  - **Multi-Volume Local EPUB Light Novel Mode (`best_novel`):** Treats a folder of EPUBs as one series with unified detail view, natural ordering (`Vol 2` < `Vol 10`, Japanese `上/中/下`), Arabic RTL & CJK typography, and shared library/dictionary/sync integration.
- **Rejected Bloat:** Always-on floating system-wide dictionary button (**Chimahon**), auto-mutating Anki note types without consent, and bundling huge proprietary dictionaries.
- **Next-Level Native Upgrade:** Because our live translation overlay keeps **both `source_text` and `translated_text` bound to each `TypesetBlock`**, tapping any word in a translated Arabic bubble lets language learners flip instantly between **Arabic meaning, original Japanese/Korean/English sentence, dictionary definition, and 1-tap Anki card**.

---

## Explicitly Rejected Features Ledger (Anti-Bloat Guardrails)

| Rejected Feature | Seen In | Reason for Rejection |
|---|---|---|
| **MPV Anime / Video Player & Subtitle Mining** | Chimahon, Mangatan | Doubles native binary size and maintenance surface; breaks focus on core Manga/Manhwa/Translation excellence. |
| **System-Wide Screen Overlay (MediaProjection / Accessibility)** | Overlay-translator, Chimahon | Fragile OEM battery killers, Play Store policy friction, anti-cheat conflicts, and poor UX compared to an integrated native reader. |
| **Desktop Pets (Non-Commercial Fan Art)** | Koharu | Zero mobile utility + non-commercial copyright violation. |
| **Gamified Coins, Rewarded Ads, VIP Frames & Social Comments** | Hikari-re | Degrades premium commercial feel, adds moderation/security liability, and bloats APK/telemetry. |
| **Arbitrary In-Process JS / Signed APK Extensions** | Hikari-re, VeneraX, Yomihon, Chimahon | Unacceptable supply-chain/RCE risk and blocks iOS App Store distribution; replaced by Ed25519-signed `wasmi` connectors. |
| **150-Knob Settings Walls & Unwired Prototype Features** | Overlay-translator, Mangatan | High cognitive load and doc drift; replaced by 3-tier progressive disclosure and strict phase-gated flags. |
