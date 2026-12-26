# Neural Engine Architecture

## Three-Layer Design

```text
Flutter UI (apps/best_app)
  ├─ NeuralEngineClient (MethodChannel: "app.best/neural")
  ├─ ModelManagerScreen (SAFE_COMMERCIAL default + consent-gated opt-in)
  ├─ CloudTranslationClient (explicit BYOK OpenAI-compatible HTTP only)
  └─ BestRustBridge (dart:ffi -> best_ffi_neural_*)
          │
          ├───► Rust Core (rust/crates/best_neural + best_ffi)
          │       ├─ Tile planning (StandardManga / DoubleSpread / TallWebtoon)
          │       ├─ Reading order sorting (RTL / LTR / vertical scroll)
          │       ├─ Unicode script evidence & language routing
          │       ├─ Strict region_id translation validation
          │       ├─ Context-aware prompt assembly
          │       └─ SQLite + FTS5 story context / glossary store
          │
          └───► Native Android Host (Kotlin + onnxruntime-android:1.32.0)
                  ├─ Resumable Range downloads (.part -> SHA-256 -> atomic rename)
                  ├─ Session lifecycle & memory unload hooks
                  ├─ Pass 1: RT-DETR-v4-s INT8 detector
                  ├─ Segmentation: BubblePop FP16 (3-channel sigmoid)
                  └─ Pass 2 OCR: PP-OCRv5 (EN/KO/AR) or opt-in Manga109-s packs
```

## Layer Status

| Layer | Status | Notes |
|---|---|---|
| Rust `best_neural` + `best_ffi` C-ABI | `COMPLETE` | 7 JSON-in/JSON-out C-ABI entrypoints, caller frees via `best_ffi_free_string`. 59 workspace tests pass with zero clippy warnings (board #8). |
| Android `NeuralEngineHost.kt` & `onnxruntime-android:1.32.0` | `PARTIAL` | Owned by `@android-flutter`; Kotlin compilation and physical device inference are `NOT TESTED` locally (CI compiles Kotlin/Gradle). |
| Flutter `NeuralEngineClient` & `ModelManagerScreen` | `PARTIAL` | Owned by `@android-flutter`; headless widget/APK runtime on device is `NOT TESTED` locally. |
| On-device `llama.cpp` GGUF inference runtime | `NOT TESTED` | Not yet bundled in `tool/android/`; local GGUF models are manifest-pinned only. |
| On-device inpainting runtime (`lama-manga`) | `BLOCKED` | Upstream weights are safetensors-only; community ONNX exports are ~207 MB (`OPTIONAL` / `NOT TESTED`). |

## Verified ONNX Tensor Contracts (ARM64 ORT 1.32.0)

| Model | Input Tensor(s) | Output Tensor(s) | Critical Runtime Contract |
|---|---|---|---|
| `detector-v4-s_int8.onnx` | `images: [B,3,640,640] float32`, `orig_target_sizes: [B,2] int64` | `labels: [1,300] int64`, `boxes: [B,300,4] float32`, `scores: [1,300] float32` | `do_normalize: false`, rescale `rgb / 255.0`. **`orig_target_sizes` MUST be `[orig_w, orig_h]`**, empirically proven via IoU (`0.2782` vs `0.0543` and 0 vs 2 out-of-bounds boxes on 1024×1366). Classes: `0=bubble`, `1=text_bubble`, `2=text_free`. |
| `bubblepop/model_fp16.onnx` | `image: [1,1024,768,1] float16` | `logits: [1,1024,768,3] float16` | NHWC grayscale letterbox `(x/255 - 0.449) / 0.226`. Output channels are **3 independent sigmoid logits** `(mask, boundary, confidence)`, NOT 3-class softmax. |
| `ppocrv6/manga_det_fp16.onnx` | `x: [B,3,H,W] float16` | `fetch_name_0: [B,1,H,W] float16` | `BLOCKED` on ARM64 CPU ORT 1.32.0: full-range normalized inputs overflow FP16 intermediates to 100% NaN. Use FP32 `det/manga_det.onnx` on CPU. |
| `ppocrv6/manga_rec_fp16.onnx` | `x: [B,3,48,W] float16` | `fetch_name_0: [B,T,19055] float16` | `chars = ["blank"] + dict_lines(19053) + [" "]` = 19,055 CTC classes. Normalize `(rgb/255 - 0.5) / 0.5`. |
| `ppocrv5_en/rec.onnx` | `x: [B,3,48,W] float32` | `fetch_name_0: [B,T,438] float32` | `chars = ["blank"] + dict_lines(436) + [" "]` = 438 CTC classes. Single-line crops required. |
| `ppocrv5_ko/rec.onnx` | `x: [B,3,48,W] float32` | `fetch_name_0: [B,T,11947] float32` | `chars = ["blank"] + dict_lines(11945) + [" "]` = 11,947 CTC classes. |
| `tiny_manga/encoder_quantized.onnx` | `pixel_values: [B,3,224,224] float32` | `memory: [B,196,256] float32` | Grayscale resized bicubic `224×224`, normalized `(g - 0.5)/0.5`, repeated to 3 channels. |
| `tiny_manga/decoder_quantized.onnx` | `memory: [B,196,256] float32`, `input_ids: [B,L] int64` | `logits: [B,6144] float32` | Autoregressive greedy decode from BOS `2` (`[CLS]`) until EOS `3` (`[SEP]`), skipping token ids `< 15`. |

## Privacy & Consent Architecture

- All default ONNX models operate strictly `on_device_only` with zero silent page uploads.
- `CHECK_MODEL_LICENSE` models (`Manga109-s`-trained recognizers/detectors, `TranslateGemma 4B`, `Google ML Kit`) are never bundled and require explicit consent modal confirmation prior to download or activation.
- Cloud BYOK translation (OpenAI-compatible endpoint) requires user-supplied URL, key, and explicit opt-in consent; API keys are never logged.
