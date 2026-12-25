#!/usr/bin/env python3
"""Generates THIRD_PARTY_NOTICES.md and assets/manifests/notices.generated.json
from the single-source manifests (models.json & fonts.json)."""

from __future__ import annotations

import argparse
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MODELS_PATH = ROOT / "assets" / "manifests" / "models.json"
FONTS_PATH = ROOT / "assets" / "manifests" / "fonts.json"
OUT_MD = ROOT / "THIRD_PARTY_NOTICES.md"
OUT_JSON = ROOT / "assets" / "manifests" / "notices.generated.json"


def build_notices(root: pathlib.Path = ROOT) -> tuple[str, dict]:
    models_data = json.loads((root / "assets" / "manifests" / "models.json").read_text("utf-8"))
    fonts_data = json.loads((root / "assets" / "manifests" / "fonts.json").read_text("utf-8"))

    default_models = models_data.get("default_catalog", [])
    opt_in_models = models_data.get("opt_in_gated_catalog", [])
    fonts = fonts_data.get("fonts", [])

    # Deduplicate font families for concise display
    families: dict[str, dict] = {}
    for f in fonts:
        fam = f["family_name"]
        entry = families.setdefault(
            fam,
            {
                "family_name": fam,
                "spdx": f["spdx"],
                "license_tag": f["license_tag"],
                "role": f["role"],
                "weights": [],
                "script_coverage": f.get("script_coverage", []),
                "notice_file": f.get("notice_file"),
            },
        )
        entry["weights"].append(f["weight"])
    for fam in families.values():
        fam["weights"].sort()

    lines: list[str] = [
        "# Third-Party Notices",
        "",
        "> **AUTO-GENERATED** by `scripts/gen_third_party_notices.py` from",
        "> `assets/manifests/models.json` and `assets/manifests/fonts.json`.",
        "> Do NOT edit manually — run the generator and commit the result.",
        "",
        "## Bundled & Recommended Models (`[SAFE_COMMERCIAL]`)",
        "",
        "| ID | Name | Publisher | SPDX | Tier | SHA-256 Status | Notes |",
        "|---|---|---|---|---|---|---|",
    ]

    for m in default_models:
        lines.append(
            f"| `{m['id']}` | {m['name']} | {m['publisher']} | `{m['spdx']}` | "
            f"`{m['tier']}` | `{m['sha256_status']}` | {m['dataset_notice']} |"
        )

    lines.extend([
        "",
        "## Bundled Fonts (`[SAFE_COMMERCIAL]`)",
        "",
        "| Family | Role | Weights | Scripts | SPDX | License File |",
        "|---|---|---|---|---|---|",
    ])

    for fam in sorted(families.values(), key=lambda x: x["family_name"]):
        weights = ", ".join(str(w) for w in fam["weights"])
        scripts = ", ".join(fam["script_coverage"])
        notice_ref = f"`{fam['notice_file']}`" if fam.get("notice_file") else "SIL OFL 1.1"
        lines.append(
            f"| {fam['family_name']} | `{fam['role']}` | {weights} | {scripts} | `{fam['spdx']}` | {notice_ref} |"
        )

    lines.extend([
        "",
        "## Optional User-Configured Items (`[CHECK_MODEL_LICENSE]` — Never Bundled)",
        "",
        "| ID | Name | Publisher | Terms | Consent Summary |",
        "|---|---|---|---|---|",
    ])

    for m in opt_in_models:
        lines.append(
            f"| `{m['id']}` | {m['name']} | {m['publisher']} | `{m['spdx']}` | {m['consent_summary']} |"
        )

    lines.append("")
    md_text = "\n".join(lines)

    payload = {
        "schema_version": "1.0.0",
        "models_manifest_version": models_data.get("manifest_version", "1.0.0"),
        "fonts_manifest_version": fonts_data.get("manifest_version", "1.0.0"),
        "safe_commercial_models": [
            {
                "id": m["id"],
                "name": m["name"],
                "publisher": m["publisher"],
                "spdx": m["spdx"],
                "tier": m["tier"],
                "role": m["role"],
                "sha256_status": m["sha256_status"],
                "dataset_notice": m["dataset_notice"],
            }
            for m in default_models
        ],
        "bundled_font_families": sorted(
            [
                {
                    "family_name": fam["family_name"],
                    "role": fam["role"],
                    "weights": fam["weights"],
                    "script_coverage": fam["script_coverage"],
                    "spdx": fam["spdx"],
                }
                for fam in families.values()
            ],
            key=lambda x: x["family_name"],
        ),
        "opt_in_gated_items": [
            {
                "id": m["id"],
                "name": m["name"],
                "publisher": m["publisher"],
                "spdx": m["spdx"],
                "consent_summary": m["consent_summary"],
            }
            for m in opt_in_models
        ],
    }

    return md_text, payload


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate THIRD_PARTY_NOTICES.md and notices JSON.")
    parser.add_argument("--check", action="store_true", help="Fail if generated files are stale.")
    args = parser.parse_args()

    md_text, payload = build_notices(ROOT)
    json_text = json.dumps(payload, indent=2, ensure_ascii=False) + "\n"

    if args.check:
        ok = True
        if not OUT_MD.exists() or OUT_MD.read_text("utf-8") != md_text:
            print("ERROR: THIRD_PARTY_NOTICES.md is out of date.", file=sys.stderr)
            ok = False
        if not OUT_JSON.exists() or OUT_JSON.read_text("utf-8") != json_text:
            print("ERROR: assets/manifests/notices.generated.json is out of date.", file=sys.stderr)
            ok = False
        if not ok:
            print("Run: python3 scripts/gen_third_party_notices.py", file=sys.stderr)
            return 1
        print("OK: Third-party notices are up to date.")
        return 0

    OUT_MD.write_text(md_text, "utf-8")
    OUT_JSON.write_text(json_text, "utf-8")
    print(f"Generated {OUT_MD.relative_to(ROOT)} and {OUT_JSON.relative_to(ROOT)}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
