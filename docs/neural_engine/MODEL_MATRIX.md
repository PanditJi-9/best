# Neural Model Matrix

All revisions, byte sizes, and SHA-256 hashes below were verified against local disk (`~/.cache/best-neural-models/`) and/or upstream HuggingFace / GitHub APIs on 2026-12-26.

## Catalog 1: `default_catalog` (`SAFE_COMMERCIAL`, Pinned SHA-256)

| Manifest ID | Upstream Repo & Revision | File | Bytes | Precision | License | Status |
|---|---|---|---:|---|---|---|
| `ogkalu-rtdetr-v4s-int8` | `ogkalu/comic-text-and-bubble-detector` @ `43838e758e4a097f7dc42f001ac8c8b79ed6ebe5` | `detector-v4-s_int8.onnx` | 11,119,359 | INT8 | Apache-2.0 | `PARTIAL` |
| `bubble-pop-fp16` | `letmutex/bubble-pop` @ `4d061822eb75994f8d9cc9c610d518654a8e4df0` | `model_fp16.onnx` | 1,904,999 | FP16 | Apache-2.0 | `COMPLETE` |
| `pplcnet-textline-ori` | `monkt/paddleocr-onnx` @ `7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65` | `preprocessing/textline-orientation/PP-LCNet_x1_0_textline_ori.onnx` | 6,774,157 | FP32 | Apache-2.0 | `NOT TESTED` |
| `ppocr-v5-en-rec` | `monkt/paddleocr-onnx` @ `7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65` | `languages/english/rec.onnx` (+ `dict.txt` 1,416 B) | 7,830,888 | FP32 | Apache-2.0 | `COMPLETE` |
| `ppocr-v5-ko-rec` | `monkt/paddleocr-onnx` @ `7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65` | `languages/korean/rec.onnx` (+ `dict.txt` 47,451 B) | 13,401,252 | FP32 | Apache-2.0 | `COMPLETE` |
| `ppocr-v5-ar-rec` | `monkt/paddleocr-onnx` @ `7b02d0a30a07ba2b92ad1ff5a8941ae2c633de65` | `languages/arabic/rec.onnx` (+ `dict.txt` 405 B) | 8,978,664 | FP32 | Apache-2.0 | `NOT TESTED` |
| `qwen3.5-2b-q4km-gguf` | `bartowski/Qwen_Qwen3.5-2B-GGUF` @ `7d26695454df6de5fbcce2e58681e62dae06ce43` | `Qwen_Qwen3.5-2B-Q4_K_M.gguf` | 1,396,198,496 | Q4_K_M | Apache-2.0 | `NOT TESTED` |
| `qwen3-1.7b-q8_0-gguf` | `Qwen/Qwen3-1.7B-GGUF` @ `90862c4b9d2787eaed51d12237eafdfe7c5f6077` | `Qwen3-1.7B-Q8_0.gguf` | 1,834,426,016 | Q8_0 | Apache-2.0 | `NOT TESTED` |

Exact 64-character SHA-256 digests live in [models.json](file:///storage/emulated/0/best/assets/manifests/models.json). Note: no `default_catalog` model is bundled inside the APK (`tier: "recommended_on_demand"`).

## Catalog 2: `opt_in_gated_catalog` (`CHECK_MODEL_LICENSE`, Consent Modal Required, Never Bundled)

| Manifest ID | Upstream Repo & Revision | File(s) | Bytes | Terms / Caveat | Status |
|---|---|---|---:|---|---|
| `ppocr-v6-manga-det-fp16` | `Kellenok/PP-OCRv6_manga` @ `d65838996a00ef6b1c73ca3a700d7a8c5fbbef8a` | `det/manga_det_fp16.onnx` | 961,964 | Apache-2.0 + `Manga109-s` caveat | `BLOCKED` (FP16 NaN on ARM64 CPU) |
| `ppocr-v6-manga-det-fp32` | `Kellenok/PP-OCRv6_manga` @ `d65838996a00ef6b1c73ca3a700d7a8c5fbbef8a` | `det/manga_det.onnx` | 1,816,958 | Apache-2.0 + `Manga109-s` caveat | `NOT TESTED` (CPU-safe candidate) |
| `ppocr-v6-manga-rec-fp16` | `Kellenok/PP-OCRv6_manga` @ `d65838996a00ef6b1c73ca3a700d7a8c5fbbef8a` | `rec/manga_rec_fp16.onnx` (+ `ppocrv6_dict.txt` 76,327 B) | 10,715,828 | Apache-2.0 + `Manga109-s` caveat | `COMPLETE` |
| `tiny-manga-ocr-small-int8` | `tinylens/tiny-manga-ocr-small` @ `623e12e62883fc7be1e4ec223ffec170b1ce7844` | `encoder_quantized.onnx` (2,101,178 B) + `decoder_quantized.onnx` (8,988,273 B) + `vocab.json` (42,506 B) + `preprocess.json` (113 B) | 11,132,070 | Apache-2.0 + `Manga109-s` (72 titles) caveat | `PARTIAL` |
| `translategemma-4b-it` | `google/translategemma-4b-it` @ `10042cb0e6e7fdce748996a71dc3dc432a4e0c89` | Gated safetensors shards | 8,600,277,880 | Gemma Terms of Use (manual gate) | `OPTIONAL` |
| `google-mlkit-optin` | Google ML Kit SDK | Proprietary SDK | N/A | Proprietary ML Kit Terms | `OPTIONAL` |

## Evaluated Candidates Outside Active Catalog

| Candidate | Repo & Revision | File / Size | License | Status | Reason |
|---|---|---|---|---|---|
| `hayai-ocr-v2.7-supernova` | `JustANormalTinkerer/hayai-ocr-v2.7-supernova` @ `d57661b3e03e3b60f2814a1c039b31e06091f8b0` | `model.safetensors` (633,564,960 B) | Apache-2.0 | `BLOCKED` | Official repo ships safetensors only; requires PyTorch/ONNX conversion and mobile RAM reduction. |
| `lama-manga` (upstream) | `mayocream/lama-manga` @ `f91c85b26913b3e83f9877867b4c336da3675238` | `lama-manga.safetensors` (204,332,996 B) | MIT | `BLOCKED` | Upstream weights are safetensors only; no bundled inpainting runner. |
| `lama-manga-onnx` (community) | `mayocream/lama-manga-onnx` @ `b55497aadbfcb9740e1ed16f008268d71b4f3f79` / `ogkalu/lama-manga-onnx-dynamic` @ `ee4ed4a8447b6730fc41d34f90876b6c48af925a` | `lama-manga.onnx` (207,482,644 B) / `lama-manga-dynamic.onnx` (206,291,843 B) | Apache-2.0 | `OPTIONAL` | FP32 ONNX exports exist, but ~207 MB footprint is large for mobile and remains `NOT TESTED`. |
| `kemolate-ocr` | `azeranex/kemolate-ocr` @ `b80bfc71ea0b5a649f57aa720fd3375e8f4e8f62` | ONNX encoder/decoder variants | `cc-by-sa-4.0` | `REJECTED` | CC BY-SA 4.0 ShareAlike copyleft conflicts with commercial-safe default distribution policy. |

## Published External Size/Metric Highlights (Not Locally Re-measured)

- `letmutex/bubble-pop`: 0.93M params, 1.8 MB FP16, ~110 ms CPU / ~40 ms GPU on Qualcomm Snapdragon 845 (upstream README).
- `Kellenok/PP-OCRv6_manga` v0.3: 19,053-symbol JIS X 0208 Level 1 & 2 dict; published end-to-end CER: Manga 5.98%, Webtoons 2.74%, Illustrations 14.92%, Total 7.57% (upstream README, 459 test pages / 5,181 lines).
- `tinylens/tiny-manga-ocr-small`: 7.4M params, 11 MB INT8 ONNX; published Manga109-s 10 held-out titles (13,722 crops) CER 3.66% (3.67% INT8 ONNX), exact match 84.7%, strict CER 6.60%, 26 ms CPU (4 threads) per crop (upstream README).
