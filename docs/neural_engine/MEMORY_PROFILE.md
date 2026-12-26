# Memory Profile

## Host RSS Measurements (`onnxruntime 1.32.0`, `CPUExecutionProvider`)

Measured sequentially in a single Python 3.14.11 process via `/proc/self/status` (`VmRSS`) and `resource.getrusage(resource.RUSAGE_SELF).ru_maxrss` (Linux reports KiB, converted to MiB via `/ 1024.0`). Raw values come from `$HOME/.cache/best-neural-bench/results.json`.

| Stage (after model load + 3 warm runs) | Model Disk Bytes | `VmRSS` After (MiB) | Cumulative Peak RSS (MiB) | Status |
|---|---:|---:|---:|---|
| `rtdetr/detector-v4-s_int8.onnx` | 11,119,359 (10.6 MiB) | 255.83 | 347.37 | `COMPLETE` |
| `bubblepop/model_fp16.onnx` | 1,904,999 (1.8 MiB) | 263.36 | 347.37 | `COMPLETE` |
| `ppocrv6/manga_det_fp16.onnx` | 961,964 (0.9 MiB) | 182.43 | 347.37 | `BLOCKED` (NaN output) |
| `ppocrv6/manga_det.onnx` (FP32) | 1,816,958 (1.7 MiB) | 192.09 | 347.37 | `COMPLETE` |
| `orientation/PP-LCNet_x1_0_textline_ori.onnx` | 6,774,157 (6.5 MiB) | 81.68 | 347.37 | `COMPLETE` |
| `ppocrv6/manga_rec_fp16.onnx` | 10,715,828 (10.2 MiB) | 90.70 | 347.37 | `COMPLETE` |
| `ppocrv5_en/rec.onnx` | 7,830,888 (7.5 MiB) | 86.02 | 347.37 | `COMPLETE` |
| `ppocrv5_ko/rec.onnx` | 13,401,252 (12.8 MiB) | 90.31 | 347.37 | `COMPLETE` |
| `ppocrv5_ar/rec.onnx` | 8,978,664 (8.6 MiB) | 88.67 | 347.37 | `COMPLETE` |
| `tiny_manga` (`enc` + `dec` INT8) | 11,089,451 (10.6 MiB) | 283.28 | 415.48 | `PARTIAL` |

> **Interpretation caveat:** `ru_maxrss` (`415.48 MiB` overall peak across the extended suite) is the process high-water mark across the full sequential script (including Python interpreter, numpy, Pillow, ONNX Runtime allocator arenas, and the `XnnpackExecutionProvider` comparison block executed immediately before `tiny_manga`). Because `VmRSS` drops down to `~82–91 MiB` for lightweight OCR/orientation sessions once `rtdetr` / `bubblepop` / `manga_det` sessions are released between functions, **session unloading works effectively** to prevent additive RSS bloat.

## Disk Footprint Budget

| Bundle / Tier | Exact Disk Size | Notes |
|---|---:|---|
| Core `default_catalog` vision + OCR (RT-DETR + BubblePop + PP-LCNet + EN/KO/AR PP-OCRv5 + dicts) | 50,058,591 B (~47.7 MiB) | Excludes LLMs; `recommended_on_demand`. |
| Opt-in Japanese Manga packs (`ppocr-v6-manga-det-fp32` + `rec-fp16` + `dict` + `tiny-manga-ocr-small-int8`) | 23,741,183 B (~22.6 MiB) | `CHECK_MODEL_LICENSE` (`Manga109-s`), consent-gated. |
| Local LLM candidate: `Qwen3.5-2B-Q4_K_M.gguf` | 1,396,198,496 B (~1.30 GiB) | `NOT TESTED` (no `llama.cpp` runtime yet). |
| Local LLM candidate: `Qwen3-1.7B-Q8_0.gguf` | 1,834,426,016 B (~1.71 GiB) | `NOT TESTED` (no `llama.cpp` runtime yet). |
| Optional gated safetensors: `translategemma-4b-it` | 8,600,277,880 B (~8.01 GiB) | Requires external quantization before mobile use. |

## Mobile Memory Policy & Gaps

- **Recommended Android strategy:** Load one heavy vision model at a time on <=4 GB RAM devices, release `OrtSession` objects on `onTrimMemory` / `unloadAll`, and keep OCR recognizer sessions lightweight (~95–129 MiB host RSS).
- **LLM RAM gate:** Local Qwen models require `min_ram_mb: 6144` (actual Android PSS/RSS under `llama.cpp` is `NOT TESTED`).
- **Physical device profiling (Android `dumpsys meminfo`, Vulkan/NNAPI buffers, thermal throttling on POCO X7 Pro):** `NOT TESTED`.
