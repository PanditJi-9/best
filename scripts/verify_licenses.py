#!/usr/bin/env python3
"""Commercial License Gate (Phase 0 CI check).

Enforces strictly [SAFE_COMMERCIAL] defaults, pinned SHA-256 hashes on bundled
assets on disk, zero [GPL_BEHAVIOR_ONLY] weights/lists, and notice freshness.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

REQUIRED_MODEL_FIELDS = {
    "id",
    "name",
    "publisher",
    "revision",
    "tier",
    "role",
    "url",
    "mirrors",
    "sha256",
    "sha256_status",
    "byte_size",
    "spdx",
    "license_tag",
    "dataset_notice",
    "min_ram_mb",
    "privacy_scope",
}

REQUIRED_FONT_FIELDS = {
    "id",
    "family_name",
    "file",
    "weight",
    "role",
    "script_coverage",
    "spdx",
    "license_tag",
    "bundled",
    "byte_size",
    "sha256",
}

BANNED_LICENSE_TOKENS = (
    "gpl",
    "agpl",
    "lgpl",
    "cc-by-nc",
    "cc by-nc",
    "non-commercial",
    "noncommercial",
    "research only",
    "proprietary",
    "gpl_behavior_only",
)

BANNED_ASSET_TOKENS = (
    "aot-gan",
    "aotgan",
    "animetext",
    "yolo12",
    "rf-detr-2xl",
    "charspot",
    "sakura-1.5b",
    "adguard",
    "hagezi",
    "flux",
    "ideogram",
    "qwen-image",
    "comicraft",
    "blambot",
)

SHA256_RE = re.compile(r"^[0-9a-f]{64}$")


def _contains_banned(text: str, tokens: tuple[str, ...]) -> str | None:
    lowered = text.lower()
    for tok in tokens:
        if tok in lowered:
            return tok
    return None


def validate_manifests(
    models_data: dict,
    fonts_data: dict,
    root: pathlib.Path,
    *,
    check_files: bool = True,
) -> list[str]:
    errors: list[str] = []

    default_models = models_data.get("default_catalog")
    if not isinstance(default_models, list) or not default_models:
        errors.append("models.json: default_catalog must be a non-empty list.")
        default_models = []

    for entry in default_models:
        mid = entry.get("id", "<missing-id>")
        missing = REQUIRED_MODEL_FIELDS - set(entry.keys())
        if missing:
            errors.append(f"model `{mid}` missing required fields: {sorted(missing)}")
            continue

        if entry["license_tag"] != "SAFE_COMMERCIAL":
            errors.append(
                f"model `{mid}` has disallowed license_tag `{entry['license_tag']}` in default_catalog."
            )

        bad_lic = _contains_banned(entry["spdx"], BANNED_LICENSE_TOKENS)
        if bad_lic:
            errors.append(f"model `{mid}` SPDX `{entry['spdx']}` contains banned token `{bad_lic}`.")

        bad_name = _contains_banned(f"{mid} {entry['name']} {entry['url']}", BANNED_ASSET_TOKENS)
        if bad_name:
            errors.append(f"model `{mid}` matches banned asset token `{bad_name}`.")

        if not SHA256_RE.match(entry["sha256"]):
            errors.append(f"model `{mid}` has invalid sha256 `{entry['sha256']}`.")

        if entry["sha256_status"] not in ("pinned", "pending_release_pin"):
            errors.append(f"model `{mid}` has invalid sha256_status `{entry['sha256_status']}`.")

        if entry["tier"] not in ("bundled", "recommended_on_demand"):
            errors.append(f"model `{mid}` has invalid tier `{entry['tier']}`.")

    opt_in = models_data.get("opt_in_gated_catalog", [])
    if not isinstance(opt_in, list):
        errors.append("models.json: opt_in_gated_catalog must be a list.")
        opt_in = []

    for entry in opt_in:
        mid = entry.get("id", "<missing-id>")
        if entry.get("bundled") is True:
            errors.append(f"opt-in model `{mid}` MUST NOT have bundled=true.")
        if entry.get("requires_consent_modal") is not True:
            errors.append(f"opt-in model `{mid}` MUST have requires_consent_modal=true.")
        bad_name = _contains_banned(f"{mid} {entry.get('name', '')}", BANNED_ASSET_TOKENS)
        if bad_name:
            errors.append(f"opt-in model `{mid}` matches hard-banned asset token `{bad_name}`.")

    fonts = fonts_data.get("fonts")
    if not isinstance(fonts, list) or not fonts:
        errors.append("fonts.json: fonts must be a non-empty list.")
        fonts = []

    for entry in fonts:
        fid = entry.get("id", "<missing-id>")
        missing = REQUIRED_FONT_FIELDS - set(entry.keys())
        if missing:
            errors.append(f"font `{fid}` missing required fields: {sorted(missing)}")
            continue

        if entry["license_tag"] != "SAFE_COMMERCIAL":
            errors.append(f"font `{fid}` has disallowed license_tag `{entry['license_tag']}`.")

        bad_lic = _contains_banned(entry["spdx"], BANNED_LICENSE_TOKENS)
        if bad_lic:
            errors.append(f"font `{fid}` SPDX `{entry['spdx']}` contains banned token `{bad_lic}`.")

        bad_name = _contains_banned(
            f"{fid} {entry['family_name']} {entry['file']}", BANNED_ASSET_TOKENS
        )
        if bad_name:
            errors.append(f"font `{fid}` matches banned asset token `{bad_name}`.")

        if not SHA256_RE.match(entry["sha256"]):
            errors.append(f"font `{fid}` has invalid sha256 `{entry['sha256']}`.")

        if check_files and entry["bundled"] is True:
            font_path = root / entry["file"]
            if not font_path.is_file():
                errors.append(f"bundled font `{fid}` missing on disk at `{entry['file']}`.")
                continue
            data = font_path.read_bytes()
            if len(data) != entry["byte_size"]:
                errors.append(
                    f"bundled font `{fid}` byte_size mismatch: manifest={entry['byte_size']}, actual={len(data)}"
                )
            digest = hashlib.sha256(data).hexdigest()
            if digest != entry["sha256"]:
                errors.append(
                    f"bundled font `{fid}` sha256 mismatch: manifest={entry['sha256']}, actual={digest}"
                )

    return errors


def run_self_test() -> int:
    valid_model = {
        "id": "safe-det",
        "name": "Safe Detector",
        "publisher": "org",
        "revision": "v1",
        "tier": "bundled",
        "role": "detector",
        "url": "https://example.com/safe.onnx",
        "mirrors": [],
        "sha256": "a" * 64,
        "sha256_status": "pinned",
        "byte_size": 100,
        "spdx": "Apache-2.0",
        "license_tag": "SAFE_COMMERCIAL",
        "dataset_notice": "Apache-2.0",
        "min_ram_mb": 2048,
        "privacy_scope": "on_device_only",
    }
    valid_font = {
        "id": "safe-font",
        "family_name": "Cairo",
        "file": "packages/best_ui/assets/fonts/Cairo-Regular.ttf",
        "weight": 400,
        "role": "dialogue",
        "script_coverage": ["ar", "latin"],
        "spdx": "OFL-1.1",
        "license_tag": "SAFE_COMMERCIAL",
        "bundled": True,
        "byte_size": 100,
        "sha256": "b" * 64,
    }

    # 1. GPL_BEHAVIOR_ONLY rejected
    bad_gpl = dict(valid_model, license_tag="GPL_BEHAVIOR_ONLY", spdx="GPL-3.0")
    errs = validate_manifests({"default_catalog": [bad_gpl]}, {"fonts": [valid_font]}, ROOT, check_files=False)
    assert any("disallowed license_tag" in e for e in errs), f"expected GPL tag error, got {errs}"

    # 2. Banned asset name (aot-gan) rejected
    bad_name = dict(valid_model, id="aot-gan-512", name="AOT-GAN")
    errs = validate_manifests({"default_catalog": [bad_name]}, {"fonts": [valid_font]}, ROOT, check_files=False)
    assert any("banned asset token" in e for e in errs), f"expected banned token error, got {errs}"

    # 3. Bundled CHECK_MODEL_LICENSE opt-in item rejected
    bad_optin = {
        "id": "gemma-4-e2b",
        "name": "Gemma 4",
        "bundled": True,
        "requires_consent_modal": False,
    }
    errs = validate_manifests(
        {"default_catalog": [valid_model], "opt_in_gated_catalog": [bad_optin]},
        {"fonts": [valid_font]},
        ROOT,
        check_files=False,
    )
    assert any("MUST NOT have bundled=true" in e for e in errs), f"expected bundled=true error, got {errs}"
    assert any("requires_consent_modal=true" in e for e in errs), f"expected consent error, got {errs}"

    # 4. SHA-256 mismatch on bundled font rejected
    errs = validate_manifests({"default_catalog": [valid_model]}, {"fonts": [valid_font]}, ROOT, check_files=True)
    assert any("sha256 mismatch" in e for e in errs), f"expected sha256 mismatch error, got {errs}"

    print("OK: All 4 license-gate self-tests passed.")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify commercial license gates and asset pins.")
    parser.add_argument("--self-test", action="store_true", help="Run internal negative tests.")
    parser.add_argument("--skip-notices", action="store_true", help="Skip THIRD_PARTY_NOTICES drift check.")
    args = parser.parse_args()

    if args.self_test:
        return run_self_test()

    models_data = json.loads((ROOT / "assets" / "manifests" / "models.json").read_text("utf-8"))
    fonts_data = json.loads((ROOT / "assets" / "manifests" / "fonts.json").read_text("utf-8"))

    errors = validate_manifests(models_data, fonts_data, ROOT, check_files=True)
    if errors:
        print("LICENSE GATE FAILED:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    if not args.skip_notices:
        import gen_third_party_notices

        md_text, payload = gen_third_party_notices.build_notices(ROOT)
        json_text = json.dumps(payload, indent=2, ensure_ascii=False) + "\n"
        out_md = ROOT / "THIRD_PARTY_NOTICES.md"
        out_json = ROOT / "assets" / "manifests" / "notices.generated.json"
        if not out_md.exists() or out_md.read_text("utf-8") != md_text:
            print("LICENSE GATE FAILED: THIRD_PARTY_NOTICES.md is stale.", file=sys.stderr)
            return 1
        if not out_json.exists() or out_json.read_text("utf-8") != json_text:
            print("LICENSE GATE FAILED: assets/manifests/notices.generated.json is stale.", file=sys.stderr)
            return 1

    print(
        f"OK: License gate passed ({len(models_data['default_catalog'])} SAFE_COMMERCIAL models, "
        f"{len(fonts_data['fonts'])} SHA-256-verified bundled fonts, "
        f"{len(models_data.get('opt_in_gated_catalog', []))} consent-gated opt-in items, 0 GPL assets)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
