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
| `rtdetr/detector-v4-s_int8.onnx` | 11,119,359 | `[1,3,640,640]` `fp32` + `[1,2]` `int64` | 481.25 | 317.23, 218.88, 258.43 | 264.85 | `W_H` IoU `0.2782` (0 OOB) vs `H_W` IoU `0.0543` (2 OOB); 0 dets `>=0.30`, 3 dets `>=0.05` on flat synthetic page | `PARTIAL` |
| `bubblepop/model_fp16.onnx` | 1,904,999 | `[1,1024,768,1]` `fp16` | 66.91 | 259.16, 263.77, 242.31 | 255.08 | 3 sigmoid channels: `mask>0.5 = 0.2291` (`max=0.9804`), `boundary>0.5 = 0.0022` (`max=0.9752`), `mean_conf=0.2731` | `COMPLETE` |
| `ppocrv6/manga_det_fp16.onnx` | 961,964 | `[1,3,832,640]` `fp16` | 123.25 | 189.25, 126.42, 115.40 | 143.69 | **532,480 / 532,480 NaN** (FP16 overflow); `scale*0.1` probe yields `0` NaN in `[0.0, 1.0]` | `BLOCKED` |
| `ppocrv6/manga_rec_fp16.onnx` | 10,715,828 | `[1,3,48,176]` `fp16` | 187.47 | 41.02, 33.22, 35.99 | 36.74 | `こんにちは` (conf `1.0000`), `HELLO WORLD` (conf `0.9999`), dict 19,053 + 2 = 19,055 | `COMPLETE` |
| `ppocrv5_en/rec.onnx` | 7,830,888 | `[1,3,48,256]` `fp32` | 122.98 | 23.42, 21.16, 26.48 | 23.68 | 3/3 single-line exact matches (`0.9979–0.9998`); multi-line bubble crop partial (`0.7345`) | `COMPLETE` |
| `ppocrv5_ko/rec.onnx` | 13,401,252 | `[1,3,48,168]` `fp32` | 138.55 | 16.76, 15.08, 20.94 | 17.59 | `안녕하세요` exact match (conf `0.9997`), dict 11,945 + 2 = 11,947 | `COMPLETE` |
| `tiny_manga` (`enc` + `dec` INT8, 3 decode steps) | 11,089,451 | `enc [1,3,224,224]` `fp32`, `dec [1,L]` `int64` | 191.66 (`59.49` + `132.17`) | 128.22, 117.83, 62.94 | 103.00 | Last split: `enc=36.06 ms`, `dec3=26.85 ms`; tokens `['[CLS]', 'こ', 'ん', 'に']` (`こんに`) | `PARTIAL` |

> **Per-page CPU budget estimate (warm, host only, NOT measured inside APK):**
> `RT-DETR (265 ms)` + `BubblePop (255 ms)` + `5–10 line crops × PP-OCR rec (~18–37 ms each = ~90–370 ms)` ≈ **0.6–0.9 s per page** on ARM64 host CPU (excluding image decoding, UI rendering, translation, and FP32 DBNet pass 2).

## Tier 2: Published External Metrics (Upstream READMEs, Different Hardware)

| Model | Upstream Source | Hardware / Setting | Published Metric |
|---|---|---|---|
| `letmutex/bubble-pop` | GitHub README @ `4d061822` | Qualcomm Snapdragon 845 | ~110 ms CPU / ~40 ms GPU |
| `Kellenok/PP-OCRv6_manga` v0.3 | HF README @ `d6583899` | 459 test pages / 5,181 lines | End-to-end CER: Manga `5.98%`, Webtoons `2.74%`, Illustrations `14.92%`, Total `7.57%` |
| `tinylens/tiny-manga-ocr-small` | HF README @ `623e12e6` | Manga109-s 10 held-out titles (13,722 crops), CPU 4 threads | INT8 ONNX: CER `3.67%`, exact match `84.7%`, FP32 CER `3.66%`, strict CER `6.60%`, `26 ms/crop` |

## Tier 3: Physical Device & Runtime Not Yet Executed

| Target | Status |
|---|---|
| `ppocr-v5-ar-rec`, `pplcnet-textline-ori`, `ppocr-v6-manga-det-fp32` | `NOT TESTED` |
| `Qwen3.5-2B-Q4_K_M`, `Qwen3-1.7B-Q8_0` (`llama.cpp`) | `NOT TESTED` |
| `NnapiExecutionProvider` / `XnnpackExecutionProvider` | `NOT TESTED` |
| Full APK pipeline on **POCO X7 Pro** (Dimensity 8400-Ultra) | `NOT TESTED` |
