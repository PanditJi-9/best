# Neural Engine Status

> **Last updated:** 2026-12-26
> **Scope:** On-device comic/manga neural detection, segmentation, OCR, and translation readiness across ARM64 Android host verification, Rust `best_neural`/`best_ffi`, manifests, and Android/Flutter integration.

## Status Vocabulary

Only these six labels are used across `docs/neural_engine/`:

- `COMPLETE` — implemented and directly verified with reproducible command or runtime evidence.
- `PARTIAL` — core artifact exists and works on a subset of paths, with documented gaps.
- `BLOCKED` — cannot execute on the current runtime without upstream export or toolchain work.
- `NOT TESTED` — artifact or integration is declared/pinned but has not been executed on the target runtime.
- `OPTIONAL` — non-default, user-opt-in or consent-gated enhancement.
- `REJECTED` — excluded due to licensing or policy incompatibility.

## Component Status Matrix

| Component | Status | Evidence / Scope |
|---|---|---|
| Pinned model manifest (`assets/manifests/models.json` v2.0.0) | `COMPLETE` | 8 `SAFE_COMMERCIAL` pinned SHA-256 models + 6 `CHECK_MODEL_LICENSE` consent-gated items + 0 GPL/CC-BY-SA assets; verified by `scripts/verify_licenses.py`. |
| Third-party notices (`THIRD_PARTY_NOTICES.md`, `notices.generated.json`) | `COMPLETE` | Regenerated and checked via `scripts/gen_third_party_notices.py --check`. |
| Rust `best_neural` & `best_ffi` C-ABI (7 neural entrypoints) | `COMPLETE` | Host `cargo check --workspace`, `cargo test --workspace` (59 passed, 0 failed across 14 crates), `cargo clippy --workspace --all-targets -- -D warnings` (reported by `@rust-ffi`, board #8). |
| ARM64 host ONNX Runtime 1.32.0 benchmark harness (`scripts/benchmark_neural_engine.py`) | `COMPLETE` | Executed end-to-end on Android ARM64 userspace host (`CPUExecutionProvider`); JSON written to `$HOME/.cache/best-neural-bench/results.json`. |
| `ogkalu-rtdetr-v4s-int8` (detector pass 1) | `PARTIAL` | Runs on ARM64 ORT 1.32.0 CPU (264.85 ms warm avg). Verified `orig_target_sizes=[orig_w, orig_h]`. On flat synthetic artwork, max score was `0.1309` (0 detections `>=0.30`; all 3 dialogue blocks localized at `>=0.05`). Real manga page recall is `NOT TESTED`. |
| `bubble-pop-fp16` (bubble segmentation) | `COMPLETE` | Runs cleanly on ARM64 ORT 1.32.0 CPU (255.08 ms warm avg) with 3 independent sigmoid channels `(mask, boundary, confidence)`. |
| `ppocr-v6-manga-det-fp16` (opt-in Manga109-s detector) | `BLOCKED` | Produces 100% NaN (`532,480 / 532,480` NaN) on ARM64 ORT 1.32.0 `CPUExecutionProvider` for full-range normalized inputs due to FP16 intermediate overflow; `ppocr-v6-manga-det-fp32` is pinned as CPU-safe alternative (`NOT TESTED`). |
| `ppocr-v6-manga-det-fp32` (opt-in CPU-safe Manga109-s detector) | `COMPLETE` | Verified on ARM64 ORT 1.32.0 CPU (145.02 ms warm avg): `532,480 / 532,480` finite (`0` NaN, `0` Inf), DB prob-map `min=0.0`, `max=0.99985`, `mean=0.01558`, `p99=0.99436` (resolving FP16 NaN overflow). |
| `ppocr-v6-manga-rec-fp16` (opt-in Japanese/Chinese recognizer) | `COMPLETE` | Verified on ARM64 ORT 1.32.0 CPU (114.71 ms warm avg latest run; 36.74 ms earlier unloaded run): exact match on Japanese (`こんにちは`, 1.0000) and English (`HELLO WORLD`, 0.9999) single-line synthetic crops. |
| `ppocr-v5-en-rec` (English recognizer) | `COMPLETE` | Verified on ARM64 ORT 1.32.0 CPU (54.34 ms warm avg; 38.78 ms in provider cmp): exact match on 3/3 single-line crops; multi-line bubble crop only captured line 1 (conf `0.7345`), confirming line splitting is required. |
| `ppocr-v5-ko-rec` (Korean recognizer) | `COMPLETE` | Verified on ARM64 ORT 1.32.0 CPU (36.70 ms warm avg latest run; 17.59 ms earlier run): exact match on `안녕하세요` (0.9997). |
| `ppocr-v5-ar-rec` (Arabic recognizer) | `COMPLETE` | Verified on ARM64 ORT 1.32.0 CPU (31.99 ms warm avg): dict aligned (`161 + 2 = 163`), outputs visual LTR order (`كلاح فيك ابحرم`) which **reverses to exact match `مرحبا كيف حالك`** (`0.8967`). |
| `pplcnet-textline-ori` (0° vs 180° orientation classifier) | `COMPLETE` | Verified on ARM64 ORT 1.32.0 CPU (42.46 ms warm avg): `4/4` (100%) accuracy on EN & JA `0°`/`180°` synthetic crops (`0.99984–1.00000` confidence). |
| `tiny-manga-ocr-small-int8` (opt-in Japanese Seq2Seq OCR) | `PARTIAL` | Runs encoder + 3-step greedy decoder cleanly on ARM64 CPU (103.00 ms warm avg), producing `['[CLS]', 'こ', 'ん', 'に']` for `こんにちは`. Full-length decode & Manga109-s accuracy locally are `NOT TESTED`. |
| `hayai-ocr-v2.7-supernova` | `BLOCKED` | Upstream repo (`JustANormalTinkerer/hayai-ocr-v2.7-supernova`) ships `model.safetensors` only (633.6 MB); no verified official ONNX export bundled. |
| `lama-manga` (upstream safetensors) | `BLOCKED` | Upstream `mayocream/lama-manga` ships `lama-manga.safetensors` only (204.3 MB). Third-party ONNX exports (~206–207 MB FP32) are `OPTIONAL` / `NOT TESTED`. |
| `qwen3.5-2b-q4km-gguf` & `qwen3-1.7b-q8_0-gguf` (local LLMs) | `NOT TESTED` | Exact HuggingFace LFS SHA-256 hashes pinned; `llama.cpp` Android native runtime is not bundled yet, so zero local inference has been run. |
| `translategemma-4b-it` | `OPTIONAL` | Manually gated HuggingFace repo under Gemma Terms of Use (8.6 GB safetensors). Never bundled; consent modal required. |
| `kemolate-ocr` (`azeranex/kemolate-ocr`) | `REJECTED` | `cc-by-sa-4.0` ShareAlike license conflicts with the commercial-safe default manifest policy. |
| Full Flutter APK / Kotlin `NeuralEngineHost` on physical POCO X7 Pro | `NOT TESTED` | No local Flutter SDK or Gradle build/install executed in this session; CI builds the release APKs. |
| `XnnpackExecutionProvider` vs `CPUExecutionProvider` | `COMPLETE` | Benchmarked on ARM64 ORT 1.32.0 host: XNNPACK was slower than `CPUExecutionProvider` on both `rtdetr` (`492.55 ms` vs `348.13 ms`, `0.707x`) and `ppocrv5_en_rec` (`41.51 ms` vs `38.78 ms`, `0.934x`). Keep `CPUExecutionProvider` as default. |
| `NnapiExecutionProvider` | `NOT TESTED` | Listed by `ort.get_available_providers()`, not yet benchmarked on physical device hardware. |

## Evidence Tier Separation

1. **Published External Metrics:** Cited explicitly with upstream source in `MODEL_MATRIX.md`, `OCR_EVALUATION.md`, and `BENCHMARKS.md`.
2. **Locally Measured ARM64 Host Metrics:** Run via `scripts/benchmark_neural_engine.py` on Android ARM64 userspace (`com.agy`, Python 3.14.11, `onnxruntime 1.32.0`, `CPUExecutionProvider`).
3. **Android Emulator / Physical Device (POCO X7 Pro) Metrics:** `NOT TESTED`.
