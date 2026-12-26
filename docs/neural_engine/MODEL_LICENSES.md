# Model Licenses & Commercial Gate

## Policy Enforcement

The single source of truth is [models.json](file:///storage/emulated/0/best/assets/manifests/models.json) (paired with [fonts.json](file:///storage/emulated/0/best/assets/manifests/fonts.json)), enforced by:

```bash
python3 scripts/gen_third_party_notices.py
python3 scripts/verify_licenses.py --self-test
python3 scripts/verify_licenses.py
python3 scripts/gen_third_party_notices.py --check
```

Verified output (2026-12-26):

- `OK: All 4 license-gate self-tests passed.`
- `OK: License gate passed (8 SAFE_COMMERCIAL models, 16 SHA-256-verified bundled fonts, 6 consent-gated opt-in items, 0 GPL assets).`
- `OK: Third-party notices are up to date.`

## License Classification Summary

| Classification | Models | Bundled in APK | Consent Modal | Status |
|---|---|---|---|---|
| `SAFE_COMMERCIAL` (`Apache-2.0`) | `ogkalu-rtdetr-v4s-int8`, `bubble-pop-fp16`, `pplcnet-textline-ori`, `ppocr-v5-en-rec`, `ppocr-v5-ko-rec`, `ppocr-v5-ar-rec`, `qwen3.5-2b-q4km-gguf`, `qwen3-1.7b-q8_0-gguf` | No (`recommended_on_demand`) | No | `COMPLETE` |
| `CHECK_MODEL_LICENSE` (`Apache-2.0` + `Manga109-s` dataset caveat) | `ppocr-v6-manga-det-fp16`, `ppocr-v6-manga-det-fp32`, `ppocr-v6-manga-rec-fp16`, `tiny-manga-ocr-small-int8` | No (`bundled: false`) | Yes (`requires_consent_modal: true`) | `OPTIONAL` |
| `CHECK_MODEL_LICENSE` (Gemma Terms of Use, gated repo) | `translategemma-4b-it` | No (`bundled: false`) | Yes (`requires_consent_modal: true`) | `OPTIONAL` |
| `CHECK_MODEL_LICENSE` (Proprietary SDK Terms) | `google-mlkit-optin` | No (`bundled: false`) | Yes (`requires_consent_modal: true`) | `OPTIONAL` |
| `CC BY-SA 4.0` (ShareAlike copyleft) | `azeranex/kemolate-ocr` | Excluded | N/A | `REJECTED` |
| `GPL` / `AGPL` / `LGPL` / `CC-BY-NC` | None present | Excluded | N/A | `REJECTED` |

## Why `Manga109-s` Models Are Consent-Gated

Both `Kellenok/PP-OCRv6_manga` and `tinylens/tiny-manga-ocr-small` declare `license: apache-2.0` on their HuggingFace model cards, **and** explicitly list `hal-utokyo/Manga109-s` under `datasets:`. Because `Manga109-s` carries academic/non-commercial dataset terms and redistribution restrictions, Best isolates both families in `opt_in_gated_catalog` with `bundled: false` and `requires_consent_modal: true`, keeping `default_catalog` strictly clean.

## Why `kemolate-ocr` Is Rejected

`azeranex/kemolate-ocr` (`b80bfc71ea0b5a649f57aa720fd3375e8f4e8f62`) declares `license: cc-by-sa-4.0`. Because ShareAlike obligations create derivative-distribution risk, it is permanently excluded from `models.json` and marked `REJECTED`.

## SHA-256 Pinning Audit

- **All 8 `default_catalog` models:** `sha256_status: "pinned"` with full 64-char SHA-256 verified via local file hashing and/or HuggingFace API LFS metadata.
- **All 4 `Manga109-s` opt-in models:** `sha256_status: "pinned"` with full 64-char SHA-256 (including companion `vocab.json`, `preprocess.json`, and `ppocrv6_dict.txt`).
- **`translategemma-4b-it`:** `sha256_status: "gated_upstream"` (manual HuggingFace license acceptance required before downloading shards).
- **All 16 bundled fonts (`fonts.json`):** `SIL OFL 1.1`, `SAFE_COMMERCIAL`, SHA-256 verified on disk.
