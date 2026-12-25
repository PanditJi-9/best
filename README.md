# Best — Clean-Room Manga, Manhwa & Live-Translation App

Proprietary, closed-source commercial Manga, Manhwa & Live-Translation App engineered for smooth 60/120fps reading, on-device privacy defaults, and first-class Arabic/RTL typography alongside English and CJK.

## Blueprint Documentation

- [`blueprint/00_MASTER_ARCHITECTURE.md`](blueprint/00_MASTER_ARCHITECTURE.md) — Architecture, 17+ contradiction resolutions, FRB contracts, SQLite schema, budgets & licensing matrix.
- [`blueprint/01_SUBSYSTEM_SPECS.md`](blueprint/01_SUBSYSTEM_SPECS.md) — Core Subsystems 1–6 & Open-Discovery Subsystems 7–11.
- [`blueprint/02_ROADMAP.md`](blueprint/02_ROADMAP.md) — Dependency-ordered Phases 0–11.
- [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) — Auto-generated from `assets/manifests/*.json`.

## Legacy Backup

The earlier 2-week prototype is preserved on the git branch `legacy-prototype`.

## Phase 0 Verification Commands

```bash
python3 scripts/verify_licenses.py --self-test
python3 scripts/verify_licenses.py
python3 scripts/gen_third_party_notices.py --check
(cd rust && cargo check --workspace && cargo test -p best_store -p best_ffi && cargo clippy --workspace --all-targets -- -D warnings)
flutter analyze
flutter test
```
