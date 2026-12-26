# Stage 4 — Vertical Slice Roadmap (`v1.0.0` Execution Plan)

> Grounded in Stages 1–3 ([`01`](01_EXPERTISE_AND_FLAW_MATRIX.md), [`02`](02_IDENTITY_AND_PRODUCT.md), [`03`](03_ENGINEERING_ARCHITECTURE.md)).
> **Rule:** Every slice delivers an end-to-end **working vertical capability** across Flutter, Rust, and Android — **ZERO stubs, ZERO fake progress bars, ZERO hardcoded demo data masquerading as live backend logic**. All builds/tests run on CI (per `AGENTS.project.md`, never long Flutter/Gradle builds on the phone).

---

## Slice 0 — Brand, Foundation & Native Bridge

**Goal:** Lock brand tokens, adaptive icon assets, clean license firewall, compiled 14-crate Rust C-ABI bridge, and verified ORT `1.32.0` Kotlin host.

| Layer | Concrete Deliverables |
|-------|----------------------|
| **Flutter** | Apply *Midad* (`مِداد`) tokens across `packages/best_ui` (4 palettes + Arabic/Latin typography hierarchy, `letterSpacing: 0` on Arabic); export verified `ic_launcher_{background,foreground,monochrome}` vectors (`x:31..77, y:33..75`, `r=31.1 dp < 33 dp` safe circle); bind all 7 `best_ffi_neural_*` calls in `best_rust_bridge.dart` with parity fallbacks; keep `app.best.best_app` scaffold stable until ADR-010 cutover PR. |
| **Rust** | `best_neural` crate (11 modules: `error`, `model_spec`, `detector`, `segmenter`, `tiling`, `ocr`, `reading_order`, `translation`, `context`, `scheduler`, `lib`); 7 C-ABI exports in `best_ffi/src/c_api.rs` with `catch_unwind` + `best_ffi_free_string` + unit tests; `best_ffi_version` reports `14 crates, neural`. |
| **Native Android** | Add `com.microsoft.onnxruntime:onnxruntime-android:1.32.0`; implement `NeuralEngineHost.kt` (`MethodChannel('app.best/neural')`: `runtimeInfo`, `downloadModel`, `verifyModel`, `deleteModel`, `listInstalledModels`, `unloadAll`, `detectRegions`, `recognizeRegion`, `segmentBubble`) registered inside `BestEngine.kt`. |
| **Manifests / Docs** | Pin real commit SHAs, byte sizes, and 64-char SHA-256 digests in `assets/manifests/models.json`; regenerate `THIRD_PARTY_NOTICES.md` + `notices.generated.json`. |

- **Anti-Stub Acceptance Gate:**
  - `best_ffi_version` returns `best_ffi/0.1.0 (14 crates, neural)` and all 7 C-ABI unit tests pass with real JSON round-trips and freed pointers (live baseline: **59/59 tests passing** across 14 crates).
  - `NeuralEngineHost.downloadModel` rejects a tampered byte (corrupt SHA-256 deleted atomically; returns error, never silent success).
  - `verify_licenses.py` passes with **0** GPL/AGPL/NC weights in `default_catalog` and **0** unpinned SHA-256 entries.
- **Automated Verification Commands:**
  ```bash
  export PATH="/data/user/0/com.agy/files/usr/bin:$PATH" HOME="/data/user/0/com.agy/files" GIT_CONFIG_NOSYSTEM=1 CARGO_TARGET_DIR="$HOME/.cache/best-rust-target"
  cd /storage/emulated/0/best/rust && cargo check --workspace && cargo test --workspace && cargo clippy --workspace --all-targets -- -D warnings
  cd /storage/emulated/0/best && python3 scripts/verify_licenses.py --self-test && python3 scripts/verify_licenses.py && python3 scripts/gen_third_party_notices.py --check
  python3 -m unittest discover -s tool/tests -v
  ```

---

## Slice 1 — Real Reading Experience (Manga, Webtoon & EPUB)

**Goal:** Deliver a genuinely calm, 60/120 fps offline-capable reader across RTL manga, LTR comics, continuous Webtoons, double spreads, and EPUB light novels — zero ads, zero clutter, `320 dp` safe.

| Layer | Concrete Deliverables |
|-------|----------------------|
| **Flutter** | 4-tab shell (`Home`, `Library`, `History`, `Settings`), Grid ↔ List masthead toggle, Floating Source Switcher Pill, Paged RTL/LTR + Spread + Continuous Webtoon readers, brief top HUD + frosted Quick Dock, `EpubReaderScreen` (Sepia/AMOLED/Paper, font scaling, RTL/LTR auto-detect), Arabic + English instant locale switching. |
| **Rust** | `best_image` seam-matching strip slicer; `best_novel` EPUB parser; `best_downloads` zip-slip-safe CBZ/ZIP inspector; `best_store` Arabic-aware search folding & unit-number parser (`.5` / `0` aware). |
| **Native Android** | `WebtoonDecoder.kt` with header-only **40 MPx pre-decode guard** + hardware tile decode; Android SAF `app.best/files` local archive picker (CBZ/ZIP/EPUB); split-screen resizable Activity. |

- **Anti-Stub Acceptance Gate:**
  - Opening a local CBZ containing `page2.png` and `page10.png` sorts `page2` BEFORE `page10` (natural sort, no lexicographic bug).
  - Attempting to decode a `>40 MPx` image header is skipped cleanly with a typed message and **zero OOM crash**.
  - Importing a zip-slip archive (`../../evil.txt`) is rejected with zero writes outside sandbox.
  - All reader masthead/dock widget tests pass at **`320 dp`** width in **both** `ar` (RTL) and `en` (LTR) locales.
- **Automated Verification Commands:**
  ```bash
  # Local formatting & static check (CI runs Flutter analyze + tests + 4 APKs)
  cd /storage/emulated/0/best
  dart format --output=none --set-exit-if-changed apps/best_app/lib packages/best_ui/lib packages/best_domain/lib packages/best_data/lib
  # CI workflow gates:
  # flutter analyze && flutter test (apps/best_app, packages/best_domain, packages/best_data, packages/best_ui)
  ```

---

## Slice 2 — Dual-Path Live Translation & Arabic Excellence

**Goal:** Ship end-to-end **on-device detection + OCR + Arabic translation** with zero API keys required by default, plus strictly opt-in text-only OpenAI-compatible BYOK with SQLite FTS5 series context and consent-gated model management.

| Layer | Concrete Deliverables |
|-------|----------------------|
| **Flutter** | `ModelManagerScreen` (`/neural/models`, Arabic/English UI, live ORT runtime status, download/verify/delete, separate Consent Modal section for `CHECK_MODEL_LICENSE` packs like `PP-OCRv6_manga` & `tiny-manga-ocr-small`); `OcrClient` wiring ORT detector+recognizer sorted via `BestRustBridge.neuralSortOrder` with explicit graceful fallback; `CloudTranslationClient` (BYOK OpenAI-compat, zero redirect, 4 MB cap, key never logged); `BubbleOverlayWidget` (zero Arabic positive tracking, outline/gradient contrast, tap-to-peek original, manual edit saving into FTS5 memory). |
| **Rust** | Live `best_neural` orchestration: `plan_tiles` (adaptive webtoon/spread tiling + dedup), `sort_order` (decoupled source dir vs Arabic target), `resolve_script` (single-Han ambiguity guard), `OcrRouter` (low-confidence local fallback), `MangaPromptBuilder`, `validate_region_mapping` (strict `region_id` parity), SQLite FTS5 `StoryContextStore` (glossary + approved edits); `best_translate` Arabic polisher, name transliteration, manga idioms dictionary. |
| **Native Android** | `NeuralEngineHost.kt` real `OrtSession` inference: `detector-v4-s_int8.onnx` (NCHW `float32` `rgb/255.0` + `orig_target_sizes int64 [orig_w, orig_h]`, bubble perimeter color sampling), `ppocr-v5-{en,ko}-rec` (`float32` CTC greedy decode), `ppocr-v6-manga-rec-fp16` (`float16` IEEE-754 `ShortBuffer` helper; note FP32 `manga_det.onnx` for CPU fallback since FP16 `manga_det_fp16.onnx` overflows to NaN), `bubble-pop-fp16` (NHWC grayscale letterbox, 3 independent sigmoid channels `(mask, boundary, confidence)`); single-threaded cold-load warm-up. |

- **Anti-Stub Acceptance Gate:**
  - `scripts/benchmark_neural_engine.py` runs **real ORT `1.32.0` ARM64 inference** on a synthetic comic page PNG, produces verified box + Arabic label overlay PNG, and records real cold load / warm ms / peak RSS in `results.json` (exit `0`).
  - `best_ffi_neural_validate_translation` rejects any mocked LLM JSON missing/inventing a `region_id`.
  - Editing one character name in series glossary changes subsequent `best_ffi_neural_context_query` output immediately and invalidates only context-dependent translation cache keys.
  - Zero outbound network requests occur when running local-only mode with mock offline HTTP client.
  - `CloudTranslationClient` disables HTTP redirects, refuses cleartext public hosts, and never prints API key in logs.
- **Automated Verification Commands:**
  ```bash
  export PATH="/data/user/0/com.agy/files/usr/bin:$PATH" HOME="/data/user/0/com.agy/files" GIT_CONFIG_NOSYSTEM=1
  cd /storage/emulated/0/best
  python3 scripts/benchmark_neural_engine.py
  python3 scripts/verify_licenses.py && python3 scripts/gen_third_party_notices.py --check
  # CI runs: cargo-ndk (arm64-v8a, armeabi-v7a, x86_64) + Kotlin compile + flutter test + 4 release APK artifacts
  ```

---

## Slice 3 — Offline-First, Optical Comfort & Reliability

**Goal:** Harden all 6 stress state machines (disconnect, RAM/thermal, OCR hallucination, complex art, pinch-zoom mid-run, crash recovery), deliver full offline downloads, optical comfort live split preview, and encrypted backups + WebDAV conditional-write sync.

| Layer | Concrete Deliverables |
|-------|----------------------|
| **Flutter** | Live draggable **Before/After Optical Comfort** split preview (`Warm`, `Sepia`, `AMOLED`, `Dim Red`, `Greyscale/E-Ink`, `Invert`, intensity `0.10–0.85`, dim); E-Ink instant-cut (`0 ms` motion) mode; generation-ID pinch-zoom cancellation (`450 ms` settle); **Safe Mode** prompt after `>=3` launch crashes; sanitized diagnostics viewer (`<=60K` chars, zero keys); **AES-256-GCM `.bestbak`** export/import + **HTTPS-only ETag conditional-write WebDAV** UI. |
| **Rust** | `InferenceScheduler` wired into pipeline queue (`allow_commit()` fencing, `LowMemory` mode = 1 heavy model); `best_sync` (PBKDF2 150k + AES-256-GCM + conditional WebDAV ETag preconditions + pre-import snapshot merge); `best_ffi` secret scrubber verified against token/key patterns; batched SQLite queue writer. |
| **Native Android** | `DownloadWorker` (WorkManager resumable HTTP `Range` + Wi-Fi-only re-queue + atomic `.part` swap); thermal (`THERMAL_STATUS_SEVERE`) & low-battery (`<15%` unplugged) pause gates; `onTrimMemory` session unloader (`idle immediate / busy 5 s`); `BiometricHost.kt` (hides titles/covers when locked). |

- **Anti-Stub Acceptance Gate:**
  - Killing/restarting during a simulated multi-chapter download resets `running → queued`, preserves already-completed pages, and resumes `.part` via HTTP `Range`.
  - Submitting `gen=1` then `gen=2` for the same page guarantees `gen=1` returns `allow_commit == false` and **never** flashes stale bubbles over the zoomed view.
  - WebDAV upload against a mock server returning `412 Precondition Failed` surfaces a merge conflict instead of blindly overwriting remote data.
  - `.bestbak` payload inspected with `strings`/JSON parse contains **zero plaintext titles, reading history, or API keys** (ciphertext + envelope metadata only).
- **Automated Verification Commands:**
  ```bash
  export PATH="/data/user/0/com.agy/files/usr/bin:$PATH" HOME="/data/user/0/com.agy/files" GIT_CONFIG_NOSYSTEM=1 CARGO_TARGET_DIR="$HOME/.cache/best-rust-target"
  cd /storage/emulated/0/best/rust && cargo test -p best_sync -p best_neural -p best_downloads -p best_ffi
  # CI runs full widget/offline/mock-WebDAV/APK integration matrix + physical-device QA checklist (currently NOT TESTED)
  ```

---

## Slice 4 — Personalization, Discovery, Sync Polish & Optional Modules

**Goal:** Elevate daily delight with local-only insights, declarative Source Packs, optional immersion tools, and vetted future local LLM / inpaint packs — strictly opt-in so core stays fast and lean.

| Layer | Concrete Deliverables |
|-------|----------------------|
| **Flutter** | Reading Insights dashboard (`reading_sessions`, streak card, 7-day bar chart, **28-day Activity Heatmap**, live Hours/Chapters/Favorites bar), **Chapter Gap Radar** banner, **non-repeating Random Pick**, declarative **Source Pack** importer (showing SHA-256 + HTTPS host before enabling), optional **Immersion Study Sheet** (dictionary lookup + clean 8-field Anki/CSV export + `.mokuro` v0.2.0 sidecar import/export), optional **Panel-by-Panel** reading mode (using cleared detector boxes — zero Manga109-only mandatory lock-in!), optional ADR-010 brand cutover (`app.midad.reader`). |
| **Rust** | `best_insights` Gap Radar + local-only tag/affinity recommender; `best_sources` declarative JSON Source Pack validator (HTTPS-only, zero code exec, placeholder rules); `best_immersion` `.mokuro` v0.2.0 importer/exporter + Yomitan/CSV parser; `best_studio` CSV round-trip escape hatch (RFC 4180, BOM, stable `key`→`page+index`→`source`). |
| **Native Android** | Optional AnkiDroid API intent bridge (explicit permission & missing-app fallback to CSV export); optional future `llama.cpp` GGUF engine host (`Qwen3.5-2B-Q4_K_M`, `Qwen3-1.7B-Q8_0` — gated `>=6/8 GB RAM`, `NOT TESTED` until runtime bundled & benchmarked); optional future `ppocr-v5-ar-rec` / `lama-manga` pack once ONNX exports + SHA-256 verified. |

- **Anti-Stub Acceptance Gate:**
  - `SourcePack.parse` rejects any HTTP (non-HTTPS) base URL, executable script field, or missing required placeholder.
  - Non-repeating Random Pick over `N` eligible works visits all `N` items before repeating once.
  - Gap Radar on chapters `[0, 1, 2, 2.5, 4]` reports **1 missing gap (`#3`)** and does **NOT** flag `0` (prologue) or `2.5` (extra) as errors.
  - Optional local GGUF / `lama-manga` packs stay marked `NOT TESTED` / `BLOCKED` / `OPTIONAL` in `docs/neural_engine/MODEL_MATRIX.md` until real ARM64 binary inference passes!
- **Automated Verification Commands:**
  ```bash
  export PATH="/data/user/0/com.agy/files/usr/bin:$PATH" HOME="/data/user/0/com.agy/files" GIT_CONFIG_NOSYSTEM=1 CARGO_TARGET_DIR="$HOME/.cache/best-rust-target"
  cd /storage/emulated/0/best/rust && cargo test --workspace && cargo clippy --workspace --all-targets -- -D warnings
  cd /storage/emulated/0/best && python3 scripts/verify_licenses.py && python3 scripts/gen_third_party_notices.py --check
  python3 -m unittest discover -s tool/tests -v
  ```

---

## Explicit Release Cutline & Honesty Policy

| Item | Status / Policy |
|------|-----------------|
| Ads, coins, VIP, forced accounts, telemetry | **Permanently Excluded** |
| Executable remote JS/APK scripts inside core | **Permanently Excluded** |
| Silent Google Lens / cloud OCR fallback | **Permanently Excluded** |
| GPL/AGPL/NC weights in `default_catalog` | **Permanently Excluded (CI Hard Fail)** |
| `hayai-ocr-v2.7-supernova` / `lama-manga` ONNX | `BLOCKED` / `OPTIONAL` until legal ONNX export exists |
| `kemolate-ocr` (CC BY-SA 4.0) | `REJECTED` |
| `Qwen3.5-2B` / `Qwen3-1.7B` real GGUF inference | `NOT TESTED` (requires bundled `llama.cpp` Android runtime) |
| Physical-device validation (e.g., POCO X7 Pro) | `NOT TESTED` (host ARM64 ORT != thermal/PSS phone proof) |
| Unverified Matrix B names (`Mekuru`, `Catalyst`, `Kites`) | `[UNVERIFIED / CONCEPTUAL ONLY]` until public repo verified |
