# OCR Evaluation

## Synthetic Benchmark Methodology (Locally Measured ARM64 Host)

The benchmark generates a legally original 1024×1366 RGB page with real system fonts (zero placeholder rectangles or synthetic noise glyphs):

- **English (`MiSansLatinVF.ttf`):** Bubble 1 (`"HELLO WORLD"` / `"HOW ARE YOU?"`), Caption (`"CHAPTER ONE"`)
- **Japanese (`MiSansJapaneseVF.ttf`):** Bubble 2 (`"こんにちは"` / `"元気ですか"`)
- **Korean (`MiSansKoreanVF.ttf`):** Bubble 3 (`"안녕하세요"` / `"반갑습니다"`)
- **Arabic (`NotoNaskhArabic-Bold.ttf`):** Overlay verification strip (`"مرحباً! كيف حالك؟"`, HarfBuzz shaped via Pillow `raqm=True`)

All synthetic crops were verified with non-empty real glyphs (`real_glyphs: true`).

## Locally Measured Recognition Results (`onnxruntime 1.32.0`, CPU)

| Model | Crop | Ground Truth | Recognized Output | Exact Match | Confidence | Status |
|---|---|---|---|---|---:|---|
| `ppocrv6/manga_rec_fp16.onnx` | `ja_line1` | `こんにちは` | `こんにちは` | Yes | `1.0000` | `COMPLETE` |
| `ppocrv6/manga_rec_fp16.onnx` | `en_line1` | `HELLO WORLD` | `HELLO WORLD` | Yes | `0.9999` | `COMPLETE` |
| `ppocrv5_en/rec.onnx` | `en_line1` | `HELLO WORLD` | `HELLO WORLD` | Yes | `0.9998` | `COMPLETE` |
| `ppocrv5_en/rec.onnx` | `en_line2` | `HOW ARE YOU?` | `HOW ARE YOU?` | Yes | `0.9988` | `COMPLETE` |
| `ppocrv5_en/rec.onnx` | `en_caption` | `CHAPTER ONE` | `CHAPTER ONE` | Yes | `0.9979` | `COMPLETE` |
| `ppocrv5_en/rec.onnx` | `en_bubble_full` (2 lines) | `HELLO WORLD HOW ARE YOU?` | `HELLO WORLD` | No | `0.7345` | `PARTIAL` |
| `ppocrv5_ko/rec.onnx` | `ko_line1` | `안녕하세요` | `안녕하세요` | Yes | `0.9997` | `COMPLETE` |
| `ppocrv5_ar/rec.onnx` | `ar_line1` | `مرحبا كيف حالك` | Raw: `كلاح فيك ابحرم` → Reversed: `مرحبا كيف حالك` | Yes (after RTL reverse) | `0.8967` | `COMPLETE` |
| `tiny_manga` (`enc`+`dec` INT8, 3 steps) | `ja_line1` | `こんにちは` (prefix probe) | `こんに` (`['[CLS]','こ','ん','に']`) | Prefix only (3-step cap) | N/A | `PARTIAL` |

## Textline Orientation Verification (`PP-LCNet_x1_0_textline_ori.onnx`)

| Sample | Input Angle | Predicted Angle | Probs `[0°, 180°]` | Correct | Status |
|---|---:|---:|---|---|---|
| `en_line1_0deg` | `0°` | `0°` | `[0.99984, 0.00016]` | Yes | `COMPLETE` |
| `en_line1_180deg` | `180°` | `180°` | `[0.00004, 0.99996]` | Yes | `COMPLETE` |
| `ja_line1_0deg` | `0°` | `0°` | `[1.00000, 0.00000]` | Yes | `COMPLETE` |
| `ja_line1_180deg` | `180°` | `180°` | `[0.00001, 0.99999]` | Yes | `COMPLETE` |

### Key Engineering Lessons from Local Evaluation

1. **Line splitting is mandatory for PP-OCR CTC recognizers.** Running `ppocrv5_en/rec.onnx` on the full 2-line bubble crop (`en_bubble_full`) dropped confidence from `0.9998` to `0.7345` and missed line 2 completely. Single-line crops achieved `100%` exact match across all tested scripts (EN, JA, KO, and AR after RTL reversal).
2. **Arabic CTC output MUST be reversed.** `ppocrv5_ar/rec.onnx` emits characters in visual left-to-right order (`كلاح فيك ابحرم`). Reversing the decoded string (`[::-1]`) produces the exact logical RTL Arabic sentence (`مرحبا كيف حالك`, confidence `0.8967`).
3. **Dictionary alignment verified (`["blank"] + dict_lines + [" "]`):**
   - `ppocrv6_dict.txt`: `19,053 + 2 = 19,055` (exact match).
   - `ppocrv5_en/dict.txt`: `436 + 2 = 438` (exact match).
   - `ppocrv5_ko/dict.txt`: `11,945 + 2 = 11,947` (exact match).
   - `ppocrv5_ar/dict.txt`: `161 + 2 = 163` (exact match).
4. **Detector evaluation caveat:**
   - `detector-v4-s_int8.onnx` localized all 3 speech bubbles with `0` out-of-bounds boxes using `orig_target_sizes=[orig_w, orig_h]` (IoUs: `0.4509`, `0.3225`, `0.3394`; caption box missed at `>=0.05`), but max confidence was only `0.1309` (`0` detections at `>=0.30`). This reflects domain gap between flat vector ellipses and real scanned manga/comics, **not** proven real-manga recall.
   - `ppocrv6/manga_det_fp16.onnx` is `BLOCKED` on ARM64 CPU due to 100% NaN FP16 overflow.
   - `ppocrv6/manga_det.onnx` (FP32) is **`COMPLETE`** on ARM64 CPU: `532,480 / 532,480` finite (`0` NaN, `0` Inf), DB prob-map `min=0.0`, `max=0.99985`, `mean=0.01558`, `p99=0.99436`, `ratio>0.30 = 0.01613`, `ratio>0.50 = 0.01566`.

## Real-World Manga / Vertical Text Evaluation Status

| Evaluation Set | Status | Notes |
|---|---|---|
| Clean synthetic horizontal EN / JA / KO single lines | `COMPLETE` | Small smoke set (1 page, 6 crops); confirms tensor math & dict alignment, **not** statistical CER. |
| Vertical Japanese manga bubbles (`tategaki`), furigana, handwritten SFX | `NOT TESTED` | No licensed real manga corpus bundled in workspace. |
| Real webtoon long-strip PNG/WEBP tiles | `NOT TESTED` | Tile planner unit-tested in Rust `best_neural`, end-to-end OCR on real strips pending. |
| Published `PP-OCRv6_manga` v0.3 CER (Manga `5.98%`, Webtoons `2.74%`, Illus `14.92%`) | External citation only | Source: HuggingFace README @ `d6583899` (459 pages / 5,181 lines). |
| Published `tiny-manga-ocr-small` INT8 CER (`3.67%`, exact `84.7%`) | External citation only | Source: HuggingFace README @ `623e12e6` (13,722 Manga109-s crops). |
