# Translation Evaluation

## Current Runtime Reality

| Translation Path | Status | Details |
|---|---|---|
| Rust prompt builder, script resolver, strict `region_id` validator, SQLite/FTS5 story context | `COMPLETE` | Tested in `best_neural` (7 tests) & `best_ffi` (8 tests); enforces exact `region_id` preservation and quotes FTS5 punctuation queries (board #8). |
| Local `Qwen3.5-2B-Q4_K_M.gguf` (`bartowski/Qwen_Qwen3.5-2B-GGUF` @ `7d266954`, 1.40 GB) | `NOT TESTED` | SHA-256 pinned in `models.json` (`Apache-2.0`). Zero inference executed because `llama.cpp` Android native runtime is not bundled yet. |
| Local `Qwen3-1.7B-Q8_0.gguf` (`Qwen/Qwen3-1.7B-GGUF` @ `90862c4b`, 1.83 GB) | `NOT TESTED` | SHA-256 pinned in `models.json` (`Apache-2.0`). Zero inference executed because `llama.cpp` Android native runtime is not bundled yet. |
| Optional `google/translategemma-4b-it` (8.60 GB safetensors) | `OPTIONAL` | Manually gated repo under Gemma Terms of Use; requires external quantization/conversion and `>=8 GB` RAM. Not downloaded or executed (`NOT TESTED`). |
| Explicit BYOK Cloud OpenAI-compatible HTTP client | `PARTIAL` | Privacy-safe opt-in design (`CloudTranslationClient` in Flutter, never silent upload, validates `region_id` preservation). End-to-end live API translation accuracy is `NOT TESTED`. |
| Google ML Kit Translate SDK | `OPTIONAL` | Proprietary SDK gated in `opt_in_gated_catalog`; never the silent default. |

## `Qwen3.5-2B Q4_K_M` vs `Qwen3-1.7B Q8_0` Comparison (Metadata Only)

No quality, Arabic fluency, JSON adherence, or tokens/sec claims are fabricated here — both remain `NOT TESTED` until `llama.cpp` is compiled for `arm64-v8a` Android.

| Property | `qwen3.5-2b-q4km-gguf` | `qwen3-1.7b-q8_0-gguf` |
|---|---|---|
| Repo & Revision | `bartowski/Qwen_Qwen3.5-2B-GGUF` @ `7d26695454df6de5fbcce2e58681e62dae06ce43` | `Qwen/Qwen3-1.7B-GGUF` @ `90862c4b9d2787eaed51d12237eafdfe7c5f6077` |
| Exact File Size | 1,396,198,496 B (~1.30 GiB) | 1,834,426,016 B (~1.71 GiB) |
| Quantization | `Q4_K_M` | `Q8_0` |
| License | `Apache-2.0` (`SAFE_COMMERCIAL`) | `Apache-2.0` (`SAFE_COMMERCIAL`) |
| Trade-off Hypothesis (to verify post-integration) | ~438 MB smaller download & KV/weight bandwidth; slightly more aggressive quantization. | Official Qwen release with minimal 8-bit quantization loss; heavier disk and RAM bandwidth. |
| Arabic Manga Quality / JSON Validity / tok/s | `NOT TESTED` | `NOT TESTED` |

## Required Acceptance Tests Before Claiming Local Translation Ready

1. Bundle `llama.cpp` `arm64-v8a` shared library + JNI/C-ABI wrapper.
2. Benchmark cold load, prefill tok/s, decode tok/s, peak RSS, and thermal throttling on POCO X7 Pro.
3. Evaluate a 50-bubble bilingual JP/KO/EN -> Arabic corpus for: exact `region_id` JSON preservation, pronoun/gender consistency with `StoryContextStore`, Modern Standard Arabic naturalness, and zero hallucinated extra bubbles.
4. Verify fallback behavior when JSON output is truncated or malformed (retry once -> flag region `uncertain`, never drop a bubble silently).
