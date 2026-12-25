# Third-Party Notices

> **AUTO-GENERATED** by `scripts/gen_third_party_notices.py` from
> `assets/manifests/models.json` and `assets/manifests/fonts.json`.
> Do NOT edit manually — run the generator and commit the result.

## Bundled & Recommended Models (`[SAFE_COMMERCIAL]`)

| ID | Name | Publisher | SPDX | Tier | SHA-256 Status | Notes |
|---|---|---|---|---|---|---|
| `ogkalu-rtdetr-v2-int8` | Comic Text & Bubble Detector (RT-DETR-v2 INT8) | ogkalu | `Apache-2.0` | `bundled` | `pending_release_pin` | Retain upstream Apache-2.0 notice and verify training-data acknowledgements before Phase 4 release. |
| `ppocr-v6-tiny-dbnet` | PP-OCRv6 Tiny DBNet Text Detector | PaddlePaddle | `Apache-2.0` | `bundled` | `pending_release_pin` | Apache-2.0 model card; retain upstream PaddleOCR notices. |
| `pplcnet-orientation` | PP-LCNet Textline Orientation Classifier | PaddlePaddle | `Apache-2.0` | `bundled` | `pending_release_pin` | Apache-2.0 model card; retain upstream PaddleOCR notices. |
| `ppocr-v5-mobile-cjk-rec` | PP-OCRv5 Mobile CJK Recognizer | PaddlePaddle | `Apache-2.0` | `recommended_on_demand` | `pending_release_pin` | Apache-2.0 recognizer + dictionary; retain upstream notices. |
| `ppocr-v5-mobile-latin-rec` | PP-OCRv5 Mobile Latin Recognizer | RapidAI / PaddlePaddle | `Apache-2.0` | `recommended_on_demand` | `pending_release_pin` | Apache-2.0 per publisher statement; pin exact revision before Phase 4 download. |
| `ppocr-v3-en-rec` | PP-OCRv3 English Mobile Recognizer | RapidOCR / PaddlePaddle | `Apache-2.0` | `recommended_on_demand` | `pending_release_pin` | Apache-2.0 per RapidOCR and PaddleOCR v2.7.0 dictionary terms. |
| `ppocr-v2-ko-rec` | PP-OCRv2 Korean Mobile Recognizer | RapidOCR / PaddlePaddle | `Apache-2.0` | `recommended_on_demand` | `pending_release_pin` | Apache-2.0 per RapidOCR and PaddleOCR dictionary terms. |
| `hayai-inpaint-nano-512` | Hayai Inpaint Nano 512 ONNX | Hayai | `Apache-2.0` | `recommended_on_demand` | `pending_release_pin` | Verify exact upstream model card and pin SHA-256 before enabling downloads. |
| `lama-manga-512-int8` | LaMa Manga 512 INT8 ONNX | saic-mdal / manga-conversion | `Apache-2.0` | `recommended_on_demand` | `pending_release_pin` | MIT weights / Apache-2.0 ONNX export; confirm exact conversion card before release pin. |
| `qwen3-0.6b-gguf` | Qwen 3 0.6B Local Translator (GGUF) | Qwen | `Apache-2.0` | `recommended_on_demand` | `pending_release_pin` | Apache-2.0 per Qwen model card; optional offline opt-in only. |
| `qwen2.5-1.5b-instruct-q8` | Qwen 2.5 1.5B Instruct Local Translator | Qwen | `Apache-2.0` | `recommended_on_demand` | `pending_release_pin` | Apache-2.0 per Qwen model card; gated to >=6 GB RAM devices. |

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
| `manga-ocr-byom` | manga-ocr (Japanese Vertical OCR — Optional) | kha-white / ONNX export | `Apache-2.0 (dataset caveats)` | Trained on Manga109-s and CC-100; commercial dataset redistribution prohibited and acknowledgement required. Optional user-installed download only. |
| `gemma-4-e2b-optin` | Gemma 4 E2B (Optional On-Device LLM) | Google | `Gemma-Terms-of-Use` | Governed by Gemma Terms of Use (prohibited-use policy applies). Never bundled; requires >=8 GB RAM and explicit user acceptance. |
| `google-mlkit-optin` | Google ML Kit OCR / Translate SDK | Google | `Proprietary-ML-Kit-Terms` | Proprietary Google SDK sending non-content diagnostics to Google. Optional opt-in only; never the silent default. |
