# Stage 1 Audit Index

> Clean-room research only. All audit files below follow the exact 8-section clean-room template (Repo Profile & License Risk Audit; Reader Engine & Viewport Mechanics; Translation, OCR & Inpainting Pipeline; Sources, Extensions & Network Resilience; Library, Smart Updates, Tracking & Sync; Downloads, Cache & Offline Storage; Standout Engineering Wins vs. Anti-Patterns to Reject; Bonus & Unexpected Gems).

| # | Reference repository | Audit file(s) | One-line description / repo tag |
|---|----------------------|---------------|----------------------------------|
| 1 | Local: `/storage/emulated/0/hikari-re/` | `hikari-re.md` | Hikari-re: proprietary Arabic-first Android manga/manhwa/novel reader with on-device OCR and remote AI translation — `[GPL_BEHAVIOR_ONLY]` |
| 2 | https://github.com/koharu-rs/koharu | `koharu.md` | Koharu: local-first desktop manga translation studio with tiered inpainting and computed typesetting — `[SAFE_COMMERCIAL]` (MIT/Apache-2.0) |
| 3 | https://github.com/yomihon/yomihon | `yomihon.md` | Yomihon: Android reader/language-learning fork with OCR queue, dictionaries, AnkiDroid and panel navigation — `[SAFE_COMMERCIAL]` (Apache-2.0) |
| 4 | https://github.com/ciddwd/overlay-translator | `overlay-translator.md` | Overlay-translator / Screen Translator: Android live screen/video overlay translator with model-free bubble repair — `[SAFE_COMMERCIAL]` (Apache-2.0) |
| 5 | https://github.com/finnuen/LemonMTL | `lemonmtl.md` | LemonMTL: offline Android page-translation editor with tiny default models, CSV/chatbot workflow and font library — `[SAFE_COMMERCIAL]` (Apache-2.0) |
| 6 | https://github.com/smnexstudio/Panelglass | `panelglass.md` | Panelglass: Android real-time in-place manga translator with composited-screen patches and Studio — `[SAFE_COMMERCIAL]` (Apache-2.0) |
| 7 | https://github.com/joyeli/Yakuyomi + https://github.com/joyeli/yakuyomi-engine | `yakuyomi.md`, `yakuyomi-engine.md` | Yakuyomi reader + native engine: on-device detection/OCR/inpaint, cloud-only LLM, night-read and ban-safe browsing — `[GPL_BEHAVIOR_ONLY]` (GPL-3.0) |
| 8 | https://github.com/Chimahon/chimahon | `chimahon.md` | Chimahon: Android immersion suite across manga, novels, anime and screen OCR with dictionaries and Anki mining — `[GPL_BEHAVIOR_ONLY]` (GPL-3.0) |
| 9 | https://github.com/Kyosee/VeneraX | `venerax.md` | VeneraX: cross-platform comic reader with model notice table, opt-in text-only translation, WebDAV/device sync and adaptive reader — `[GPL_BEHAVIOR_ONLY]` (GPL-3.0) |
| 10 | https://github.com/1Selxo/Mangatan | `mangatan.md` | Mangatan: desktop manga/novel/anime reader with OCR privacy table, cross-platform Anki and a mutual-TLS sync transport present in code but not wired to the app UI — `[GPL_BEHAVIOR_ONLY]` (GPL-3.0) |
| 11 | — | — | Skipped: placeholder only, no URL/path supplied; not audited. |

## Companion files

- `_PROGRESS.md` — per-repo audit progress table and final synthesis links.
- `_SIGNAL_MATRIX.md` — cross-repo capability comparison (with best/excelling repos), bonus gems, consolidated model/weight/asset licence inventory (one tag per asset), observed contradictions, cross-cutting recommendations and Section G deepening-pass feature notes for #1–#10.

> Deepening pass applied: all audits #1–#10 expanded and matrix reconciled.
