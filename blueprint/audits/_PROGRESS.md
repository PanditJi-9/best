# Stage 1 Audit Progress

> Clean-room research only. No source code, identifiers, or file trees are copied into reports.
> Processed one repository at a time; each audit saved before moving on. Repo #11 is a placeholder with no URL/path.

| # | Reference repository | Status | Audit file | Notes |
|---|----------------------|--------|------------|-------|
| 1 | Local: `/storage/emulated/0/hikari-re/` | [x] Done | `hikari-re.md` | Proprietary APK static-analysis bundle; `[GPL_BEHAVIOR_ONLY]` treatment |
| 2 | https://github.com/koharu-rs/koharu | [x] Done | `koharu.md` | Dual MIT/Apache-2.0; `[SAFE_COMMERCIAL]` repo, model weights `[CHECK_MODEL_LICENSE]` |
| 3 | https://github.com/yomihon/yomihon | [x] Done | `yomihon.md` | Apache-2.0; `[SAFE_COMMERCIAL]` repo, OCR/panel/dictionary assets `[CHECK_MODEL_LICENSE]` |
| 4 | https://github.com/ciddwd/overlay-translator | [x] Done | `overlay-translator.md` | Apache-2.0 "Screen Translator"; `[SAFE_COMMERCIAL]` repo, bundled models Apache-2.0, optional weights `[CHECK_MODEL_LICENSE]` |
| 5 | https://github.com/finnuen/LemonMTL | [x] Done | `lemonmtl.md` | Apache-2.0; `[SAFE_COMMERCIAL]` app, GPL/AGPL model defaults and commercial font library tagged separately |
| 6 | https://github.com/smnexstudio/Panelglass | [x] Done | `panelglass.md` | Apache-2.0; `[SAFE_COMMERCIAL]` app & bundled models; Gemma/ML Kit `[CHECK_MODEL_LICENSE]`, fetched GPL filter lists noted |
| 7 | https://github.com/joyeli/Yakuyomi + https://github.com/joyeli/yakuyomi-engine | [x] Done | `yakuyomi.md`, `yakuyomi-engine.md` | GPL-3.0 (Mihon fork + GPL engine/night-read); `[GPL_BEHAVIOR_ONLY]` |
| 8 | https://github.com/Chimahon/chimahon | [x] Done | `chimahon.md` | GPL-3.0; `[GPL_BEHAVIOR_ONLY]`, weights/dicts `[CHECK_MODEL_LICENSE]` |
| 9 | https://github.com/Kyosee/VeneraX | [x] Done | `venerax.md` | GPL-3.0; `[GPL_BEHAVIOR_ONLY]`, OCR weights Apache-2.0 with dataset caveats |
| 10 | https://github.com/1Selxo/Mangatan | [x] Done | `mangatan.md` | GPL-3.0; `[GPL_BEHAVIOR_ONLY]`, model/OCR assets `[CHECK_MODEL_LICENSE]` |
| 11 | `[أضف رابط أو مسار holo-manga هنا أو احذف هذا السطر]` | [—] Skipped | — | Placeholder only; no URL/path supplied. Not audited. |

> Deepening pass: #1–#10 audits expanded (new assets, contradictions and Section G feature notes reconciled in the matrix).

**Audit index:** `_INDEX.md` (all completed #1–#10 audit files with one-line descriptions and repo tags; #11 skipped placeholder).

**Final synthesis:** `_SIGNAL_MATRIX.md` (cross-repo capability table with best/excelling repos, consolidated model/weight/asset licence inventory, observed contradictions) and `_INDEX.md` (file-level index).
