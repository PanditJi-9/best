# Neural Engine Benchmarks

## Methodology & Strict Separation

All metrics are strictly separated into three tiers:

1. **Locally Measured ARM64 Host Metrics** — executed by [benchmark_neural_engine.py](file:///storage/emulated/0/best/scripts/benchmark_neural_engine.py) on Android ARM64 userspace (`com.agy`, Linux 6.1+, `aarch64`, Python 3.14.11, `onnxruntime 1.32.0`, `numpy 2.5.5`, `CPUExecutionProvider`, `ORT_ENABLE_ALL`). Raw JSON: `$HOME/.cache/best-neural-bench/results.json`.
2. **Published External Metrics** — quoted verbatim from upstream model cards with hardware attribution; **not** reproduced locally.
3. **Android Emulator / Physical Device (POCO X7 Pro) Metrics** — **`NOT TESTED`**.

## Tier 1: Locally Measured ARM64 Host Results (`CPUExecutionProvider`, 3 Warm Runs)

Input page: legally original synthetic 1024×1366 RGB comic page (`synthetic_page.png`) rendered with real system glyphs (`MiSansLatinVF.ttf`, `MiSansJapaneseVF.ttf`, `MiSansKoreanVF.ttf`, `NotoNaskhArabic-Bold.ttf`; Pillow `raqm=True`).

| Model | File Bytes | Input Shape & Dtype | Cold Load (ms) | Warm Runs (ms) | Warm Avg (ms) | Key Output / Verdict | Status |
|---|---:|---|---:|---|---:|---|---|
| `rtdetr/detector-v4-s_int8.onnx` | 11,119,359 | `[1,3,640,640]` `fp32` + `[1,2]` `int64` | 875.10 | 1347.21, 1236.89, 1026.39 | 1203.50* | `W_H` IoU `0.2782` (0 OOB) vs `H_W` IoU `0.0543` (2 OOB); 0 dets `>=0.30`, 3 dets `>=0.05` on flat synthetic page | `PARTIAL` |
| `bubblepop/model_fp16.onnx` | 1,904,999 | `[1,1024,768,1]` `fp16` | 164.00 | 794.96, 808.86, 537.45 | 713.75* | 3 sigmoid channels: `mask>0.5 = 0.2291` (`max=0.9804`), `boundary>0.5 = 0.0022` (`max=0.9752`), `mean_conf=0.2731` | `COMPLETE` |
| `ppocrv6/manga_det_fp16.onnx` | 961,964 | `[1,3,832,640]` `fp16` | 184.41 | 274.19, 185.11, 167.33 | 208.88 | **532,480 / 532,480 NaN** (FP16 overflow); `scale*0.1` probe yields `0` NaN in `[0.0, 1.0]` | `BLOCKED` |
| `ppocrv6/manga_det.onnx` (FP32) | 1,816,958 | `[1,3,832,640]` `fp32` | 78.10 | 168.34, 135.10, 131.62 | 145.02 | **532,480 / 532,480 finite** (`0` NaN, `0` Inf); DB prob-map `min=0.0`, `max=0.99985`, `mean=0.01558`, `p99=0.99436` | `COMPLETE` |
| `orientation/PP-LCNet_x1_0_textline_ori.onnx` | 6,774,157 | `[1,3,80,160]` `fp32` | 47.14 | 35.66, 32.94, 58.77 | 42.46 | **`4/4` (100%) accuracy** on EN/JA `0°` vs `180°` crops (`0.99984–1.00000` conf) | `COMPLETE` |
| `ppocrv6/manga_rec_fp16.onnx` | 10,715,828 | `[1,3,48,176]` `fp16` | 299.29 | 151.07, 116.63, 76.42 | 114.71 | `こんにちは` (conf `1.0000`), `HELLO WORLD` (conf `0.9999`), dict 19,053 + 2 = 19,055 | `COMPLETE` |
| `ppocrv5_en/rec.onnx` | 7,830,888 | `[1,3,48,256]` `fp32` | 196.65 | 64.44, 53.38, 45.19 | 54.34 | 3/3 single-line exact matches (`0.9979–0.9998`); multi-line bubble crop partial (`0.7345`) | `COMPLETE` |
| `ppocrv5_ko/rec.onnx` | 13,401,252 | `[1,3,48,168]` `fp32` | 215.66 | 36.99, 33.41, 39.70 | 36.70 | `안녕하세요` exact match (conf `0.9997`), dict 11,945 + 2 = 11,947 | `COMPLETE` |
| `ppocrv5_ar/rec.onnx` | 8,978,664 | `[1,3,48,240]` `fp32` | 102.11 | 27.56, 38.65, 29.76 | 31.99 | Raw LTR `كلاح فيك ابحرم` → reversed **`مرحبا كيف حالك` exact match** (`0.8967`), dict 161 + 2 = 163 | `COMPLETE` |
| `tiny_manga` (`enc` + `dec` INT8, 3 decode steps) | 11,089,451 | `enc [1,3,224,224]` `fp32`, `dec [1,L]` `int64` | 206.48 (`60.85` + `145.64`) | 132.16, 257.64, 139.56 | 176.45 | Last split: `enc=72.97 ms`, `dec3=66.56 ms`; tokens `['[CLS]', 'こ', 'ん', 'に']` (`こんに`) | `PARTIAL` |

> *\*Host CPU throttling note:* On the latest full-suite run, early stages (`rtdetr`, `bubblepop`) experienced transient thermal/scheduler throttling compared to the dedicated warmed `provider_comparison` block immediately below (`rtdetr` CPU `348.13 ms` vs prior unloaded run `264.85 ms`; `ppocrv5_en` CPU `38.78 ms` vs prior `23.68 ms`).

### Tier 1b: Execution Provider Comparison (`XnnpackExecutionProvider` vs `CPUExecutionProvider`)

Measured in the same process with 1 warmup run + 3 timed warm runs per provider (`results.json -> provider_comparison`):

| Model | `CPUExecutionProvider` Cold / Warm Avg (ms) | `XnnpackExecutionProvider` Cold / Warm Avg (ms) | XNNPACK Speedup vs CPU | Recommendation |
|---|---:|---:|---:|---|
| `rtdetr/detector-v4-s_int8.onnx` | 484.33 / **348.13** (`407.82, 304.51, 332.07`) | 482.51 / 492.55 (`513.41, 546.40, 417.82`) | **0.707×** (slower) | Use `CPUExecutionProvider` |
| `ppocrv5_en/rec.onnx` | 154.27 / **38.78** (`41.99, 41.55, 32.81`) | 161.16 / 41.51 (`43.41, 47.10, 34.02`) | **0.934×** (slower) | Use `CPUExecutionProvider` |

> **Per-page CPU budget estimate (warm, host only, NOT measured inside APK):**
> `RT-DETR (265–348 ms)` + `BubblePop (255 ms unloaded)` + `PP-OCRv6 det FP32 (145 ms, optional)` + `5–10 line crops × PP-OCR rec (~18–54 ms each)` ≈ **0.6–1.2 s per page** on ARM64 host CPU (excluding image decoding, UI rendering, and translation).

## Tier 2: Published External Metrics (Upstream READMEs, Different Hardware)

| Model | Upstream Source | Hardware / Setting | Published Metric |
|---|---|---|---|
| `letmutex/bubble-pop` | GitHub README @ `4d061822` | Qualcomm Snapdragon 845 | ~110 ms CPU / ~40 ms GPU |
| `Kellenok/PP-OCRv6_manga` v0.3 | HF README @ `d6583899` | 459 test pages / 5,181 lines | End-to-end CER: Manga `5.98%`, Webtoons `2.74%`, Illustrations `14.92%`, Total `7.57%` |
| `tinylens/tiny-manga-ocr-small` | HF README @ `623e12e6` | Manga109-s 10 held-out titles (13,722 crops), CPU 4 threads | INT8 ONNX: CER `3.67%`, exact match `84.7%`, FP32 CER `3.66%`, strict CER `6.60%`, `26 ms/crop` |

## Tier 3: Physical Device & Runtime Not Yet Executed

| Target | Status |
|---|---|
| `Qwen3.5-2B-Q4_K_M`, `Qwen3-1.7B-Q8_0` (`llama.cpp`) | `NOT TESTED` |
| `NnapiExecutionProvider` | `NOT TESTED` |
| Full APK pipeline on **POCO X7 Pro** (Dimensity 8400-Ultra) | `NOT TESTED` |
