# Third-Party Notices

> **AUTO-GENERATED** by `scripts/gen_third_party_notices.py` from
> `assets/manifests/models.json` and `assets/manifests/fonts.json`.
> Do NOT edit manually — run the generator and commit the result.

## Bundled & Recommended Models (`[SAFE_COMMERCIAL]`)

| ID | Name | Publisher | SPDX | Tier | SHA-256 Status | Notes |
|---|---|---|---|---|---|---|
| `ogkalu-rtdetr-v4s-int8` | Comic Text & Bubble Detector (RT-DETR-v4-s INT8) | ogkalu | `Apache-2.0` | `recommended_on_demand` | `pinned` | Apache-2.0 model card (fine-tuned on ~11k manga, webtoon, manhua, and Western comic images). Local ARM64 ORT 1.32.0 verified: rgb/255.0 input, orig_target_sizes=[orig_w, orig_h]. |
| `ogkalu-detector-int8` | Comic Text & Bubble Detector (RT-DETR-v2 R50VD INT8 — Flagship) | ogkalu | `Apache-2.0` | `recommended_on_demand` | `pinned` | Apache-2.0 model card (RT-DETR-v2 R50VD INT8). Optional higher-capacity detector for 8GB+ devices. Hash pinned from HuggingFace LFS metadata; physical-device validation NOT TESTED yet. |
| `ppocr-v6-tiny-det` | PP-OCRv6 Tiny Text Detector (ONNX — Pass-2 SFX) | PaddlePaddle | `Apache-2.0` | `recommended_on_demand` | `pinned` | Pure Apache-2.0 official PaddlePaddle PP-OCRv6 tiny DBNet detector (no Manga109/AnimeText). Used for Pass-2 free text/SFX capture. |
| `ppocr-v6-small-rec` | PP-OCRv6 Small Multilingual Recognizer (50 Languages: EN/ZH/JA) | PaddlePaddle | `Apache-2.0` | `recommended_on_demand` | `pinned` | Pure Apache-2.0 official PaddlePaddle PP-OCRv6 small recognizer covering 50 languages (English, Chinese, Japanese + Latin scripts; excludes Korean/Arabic). Uses embedded character_dict in inference.yml. |
| `bubble-pop-fp16` | BubblePop Speech Bubble Segmenter (UNet MobileNetV3-Small FP16) | letmutex | `Apache-2.0` | `recommended_on_demand` | `pinned` | Apache-2.0 repo (distilled from SAM 3.1 on ~12k web comic/manga pages + ~2.4k synthetic hard samples). Outputs 3 independent sigmoid channels: mask, boundary, confidence. |
| `pplcnet-textline-ori` | PP-LCNet x1.0 Textline Orientation Classifier | monkt / PaddlePaddle | `Apache-2.0` | `recommended_on_demand` | `pinned` | Apache-2.0 model card; retain upstream PaddleOCR notices. Hash pinned from HuggingFace LFS metadata (not yet downloaded or locally benchmarked). |
| `ppocr-v5-en-rec` | PP-OCRv5 English Mobile Recognizer | monkt / PaddlePaddle | `Apache-2.0` | `recommended_on_demand` | `pinned` | Apache-2.0 recognizer and 436-line English dictionary (438 CTC classes with blank + space). Local ARM64 ORT 1.32.0 verified. |
| `ppocr-v5-ko-rec` | PP-OCRv5 Korean Mobile Recognizer | monkt / PaddlePaddle | `Apache-2.0` | `recommended_on_demand` | `pinned` | Apache-2.0 recognizer and 11,945-line Korean dictionary (11,947 CTC classes with blank + space). Local ARM64 ORT 1.32.0 verified. |
| `ppocr-v5-ar-rec` | PP-OCRv5 Arabic Mobile Recognizer | monkt / PaddlePaddle | `Apache-2.0` | `recommended_on_demand` | `pinned` | Apache-2.0 recognizer and 161-line Arabic dictionary. Hash pinned from HuggingFace LFS metadata (not yet downloaded or locally benchmarked). |
| `index-translate-2b-q4km-gguf` | Index-Translate 2B Local Translator (Q4_K_M GGUF — Best 6GB Tier) | IndexTeam (Bilibili) | `Apache-2.0` | `recommended_on_demand` | `pinned` | Pure Apache-2.0 (IndexTeam/Bilibili, built on Qwen3.5). 150 languages incl. Arabic (ar), strong JSON & glossary adherence. Hash pinned from HuggingFace LFS metadata; executed via llama.cpp (arm64-v8a). Physical-device runtime validation NOT TESTED yet. |
| `hy-mt3-1.8b-q4km-gguf` | Hy-MT3 1.8B Local Translator (Q4_K_M GGUF — 102 Languages) | Tencent | `Apache-2.0` | `recommended_on_demand` | `pinned` | Pure Apache-2.0 (no EU/UK/KR exclusions, unlike HY-MT1.5). 102 languages incl. Arabic (ar). Use simple delimiter/glossary prompt templates (avoid multi-constraint JSON). Hash pinned from HuggingFace LFS metadata; physical-device validation NOT TESTED yet. |
| `hy-mt2-1.8b-1.25bit-gguf` | Hy-MT2 1.8B Ultra-Compact Translator (1.25-bit GGUF — 4GB Tier) | Tencent | `Apache-2.0` | `recommended_on_demand` | `pinned` | Pure Apache-2.0 ultra-compact 1.25-bit GGUF (~440 MiB) for 4GB RAM Android devices. Hash pinned from HuggingFace LFS metadata; note STQ1_0 kernel compatibility must be tested on physical arm64 hardware (NOT TESTED yet). |
| `qwen3.5-0.8b-q4km-gguf` | Qwen 3.5 0.8B Fast Local Translator (Q4_K_M GGUF — 4GB Tier) | unsloth / Qwen | `Apache-2.0` | `recommended_on_demand` | `pinned` | Pure Apache-2.0 lightweight 0.8B model for 4GB RAM phones (~508 MiB). Hash pinned from HuggingFace LFS metadata; physical-device runtime validation NOT TESTED yet. |
| `qwen3.5-2b-q4km-gguf` | Qwen 3.5 2B Local Translator (Q4_K_M GGUF) | bartowski / Qwen | `Apache-2.0` | `recommended_on_demand` | `pinned` | Apache-2.0 per Qwen/bartowski model card. Hash pinned from HuggingFace LFS metadata; executed via dev.ffmpegkit-maintained:llama-android:0.1.1 (MIT, arm64-v8a). Physical-device runtime inference NOT TESTED yet. |
| `qwen3-1.7b-q8_0-gguf` | Qwen 3 1.7B Local Translator (Q8_0 GGUF) | Qwen | `Apache-2.0` | `recommended_on_demand` | `pinned` | Apache-2.0 per Qwen model card. Hash pinned from HuggingFace LFS metadata; executed via dev.ffmpegkit-maintained:llama-android:0.1.1 (MIT, arm64-v8a). Physical-device runtime inference NOT TESTED yet. |

## Bundled Fonts (`[SAFE_COMMERCIAL]`)

| Family | Role | Weights | Scripts | SPDX | License File |
|---|---|---|---|---|---|
| Amiri | `narration` | 400, 700 | ar, latin | `OFL-1.1` | `packages/best_ui/assets/fonts/Amiri-OFL.txt` |
| Cairo | `dialogue` | 400, 500, 600, 700 | ar, latin | `OFL-1.1` | SIL OFL 1.1 |
| IBMPlexSansArabic | `ui` | 400, 500, 600, 700 | ar, latin | `OFL-1.1` | `packages/best_ui/assets/fonts/IBMPlexSansArabic-OFL.txt` |
| JetBrainsMono | `mono` | 500, 700 | latin | `OFL-1.1` | SIL OFL 1.1 |
| Tajawal | `sfx` | 500, 700, 800, 900 | ar, latin | `OFL-1.1` | SIL OFL 1.1 |

## Optional User-Configured Items (`[CHECK_MODEL_LICENSE]` — Never Bundled)

| ID | Name | Publisher | Terms | Consent Summary |
|---|---|---|---|---|
| `ppocr-v6-manga-det-fp16` | PP-OCRv6 Manga Detector (FP16 — Optional, Manga109-s caveats) | Kellenok / PaddlePaddle | `Apache-2.0 (Manga109-s training dataset caveat)` | Trained on hal-utokyo/Manga109-s (academic/non-commercial dataset terms). Never bundled; explicit user acknowledgement required. Known issue: produces 100% NaN on ARM64 ORT 1.32.0 CPUExecutionProvider due to FP16 intermediate overflow; prefer ppocr-v6-manga-det-fp32 on CPU. |
| `ppocr-v6-manga-det-fp32` | PP-OCRv6 Manga Detector (FP32 — Optional CPU-safe, Manga109-s caveats) | Kellenok / PaddlePaddle | `Apache-2.0 (Manga109-s training dataset caveat)` | Trained on hal-utokyo/Manga109-s (academic/non-commercial dataset terms). Never bundled; explicit user acknowledgement required. Hash pinned from HuggingFace LFS metadata as the FP32 alternative to FP16 overflow on ARM64 CPU (not yet downloaded or locally benchmarked). |
| `ppocr-v6-manga-rec-fp16` | PP-OCRv6 Manga Recognizer (FP16 — Optional, Manga109-s caveats) | Kellenok / PaddlePaddle | `Apache-2.0 (Manga109-s training dataset caveat)` | Trained on hal-utokyo/Manga109-s (academic/non-commercial dataset terms). Never bundled; requires explicit user consent modal before download. Verified on ARM64 ORT 1.32.0 with 19,053-symbol JIS X 0208 dict. |
| `tiny-manga-ocr-small-int8` | tiny-manga-ocr-small INT8 (Optional Japanese Manga OCR) | tinylens | `Apache-2.0 (Manga109-s training dataset caveat)` | Stage-2 trained on 72 Manga109-s titles + synthetic CC-100 snippets. Weights are Apache-2.0, but dataset provenance requires explicit user acknowledgement. Never bundled. |
| `hayai-inpaint-nano-512` | Hayai Inpaint Nano 512 (Optional Screentone Cleanup, dataset caveat) | JustANormalTinkerer | `Apache-2.0 (AnimeText-OCR CC BY-NC-SA 4.0 dataset caveat)` | Trained on 85% Manga109-s + 15% AnimeText (CC BY-NC-SA 4.0 non-commercial). Never bundled; explicit user consent required. |
| `hy-mt1.5-1.8b-q4km-gguf` | HY-MT1.5 1.8B Translation Specialist (Q4_K_M GGUF — Optional, Tencent Hunyuan License) | Tencent | `Tencent-Hunyuan-Community-License` | Dedicated 33-language translation model supporting terminology intervention and scene context (ar, ja, ko, zh, en). Governed by Tencent Hunyuan Community License (territory exclusions apply to EU, UK, and South Korea). Never bundled; explicit user consent required. Executed offline via llama.cpp (arm64-v8a); physical-device runtime validation NOT TESTED yet. |
| `translategemma-4b-it` | TranslateGemma 4B IT (Optional Translation Model) | Google | `Gemma-Terms-of-Use` | Manually gated HuggingFace repository governed by Gemma Terms of Use (prohibited-use policy applies). Shipped as safetensors (8.6 GB); never bundled, requires external quantization and >=8 GB RAM plus explicit user acceptance. |
| `google-mlkit-optin` | Google ML Kit OCR / Translate SDK | Google | `Proprietary-ML-Kit-Terms` | Proprietary Google SDK sending non-content diagnostics to Google. Optional opt-in fallback only when ONNX model packs are not installed; never the silent default. |
