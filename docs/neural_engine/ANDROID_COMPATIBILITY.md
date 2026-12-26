# Android Compatibility

## Runtime Environment Matrix

| Target | ORT / Runtime | Providers | Status |
|---|---|---|---|
| Android ARM64 userspace host (`com.agy`, Linux 6.1+, `aarch64`) | Python 3.14.11 + `onnxruntime 1.32.0` | Listed: `NnapiExecutionProvider`, `XnnpackExecutionProvider`, `CPUExecutionProvider`; Executed: `CPUExecutionProvider` | `COMPLETE` (for CPU host benchmarks) |
| Android Gradle dependency (`com.microsoft.onnxruntime:onnxruntime-android:1.32.0`) | Maven artifact pinned for CI APK builds | CPU / NNAPI / XNNPACK available in AAR | `NOT TESTED` (no local Gradle runner) |
| Physical target device: **POCO X7 Pro** (Dimensity 8400-Ultra, ARMv9, 8/12 GB RAM) | Full Flutter + Rust FFI + Kotlin ORT APK | CPU / NNAPI / XNNPACK | `NOT TESTED` |
| Android Emulator (`x86_64` / `arm64-v8a`) | Full APK | CPU | `NOT TESTED` |
| `llama.cpp` Android native runtime (for Qwen GGUF) | Not bundled | N/A | `NOT TESTED` |

## Host Observations Affecting Android Deployment

1. **ORT Android platform warning (`python-onnxruntime`):** Importing `onnxruntime 1.32.0` on Android emits `UserWarning: Unsupported platform (android)` because upstream Python wheels officially list Linux/macOS/AIX/Windows. Native Android APKs use the official `com.microsoft.onnxruntime:onnxruntime-android:1.32.0` Maven AAR instead.
2. **FP16 Overflow Hazard (`ppocrv6/manga_det_fp16.onnx`):**
   - Status: `BLOCKED` on ARM64 `CPUExecutionProvider`.
   - At standard normalized input scale (`1.0` or `0.5`), all `532,480` output pixels became `NaN` (`0` Inf).
   - At `input * 0.1`, all `532,480` output pixels were finite in `[0.0, 1.0]`, proving intermediate FP16 overflow inside the graph on CPU.
   - **Android Mitigation:** Do **not** run `manga_det_fp16.onnx` on CPU fallback. Use FP32 `det/manga_det.onnx` (`1,816,958 B`, SHA-256 `97c434ae8deaad83513fb132b605d5085a3af8ffac2cb15e2aa096815c206172`) on CPU, and gate FP16 detector activation strictly behind verified device-level NaN checks.
3. **FP16 Models That Executed Cleanly on ARM64 CPU:**
   - `bubblepop/model_fp16.onnx`: zero NaNs, `mask_max=0.9804`, `boundary_max=0.9752`.
   - `ppocrv6/manga_rec_fp16.onnx`: zero NaNs, `1.0000` JA and `0.9999` EN confidence.
   - In Kotlin (`onnxruntime-android:1.32.0`), FP16 tensors require IEEE-754 float-to-half packing into `ShortBuffer` with `OnnxJavaType.FLOAT16` (device compilation/execution `NOT TESTED` locally).
4. **RT-DETR `orig_target_sizes` Axis Ordering:**
   - Empirically verified on `detector-v4-s_int8.onnx`: **`[orig_w, orig_h]`**, NOT `[orig_h, orig_w]`. Passing `[orig_h, orig_w]` scales boxes past image width on portrait manga pages (2/3 detections out-of-bounds on 1024×1366).
5. **NNAPI / XNNPACK Execution Providers:** `NOT TESTED`. Physical SoC benchmarking on Dimensity 8400-Ultra (POCO X7 Pro) is required before enabling NNAPI by default, because vendor NNAPI delegates can fail or fall back per-subgraph on quantized RT-DETR or dynamic-width PP-OCR tensors.
6. **Dynamic-Width OCR Shapes:** `ppocrv5_en`, `ppocrv5_ko`, and `ppocrv6_rec` use dynamic width `W` (`[B,3,48,W]`). Pad widths to multiples of 8 (as done in `scripts/benchmark_neural_engine.py`) for SIMD alignment; note NNAPI delegates often struggle with dynamic shapes unless bucketed.
7. **Arabic Text Shaping:** Host Pillow reports `raqm=True` (HarfBuzz/FriBidi), rendering properly connected RTL Arabic with `/system/fonts/NotoNaskhArabic-Bold.ttf`. Flutter uses bundled `Cairo`, `Amiri`, `IBMPlexSansArabic`, and `Tajawal` (`OFL-1.1`) via HarfBuzz/Impeller/Skia.
8. **Storage & RAM Gates:**
   - Minimum `2,048 MB` RAM declared for vision/OCR ONNX models; `3,072 MB` for `tiny-manga-ocr-small-int8`; `6,144 MB` for `Qwen3.5-2B Q4_K_M` / `Qwen3-1.7B Q8_0`; `8,192 MB` for `translategemma-4b-it`.
   - Total downloaded footprint for core vision + EN/KO/AR/JA OCR packs (excluding LLMs): ~55 MB on disk.
