# Stage 1 — Expertise & Flaw Matrix (Cross-Project Synthesis)

> Clean-room synthesis across **11 Matrix A verified audits**, **3 Matrix B verified public repositories** (including `yomitori-engine`), and **3 Matrix B unverified conceptual stubs** (`[UNVERIFIED / CONCEPTUAL ONLY]`).
> Zero source code, identifiers, structs, or restricted weights are copied. Every claim traces directly to a verified audit file in [`audits/`](audits/) or live GitHub metadata checked **2026-12-26**.

## 1. Master License Firewall & Audit Index

| # | Project | Matrix | Repo / Source | License Firewall Tag | Audit |
|---|---------|--------|---------------|----------------------|-------|
| 1 | **Koharu** | A | `koharu-rs/koharu` (desktop studio) | **`[SAFE_COMMERCIAL]`** (MIT OR Apache-2.0; retain BSD-2/3; weights/pets `[CHECK_MODEL_LICENSE]`) | [`audits/koharu.md`](audits/koharu.md) |
| 2 | **Yomihon** | A | `yomihon/yomihon` (Android reader + learning) | **`[SAFE_COMMERCIAL]`** (Apache-2.0; OCR/panel/dicts/APKs `[CHECK_MODEL_LICENSE]`) | [`audits/yomihon.md`](audits/yomihon.md) |
| 3 | **Overlay Translator** | A | `ciddwd/overlay-translator` (Android overlay) | **`[SAFE_COMMERCIAL]`** (Apache-2.0; Sakura NC, Gemma/LFM/ML Kit/manga-ocr `[CHECK_MODEL_LICENSE]`) | [`audits/overlay-translator.md`](audits/overlay-translator.md) |
| 4 | **LemonMTL** | A | `finnuen/LemonMTL` (Android editor) | **`[SAFE_COMMERCIAL]`** app; **YOLO12/RF-DETR `[GPL_BEHAVIOR_ONLY]`**; CharSpot/fonts `[CHECK_MODEL_LICENSE]` | [`audits/lemonmtl.md`](audits/lemonmtl.md) |
| 5 | **Panelglass** | A | `smnexstudio/Panelglass` (Android live translator) | **`[SAFE_COMMERCIAL]`** app; Gemma/ML Kit/manga-ocr `[CHECK_MODEL_LICENSE]`; AdGuard/HaGeZi `[GPL_BEHAVIOR_ONLY]` | [`audits/panelglass.md`](audits/panelglass.md) |
| 6 | **Yakuyomi** | A | `joyeli/Yakuyomi` (Android reader) | **`[GPL_BEHAVIOR_ONLY]`** (GPL-3.0 fork + engine + weights) | [`audits/yakuyomi.md`](audits/yakuyomi.md) |
| 7 | **Yakuyomi Engine** | A | `joyeli/yakuyomi-engine` (NCNN library) | **`[GPL_BEHAVIOR_ONLY]`** (GPL-3.0 library + weights; NCNN BSD-3 `[SAFE_COMMERCIAL]`) | [`audits/yakuyomi-engine.md`](audits/yakuyomi-engine.md) |
| 8 | **Chimahon** | A | `Chimahon/chimahon` (Android immersion) | **`[GPL_BEHAVIOR_ONLY]`** (GPL-3.0 fork; Lens/dicts/YOLO26n/LiteRT fetch `[CHECK_MODEL_LICENSE]`) | [`audits/chimahon.md`](audits/chimahon.md) |
| 9 | **VeneraX** | A | `Kyosee/VeneraX` (Flutter cross-platform) | **`[GPL_BEHAVIOR_ONLY]`** (GPL-3.0; PP-OCRv5/RT-DETR Apache-2.0 w/ caveats) | [`audits/venerax.md`](audits/venerax.md) |
| 10 | **Mangatan** | A | `1Selxo/Mangatan` (Flutter+Rust desktop) | **`[GPL_BEHAVIOR_ONLY]`** (GPL-3.0; OCR/dicts/panel `[CHECK_MODEL_LICENSE]`) | [`audits/mangatan.md`](audits/mangatan.md) |
| 11 | **Hikari-re** | A | Local static APK bundle (1.4.8) | **`[GPL_BEHAVIOR_ONLY]`** (proprietary black-box only; zero reuse) | [`audits/hikari-re.md`](audits/hikari-re.md) |
| 12 | **Mihon** | B | `mihonapp/mihon` (26,517★, checked 2026-12-26) | **`[SAFE_COMMERCIAL]`** (Apache-2.0; external APK extensions `[CHECK_MODEL_LICENSE]`) | [`audits/mihon.md`](audits/mihon.md) |
| 13 | **Mokuro** | B | `kha-white/mokuro` (1,812★, checked 2026-12-26) | **`[GPL_BEHAVIOR_ONLY]`** (GPL-3.0; Manga109-s/manga-ocr `[CHECK_MODEL_LICENSE]`) | [`audits/mokuro.md`](audits/mokuro.md) |
| 14 | **Yomitori + Engine** | B | `vaporlocomotive-dev/Yomitori` + `yomitori-engine` | App **`[SAFE_COMMERCIAL]`** (Apache-2.0) / Engine **`[GPL_BEHAVIOR_ONLY]`** (GPL-3.0, Yakuyomi-derived) | [`audits/yomitori.md`](audits/yomitori.md) |
| 15 | **Mekuru** | B | No matching public repo (checked 2026-12-26) | **`[UNVERIFIED / CONCEPTUAL ONLY]`** | [`audits/mekuru.md`](audits/mekuru.md) |
| 16 | **Catalyst** | B | No matching public repo (checked 2026-12-26) | **`[UNVERIFIED / CONCEPTUAL ONLY]`** | [`audits/catalyst.md`](audits/catalyst.md) |
| 17 | **Kites** | B | No matching public repo (checked 2026-12-26) | **`[UNVERIFIED / CONCEPTUAL ONLY]`** | [`audits/kites.md`](audits/kites.md) |

> **Firewall Law:** Only **`[SAFE_COMMERCIAL]`** code concepts and verified permissive model weights may ship in default catalogs. **`[CHECK_MODEL_LICENSE]`** assets (e.g., `Manga109-s`-trained recognizers, Gemma Terms, proprietary ML Kit) may *never* be bundled silently — they require explicit opt-in consent modals and separate manifests. **`[GPL_BEHAVIOR_ONLY]`** repos/weights are strictly behavioral references. **`[UNVERIFIED / CONCEPTUAL ONLY]`** names supply zero engineering facts.

---

## 2. 17-Question Cross-Project Synthesis

| Q# | Diagnostic Axis | Strongest Verified Pattern (Source) | Most Common Ecosystem Flaw | Our Clean-Room Synthesis |
|----|-----------------|-------------------------------------|----------------------------|--------------------------|
| 1 | Single best thing | Tiered cleanup + context loop (Koharu); dual-pass recall + 962 tests (Panelglass); Arabic polish + Gap Radar (Hikari); conditional WebDAV + privacy table (Mangatan); provenance + text-only opt-in (VeneraX) | Fragmented strengths — no single app unites reading + live Arabic translation + privacy + sync | Unify all five wins in one modular Flutter + Rust + ORT `1.32.0` product |
| 2 | Why it succeeded | Solving one crisp user pain deeply (Mokuro decoupling, Mihon shell, Yomihon learning loop, LemonMTL 37.8 MB pack) | Expanding scope across 3 media types / 6 OS targets dilutes reliability | Lead with manga/webtoon + EPUB Arabic translation excellence first |
| 3 | Weakest part | Panelglass 275 MB APK & no sync; Koharu GPU-only; VeneraX LTR-only & plaintext keys; Hikari security flaws | Missing either a real reader OR real translation OR clean Arabic RTL OR clean security | Balance all four on equal footing from Slice 0–2 |
| 4 | Core problem failed | Mixed license defaults, silent cloud OCR uploads (Chimahon, Mangatan, Yomihon), zero Arabic RTL (VeneraX) | Pretending "Apache app" equals "commercial-safe model bundle" | CI-enforced `verify_licenses.py` + zero silent cloud upload rule |
| 5 | Over-engineered | Koharu 14-tool DTP + MCP 7878; Overlay 150 settings + twist/tilt + voice clone; Chimahon anime/Chromecast/60 Anki markers; Mangatan 5 extension runtimes | Unbounded power-user knobs destroy mobile UX and QA velocity | Curated presets + progressive disclosure + declarative Source Packs |
| 6 | Simpler equivalent | Flat-fill before AI; 1 OpenAI-compat contract; 1 owned native reader; 1 SQLite FTS5 store; 16 OFL fonts | Re-building Photoshop, Chrome, and OpenJDK inside a reader APK | Thin, high-leverage vertical slices with strict out-of-scope fences |
| 7 | Rust candidates | Mangatan batched queue (`1,696→62 ms`), Koharu X-Y sort & retry taxonomy, Panelglass ring erase stats & tiling, Hikari Arabic polish & Gap Radar | Doing heavy geometry, regex, crypto, and DB batching on UI thread | Concentrate pure math/NLP/context/tiling/crypto in 14 Rust crates |
| 8 | Flutter candidates | VeneraX adaptive reader & scoped settings, Panelglass progressive overlays, Hikari Midnight Cobalt clarity, Chimahon CSS-free dictionary sheet | Rebuilding UI separately per OS or coupling widgets to SQL/HTTP | Single Flutter UI + Riverpod + pure Dart domain/data packages |
| 9 | Native Android | Panelglass Keystore AES-GCM & thermal gates, Yakuyomi off-heap loader & warm-up, LemonMTL resumable `.part` service, ORT `1.32.0` | Putting model weights on ~512 MB JVM heap or needing All-Files access | Narrow Kotlin hosts (`NeuralEngineHost`, `OcrHost`, `WebtoonDecoder`, `BiometricHost`, SAF) |
| 10 | Delete / reject | Remote JS scripts, XOR obfuscation, GPL weights, silent Lens fallback, Ad/coin/VIP bloat, 2.95 GB proprietary fonts, dead mTLS code | Leaving risky or unmaintained subsystems "just in case" | Explicit Anti-Patterns Ledger enforced in review & CI |
| 11 | Disconnect mid-flow | Koharu 9-retry backoff + fail-fast quota; LemonMTL 401/403/404 fail-fast; Panelglass zero-redirect + 4 MB cap; Mangatan ETag WebDAV | Blind retries on 401/403/404 or silently wiping originals on partial error | Typed retry state machine; never overwrite original on failure |
| 12 | RAM / OOM stress | Yakuyomi 40 MPx pre-decode guard; Panelglass 96 MB scan budget + 3-viewport pruning; LemonMTL 64 MB bitmap LRU; Overlay 6-thread cap | Defaulting multi-GB local LLMs + `largeHeap` on mid-range phones | Bounded LRU + 40 MPx guard + 1-worker default + opt-in >=6/8 GB LLMs |
| 13 | OCR hallucination | Panelglass 0.80 geometric-mean gate + Otsu inversion + `±90°` shadow pass; Yakuyomi-engine FP16/FP32 mixed-precision + 30-quad fixture | Silent kana corruption (all-FP16) or single-backend blind trust | Multi-script router (`best_neural::ocr`) + confidence fallback + golden fixtures |
| 14 | Complex artwork | Koharu 256 px-context ring test + masked fill; Panelglass outer-ring stats + decline-if-noisy; Yakuyomi flat-fill bubbles + 768 px art-only | Running neural inpaint on every white bubble or claiming heuristics = AI | Flat/smooth analytic fill first; BubblePop FP16 mask; honest outline fallback |
| 15 | Pinch-zoom mid-run | Mokuro/Panelglass image-anchored normalized coords; Panelglass 450 ms settle; LemonMTL read-only lock during background write | Heavy inference competing with 120 fps pinch/scroll or shifting overlays | Monotonic `generation_id` fencing + normalized image-space anchors |
| 16 | Crash / restart | Koharu atomic SQLite; LemonMTL content-hash snapshots; Panelglass 400 ms autosave + stage rollback; Overlay 5 sanitized crash traces | Half-written pages, corrupt download poisoning, lost progress | SQLite WAL + atomic `.part` SHA-256 rename + pre-import snapshot |
| 17 | How to surpass | Synthesize all verified strengths cleanly without inheriting any single repo's debt or GPL chain | Cloning a Mihon fork and bolting AI on top | Clean-room `Midad` (`v1.0.0`): Arabic-first, privacy-first, license-gated, measurable |

---

## 3. Developer Decisions Observed Across the Ecosystem

| Decision Cluster | Repos Choosing Option A | Repos Choosing Option B | Evidence & Verdict for Our Product |
|------------------|-------------------------|-------------------------|------------------------------------|
| **Core Stack** | Kotlin-only Android forks (`Mihon`, `Yomihon`, `Yakuyomi`, `Chimahon`, `Yomitori`) | Flutter + Native/Rust (`VeneraX`, `Mangatan`) | **Flutter + Rust + narrow Kotlin hosts.** Avoids Mihon fork churn, unlocks future iOS parity, puts pure compute in Rust (`libbest_ffi.so`). |
| **Inference Runtime** | NCNN static CPU (`Yakuyomi-engine`, `Hikari`, `Yomitori-engine`) | ONNX Runtime (`Panelglass`, `LemonMTL`, `Overlay`, `VeneraX`) | **ONNX Runtime `1.32.0` (MIT).** Avoids NCNN GPL-3.0 engine coupling and custom Vulkan bugs while supporting FP16/INT8 XNNPACK/NNAPI evolution. |
| **Translation Compute** | Cloud-only BYOK (`Yakuyomi`, `Yomitori`, `LemonMTL`) | Hybrid: zero-key local + optional LLM/BYOK (`Panelglass`, `Overlay`, `Koharu`) | **Dual-path:** local zero-API-key path out of the box + strictly opt-in text-only OpenAI-compat BYOK (plus gated future `llama.cpp` GGUF). |
| **Erasure Strategy** | Always neural mask/inpaint (`LemonMTL`) | Analytic flat/smooth first + optional AI (`Koharu`, `Panelglass`, `Yakuyomi`, `VeneraX`) | **Analytic first, model second.** Never burn GPU/CPU neural cycles on plain flat white speech bubbles. |
| **Source Model** | Arbitrary executable APK / JS scripts (`Mihon`, `Chimahon`, `VeneraX`, `Hikari`) | Declarative / vetted / user-imported safe packs (`Koharu` built-in, `Yomitori` SHA-checked `.aix`) | **Declarative HTTPS JSON Source Packs** (zero arbitrary code execution in core!). |
| **Sync & Storage** | Local backup files only (`Mihon`, `Yomihon`, `Panelglass`, `LemonMTL`, `Koharu`) | Encrypted WebDAV / conditional-write sync (`Mangatan`, `VeneraX`, `Chimahon`) | **Both:** AES-256-GCM `.bestbak` local archives + HTTPS-only conditional-write ETag WebDAV. |
| **Context Memory** | Stateless 1-page-per-request (`Yakuyomi`, `Yomitori`, `LemonMTL`) | Corrected prior pages / hashed series glossary (`Koharu`, `Panelglass`, `VeneraX`, `Overlay`) | **SQLite FTS5 series glossary + approved translation memory** hashed into cache key (`best_neural::context`). |
| **API Key Storage** | Plaintext backup / private prefs (`VeneraX` backup, `LemonMTL` prefs) | OS Keystore AES-GCM (`Panelglass`, `Yakuyomi`, `Koharu`) | **Hardware-backed Android Keystore AES-GCM**, decrypted only in flight, NEVER synced in plaintext, NEVER logged. |
| **Privacy Default** | Cloud-first or silent fallback (`Chimahon`, `Mangatan` Auto, `Yomihon` fallback) | Local-default / opt-in text-only (`VeneraX`, `Panelglass`, `Yakuyomi`) | **Zero silent cloud fallback.** Explicit consent badge + text-only preview before any remote call. |
| **Monetization** | Ads + coins + VIP + Supabase (`Hikari`) | Zero ads, zero accounts (`Mihon`, `Panelglass`, `VeneraX`, `Koharu`, `LemonMTL`) | **Zero ads, zero coins, zero forced account.** Trust is the premium moat. |

---

## 4. Technical Debt Ledger (Lessons from Matrix A & B)

1. **Documentation / Inventory Drift:** Panelglass shipped stale docs citing `879` tests (actual `962`) and `21` fonts (manifest lists `20`). LemonMTL carried a stale notice claiming LaMa was bundled when only a `~2 MB` tokenizer shipped. VeneraX's sync spec contradicted its release notes on conflict resolution. **Fix:** Single-source manifests (`models.json`, `fonts.json`), auto-generate `THIRD_PARTY_NOTICES.md`, enforce `gen_third_party_notices.py --check` in CI.
2. **Fork Maintenance Debt:** `Yomihon`, `Yakuyomi`, `Chimahon`, and `Yomitori` inherit massive upstream Mihon/Komikku surfaces; `Yakuyomi` stores translation state outside DB purely to minimize merge conflicts. `Mangatan` carries unwired mTLS sync code that docs claim exists. **Fix:** Clean-room ownership with zero upstream fork debt; zero dead/unwired UI promises.
3. **License Conflation Debt:** `LemonMTL` (Apache-2.0 app) pulled GPL-3.0 `AnimeText`, AGPL `RF-DETR`, CC BY-NC-SA `CharSpot`, and proprietary commercial fonts. `Panelglass` fetched GPL-3.0 ad-block lists at runtime. `Yomitori` (Apache-2.0 app) coupled to GPL-3.0 `yomitori-engine`. **Fix:** Separate `default_catalog` (`SAFE_COMMERCIAL`) vs `opt_in_gated_catalog` (`CHECK_MODEL_LICENSE`) enforced by `scripts/verify_licenses.py`.
4. **Silent Quantization & Driver Debt:** `Yakuyomi-engine` burned weeks chasing Adreno Vulkan AOT-GAN garbage, NCNN square-pad heap corruption (`832–992`), and all-FP16 kana regressions (`219/242`). `Panelglass` had to force FP32 on Adreno to stop garbled digits. **Fix:** Frozen golden-fixture regression suite + explicit per-backend capability probe + CPU-safe default.
5. **Engine-Coupled Cache Debt:** `Hikari` keyed OCR cache strictly to `engineId`, discarding expensive valid boxes on upgrade. **Fix:** Version cache keys by `(page_hash, detector_rev, ocr_rev, context_hash)` and separate box geometry from text recognition so UI/font/style edits never trigger re-OCR.
6. **Legacy Protocol Debt:** `Yakuyomi-engine` and `Panelglass` carry retirement tables for shut-down vendor model IDs (`deepseek-chat`, `gemini-2.0-flash`, removed Qwen/LFM3 files). **Fix:** Keep provider model catalogs data-driven (JSON/config) and test that zero preset default points to a retired ID.
7. **Unbounded File/Permission Debt:** `LemonMTL` requested All-Files storage + `largeHeap` + disabled split-screen; `Hikari` exposed a broad exported FileProvider root. **Fix:** Scoped app-private storage + SAF pickers + resizable split-screen-friendly Activity from Day 1.
8. **Polling / Serial Worker Debt:** `Mangatan` documented a serial 1-page-at-a-time download worker polling every 1 s, double page-list loads, and double extension health checks. **Fix:** Event-driven Dart streams / WorkManager + single-flight Riverpod providers.

---

## 5. Anti-Patterns Permanently Rejected

| ID | Anti-Pattern | Seen In | Rejection Rule |
|----|--------------|---------|----------------|
| **AP-01** | Silent fallback to cloud OCR (e.g., Google Lens) | `Chimahon`, `Mangatan` Auto, `Yomihon` | Local failures surface typed errors or local fallback; remote calls ALWAYS require explicit opt-in. |
| **AP-02** | In-process arbitrary JS/DEX code execution from mutable URLs | `Hikari`, `VeneraX`, `Mihon` APKs | Core supports ONLY declarative HTTPS JSON Source Packs. Zero remote code execution. |
| **AP-03** | Reversible XOR obfuscation as "security" | `Hikari` | Use OS Keystore AES-GCM and PBKDF2-HMAC-SHA256. Never ship obfuscated "secrets". |
| **AP-04** | Global cleartext HTTP / disabled TLS cert checking | `Hikari`, `LemonMTL`, `VeneraX` | Strict HTTPS-only globally (loopback test hosts only exception). |
| **AP-05** | Following HTTP redirects on API-key requests | General risk (guarded by `Panelglass`) | Redirects MUST be disabled on BYOK translation endpoints to prevent credential leakage. |
| **AP-06** | Plaintext API keys in backups / logs / prefs | `VeneraX` backups, `LemonMTL` prefs | Strip secrets before backup export; scrub tokens/keys in Rust `best_ffi` logger. |
| **AP-07** | Fail-open integrity checks / broad FileProvider root | `Hikari` | Fail closed on hash/integrity mismatch; never export root external storage. |
| **AP-08** | GPL/AGPL/NC weights inside default commercial catalogs | `LemonMTL`, `Koharu`, `Yakuyomi`, `Yomitori` | CI `verify_licenses.py` hard-fails on any non-cleared weight in `default_catalog`. |
| **AP-09** | Multi-GB local LLMs as out-of-box default | `Panelglass` (early), `Overlay` | Default path must stay light & zero-key; LLMs gated to opt-in `>=6/8 GB RAM`. |
| **AP-10** | Mandatory GPU / no CPU fallback to view library | `Koharu` | Reading & UI NEVER require ML acceleration or GPU shader compilation. |
| **AP-11** | All-neural inpainting on flat white bubbles | `LemonMTL` | Analytic flat/smooth color fill ALWAYS precedes any neural mask/inpainting pass. |
| **AP-12** | Hardcoded LTR-only translation rendering | `VeneraX` | Arabic RTL (`Directionality.rtl`, zero positive letter-spacing, cursive joining) is first-class. |
| **AP-13** | Unverified repo claims treated as engineering facts | `Mekuru`, `Catalyst`, `Kites` | Label `[UNVERIFIED / CONCEPTUAL ONLY]` — zero fabricated specs. |
| **AP-14** | Feature/settings sprawl (`150` knobs, coins, VIP, pets, Discord) | `Overlay`, `Koharu`, `Hikari`, `Chimahon` | Max 2-tap depth for reading/translation; zero ads, coins, VIP, or desktop pets. |
| **AP-15** | Non-resizable Activity disabling split-screen | `LemonMTL` | Keep full Android split-screen, tablet, and foldable adaptability. |
| **AP-16** | `All-Files` storage permission for private reader state | `LemonMTL` | App-private storage + Android SAF document pickers only. |
| **AP-17** | Loading multi-hundred-MB models into JVM heap | Anti-pattern avoided by `Yakuyomi` | Always pass verified native filesystem paths to off-heap ORT/Rust loaders. |
| **AP-18** | Overwriting original page before translation succeeds | Anti-pattern avoided by `Yakuyomi` | Non-destructive overlay layer by default; atomic temp-file swap on export/merge. |
| **AP-19** | Shipping unwired dead UI/docs promising unbuilt sync | `Mangatan` mTLS docs | Every doc claim maps to a live tested code path or explicit `NOT TESTED` / `OPTIONAL` label. |
| **AP-20** | Unpinned mutable `main`-branch model downloads | `VeneraX` (`manga-ocr`) | Every downloadable artifact MUST pin exact commit SHA, byte size, and 64-char SHA-256. |
