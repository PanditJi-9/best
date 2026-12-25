# Best — Unified Product Specification (`PRODUCT_SPEC.md`)

> Synthesized from all 11 Clean-Room Audits (`chimahon`, `hikari-re`, `koharu`, `lemonmtl`, `mangatan`, `overlay-translator`, `panelglass`, `venerax`, `yakuyomi-engine`, `yakuyomi`, `yomihon`) and real-device UX inspection.

## 1. Product Identity
- **Name:** Best (`app.best.best_app`)
- **Positioning:** A commercial-grade, privacy-first Manga, Manhwa/Webtoon, Light Novel (EPUB), and Live Arabic Translation reader — Arabic/RTL-first with full English/CJK excellence.
- **Visual Language:** *Midnight Cobalt* (default flagship dark-blue canvas `#0B0E14` + electric cobalt `#3B82F6`), plus 4 curated instant-switch palettes (*Ink & Ember*, *Obsidian AMOLED*, *Paper & Ink*, *Soft Mist*), frosted-glass floating docks, and spring-scale tactile feedback (`BestTapScale`).

## 2. Product Concept & Domain
- **Domain:** Digital comics (Manga, Manhwa, Manhua, Webtoons), Light Novels (EPUB), self-hosted/public catalogs, and offline-first neural OCR/translation.
- **Core Idea:** *Read anywhere, understand every page locally.* Combines a rich, multi-source catalog shell with an integrated native Rust core (`libbest_ffi.so`, 13 crates) and **zero-API-key** on-device Hikari-style Arabic translation.

## 3. Product Vision
Replace fragmented reader + external screen-overlay + cloud-subscription tools with one cohesive, ad-free, 60/120fps app where:
- Sources are modular and user-controlled (never hard-coupled to a single server).
- Reading, OCR, translation, caching, and encrypted backups run locally on-device by default.
- Typography and comfort adapt seamlessly to Arabic RTL, vertical webtoons, tablets, and dark-room reading.

## 4. Core Features & Feature Set

| Area | Capabilities |
|---|---|
| **Discovery & Sources** | Built-in `MangaDex`, `Suwayomi`, declarative JSON `Source Packs`, Mihon/Aniyomi extension host (`ExtensionHost.kt`), `Home` Grid ↔ List toggle, Floating Source Switcher Pill, unified Meta encyclopedia search. |
| **Library & Organization** | Shelf categories, Reading/Watching split, bulk actions, search normalization (Arabic diacritics/digits folding in Rust), **non-repeating Random Pick**, offline archive import (**Android SAF CBZ/ZIP/EPUB**). |
| **Reader Engine** | Continuous Webtoon vertical slicing (`WebtoonDecoder.kt` + Rust `best_image` seam-slicer), RTL/LTR paged modes, zoom physics, auto-scroll speeds, bookmarks, brief top Reading HUD, frosted Quick Dock. |
| **On-Device Translation (No API Keys)** | **100% local Hikari-style pipeline:** `OcrManager.kt` (tiled ML Kit OCR) + `TranslateEngineManager.kt` (ML Kit on-device EN→AR) + `ArabicTranslationPolisher` + name transliteration + manga idioms dictionary + organic elliptical `BubbleOverlayWidget` with tap-to-peek original. |
| **Optical Comfort** | Live draggable Before/After split preview supporting `Warm`, `Sepia`, `AMOLED`, `Dim Red`, `Greyscale/E-Ink`, `Invert`, tint intensity (`0.10–0.85`), and brightness dimming. |
| **Smart Tracking & Insights** | Local SQLite `reading_sessions`, streak card, 7-day bar chart, **28-day GitHub-style Activity Heatmap**, live Profile Metrics Bar (Hours / Chapters / Favorites), and **Rust Chapter Gap Radar** (`.5`/`0` aware). |
| **Light Novels & Archives** | Native Rust `best_novel` EPUB parser & `EpubReaderScreen` (RTL/LTR auto-detect, Sepia/AMOLED/Paper tones, font scaling) + `best_downloads` zip-slip safe CBZ inspector. |
| **Downloads, Backup & Sync** | Background WorkManager downloader, bounded `PageImageCache` (160 MB disk + 24 RAM LRU), AES-256-GCM + PBKDF2 encrypted `.bestbak` backups (`SyncCipher`), and HTTPS-only conditional-write `WebDavSync`. |
| **Security & Licensing** | Biometric lock (`BiometricHost.kt`), secret scrubbing in Rust `best_ffi`, strict commercial license gate (`verify_licenses.py`: 11 `SAFE_COMMERCIAL` models, 16 SHA-256-verified fonts, 0 GPL assets). |

## 5. UX Principles
1. **Poster-First Hierarchy:** Quiet dark canvas lets manga covers and pages carry all visual color.
2. **One-Tap Source Switching:** Floating source pill at thumb reach on `HomeScreen` + Grid/List toggle in masthead.
3. **Zero Silent Network Surprise:** Translation runs locally with clear inline status pill (`جاري الترجمة...`) and tap-to-peek original bubbles.
4. **Arabic-First Precision:** Zero positive letter-spacing in Arabic (preserves cursive joining), generous `1.32–1.75` line-height, and RTL-mirrored navigation.
5. **Narrow-Phone Resilience:** Tested down to `320 dp` width without header or dock overflow.

## 6. Architecture & Business Logic
- **Hybrid Layered Architecture:**
  - **Flutter UI & State:** Riverpod + GoRouter (`apps/best_app`) + Design System (`packages/best_ui`).
  - **Domain & Persistence:** Pure Dart models (`packages/best_domain`) + SQLite WAL (`packages/best_data`).
  - **Native Android Host:** Kotlin (`ExtensionHost`, `OcrHost`, `DownloadWorker`, `WebtoonDecoder`, `BiometricHost`, SAF `app.best/files`).
  - **Compiled Rust Core (`libbest_ffi.so`):** 13-crate workspace cross-compiled via `cargo-ndk` for `arm64-v8a`, `armeabi-v7a`, and `x86_64`, invoked directly from Dart via `dart:ffi` (`BestRustBridge`) with automatic host-test fallbacks.
- **Release & CI Contract:** Every push runs 5 parallel/gated checks (`Commercial License & Notice Gate`, `Rust 13-crate workspace + best_core`, `Packaging/Tooling regressions`, `Guide sample streams`, and `Flutter analyze + 256+ tests + cargo-ndk + 4 separate signed APK artifacts`).
