# DESIGN.md — Midad (مِداد) Flutter UI/UX Specification

> **Stack:** Flutter (`apps/best_app/`, `packages/best_ui/`) + Rust `libbest_ffi.so` (14 crates) + Native Android Kotlin (`ONNX Runtime 1.32.0`)
> **Primary Language:** Arabic (`RTL`) first, English (`LTR`) full parity
> **Sources Synthesized (behavior only, zero code copied):** Live `deepwiki` audits of `mihonapp/mihon`, `KotatsuApp/Kotatsu`, `aniyomiorg/aniyomi`, and `rebelonion/Dantotsu`, merged with [02_IDENTITY_AND_PRODUCT.md](master_plan/02_IDENTITY_AND_PRODUCT.md).

---

## 1. Visual North Star & Anti-Clutter Rules

- **Aesthetic:** *Midnight Cobalt ink-on-slate* — calm, poster-first silence where cover artwork carries color and UI chrome recedes to `#0B0E14` / `#121722` with `1 px` hairline borders (`#232C3F`).
- **Two-Tap Ceiling:** Starting reading, toggling live translation, switching optical comfort filter, or peeking original art takes at most **2 taps**.
- **Anti-Bloat:** Surface high-frequency actions directly; tuck rarely used settings into tabbed modal sheets (`Filter / Sort / Display`, `Reading Mode / General / Color Filter`).
- **Honest Inline Badges:** Always display real state (`محلي على جهازك`, `سحابي بموافقتك`, `قيد الترجمة`, `مقروء`) — never vague spinners hiding network/cloud behavior.
- **Responsive Breakpoints:**
  - `320 dp` narrow phone: 2-column grid, zero header wrapping/overflow.
  - `360–599 dp` standard phone: 3-column full-bleed poster grid, bottom navigation bar (`60 dp`).
  - `600 dp+` tablet / foldable: navigation rail + two-pane series detail (info left/start, chapters right/end).

---

## 2. Color Tokens & Typography (`packages/best_ui`)

| Token | Midnight Cobalt (Default) | Soft Mist (Light) | Obsidian (AMOLED) | Paper & Ink |
| :--- | :--- | :--- | :--- | :--- |
| `bg.canvas` | `#0B0E14` | `#F4F6FA` | `#000000` | `#F2ECE1` |
| `bg.surface` | `#121722` | `#FFFFFF` | `#0C0F14` | `#FAF6EE` |
| `bg.elevated` | `#1A2232` | `#E9EEF6` | `#161B24` | `#E8DFCF` |
| `text.primary` | `#F1F5F9` | `#0F172A` | `#F8FAFC` | `#1F1B16` |
| `text.secondary` | `#94A3B8` | `#475569` | `#9CA3AF` | `#5C5346` |
| `border.subtle` | `#232C3F` | `#DCE3EE` | `#1F2430` | `#D7CCB9` |
| `accent.primary` | `#3B82F6` | `#2563EB` | `#60A5FA` | `#234E70` |
| `privacy.local` | `#2DD4BF` | `#0D9488` | `#2DD4BF` | `#1E6058` |
| `privacy.cloud` | `#A78BFA` | `#7C3AED` | `#C4B5FD` | `#5B4B8A` |

**Typography (SIL OFL 1.1 bundled, SHA-256 verified):**
- **UI Display & Body:** `IBM Plex Sans Arabic` (`600–700` display `20–24 sp`, `400–600` body `11–15 sp`, line-height `1.32–1.45`).
- **Speech Bubbles:** `Cairo` (`500–700`, auto-fit `10–30 sp`, floor `9 px`, line-height `1.35`).
- **Narration & EPUB Light Novels:** `Amiri` (`400/700`, line-height `1.65–1.75`).
- **SFX / Impact:** `Tajawal` (`700–900`, line-height `1.18`, luminance-matched stroke).
- **Mono / Diagnostics:** `JetBrains Mono` (`500/700`, tabular numerals for progress/timers/SHA).
- **Mandatory Arabic Rule:** `letterSpacing: 0.0` on **all** Arabic text runs so cursive joining never breaks.

**Motion:**
- Tap feedback (`BestTapScale`): `scale(0.97)` (~`120 ms`).
- Sheets / HUD / pills: `200 ms`, `cubic-bezier(0.2, 0.0, 0.0, 1.0)`.
- Translated bubble reveal: `180 ms` fade + `0.98 -> 1.0` settle.
- Hold-for-original peek: `90 ms` instant crossfade.
- **E-Ink / Reduced Motion:** `0 ms` instant cuts.

---

## 3. Reference Pattern Synthesis (From Live `deepwiki` Audits)

| Reference | Adopted UX Pattern | Rejected / Avoided |
| :--- | :--- | :--- |
| **Mihon** | 5-tab/rail adaptive shell; `Filter / Sort / Display` 3-tab sheets with tri-state filters; blurred-cover series header + sticky Start/Resume FAB; chapter multi-select & configurable swipe actions; tablet 2-pane detail; tap-zone maps. | Dense ungrouped metadata walls and cramped badges covering small covers. |
| **Kotatsu** | Explore feed with quick actions + pinned sources; hidden/reorderable category tabs with counts; **floating one-tap Continue button** (hidden in incognito); preview-led **Color Correction** screen (before/after preview, brightness/contrast/warm/invert/grayscale) scoped per-series or globally. | Hiding core controls too deeply when reading with live translation. |
| **Aniyomi** | Keep **Manga and Anime** data/progress models distinct while sharing top-level destinations (`Updates` / `History`) with clean **subtabs** and a combined unread badge; per-action alternate player choice without mutating global default. | Splitting top-level nav into redundant duplicate screens that crowd phones. |
| **Dantotsu** | Atmospheric profile/home banner with dark gradient scrim; horizontal discovery shelves with "More" links; OLED-only pure `#000000` toggle; banner-derived subtle detail tint; collapsing media detail header sharing a unified `Media` entry point branching cleanly to **Read** vs **Watch**. | Heavy visual flourishes (always-on Ken Burns motion) on low-end/E-Ink devices. |

---

## 4. Screen-by-Screen Flutter Blueprint

### 4.1 App Shell (`shell_screen.dart`)
- **Phone (`<600 dp`):** Edge-to-edge frosted bottom bar (`60 dp`, top `0.8 px` hairline, zero floating gaps). Hide bar during multi-select mode (Mihon pattern).
- **Tablet (`>=600 dp`):** Convert smoothly to a `NavigationRail` keeping state alive across branches.
- **Manga + Anime Unification (Aniyomi/Dantotsu):** Separate `Read` vs `Watch` progress semantics; share `Updates` and `History` with clean underline subtabs and combined unread count badges.

### 4.2 Home / Explore (`home_screen.dart`)
- **Compact 1-line masthead:** Brand mark (`30 dp`) + title + Grid/List toggle + Unified Search + Settings (zero tall hero wasting the top third).
- **Feed Underline Tabs:** `الأحدث` / `الشائعة` with cobalt indicator line.
- **Grid:** Full-bleed **3-column** cover grid on standard phones (`2-column` at `320 dp`), clean rounded covers (`BestRadius.sm`), minimal top badges (`unread` / `local`), crisp 1-line titles.
- **Floating Source Switcher Pill:** Thumb-reach bottom-end pill to switch sources instantly (long-press pins favorite sources — Kotatsu pattern).

### 4.3 Library (`library_screen.dart`)
- Horizontally scrollable **category tabs** synced to a swipeable `PageView`, optional item counts, reorder/hide support.
- Display modes: **Comfortable grid**, **Compact overlay grid**, **Cover-only grid**, **List row**.
- Single `Filter / Sort / Display` 3-tab modal sheet with **tri-state filters** (include / exclude / ignore).
- Optional **Random Pick** and **Local SAF Import** (`CBZ/ZIP/EPUB`) in overflow menu.

### 4.4 Series Detail (`series_screen.dart`)
- **Phone:** Single vertical scroll — subdued blurred-banner/cover backdrop (Dantotsu) + cover + title/source/status + compact action row (Library, Tracking, Migrate, Source) + expandable synopsis/tags + **Chapter Gap Radar** + chapter header (`Filter / Sort / Display` sheet) + chapter rows.
- **Tablet (`>=600 dp`):** 2-pane split (info start-pane, chapters end-pane — Mihon).
- **Chapter Rows:** Title + date/scanlator/progress, read & bookmark dots, download ring, swipe actions, long-press multi-select. Sticky bottom-end **Start / Resume** button.

### 4.5 History & Active Queue (`history_screen.dart`)
- Clean **3-tab underline bar:** `أكمل القراءة` • `آخر المشاهدات` • `التحميلات الجارية` (live cobalt progress bars + jump to Downloads manager).
- One-tap resume directly into the saved page/scroll offset.

### 4.6 Immersive Reader + Live Translation (`reader_screen.dart`)
- **Full-bleed canvas** with edge-to-edge HUD toggle (`200 ms`).
- **Top bar:** Minimal 1-line `Title / Chapter` + live translation privacy badge (`محلي` / `سحابي`) + settings gear.
- **Bottom pill scrubber:** `← page  [ ──●── ]  total →` respecting **source reading direction** (`RTL` manga vs `LTR` comic vs `Vertical` webtoon) independently from UI/Arabic direction.
- **Gestures:** Configurable tap zones (Mihon: default / L-shaped / Kindle / edge / disabled) + **Hold-for-Original** long press anywhere (`90 ms` crossfade hiding all bubbles smoothly) + tap single bubble to peek/edit.
- **Tabbed Reader Settings Sheet:** `Reading Mode` (paged / spread / vertical / webtoon + side padding + auto-scroll), `Translation & Models` (layout mode: Overlay / Bubble Clean / Full Clean / Original; links to `ModelManagerScreen`), `Optical Comfort` (live before/after preview, Warm / Sepia / Dim Red / AMOLED / E-Ink / Invert, saved per-series or global — Kotatsu pattern).

### 4.7 Neural Models & Settings (`model_manager_screen.dart`, `settings_screen.dart`)
- Atmospheric Midnight Cobalt profile card with 3-column live stats (`ساعات القراءة • فصل مقروء • المفضلة`).
- Dedicated **Neural Engine & Models** screen: live ONNX Runtime status, pack cards (`SAFE_COMMERCIAL` default vs separate consent-gated `CHECK_MODEL_LICENSE` section with explicit `AlertDialog`), SHA-256 verification badge, download/verify/delete actions.

---

## 5. Implementation Hygiene Checklist
- Use `packages/best_ui` semantic tokens only (zero raw hex literals inside new feature widgets).
- Test every header/pill/sheet at `320 dp` width, Arabic `RTL`, English `LTR`, and `textScaleFactor: 1.3`.
- Keep all Arabic text at `letterSpacing: 0.0`.
- Reuse `BestTapScale`, `BestCover`, `EmptyState`, and existing `ValueKey`s so all widget tests stay green.
- Never bundle `.onnx`/`.gguf` models inside the APK or silently fall back to cloud translation.

---

## 6. Extended Reference Patterns (Koharu, Yomihon & 2025–2026 Ecosystem)

*Extracted via live `deepwiki` (`koharu-rs/koharu`, `yomihon/yomihon`) and web discovery — behavioral patterns only, zero code copied:*

| Project | Stack / Domain | Key Pattern Worth Adopting in **Midad** |
| :--- | :--- | :--- |
| **Koharu** (`deepwiki`) | Studio / Canvas | **3-pane collapsible workspace** (virtualized thumbnail rail + central canvas + inspector) on tablets; floating contextual tool rail (shows brush/color controls only when editing); separate **OCR analysis regions** from editable text layers; reversible preview commit/cancel. |
| **Yomihon** (`deepwiki`) | Android + OCR + Anki | **Smart directional tap** (when zoomed in, directional tap *pans* the page before turning it!); animated bottom OCR status bar (`Processing OCR…`); **resizable partially-expanded lookup sheet** (side sheet on tablets) with instant term cards + 1-tap Anki snapshot export. |
| **artsaraiva/yomu** | Android Offline Live AI | Closest mobile peer: `RT-DETR` + `Hayai OCR` + **`llama.cpp` Qwen GGUF** fully offline on Android. Confirms our next big runtime milestone is bundling **`llama.cpp`** for `Qwen3.5-2B-Q4_K_M` (already SHA-256 pinned in `models.json`). |
| **BallonsTranslator** | Desktop Studio | WYSIWYG speech-bubble editor with **glossary + context history budgets** to preserve character tone/names across pages. |
| **Mangayomi / AnymeX** | **Flutter** Manga+Anime | Direct proof that unified **Flutter** manga + anime + extension clients scale smoothly across Android/iOS/Desktop with fluid card grids and AniList/MAL tracking. |
| **Suwayomi-Bunko** | Modern Compose Client | **Cover-derived dynamic accent colors** on series detail screens (like Dantotsu) while dropping legacy database bloat. |
| **Aidoku** | Native SwiftUI Craft | Benchmark for **tactile minimalism** — quiet typography, generous whitespace, silky gesture physics, zero cluttered chrome. |
| **manga-image-translator** | CLI/Server Pipeline | Industry reference for automated detection → LaMa inpainting → OCR → translation orchestration (behavior/pipeline benchmark only). |
