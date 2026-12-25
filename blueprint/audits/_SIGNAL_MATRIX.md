# Stage 1 Signal Matrix — Clean-Room Manga Translation Audit

> Companion to the 10 repo audit files (`hikari-re.md`, `koharu.md`, `yomihon.md`, `overlay-translator.md`, `lemonmtl.md`, `panelglass.md`, `yakuyomi.md` + `yakuyomi-engine.md`, `chimahon.md`, `venerax.md`, `mangatan.md`) and `_INDEX.md`.
> Tags: `[SAFE_COMMERCIAL]` = permissive for commercial reuse with notices; `[CHECK_MODEL_LICENSE]` = per-model/asset legal review required before shipping; `[GPL_BEHAVIOR_ONLY]` = copyleft or proprietary, behavior/UX study only.
> Repo #11 was a placeholder with no URL/path and is excluded.

## A. Repo-level quick reference

| # | Repo | Class / platform | Repo tag | App/UI stack (behavior level) | Core position |
|---|------|------------------|----------|-------------------------------|---------------|
| 1 | Hikari-re (`/storage/emulated/0/hikari-re/`) | Proprietary Android manga/manhwa/novel reader (APK reverse-engineering bundle) | `[GPL_BEHAVIOR_ONLY]` | Android native | Arabic-first reader; dynamic remote JS sources, Cloudflare bypass, on-device OCR + remote AI translation, Supabase sync/coins |
| 2 | Koharu (`koharu-rs/koharu`) | Desktop manga translation studio | `[SAFE_COMMERCIAL]` (MIT OR Apache-2.0) | Rust core + TypeScript desktop UI, single GPU renderer | Local-first full pipeline: detection→OCR→translation→inpainting/lettering→proofread→export; 16-site gallery; MCP agent |
| 3 | Yomihon (`yomihon/yomihon`) | Android reader + language learning | `[SAFE_COMMERCIAL]` (Apache-2.0) | Android Kotlin/Compose (Mihon fork) | OCR (local/remote/self-hosted) + Yomitan dictionaries + AnkiDroid mining + experimental panel navigation |
| 4 | overlay-translator / Screen Translator | Android live screen/video overlay translator | `[SAFE_COMMERCIAL]` (Apache-2.0) | Android Kotlin/Compose | Capture→OCR→translate→overlay; model-free bubble erase/repair ("Adapt to screen"); loop/settlement translation; TTS |
| 5 | LemonMTL (`finnuen/LemonMTL`) | Android offline page-translation editor | `[SAFE_COMMERCIAL]` (Apache-2.0) | Android Kotlin/Compose (independent Koharu behavior port) | 5-stage per-page pipeline with tiny 37 MB default models; CSV/chatbot workflow; instructions profiles |
| 6 | Panelglass (`smnexstudio/Panelglass`) | Android real-time in-place manga translator + Studio | `[SAFE_COMMERCIAL]` (Apache-2.0) | Android Kotlin/Compose + WebView | Captures composited viewport, overlays translated WebP patches (DOM-free); double/triple detection; on-device ML Kit/Qwen/Gemma + cloud |
| 7 | Yakuyomi + yakuyomi-engine (`joyeli/*`) | Android reader + native translation engine | `[GPL_BEHAVIOR_ONLY]` (GPL-3.0) | Android Kotlin/Compose (Mihon fork) + Kotlin/NCNN engine | On-device detection/OCR/inpaint, cloud-only LLM; overlap inpaint with in-flight translation; night-reading character darkening; ban-safe browsing |
| 8 | Chimahon (`Chimahon/chimahon`) | Android immersion reader/suite | `[GPL_BEHAVIOR_ONLY]` (GPL-3.0) | Android Kotlin/Compose (Mihon/Komikku fork) | Manga+novel+anime; dictionaries/HoshiDicts, OCR, Anki mining, anime player, sync with Mangatan |
| 9 | VeneraX (`Kyosee/VeneraX`) | Cross-platform comic reader | `[GPL_BEHAVIOR_ONLY]` (GPL-3.0) | Flutter + native; Android/iOS/desktop/HarmonyOS | Local library, JS source scripts, WebDAV + device sync, opt-in text-only AI translation, adaptive reader, night view, e-ink |
| 10 | Mangatan (`1Selxo/Mangatan`) | Desktop manga/novel/anime reader | `[GPL_BEHAVIOR_ONLY]` (GPL-3.0) | Flutter + Rust, Windows/macOS/Linux (iOS sideload) | Mangayomi fork; dictionary + multi-backend OCR + Anki; MPV player/subtitles; mutual-TLS device sync code present but not wired into the app UI |

## B. Cross-repo capability comparison

Legend: ✓ full, ◐ partial/limited, ✗ absent, ? not established from docs. "Best / excelling repos" is derived from the ✓/◐ marks and the per-repo audits (including Section C bonus gems).

| Capability | #1 Hikari | #2 Koharu | #3 Yomihon | #4 Overlay | #5 Lemon | #6 Panelglass | #7 Yakuyomi | #8 Chimahon | #9 VeneraX | #10 Mangatan | Best / excelling repos |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Paged/webtoon reader | ✓ | ✓ Read mode | ✓ | ✗ | ✗ | ◐ mirrors site | ✓ + auto webtoon | ✓ | ✓ adaptive | ✓ | #3, #8, #9, #10 |
| Double-page/spread | ? | ✓ | ◐ inherited | ✗ | ✗ | ✗ | ✓ tablet/foldable | ◐ inherited | ✓ | ✓ | #7, #9, #10 |
| Online source ecosystem | ✓ remote JS providers | ◐ 16 built-in gallery sites | ✓ signed APK extensions + local source | ✗ | ✗ | ✗ (any website in browser) | ✓ Mihon extensions | ✓ manga/novel/anime extensions | ✓ user JS source scripts/libs | ✓ Dart/JS extensions | #3, #8, #9, #10 |
| Local import (CBZ/PDF/etc.) | ? | ✓ wide (CBZ/PDF/JXL/AVIF/PSD export) | ✓ | ✗ | ✓ CBZ/ZIP/Koharu `.khr`/CSV | ✓ CBZ/ZIP/PDF/CB7/7z in Studio | ✓ capture-to-chapter | ✓ EPUB/PDF/local | ✓ PDF/local | ✓ local volumes | #2, #5, #6, #8 |
| On-device text/panel detection | ◐ OCR det only | ✓ RF-DETR layout | ◐ YOLO26n panel only | ✓ RT-DETR comic bubble | ✓ YOLO12 / RF-DETR / bubble | ✓ RT-DETR + DBNet + ML Kit backstop | ✓ DBNet | ◐ YOLO26n panel | ✓ PP-OCRv5 det (+optional) | ◐ YOLO26n panel + AnimeText | #2, #6, #9 |
| OCR engines | PP-OCRv5 ncnn + ML Kit | Hayai + PaddleOCR-VL | manga-ocr/ML Kit/online/self-host OwOCR | ML Kit/Paddle/manga-ocr/LAN/cloud | CharSpot/Paddle/Hayai | manga-ocr + ML Kit | 48px CTC NCNN | Chrome AI/Paddle + mokuro | manga-ocr/PP-OCR family | ScreenAI/Apple Vision/Hayai/Lens/Chrome/mokuro | #6, #9, #10 |
| On-device translation | ✗ (remote AI) | ✓ GGUF local models | ✗ | ✓ GGUF + ML Kit | ✗ (BYOK cloud + CSV) | ✓ ML Kit/Qwen/Gemma | ✗ (cloud LLM) | ✗ (lookup only) | ◐ no local weights; LLM text-only | ✗ | #2, #6 |
| Cloud/LLM translation | ✓ remote AI providers | ✓ BYOK providers + self-host | ✗ | ✓ many + OpenAI-compat | ✓ Gemini/OpenAI/DeepSeek/OpenRouter/Groq/etc + local server | ✓ Gemini + Custom OpenAI-compat | ✓ OpenAI-compat presets | ✗ | ✓ provider templates + custom scripts | ✗ | #4, #5, #9 |
| Inpainting/text removal | ? | ✓ tiered flat→Telea→LaMa/FLUX/Qwen/Ideogram | ✗ | ✓ model-free bubble repair | ✓ Hayai Inpaint/LaMa only (no flat fill) | ✓ deterministic + optional LaMa | ✓ fast flat-fill / AOT-GAN | ✗ | ✓ model-free "smart erase" | ✗ | #2, #6 |
| Typesetting/lettering | ✗ overlay only | ✓ rich GPU lettering + PSD | ✗ | ◐ bubble-fit overlay text | ✓ bubble auto-fit + fonts | ✓ contour-traced auto-fit | ◐ text-box auto-size | ✗ | ◐ bounded layout | ✗ | #2, #5, #6 |
| Dictionary/lookup | ✗ | ✗ | ✓ Yomitan + native lookup | ◐ word-pick + ECDICT | ✗ | ✗ | ✗ | ✓ native Hoshidicts + screen OCR | ✗ | ✓ Yomitan dictionaries | #3, #8, #10 |
| Anki mining | ✗ | ✗ | ✓ AnkiDroid | ✗ | ✗ | ✗ | ✗ | ✓ AnkiDroid/kuma3 + Lapis | ✗ | ✓ AnkiConnect/AnkiDroid/AnkiMobile | #3, #8, #10 |
| Novel reading | ✓ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ EPUB/OPDS/LNR | ✗ | ✓ | #1, #8, #10 |
| Anime/video | ✗ | ✗ | ✗ | ◐ live video translation (experimental) | ✗ | ✗ | ✗ | ✓ MPV + subtitle OCR | ✗ | ✓ MPV + subtitle mining/OCR | #8, #10 |
| Online downloads/offline | ✓ system background jobs | ◐ self-contained projects | ✓ | ✗ | ◐ project folders | ✓ Studio offline | ✓ | ✓ | ✓ | ✓ | #3, #8, #9 |
| Tracking (AniList/MAL/Kitsu/etc.) | ✗ | ✗ | ✓ many trackers | ✗ | ✗ | ✗ | ✓ Mihon base | ✓ | ✗ | ✓ MAL/AniList/SIMKL/trakt/Kitsu | #3, #7, #10 |
| Sync/backup | Supabase sync + encrypted backup | ✗ file copy | backup file | settings bundle only | project export only | partial JSON (sites/notes) | Mihon backup/sync | backup + Chimahon sync | WebDAV + experimental WebDAV library | backups + Chimahon-compatible sync (Google Drive/SyncYomi/WebDAV); mutual-TLS not wired | #9, #10 |
| Reading statistics | coins/leaderboard only | ✗ | ✗ | ◐ tags? | ◐ run timing | ✗ | ✓ reading + token stats | ◐ history | ✓ calendar/trends | ✗ | #7, #9 |

## C. Standout "bonus gems" worth remembering (by repo)

| Repo | Highest-value reusable ideas |
|---|---|
| Hikari-re | Webtoon seam matching / bitmap slicing; per-page OCR & bubble-translation caches; remote AI-provider config; practical warnings from its security flaws (cleartext, fail-open, XOR) |
| Koharu | Tiered erase strategy; 256 px-context page-scale inpainting kept under mask; corrected-translation page-order context + precise retry taxonomy; computed-on-draw typography (balloon rooms, vertical CJK, ruby, RTL); provider-agnostic local-first models; stage-level rerun + locks; in-editor agent + loopback MCP endpoint with atomic edits; self-contained project file with compressed tiles and layered PSD export |
| Yomihon | Full-chapter OCR pre-scan queue (persisted, reorderable) for instant lookup; extension trust via signing fingerprints; panel-by-panel navigation with cached direction-aware detections; AnkiDroid field mapping + cropped card image; OCR model fallback |
| Overlay-translator | Stage-isolated capture→OCR→translate→display; model-free per-bubble background repair at crop scale; loop/settlement timing taxonomy (frame dedupe, OCR verify, dialogue region); terminology library per-app without leaking package names; resumable model downloads/mirrors; word-pick mini dictionary; on-device correction memory with fuzzy matching; benchmark tables and crash-report export |
| LemonMTL | 37 MB default model set validated by SHA-256 with upstream mirror fallback; per-page 5-stage job with durable foreground-service pause/resume; bubble auto-fit 90% with saved hidden 100% frame and project-wide refit without re-detection; provider fallback chain; CSV round-trip to any chatbot; project-as-folder with group/archive/trash; 1,019-face font library with WebP previews, mirror fallback and hash checks |
| Panelglass | DOM-free composited-screen capture + image-anchored native patches (works on canvas/tiled readers); double/triple detection with explicit overlap/coverage rules; streaming patch cache + 3-viewport pruning + 96 MB whole-page budget; outer-ring variance/luminance erase classification; series glossary/pronouns/notes hashed into cache key; per-engine measured trade-off docs and one-tap remediation; glyph-coverage font picker and 400 ms autosave with preserved font; whole-page auto scan |
| Yakuyomi + engine | Overlap inpainting with in-flight LLM and cross-page pipeline behind reader; per-layer mixed precision OCR (fp16 conv + fp32 transformer via per-layer casting) with automatic fp32 fallback; off-heap model loading; ban-safe browsing (no prefetch, randomized jitter, resumable anchor crawl, offline snapshots, background detail fetch); hands-free capture-to-chapter browser with page-change detection from frame diffs; single-pass character-protected night-read darkening via YOLO11-seg ∪ CartoonSegmentation; e-ink + double-page/foldable/adaptive layout; per-source update-type semantics; incremental patch updates |
| Chimahon | Single immersion loop across manga/novel/anime/screen/video → dictionary → Anki; native CSS dictionary renderer; `.mokuro` native support; camera + screen OCR + video-frame OCR for lookup; Lapis preset; separate anime/novel libraries; video/subtitle mining with dual subtitle tracks and regex cleanup; Google Drive/SyncYomi/WebDAV sync |
| VeneraX | Versioned model provenance table with publisher/revision/SHA/licence/training data; opt-in text-only translation; "all text" vs "dialogue only" detector modes; model-free smart erase + bounded layout; adaptive reader + per-comic background/night view; e-ink refresh + iReader ripple; scoped settings (comic→device→global); QR WebDAV config transfer; headless CLI sync; reading stats & collections; diagnostics ring buffer + safe mode |
| Mangatan | OCR privacy table naming each engine's upload scope; OCR-box reading-order navigation as no-model alternative to panel zoom; cross-platform Anki transports (AnkiConnect/AnkiDroid/AnkiMobile callbacks) + audio fallback chain; mutual-TLS device sync with pinned certs, one-time QR pairing, multi-address (LAN/Tailscale) in code though not yet wired to UI; dual subtitles/regex/pitch correction; Chimahon compatibility contract |

## D. Consolidated ML model / weight / asset licence inventory

> Each asset family appears under exactly ONE tag. Conflicting declarations resolve conservatively to `[CHECK_MODEL_LICENSE]`.

### D1. `[SAFE_COMMERCIAL]`
> Permissively licensed weights/assets observed with Apache-2.0/MIT/OFL terms. Still retain notices, attribution and dataset caveats.

| Asset (family) | Licence (as documented) | Seen in |
|---|---|---|
| PaddlePaddle PP-LCNet textline orientation ONNX (bundled) | Apache-2.0 | #4 |
| ogkalu comic text-and-bubble detector (RT-DETR-v2 INT8 ONNX; LemonMTL comic text bubble detector) | Apache-2.0 | #4, #5, #6 (bundled), #9 (optional dialogue detector) |
| PaddleOCR PP-OCRv5 mobile detector/recognizers (English, Chinese/angle classification, Korean mobile, East Slavic) + PP-OCRv6 tiny/medium + PP-OCRv6 small RapidOCR conversion + shared PaddleOCR dictionaries | Apache-2.0 (publisher declarations; dictionaries upstream terms) | #1 (PP-OCRv5), #4, #5 (PP-OCRv6 small RapidOCR), #6 (PP-OCRv6 tiny), #9 (PP-OCRv5 mobile) |
| PP-OCRv3 English recognizer, Korean mobile v2.0 recognizer, Latin/Cyrillic/Thai PP-OCRv5 presets + matching dictionaries | Apache-2.0 per publishers (dictionaries: upstream terms) | #9 |
| Qwen 3 0.6B GGUF | Apache-2.0 (selected weights; verify model card) | #4 |
| Qwen 2.5 1.5B Instruct (LiteRT-LM, 1.60 GB on-device) | Apache-2.0 | #6 |
| Silero VAD ONNX | MIT (per #4 licence documentation) | #4 |
| Hayai Inpaint Nano 512 ONNX | Apache-2.0 (per #5) | #5 |
| Comic text mask 384 px ONNX | MIT | #5 |
| Speech-bubble YOLO11n | Apache-2.0 claimed; Manga109 provenance caveat (see dataset row in D3) | #5 |
| LaMa (manga fine-tune) — single reconciled family | #6 LaMa ONNX Apache-2.0; #5 LaMa Manga 512 int8 MIT weights + Apache-2.0 export; #2 uses a local LaMa default (verify model card); conversions and quality claims differ, confirm per-conversion card | #2, #5, #6 |
| ECDICT | MIT | #4 |
| StevenBlack hosts blocklist fallback (fetched at runtime, not shipped) | MIT | #6 |
| Panelglass bundled lettering + UI fonts (licence list: 17 Studio families + 3 app families = 20; project overview states 21) | SIL OFL 1.1 / Apache-2.0 (retain notices; reserved names in some OFL) | #6 |
| Runtimes: ONNX Runtime, LiteRT/TFLite (bundled), NCNN, llama.cpp/ggml, sherpa-onnx, Rust/Flutter libs | MIT / Apache-2.0 / BSD-3-Clause per project | #2–#6, #7 engine, #9, #10 |

### D2. `[GPL_BEHAVIOR_ONLY]`
> Weight files or data that are GPL/AGPL or proprietary-adjacent; cannot be bundled or used in a closed commercial product without a separate licence.

| Asset (family) | Licence | Seen in |
|---|---|---|
| Yakuyomi DBNet detector (ResNet34+DB, NCNN ~153 MB) | GPL-3.0 (manga-image-translator) | #7 engine |
| Yakuyomi 48px CTC OCR model (NCNN ~83 MB) | GPL-3.0 (manga-image-translator) | #7 engine |
| Yakuyomi fixed-512 AOT-GAN inpaint (NCNN ~11 MB, whole-page tile 768) | GPL-3.0 (manga-image-translator) | #7 engine |
| Koharu Layout RF-DETR 2XL TFLite / HighRes segmentation weights | AGPL-3.0 weights + Manga109 academic terms; RF-DETR code Apache-2.0 | #2, #5 |
| AnimeText YOLO12 text detector (N/S/M/L/X) | GPL-3.0 | #5 |
| AdGuard DNS filter / HaGeZi DNS/pop-up blocklists (fetched at runtime, not shipped) | GPL-3.0 | #6 |
| Proprietary Hikari APK / bundled assets (entire app) | Proprietary, reverse-engineering bundle | #1 |

### D3. `[CHECK_MODEL_LICENSE]`
> Everything here requires item-by-item legal review (model card, dataset/training terms, service terms) before commercial use or redistribution.

| Asset (family) | Known terms / issue | Seen in |
|---|---|---|
| Google ML Kit Text Recognition / Translation / Language Identification + language packs | ML Kit Terms; not open-source; SDK metrics to Google | #1, #3, #4, #6 |
| Remote/cloud OCR services (GLens/Google Lens, PP-OCRv6 Online, Baidu OCR, Tencent OCR, Youdao, LunaTranslator/Umi-OCR, self-host OwOCR) | Service terms, uploads, per-call limits; Chimahon's default page OCR uploads to Google Lens | #1, #3, #4, #8, #10 |
| Remote/cloud AI providers and TTS services (Gemini/OpenAI/DeepSeek/xAI/Groq/Mistral/Together/OpenRouter/Anthropic/Volcengine/MiniMax/MiMo/Aliyun/etc., custom endpoints, subscription sign-ins, unofficial Google Translate web endpoints, SiliconFlow CN/global presets) | Provider terms, data sent, billing; unofficial endpoints fragile | #1, #2, #4, #5, #6, #7, #9 |
| Hikari inpainting/other unknown remote-AI model config | provenance unknown | #1 |
| Gemma 4 family: Gemma 4 E2B/E4B QAT GGUF (#2/#4) and Gemma 4 E2B LiteRT-LM on-device 2.59 GB (#6) | conflicting claims: #4 licence documentation says Apache-2.0 for QAT GGUF; #6 ships under Gemma Terms of Use; #2 says check model card — conservatively CHECK | #2, #4, #6 |
| Gemma-3-4B-it, TranslateGemma-4B-it | Gemma Terms of Use | #4 |
| Index-Translate 2B / 9B / 35B-A3B local GGUF + Bilibili Index-Translate free cloud endpoint | #4 licence documentation claims Apache-2.0 for 2B; #2 says check model card; community cloud endpoint has no SLA | #2, #4 |
| Local translation LLMs: Hy-MT3 (1.8B/7B/30B-A3B), PLaMo 3 Translate (0.8B–31B), Sakura 14B, Qwen 3.5/3.6/3.8/4, Muse Glimmer 1.5, Inkling 2 Mini, uncensored fine-tunes (HauhauCS) | per-model licences; #2 does not pin; some non-commercial/unrated | #2 |
| Hy-MT2 1.8B GGUF | #4 licence documentation claims Apache-2.0; profile unconfirmed — check model card | #4 |
| Sakura-1.5B (local GGUF) | CC BY-NC-SA 4.0 (non-commercial) | #4 |
| LFM2.5-1.2B-Instruct; rejected LFM3-1.7B candidate (added then removed, not shipped) | LFM Open License v1.0 (commercial threshold/terms) | #4; #6 note only |
| manga-ocr ONNX / tflite (manga-ocr base; Manga109-s + CC-100 data) | Claimed Apache-2.0 by #6/#9; #4 reports undeclared model card — conflict; dataset acknowledgement required | #3, #4, #6, #9 |
| manga-ocr-tflite "Legacy"/"Fast" experimental weights (Yomihon) | exact model card/provenance not pinned | #3 |
| Hayai OCR v2.7 Supernova ONNX | #5 lists Apache-2.0; #2 says verify model card — conservatively CHECK | #2, #5 |
| Hayai reader tokenizer/position table (~2 MB bundled) | provenance/licence unverified; #5 places it in the Apache-2.0 family — conservative CHECK | #5 |
| Hayai OCR v2.1 server model | model/provider terms | #10 |
| PaddleOCR-VL 1.8 manga GGUF | check card | #2 |
| PP-OCRv6 small optional (VeneraX download from ModelScope, ~9.9 MB preset) | per-file terms and publisher model card; distinct from the D1 RapidOCR conversion | #9 |
| FLUX.3 Image Klein, Qwen-Image 2.1 Turbo (Qwen Research/Evaluation license), Qwen-Image 2.1 Uncensored, Ideogram 4.6 dev (non-commercial/revenue threshold) | non-commercial / research terms | #2 |
| Speech recognition models: SenseVoice, streaming Zipformer, Whisper ONNX | upstream terms vary | #4 |
| CharSpot manga OCR small/nano ONNX | CC BY-NC-SA 4.0 | #5 |
| LemonMTL 1,019-face font collection (Comicraft/Blambot/Adobe etc.) | commercial/proprietary; not redistributable | #5 |
| YuzuMarker.FontDetection + Koharu font dataset | per-font terms | #2 |
| Koharu desktop-pet character art (Blue Archive fan art; DeepSeek character redraw) | non-commercial fan art / CC BY-NC-SA 4.0; separate download not in code | #2 |
| Hikari bundled custom fonts | proprietary/unknown trademark terms | #1 |
| Kaggle/community manga font collections; custom user fonts | per-font terms/user | #2, #5, #6 |
| User-imported fonts (TTF/OTF/TTC) | user responsibility | #5, #6 |
| YOLO26-nano panel detector (Manga109-s trained) | model card/licence not fully standard; dataset terms | #3, #8, #10 |
| YOLO11-seg night-read character segmentation weights | AGPL-3.0 Ultralytics; "license: other" card; Manga109; non-commercial redistribution; attribution | #7 |
| CartoonSegmentation RTMDet-Ins weights | unclear upstream licence; original weights card MIT, ONNX conversion unstated; Manga109 in training data | #7 |
| Manga109 / Manga109-s / CC-100 training data terms | dataset terms: commercial use of experimental results allowed with acknowledgement; no dataset redistribution; CC-100 attribution | #3, #5, #6, #7, #8, #9, #10 |
| AnimeText LiteRT nano model (Mangatan export) | Manga109/AnimeText training terms | #10 |
| ScreenAI OCR (Windows native runtime component) | Google model/service terms | #10 |
| Apple Vision OCR | Apple platform terms | #10 |
| Mokuro pre-generated OCR data / mokuro.moe site fetches / .mokuro OCR lineage | dataset/site terms; underlying OCR licence (manga-ocr-derived) | #3, #8, #10 |
| Yomitan/Hoshidicts-format dictionaries (recommended downloads, user imports, shared local-network library, JMdict CC BY-SA, Korean Basic Dictionary CC BY-SA 2.0 KR) | per-dictionary terms/attribution/share-alike | #3, #4, #8, #10 |
| Chimahon "Chrome AI" / Chrome-integrated on-device OCR engine and model archive | provenance/terms unclear; separate public model release | #8 |
| Chimahon PaddleOCR v6 fp16 archive / user-imported Paddle OCR model archives | external/user-supplied archive; per-model/publisher terms | #8 |
| owocr-credited OCR line/paragraph reconstruction logic (Chimahon) | credited upstream project; terms unclear | #8 |
| Chimahon runtime-fetched native inference runtime (LiteRT fetched from Google's Maven distribution, not bundled) | fetched external distribution; verify terms | #8 |
| AniSkip crowd-sourced intro/outro timing data (Chimahon) | community data terms; on-demand fetch | #8 |
| Extension APKs (Mihon/Yomihon/Chimahon), JS source scripts (VeneraX), Dart/JS extensions (Mangatan) | third-party code/content licences + service ToS | #3, #8, #9, #10 |
| Custom user-supplied model/dictionary URLs (VeneraX) | publisher terms apply | #9 |
| Built-in site connectors/gallery (Koharu 16 sites; VeneraX sources; Mangatan) | site terms/content rights | #2, #9, #10 |
| Video/subtitle integrations (YouTube extension, Jimaku subtitle service, external downloaders) | service terms/content rights | #8, #10 |
| Anki ecosystem: note-type presets/templates (Lapis etc.), AnkiConnect / AnkiDroid / AnkiMobile connectors and template ecosystem | template/connector licences and terms | #8, #10 |
| Audio sources: JapanesePod101, Jisho.org, LanguagePod101, custom URL/JSON audio | service terms | #3, #10 |

## E. Observed technical contradictions across repos

1. **manga-ocr licence conflict.** Panelglass's licence documentation and VeneraX's model provenance documentation call the manga-ocr weights Apache-2.0 (with Manga109-s/CC-100 attribution), while overlay-translator's licence notice says the ONNX export has no declared licence metadata and must not be redistributed. → Tag conservatively `[CHECK_MODEL_LICENSE]`.
2. **LaMa licence and role conflict.** Panelglass lists LaMa ONNX as Apache-2.0; LemonMTL lists LaMa Manga 512 int8 as MIT weights with Apache-2.0 export; both permissive but different conversions; Koharu offers a "LaMa" default alongside FLUX/Qwen/Ideogram; Yakuyomi retired LaMa in favour of AOT-GAN. Same family name, different conversions/licences and quality claims.
3. **Gemma 4 licence split.** overlay-translator lists Gemma-4-E2B/E4B QAT as Apache-2.0 per its licence notice; Panelglass ships Gemma 4 E2B under Gemma Terms of Use; Koharu lists all Gemma 4 QAT variants under "check model card." Cannot assume one blanket licence.
4. **Hayai OCR licensing/size conflict.** LemonMTL treats Hayai OCR v2.7 Supernova as Apache-2.0 (~191 MB context for its model family); Koharu lists Hayai OCR as default but says verify each model card; LemonMTL's Hayai Inpaint Nano is ~9 MB Apache-2.0 while Panelglass/others use different inpaint stacks.
5. **Remote OCR privacy stance conflicts.** VeneraX explicitly warns that Mangatan's "Automatic" OCR order can silently use cloud (Lens) — a privacy trap; Yomihon offers an "Online" OCR mode and self-hosted OwOCR fallback; Panelglass defaults to on-device OCR/translation and only uploads crops when the user picks Gemini; overlay-translator mixes local and cloud engines behind one picker. Default-to-local must be a product rule.
6. **Performance/device claims conflict.** LemonMTL advertises ~5 s/page with 37 MB default models "on modest phones," while Panelglass's own docs report 5–15 s/screen and 1.7–3.4 GB memory for Qwen 1.5B/Gemma 4 E2B with 8 GB RAM recommended. Koharu requires a working GPU to open a project; Yakuyomi reports GPU/NPU paths don't work for its NCNN models (Vulkan miscomputes AOT-GAN), runs CPU-only, and argues cloud LLM is cheaper than on-device.
7. **GPU/NPU acceleration contradiction.** Overlay-translator says Vulkan is experimental and CPU is reliable; Panelglass offers GPU optional for LiteRT-LM; Koharu relies on a unified GPU renderer; Yakuyomi avoids GPU entirely; Mangatan uses LiteRT. No single acceleration truth across the ecosystem.
8. **Inpainting strategy conflict.** Koharu uses tiered flat→Telea→model and keeps model output under masks; LemonMTL explicitly has "no flat-fill fallback" and always runs a model; Yakuyomi alternates fast flat-fill vs AOT-GAN; Panelglass deterministically floods/ray-inpaints and makes LaMa optional; VeneraX advertises model-free "smart erase." "Generative-inpaint everywhere" vs "heuristic erase + optional model" is unsettled.
9. **Detection architecture conflict.** Sources rely on single detectors (DBNet in Yakuyomi, YOLO26n in Yomihon/Chimahon/Mangatan) vs Panelglass's multi-detector cascade (RT-DETR-v2 + PP-OCRv6 DBNet + ML Kit backstop). Recall claims (e.g., brush SFX 1/8→7/8 in Panelglass) are not independently verified; model choice and preprocessing dominate results.
10. **Translation context philosophy conflict.** Koharu feeds corrected prior-page translations and strict retry taxonomy; Panelglass hashes per-series glossary/pronouns/notes into cache keys; overlay-translator offers Fast/Same-screen/Continuous modes; Yakuyomi's engine explicitly sends one page per request with no cross-page context; LemonMTL uses instruction profiles + external CSV chatbot; Hikari uses remote provider configs. No consensus on how much context to send vs privacy/latency.
11. **Extension/source trust conflict.** Yomihon/Mihon/Chimahon use signed APK extensions + trust prompts; VeneraX lets users load arbitrary JS source scripts from URLs; Mangatan extends Dart/JS; Koharu hardcodes 16 built-in sites with per-site logins; Panelglass treats any website as a source with no catalog adapters; overlay-translator has no sources. The safer a model gets, the less coverage it offers.
12. **Storage/permission philosophy conflict.** LemonMTL requires broad shared-storage access to function; Panelglass keeps Studio data app-private and exports; Koharu stores one self-contained project file; Yakuyomi/Chimahon use per-manga folder layouts plus CBZ; VeneraX supports custom cache dirs + portable Windows mode; Mangatan syncs via WebDAV/mutual TLS.
13. **Sync scope conflict.** Hikari syncs via Supabase (own backend); VeneraX offers WebDAV + experimental WebDAV library; Mangatan documents a mutual-TLS device-to-device sync transport with QR pairing and Chimahon compatibility, but that mode is not wired into the app UI (its active sync is Chimahon-compatible Google Drive/SyncYomi/WebDAV); Koharu/Yomihon only file backups; LemonMTL only project exports; Panelglass backs up only sites/glossary/notes. Cross-device continuity is not solved uniformly.
14. **Reader-engine assumptions conflict.** Koharu's desktop reader requires GPU to open a project; Yakuyomi adds tablet double-page/foldable reading; VeneraX auto-detects webtoon/paged and uses e-ink/refresh hooks; Panelglass does not own a reader (mirrors browser layout); overlay-translator/LemonMTL have no reader at all.
15. **Security/legal posture conflict.** Hikari bundles security anti-patterns (cleartext HTTP, fail-open checks, XOR obfuscation, broad shared-storage URI grant, install-packages permission) yet ships remote code/JS providers and Supabase auth; several GPL apps ship GPL/AGPL or unlicensed model weights inside merely "Apache-2.0 app" repos; Panelglass fetches GPL-3.0 ad lists at runtime. Licence hygiene varies wildly across projects.
16. **Local-vs-cloud translation economics conflict.** Yakuyomi reports ~$0.20 for ~5,000 pages / ~2.7M tokens (~$0.001/chapter) with DeepSeek and argues on-device LLM would be 10–40× slower with GBs of RAM; Koharu/LemonMTL/Hikari push local-first or on-device small models; Panelglass ships 1.6–2.6 GB LLMs for offline quality. No settled cost/quality/latency answer.
17. **Preloading/network-privacy conflict.** Yakuyomi documents ban-safe reading (no prefetch, jittered pacing, resumable anchor crawl, offline snapshots, background detail fetch), while Yomihon preloads the next chapter within 5 pages and auto-downloads ahead, VeneraX enables auto page preload and whole-chapter pre-translation, and Panelglass caches/pre-warms viewport patches and models. Reader convenience and source/latency privacy pull in opposite directions; preloading must be opt-in/jittered.

18. **Cloud-first OCR defaults vs on-device-first designs.** Chimahon's default page OCR is cloud Google Lens with on-device Chrome AI/Paddle OCR only if the user selects them; Mangatan's Automatic cascade runs local Mokuro data first, then Google Lens, then Apple Vision/ScreenAI, and can silently upload pages when local recognition is unavailable. By contrast Yakuyomi, VeneraX and LemonMTL default to on-device OCR (or explicit opt-in text-only translation), and VeneraX warns about Mangatan's automatic order as a privacy trap.
19. **Panelglass font inventory discrepancy.** The project overview says 21 bundled lettering fonts, while the licence list names 17 Studio families plus 3 app families (20). Treat the licence list as authoritative and reconcile counts before shipping.
20. **Panelglass test-count drift.** One stale document still says 879 tests, while the current release reports 962 JVM unit tests across 127 test classes (plus 2 instrumented tests). Documentation counts must be generated or single-sourced.
21. **LemonMTL documentation inaccuracies.** One stale notice claims the download ships the LaMa inpaint model while the licence table, model manifest and loader all say no weights are bundled (only the ~2 MB Hayai tokenizer/position table); the recommended CSV workflow's QuickCSV helper was removed from the app in v1.518; and page images are attached only for Gemini (all other providers receive text only).
22. **Mangatan sync docs vs app UI.** Project documentation describes a mutual-TLS host/QR-pairing device sync, but the app UI does not expose it; the selectable app sync modes are Chimahon-compatible Google Drive, SyncYomi and WebDAV.

## F. Cross-cutting recommendations from the evidence (no app code implied)

- **Default to on-device, small, cleared models; make remote/LLM opt-in with explicit send preview.** VeneraX's text-only translation contract and Mangatan's OCR privacy table are the model to emulate; avoid silent cloud fallbacks.
- **Prefer deterministic fill/heuristics before any inpainting model, and keep the result under masks** (Koharu/Panelglass), but include a fast orientation-aware fallback and never claim generative quality for heuristic repair.
- **Make license gating a first-class feature:** ship only `[SAFE_COMMERCIAL]` weights; treat `[CHECK_MODEL_LICENSE]` as user-installed optional with warnings; never ship `[GPL_BEHAVIOR_ONLY]` weights/assets.
- **Adopt Panelglass's & VeneraX's provenance practices:** per-file model notice table (publisher, revision, SHA-256, licence, training data) and opt-in text-only translation.
- **Borrow flow ideas over UI sprawl:** Yomihon's background OCR queue + panel navigation; Koharu's computed-on-draw bubble-room typesetting and provider fallback/retry taxonomy; Panelglass's viewport-anchored patch cache; LemonMTL's per-page resumable jobs and bubble auto-fit frame reuse; VeneraX's scoped settings/search and diagnostics; Yakuyomi's ban-safe pacing; Mangatan's cross-platform Anki transports.
- **Pick one source trust model** (prefer declarative/vetted adapters or a small built-in catalog) rather than arbitrary JS/APK extensions.
- **Design sync early if claimed:** WebDAV/JSON export alone is not multi-device sync; if device-to-device is needed, Mangatan's mutual-TLS + QR pairing design is the strongest reference (behavior only), though note it is not exposed in that app's UI yet.

## G. Deepening pass — high-value features & verified details

> Clean-room notes per repo from the deepened audits; #1 reflects the completed deepened Hikari audit.

- **#1 Hikari-re:** engine-agnostic translation stack with Arabic polishing, name transliteration and an idioms dictionary; persistent per-page OCR cache keyed by engine plus bubble-translation cache; bubble-aware native overlay typesetting with styled gradients and foreground-bubble hiding; JavaScript content-provider contract with release index/ETag and CDN mirrors; server-driven home groups; gamified retention (coins, leaderboard periods, VIP frames); encrypted local backup archive; translation logs with latency/provider/bubble counts and Arabic failure explanations. Security posture remains the anti-pattern: remote scripts in-process, cleartext, broad storage share, reversible XOR obfuscation.
- **#2 Koharu:** single GPU renderer drawing canvas, thumbnails, agents and exports with dependency-cached drawing and computed-on-draw typography; tiered flat→Telea→model cleanup with model output masked and 256 px context under 1 MP and never across panels; in-editor agent + loopback MCP endpoint submitting atomic edits; self-contained SQLite project with compressed 64×64 tiles, 20-step history and cryptographically verifiable provenance records; 19 grouped typography styles with saved styles and copy-on-apply; gallery-to-project pipeline for 16 sites; PSD/PDF/CBZ/AVIF/JXL export breadth; pinned model/font commits with lock, staging and validation.
- **#3 Yomihon:** persisted, reorderable full-chapter OCR pre-scan queue; Yomitan-compatible dictionary engine with pitch/frequency/kanji metadata, deinflection and GitHub allow-list; AnkiDroid field mapping with cropped image, ruby and nested tags; extension trust via signing fingerprints; experimental panel navigation with direction-aware cached detections; model provenance page naming publisher/revision/SHA/licence/training data; custom CTC ONNX recognizer validation; smart erase/color patch with bounded layout; local/remote/self-hosted OCR fallback and integrations (Suwayomi/Komga/Kavita/OwOCR).
- **#4 Overlay-translator:** stage-isolated capture→OCR→translate→display with no reader; model-free per-bubble background repair at crop scale with residual checks and rectangle fallback; loop/settlement taxonomy (frame dedupe, OCR-change verification, dialogue region, cost-aware cloud behavior); persistent correction memory (2,000 entries per app scope, fuzzy recall) plus terminology library with batch import; per-model settings, resumable mirrors/ETag downloads, prewarm and thread caps; encrypted portable settings/preset bundles; batch image tasks and export; benchmark tables and sanitized crash reports.
- **#5 LemonMTL:** ~37.8 MB default model set with SHA-256 validation, mirror fallback, reference-counted shared files and dependency-aware downloads; per-page five-stage job with durable foreground-service pause/resume and retry/backoff; bubble auto-fit with saved hidden 100% frame and project-wide refit from saved frames without re-detection; 1,019-face font library with WebP previews, mirror fallback, hash validation and local import; CSV/chatbot round-trip to any chatbot (QuickCSV helper removed in v1.518); project-as-folder with archive/trash, group naming and history snapshots; `.khr`-compatible export; settings mirror with key stripping.
- **#6 Panelglass:** DOM-free composited-screen capture with image-anchored WebP patches; double/triple detection (RT-DETR-v2 bubbles/text, PP-OCRv6 DBNet for brush SFX, ML Kit backstop with strict centroid/overlap rules); streaming patch cache with 3-viewport pruning and 96 MB whole-page budget; outer-ring variance/luminance/tilt erase classification; glyph-coverage font picker and page→manga→language font inheritance; 400 ms autosave preserving font choice; series glossary/pronouns/notes hashed into cache keys and glossary suggestions; whole-page auto scan with lazy-load growth; verified 962 JVM tests, benchmark docs per backend and rejected-model write-ups; 16 UI locales incl. RTL; Keystore-backed keys and strict network guards.
- **#7 Yakuyomi + engine:** overlap inpainting with in-flight LLM and cross-page pipeline behind reader; per-layer mixed-precision OCR with automatic fp32 fallback and warm-up discipline; single-pass night-read character-protected darkening via YOLO11-seg ∪ CartoonSegmentation with rule-version stamps; ban-safe browsing (no prefetch, jitter, resumable anchor crawl, offline snapshots, background detail fetch); capture-to-chapter browser with frame-diff page detection; e-ink one-tap mode; tablet/foldable/adaptive grid; per-source update semantics; queue with pause/resume/prioritize; token-accounting statistics; diagnostics without secrets; BYOM model manifest with SHA/licence.
- **#8 Chimahon:** single immersion loop across manga/novel/anime/screen/video → dictionary → Anki; subtitle workflow (Jimaku, ASS/SSA/VTT, dual tracks, regex presets, audio padding) and video-frame OCR lookup; first-class `.mokuro` import/export (format 0.2.0); ~60 Anki field markers with alias auto-mapping and Lapis preset; novel extras (multi-volume EPUB series, e-ink, TTU-compatible Drive progress sync); Google Drive/SyncYomi/WebDAV sync and local backups; player polish (AniSkip, PiP, Chromecast, Discord presence); model maintenance with SHA verification and release signing certificate publication.
- **#9 VeneraX:** versioned model provenance table with publisher/revision/SHA/licence/training data; opt-in text-only translation; "all text" vs "dialogue only" modes with optional second detector; model-free smart erase + bounded layout; adaptive reader with per-comic background/night view, e-ink refresh and iReader ripple; scoped settings (comic→device→global) with search; headless desktop CLI for WebDAV/source updates; offline release notes; QR WebDAV config transfer; battery-aware background guidance; diagnostics ring buffer + safe mode; portable Windows mode.
- **#10 Mangatan:** OCR privacy table naming each engine's upload scope; cascade OCR (Mokuro local first, then Google Lens, then Apple Vision/ScreenAI) with explicit privacy warning; OCR-box reading-order navigation as a no-model alternative to panel zoom; cross-platform Anki transports (AnkiConnect/AnkiDroid/AnkiMobile) and audio fallback chain; dual subtitle/regex/pitch correction and live video OCR; Yomitan-format dictionaries with cascading profiles and shared local library; Chimahon-compatible Google Drive/SyncYomi/WebDAV sync; mutual-TLS host/QR pairing code not wired to UI; per-platform release packaging incl. unsigned sideload.

