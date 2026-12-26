# Stage 2 — Brand Identity & Product Architecture

> Clean-room product blueprint synthesized from Stage 1 ([`01_EXPERTISE_AND_FLAW_MATRIX.md`](01_EXPERTISE_AND_FLAW_MATRIX.md)).
> Fresh target identity: **`v1.0.0`** — calm, OEM-grade, Arabic/RTL-first with world-class Latin/CJK excellence.

---

## 1. Brand Naming Candidates (5 Original OEM-Grade Options)

Constraints: Original, memorable, naturally pronounceable in **both Arabic and English**, zero cliché `"X"` suffixes, zero generic `"MangaReader"` / `"TranslatePro"` phrasing, and rich resonance with comics, ink, storytelling, and Arabic editorial craft.

| # | Name | Arabic | Meaning & Cultural Resonance | Phonetics (EN / AR) | Pros | Trade-offs |
|---|------|--------|------------------------------|---------------------|------|------------|
| **1** | **Midad** ★ | **مِداد** | Classical Arabic for **ink** (calligraphy ink, printing ink, manga ink). Connects directly to both Japanese *sumi* ink panels and Arabic *khatt* lettering. | `mi-DAAD` / مِداد | 5 letters, balanced symmetry, effortless global cadence, editorial prestige (peers: *Kindle*, *Moleskine*, *Readwise*). Zero "manga-only" pigeonhole — fits novels too! | Mild spelling variation (`Midad`/`Medad`) mitigated by strong wordmark & short `.app` domain. |
| 2 | **Sard** | **سَرْد** | Narrative / storytelling flow across sequential panels and prose. | `sard` / سَرد | Punchy 4-letter monosyllable, immediately evokes immersive reading across manga + webtoons + light novels. | Less visual tie to ink/bubbles/lettering than *Midad*. |
| 3 | **Fasl** | **فَصْل** | Chapter / act / clean panel break. | `FAH-sul` / فَصل | Literal serialization signal for episodic readers and Gap Radar. | Slightly utilitarian; less poetic for a flagship suite. |
| 4 | **Riwaq** | **رِواق** | Reading gallery / quiet sunlit colonnade. | `ri-WAAQ` / رِواق | Calm, curated library sanctuary vibe; strong visual metaphor for collections. | The `q` can feel unfamiliar to some English speakers. |
| 5 | **Waraq** | **وَرَق** | Paper / leaf / sheet. | `WAH-raq` / وَرَق | Tactile warmth bridging print heritage with Paper & Ink mode. | Common word in retail stationery; slightly softer edge. |

### ★ #1 Recommendation: **Midad (مِداد)**
- **Tagline (EN):** *Every panel, in your ink.*
- **Tagline (AR):** *كل لوحة، بحبرك.*
- **Rationale:** *Midad* unites manga's black ink (`sumi`), Arabic calligraphy's timeless reed-and-ink craft, and non-destructive live translation ("re-inking the bubble cleanly in your language"). It feels like an OEM-shipped flagship app rather than a hobbyist fork, reads unmistakably in both RTL Arabic and LTR English, scales across Manga, Manhwa/Webtoons, and Light Novels without renaming, and pairs naturally with **Midnight Cobalt** and **Paper & Ink** aesthetics.
- **Target Version & Package ID Concept:**
  - **Fresh Release Identity:** `v1.0.0` (SemVer `1.0.0+10000`)
  - **Clean Package ID Concept:** `app.midad.reader`
  - **Migration Note:** The current workspace scaffold uses `app.best.best_app` (untouched by this master plan). When a formal rebrand cutover is approved, execute it as a single dedicated migration ADR (see ADR-010 in Stage 3) keeping database schema compatibility and keystore backup import intact.

---

## 2. Visual Brand System

### 2.1 Adaptive Android Icon Concept & Inline SVG Specification
**Concept:** A geometric **folded ink-nib / open comic-panel spread** centered inside the **66 dp safe zone** of a `108×108 dp` Adaptive Icon canvas. Two crisp angled pages meet at a central cobalt spine forming a subtle calligraphic nib — unmistakably communicating *reading + ink + translation* at `24 dp` status-bar size and `512 px` store art, surviving circle, squircle, rounded-square, and teardrop masks cleanly.

#### Background Layer (`ic_launcher_background.svg`) — Midnight Cobalt radial depth
```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 108" width="108" height="108">
  <defs>
    <radialGradient id="midad-bg" cx="50%" cy="38%" r="72%">
      <stop offset="0%" stop-color="#17233B"/>
      <stop offset="100%" stop-color="#0B0E14"/>
    </radialGradient>
  </defs>
  <rect width="108" height="108" fill="url(#midad-bg)"/>
</svg>
```

#### Foreground Layer (`ic_launcher_foreground.svg`) — Strictly Inside `66 dp` Safe Circle (`r = 33 dp`)
```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 108" width="108" height="108">
  <!-- Left panel page (tilted perspective sheet) -->
  <path d="M31 38.5 L51.5 33 L51.5 69.5 L31 75 Z"
        fill="#EEF2FA"/>
  <!-- Right panel page (electric cobalt inked sheet) -->
  <path d="M56.5 33 L77 38.5 L77 75 L56.5 69.5 Z"
        fill="#3B82F6"/>
  <!-- Calligraphic ink-drop / nib diamond bisecting the central gutter -->
  <path d="M54 43 L59.8 54 L54 65 L48.2 54 Z"
        fill="#0B0E14"/>
  <circle cx="54" cy="54" r="2.4" fill="#93C5FD"/>
  <!-- Minimal comic dialogue line accents on left sheet (optical balance) -->
  <rect x="36" y="47" width="10" height="2.6" rx="1.3" fill="#1E293B"/>
  <rect x="36" y="53.5" width="7.2" height="2.6" rx="1.3" fill="#64748B"/>
</svg>
```

#### Monochrome Layer (`ic_launcher_monochrome.svg`) — Android 13+ Themed Icons
```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 108" width="108" height="108">
  <path d="M31 38.5 L51.5 33 L51.5 69.5 L31 75 Z" fill="#000000"/>
  <path d="M56.5 33 L77 38.5 L77 75 L56.5 69.5 Z" fill="#000000" opacity="0.72"/>
  <path d="M54 43 L59.8 54 L54 65 L48.2 54 Z" fill="#FFFFFF"/>
</svg>
```

*Mask resilience check:* All foreground corners stay within `x: 31..77, y: 33..75`; maximum Euclidean distance from center `(54, 54)` is `√(23² + 21²) ≈ 31.1 dp < 33 dp`, guaranteeing zero corner clipping under circular, squircle, rounded-square, or teardrop launcher masks.

---

### 2.2 Color Tokens (4 Curated Palettes — WCAG AA/AAA Targets)

| Semantic Token | Light (*Soft Mist*) | Dark (*Midnight Cobalt* ★ Default) | AMOLED (*Obsidian*) | Paper & Ink |
|----------------|---------------------|------------------------------------|---------------------|-------------|
| `bg.canvas` | `#F4F6FA` | `#0B0E14` | `#000000` | `#F2ECE1` |
| `bg.surface` | `#FFFFFF` | `#121722` | `#0C0F14` | `#FAF6EE` |
| `bg.elevated` | `#E9EEF6` | `#1A2232` | `#161B24` | `#E8DFCF` |
| `bg.frostedDock` | `rgba(255,255,255,0.82)` | `rgba(18,23,34,0.80)` | `rgba(12,15,20,0.86)` | `rgba(250,246,238,0.86)` |
| `text.primary` | `#0F172A` (`>14:1`) | `#F1F5F9` (`>15:1`) | `#F8FAFC` (`>19:1`) | `#1F1B16` (`>13:1`) |
| `text.secondary` | `#475569` (`>6.5:1`) | `#94A3B8` (`>6.2:1`) | `#9CA3AF` (`>7.8:1`) | `#5C5346` (`>6.0:1`) |
| `text.muted` | `#64748B` (`>4.6:1`) | `#64748B` (UI hints only) | `#71717A` (`>4.5:1`) | `#786D5E` |
| `border.subtle` | `#DCE3EE` | `#232C3F` | `#1F2430` | `#D7CCB9` |
| `accent.primary` | `#2563EB` | `#3B82F6` | `#60A5FA` | `#234E70` |
| `accent.soft` | `#DBEAFE` | `rgba(59,130,246,0.16)` | `rgba(96,165,250,0.16)` | `#DDE6EE` |
| `status.success` | `#059669` | `#10B981` | `#34D399` | `#2D6A4F` |
| `status.warning` | `#B45309` | `#F59E0B` | `#FBBF24` | `#9C6615` |
| `status.danger` | `#DC2626` | `#EF4444` | `#F87171` | `#9B2C2C` |
| `privacy.local` | `#0D9488` | `#2DD4BF` | `#2DD4BF` | `#1E6058` |
| `privacy.cloud` | `#7C3AED` | `#A78BFA` | `#C4B5FD` | `#5B4B8A` |
| `bubble.fillDefault` | `#FFFFFF` | `#FDFDFD` | `#F8FAFC` | `#FAF6EE` |
| `bubble.inkDefault` | `#111827` | `#0F172A` | `#0F172A` | `#1F1B16` |
| `bubble.strokeLight` | `#FFFFFF` | `#FFFFFF` | `#FFFFFF` | `#FAF6EE` |

*Optional 5th mood palette:* *Ink & Ember* (`#0F0D0D` canvas + `#E06D3B` ember accent) for readers who love warm nocturnal contrast alongside the 4 canonical palettes above.

---

### 2.3 Arabic + Latin Typography Hierarchy (`[SAFE_COMMERCIAL]` SIL OFL 1.1)

**Non-negotiable Arabic Shaping Laws:**
1. **`letterSpacing: 0.0` ALWAYS on Arabic runs** — positive tracking shatters cursive glyph joining!
2. **Generous Arabic line-height (`1.32–1.75`)** to preserve diacritics (*tashkeel*), ascenders, and descenders without clipping.
3. **Tabular numerals (`fontFeatures: [FontFeature.tabularFigures()]`)** on progress counters, timers, SHA prefixes, and chapter numbers.
4. **Full `Directionality` mirroring** (`ar` = RTL, `en` = LTR) without mirroring reading-canvas gesture meaning for manga *source* direction (RTL Japanese manga stays RTL even on English UI!).

| Role | Font Family | Weights | Arabic Line-Height | Latin Line-Height | Size Scale | Usage |
|------|-------------|---------|--------------------|-------------------|------------|-------|
| **UI Display** | `IBM Plex Sans Arabic` | 600–700 | `1.32` | `1.22` | `24 / 20 sp` | Masthead, series titles, empty states |
| **UI Body / Labels** | `IBM Plex Sans Arabic` | 400–600 | `1.45` | `1.35` | `15 / 13 / 11 sp` | Navigation, metadata, settings, consent pills |
| **Comic Dialogue Bubble** | `Cairo` | 500–700 | `1.35` | `1.20` | Auto `10–30 sp` (min `9 px` floor) | Primary translated speech bubbles |
| **Narration & Light Novels** | `Amiri` | 400, 700 | `1.65–1.75` | `1.50` | `14–26 sp` user-scaled | Caption boxes, literary prose, EPUB reader |
| **SFX / Impact** | `Tajawal` | 700–900 | `1.18` | `1.08` | Auto-fit + outline | Sound-effect overlays & dramatic shouts |
| **Technical / Mono** | `JetBrains Mono` | 500, 700 | — | `1.40` | `12 / 11 sp` | Logs, SHA-256 digests, tensor debug, timings |

---

### 2.4 Motion Language
- **Core Character:** *Ink settling onto crisp paper* — fast initial response, zero bouncy cartoonish overshoot, immediate stillness once readable.
- **Timing Tokens:**
  - Micro tap/press (`BestTapScale`): `scale(0.97)` spring `stiffness: 420, damping: 32` (`~120 ms`).
  - Sheet / HUD / Pill reveal: `200 ms`, `cubic-bezier(0.2, 0.0, 0.0, 1.0)`.
  - Bubble overlay fade-in after translation completes: `180 ms` opacity + `0.98 → 1.0` subtle settle (no flying boxes!).
  - Route / Reader transition: `320 ms` shared-axis dissolve/slide respecting RTL direction.
  - **Peek Original (long-press / tap):** Instant `90 ms` crossfade revealing untouched artwork underneath.
- **Accessibility & E-Ink:** When `MediaQuery.disableAnimations` OR **E-Ink Mode** is active, ALL durations drop to `0 ms` instant cut with optional `150 ms` white-flash refresh.

---

### 2.5 Minimalist Anti-Bloat UX Principles
1. **Poster-First Silence:** Artwork carries all color; UI chrome recedes to `#0B0E14` / `#121722` with hairline borders.
2. **Two-Tap Ceiling:** Starting reading, toggling live translation, switching palette/optical comfort, or peeking original takes at most 2 taps.
3. **Honest Inline Badges:** Always tell the truth — `محلي على جهازك` (Local) vs `سحابي بموافقتك` (Cloud BYOK), `قيد الترجمة` (Translating), `مقروء` (Read) — never vague spinners hiding silent uploads.
4. **Zero Dark Patterns:** Zero ads, zero coins, zero VIP crowns, zero forced login, zero nagging review popups.
5. **Narrow-Phone First (`320 dp`):** Every header, masthead, pill, and dock passes layout checks at `320 dp` width without overflow, then scales cleanly to `600 dp+` tablets/foldables.
6. **Progressive Disclosure:** Surface 5 high-value controls in the Quick Dock; tuck advanced engine/model/sync knobs inside clean categorized sub-sheets.

---

## 3. All 13 Product & Intelligence Pillars

### Pillar 1 — UI & Visual Design
- Unified `packages/best_ui` token system driving all 4 palettes (+ optional *Ink & Ember*), frosted floating Quick Dock, thumb-reach Floating Source Switcher Pill, Grid ↔ List masthead toggle, adaptive breakpoints (`320 dp` phone / `600 dp` split / `840 dp` wide two-pane).
- Zero raw hardcoded colors inside feature screens; every widget draws from semantic tokens with automatic WCAG contrast check coverage.

### Pillar 2 — Content Quality
- **Non-destructive image fidelity:** Preserve original source bytes in downloads/archives; convert embedded ICC profiles only for display; reject corrupt/truncated images atomically before committing to cache.
- **Typography-first lettering:** Bubble contour-aware padding, luminance-matched ink/outline contrast (heavier `0.16` stroke on artwork vs `0.10` inside flat bubbles), never split words harshly on Arabic cursive runs.
- **Honest "Guide / Demo" labeling:** Bundled sample streams/works are explicitly labeled as product demos, never disguised as licensed catalogs.

### Pillar 3 — Content Management
- Unified `Media` / `MediaUnit` / `UnitProgress.merge` domain model covering Manga, Manhwa/Webtoon, and Light Novels (EPUB).
- Shelf categories, Reading/Completed/Plan-to-Read states, bulk actions, archive/CBZ/ZIP/EPUB local SAF import, **Chapter Gap Radar** (distinguishing `.5` extras and `0` prologues from true missing numbers), natural numeric sorting (`2 < 10`, `上/中/下`), and read-only preview of archived items.

### Pillar 4 — Content Discovery
- Built-in public/self-hosted adapters (`MangaDex`, `Suwayomi`, Demo Guide) plus **declarative zero-code HTTPS JSON Source Packs** — users choose what they connect; core ships zero piracy bundles and zero executable remote JS.
- Clean **Home** layout: Continue Reading hero strip, Latest Updates row, Shelf Highlights, Source Switcher Pill, and optional **non-repeating Random Pick** across filtered library states.

### Pillar 5 — Search & Recommendation
- **Arabic-aware Rust search folding:** strips *tashkeel*/diacritics, normalizes `أ/إ/آ → ا`, `ة → ه`, `ى → ي`, folds Arabic-Indic digits (`١٢٣ → 123`), and handles NFKC CJK/Latin case seamlessly.
- Unified search across local library, EPUB metadata, and enabled source packs with typed filter chips (status, unread, tags, language) — zero black-box telemetry tracking.
- **Local-only recommendations:** On-device tag/genre/creator affinity scoring + unread-next suggestions derived strictly from the user's local SQLite `media` + `reading_sessions` rows (never leaves device).

### Pillar 6 — Localization
- Full bilingual **Arabic (RTL, flagship)** + **English (LTR)** via Flutter `gen-l10n` (`app_ar.arb`, `app_en.arb`), live instant locale switch without app restart.
- Localized **diagnostics**: every HTTP status (`400/401/403/404/408/429/500/502/503`) and ML error (`checksum mismatch`, `low memory`, `missing pack`) renders clear plain-language Arabic & English remediation steps (never raw stack traces).
- **Decoupled directions:** UI direction (`ar` RTL vs `en` LTR), *source comic* reading direction (Japanese RTL vs Korean/Western LTR vs Webtoon vertical), and *target translated text* direction (Arabic RTL) stay strictly independent!

### Pillar 7 — Translation Quality
- **Dual-path translation:**
  1. **Zero-API-Key Local Path (Default):** On-device OCR (`ORT 1.32.0` packs when installed, or opt-in ML Kit fallback) + local translation + **Arabic post-processing pipeline** (polisher, name transliteration, manga idioms dictionary).
  2. **Opt-In Cloud BYOK (OpenAI-Compatible):** Text-only `region_id`-keyed JSON batching to user-chosen endpoint (DeepSeek/OpenAI/Gemini/Groq/Ollama/LM Studio/self-hosted) with explicit consent gate, zero-padded reading-order keys, strict `region_id` validation (`best_neural::validate_region_mapping`), and zero silent fallback.
- **Quality invariants:** Preserve honorific policy (`keep` / `adapt`), separate SFX policy (`keep` / `translate` / `badge`), never invent missing lines, never overwrite original pages on failure, and support one-tap **Tap-to-Peek Original** + manual bubble correction (saved into memory!).

### Pillar 8 — Context Awareness
- **Per-series SQLite FTS5 Story Context (`best_neural::context`):**
  - Series **Glossary** (character names, terms, places, preferred Arabic transliteration, pronoun/gender hints: masculine/feminine/neutral).
  - **Approved Translation Memory** (user-edited bubbles take highest priority over MT output).
  - **Prior-page corrected context window** (feeds short preceding dialogue turns in reading order, bounded strictly to prompt character budget `max_chars` so tiny models never overflow).
  - **Context-hashed cache key:** editing a glossary term invalidates only affected regions/pages immediately instead of wiping OCR boxes.

### Pillar 9 — AI Intelligence
- **Smart Orchestration, Not Raw Model Worship:**
  - `OcrRouter` (`best_neural::ocr`) inspects chapter language hint, Unicode script evidence, installed backends, low-memory mode, and prior confidence — routing cleanly with automatic fallback **between installed local models** (never silently to cloud!).
  - `InferenceScheduler` (`best_neural::scheduler`) schedules by visibility priority (`CurrentVisibleRegion = 7 > CurrentVisiblePage = 6 > NextPage = 5 > PreviousPage = 4 > NearPrefetch = 3 > BackgroundChapter = 2 > BackgroundIndex = 1`) and enforces RAM budgets + monotonic `generation_id` fencing.
  - **Model-Tier Honesty:** `default_catalog` (`SAFE_COMMERCIAL` small packs) vs `opt_in_gated_catalog` (`CHECK_MODEL_LICENSE` consent-gated packs like `Manga109-s`-trained recognizers or Gemma Terms). Future local `llama.cpp` GGUF (`Qwen3.5-2B-Q4_K_M`, `Qwen3-1.7B-Q8_0`) stays opt-in `>=6/8 GB RAM`.

### Pillar 10 — OCR Accuracy
- **Adaptive Tiling (`best_neural::tiling`):** Never squash tall webtoons or double spreads into blurry thumbnails; slices tall strips (`H/W > 2.2`) at `1.55× width` height with `25%` overlap, splits wide spreads (`W > 1.15×H`) right-half-first for manga, restores coordinates cleanly, deduplicates seam overlaps without merging distinct adjacent balloons.
- **Verified ONNX Runtime `1.32.0` Pipeline:**
  - `ogkalu-rtdetr-v4s-int8` (Apache-2.0, `11.1 MB`): detects `bubble`, `text_bubble`, `text_free`.
  - `ppocr-v5-en-rec` (Apache-2.0, `7.8 MB`) + `ppocr-v5-ko-rec` (Apache-2.0, `13.4 MB`) + future pinned `ppocr-v5-ar-rec`.
  - Consent-gated opt-in (`CHECK_MODEL_LICENSE` — `Manga109-s`): `ppocr-v6-manga-rec-fp16` (`10.7 MB`), `tiny-manga-ocr-small-int8`.
  - `bubble-pop-fp16` (Apache-2.0, `1.9 MB`): speech-bubble segmentation masks + perimeter color sampling.
- **Anti-hallucination defenses:** Confidence thresholds, CTC blank/repeat collapse with per-token confidence, low-confidence fallback router (`previous_confidence < threshold`), lone-glyph noise drop, and frozen synthetic + real-script benchmark fixtures.

### Pillar 11 — Semantic Understanding
- **Spatial & Dialogue Semantics:** Distinguishes `bubble` dialogue vs `narration` box vs `text_free` / SFX / caption; clusters lines belonging to one balloon before translation so fragmented sentences translate as complete Arabic syntax instead of choppy fragments.
- **Reading-Order Reconstruction (`best_neural::reading_order`):** Decouples *source reading direction* (RTL Japanese / LTR English & Korean / vertical webtoon) from *Arabic target rendering* (RTL).
- **Character Voice & Register:** Optional per-series style tags (formal *fusha*, light conversational, dramatic archaic) + honorific policy + speaker pronoun hints inside `MangaPromptBuilder`.
- **Single-Han Ambiguity Guard:** `detect_script_evidence("人")` returns `Unknown` (never guesses JP vs ZH blindly!) unless chapter hint resolves it (`LanguageCode::Ja`).

### Pillar 12 — Personalization Engine
- **100% On-Device, Zero Cloud Profiling:**
  - Instant-switch palettes (*Midnight Cobalt*, *Soft Mist*, *Obsidian AMOLED*, *Paper & Ink*, *Ink & Ember*) + live Optical Comfort sliders (`Warm`, `Sepia`, `AMOLED`, `Dim Red`, `Greyscale/E-Ink`, `Invert`, tint `0.10–0.85`, dim).
  - Scoped preferences: `per-series` overrides (`reading mode`, `direction`, `glossary`, `optical filter`, `font`) inherit cleanly from `device global`.
  - Adaptive insights: SQLite `reading_sessions`, streak card, 7-day bar chart, **28-day Activity Heatmap**, hours/chapters/favorites metrics, local reading-speed estimate (`best_core`).
  - Export/restore your exact taste safely via encrypted `.bestbak`.

### Pillar 13 — Learning & Immersion Mechanism
- **Optional, Non-Intrusive (Never Blocks Plain Reading!):**
  - **Tap-to-Peek Original:** Every translated bubble reveals original artwork + raw OCR text on tap/hold — effortless passive immersion for learners of Japanese, Korean, or English.
  - **Side-by-Side Study Sheet:** Optional sheet displays `source_text`, `translated_text`, transliterated names, confidence score, and edit field (edits immediately enrich SQLite FTS5 series memory!).
  - **Phase 4 Immersion Module (Opt-In):** Native Flutter dictionary bottom sheet (zero WebView latency, user-imported Yomitan/Hoshidicts packs with license warning), selectable `.mokuro` v0.2.0 sidecar import/export, and clean 8-field CSV / AnkiDroid flashcard export (expression, reading, sentence, cropped bubble image, manga+chapter tag) — without forcing anime/MPV/60-marker sprawl into core v1.

---

## 4. Product Vision, Core Logic, Reliability & Usability

### 4.1 Product Vision
**Midad is the calm, Arabic-first reading room for manga, manhwa/webtoons and light novels — where every panel can be re-inked into your language without ever leaving your device unless you explicitly ask.** It wins on four promises, in order: (1) quiet, fast, reliable reading of anything you own or source; (2) honest on-device live translation with Arabic typographic excellence; (3) zero ads, zero accounts, zero silent uploads; (4) a modular base that grows through declarative source packs and opt-in models, never bloat.

### 4.2 Core Application Logic
1. **Library → Series → Chapter → Page:** One unified `Media`/`MediaUnit`/`UnitProgress` model serves Manga, Manhwa/Webtoon and EPUB; progress merges deterministically across devices (furthest-read wins, never regressive).
2. **Reader is the product:** Paged RTL/LTR, double-spread, continuous webtoon and EPUB views share one viewport state machine (zoom, pan, tap zones, edge chapter turns) and one optical-comfort pipeline.
3. **Content is content-addressed:** Every downloaded/served page is keyed by `(source, unit, page, hash)` in disk + RAM LRU; the original bytes are immutable, so re-reading, offline reading, and re-OCR after a model upgrade never re-download.
4. **Translation is a pure, fenced pipeline:** `image → tiles → detect → sort → route OCR → read context → translate → validate mapping → polish Arabic → overlay`, keyed by `ProcessingIdentity { series, chapter, page, generation, model_rev }`. Any late result with a stale `generation` is discarded, never flashed.
5. **Users own their data:** SQLite WAL history/library, encrypted `.bestbak` export along with conditional-write HTTPS WebDAV, and an explicit local/cloud privacy badge on every translated page.

### 4.3 Reliability Guarantees
- **Never destroy originals:** failed OCR, failed translation, failed inpaint or failed export leaves the untouched page/image on screen and on disk, with a typed, localized retry action.
- **No silent fallback:** local failure never auto-routes to cloud; cloud failure never wipes progress; model mismatch never silently swaps to an unverified pack.
- **Crash-safe by construction:** SQLite WAL + atomic `.part`→SHA-256-verified rename + pre-import snapshot + Safe Mode after repeated launch crashes.
- **Bounded resources:** 40 MPx pre-decode guard, 160 MB disk / 24 MB RAM page cache, 96 MB scan budget, ≤6 worker threads (default 1 for background), thermal/low-battery pauses, `onTrimMemory` session unload.
- **Deterministic recovery:** every network error class has one action (`401/403/404` fail fast; `408/429/5xx` bounded jittered retry; captive portal = `CaptivePortalNonJson`; offline = paused queue with resume).

### 4.4 Usability Standards (Anti-Bloat Progressive Disclosure)
- **Two-tap ceiling** for reading, translating, palette switching, and peeking the original.
- **320 dp-safe first:** every masthead, pill, dock, sheet and overlay passes narrow-phone RTL/LTR checks; 600 dp and 840 dp gain pane layout without new navigation.
- **Five controls on stage, everything else behind a sheet:** Quick Dock shows only the high-value actions; engine/model/sync/backup/glossary knobs live in categorized sub-sheets.
- **Instant feedback, honest states:** skeletons/spinners only while real work runs; clear Arabic/English empty, error and permission explanations with one concrete next step; never a fake progress bar.
- **Accessibility:** WCAG AA contrast tokens, E-Ink/zero-motion mode, tabular numerals for counters, scalable Arabic/Cairo/Amiri text with `letterSpacing: 0`, and semantic labels on every icon-only control.
- **Learnability:** first-run shows the Guide sample streams and a short gesture card (tap zones, pinch, double-tap, long-press peek); no modal tutorial maze and no nagging popups.
