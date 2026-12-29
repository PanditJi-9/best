# Best — Repository Agent Guide

Proprietary, Arabic-first (RTL) **Manga, Manhwa/Webtoon, Light Novel (EPUB), Anime, and On-Device Translation** app (`app.best.best_app`).

## Architecture
- `apps/best_app/` — Flutter UI, reader/player screens, extension host bridge, ONNX Runtime & `llama.cpp` clients.
- `packages/best_domain/` — Pure Dart domain models, policies, and translation polisher.
- `packages/best_data/` — SQLite schema (`AppDatabase`), `SqfliteLibraryRepository`, and source adapters.
- `packages/best_ui/` — Shared design tokens, themes, covers, and reusable widgets.
- `rust/` — Rust workspace (`best_ffi` C-ABI linked into `libbest_ffi.so` for `arm64-v8a`, `armeabi-v7a`, `x86_64`).
- `tool/android/` — Native Kotlin hosts (`BestEngine`, `ExtensionHost`, `OcrHost`, `NeuralEngineHost`, `LocalLlmHost`, `DownloadHost`).
- `assets/manifests/` — Single source of truth for model/font pins and `THIRD_PARTY_NOTICES.md`.

## Mandatory Rules
1. **Commercial License Gate:** Default/recommended models and fonts MUST be `[SAFE_COMMERCIAL]` (Apache-2.0 / MIT / BSD / SIL OFL 1.1) with pinned SHA-256 hashes verified by `scripts/verify_licenses.py`. Zero GPL assets. Run `python3 scripts/gen_third_party_notices.py && python3 scripts/verify_licenses.py --self-test && python3 scripts/verify_licenses.py && python3 scripts/gen_third_party_notices.py --check` after any manifest edit.
2. **Zero API Keys / Zero Silent Cloud Uploads:** Local OCR and translation run strictly on-device (`ONNX Runtime` + `llama.cpp`). Never silently call external translation APIs.
3. **Four Standalone APKs:** Keep `arm64-v8a`, `armeabi-v7a`, `x86_64`, and `universal` uploaded as separate CI artifacts (never merge them into one zip).
4. **No Heavy Parsing on UI Thread:** Run EPUB/CBZ/TXT parsing and metadata inspection through `Isolate.run` (`apps/best_app/lib/src/documents/background_load.dart`).
5. **CI Verification:** After pushing to `main`, monitor `.github/workflows/ci.yml` until all jobs pass green. Do not publish releases unless all check/test/build jobs succeed.
6. **Never Commit Secrets:** Do not write GitHub tokens, keystores, or `.env` files to disk or git config.
