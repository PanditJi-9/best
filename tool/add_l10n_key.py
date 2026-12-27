#!/usr/bin/env python3
"""Atomically add static localization keys to both app_en.arb and app_ar.arb.

Usage:
    python3 tool/add_l10n_key.py key 'English text' 'النص العربي'
    printf 'key1\tEnglish\tعربي\n' | python3 tool/add_l10n_key.py --batch

Only static keys are supported (no placeholders). Existing keys are kept;
if a key already exists with a different value the call fails loudly.
"""
from __future__ import annotations

import fcntl
import json
import os
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EN = Path(os.environ.get("BEST_EN_ARB", ROOT / "apps/best_app/lib/src/l10n/app_en.arb"))
AR = Path(os.environ.get("BEST_AR_ARB", ROOT / "apps/best_app/lib/src/l10n/app_ar.arb"))
KEY_RE = re.compile(r"^[a-z][a-zA-Z0-9]*$")


def load(path: Path) -> dict:
    with path.open(encoding="utf-8") as fh:
        data = json.load(fh)
    if not isinstance(data, dict):
        raise SystemExit(f"{path}: not a JSON object")
    return data


def write(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=path.name + ".", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, ensure_ascii=False, indent=2)
            fh.write("\n")
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def entries() -> list[tuple[str, str, str]]:
    if len(sys.argv) == 2 and sys.argv[1] == "--batch":
        out = []
        for line in sys.stdin:
            line = line.rstrip("\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            parts = line.split("\t")
            if len(parts) != 3:
                raise SystemExit(f"bad batch line (need 3 tab-separated fields): {line!r}")
            out.append((parts[0].strip(), parts[1], parts[2]))
        return out
    if len(sys.argv) == 4:
        return [(sys.argv[1].strip(), sys.argv[2], sys.argv[3])]
    raise SystemExit(__doc__)


def main() -> None:
    todo = entries()
    if not todo:
        raise SystemExit("nothing to add")
    lock_path = Path(tempfile.gettempdir()) / "best_l10n_arb.lock"
    with lock_path.open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        en = load(EN)
        ar = load(AR)
        for key, en_text, ar_text in todo:
            if not KEY_RE.match(key):
                raise SystemExit(f"invalid l10n key: {key!r}")
            if "{" in en_text or "}" in en_text or "{" in ar_text or "}" in ar_text:
                raise SystemExit(f"placeholders are not supported by this helper: {key}")
            for label, data, text in (("en", en, en_text), ("ar", ar, ar_text)):
                if key in data:
                    if data[key] != text:
                        raise SystemExit(
                            f"{label} key {key!r} already exists with a different value"
                        )
                    continue
                data[key] = text
        write(EN, en)
        write(AR, ar)
    print(f"added/verified {len(todo)} l10n key(s)")


if __name__ == "__main__":
    main()
