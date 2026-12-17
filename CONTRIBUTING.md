# Contributing to PARABOLA

Thank you for contributing to PARABOLA! Before opening a pull request, please review our architecture and FOSS release standards.

## Architecture Principles

PARABOLA strictly follows a four-layer modular architecture:

1. **Layer 1 — Core (`core/LaminarOne`)**: Vectorized legacy ephemeris C core + Rust parallel computation with embedded JPL DE441 ephemeris data.
2. **Layer 2 — Aphelion Daemon & Intent Bus (`apheliond`, `src/intent.rs`)**: Every application function—from ephemeris queries to Vault mutations and Knowledgebase contributions—must register a clean command on the Aphelion Intent Bus so the GUI, CLI, scripts, and state restoration share a single execution path.
3. **Layer 3 — Standalone & Fallback CLI (`src/cli.rs`, `src/bin/`)**: Must maintain feature parity with the GUI.
4. **Layer 4 — Modular Flutter GUI (`flutter_ui/`)**: Invokes the Rust FFI bridge / intent bus while maintaining accessibility, high performance, and offline reliability.

## FOSS Compliance Rules

- **No proprietary tracking, ad SDKs, or GMS blobs in this repository's tree**: Keep the default build 100% pure-FOSS (`flutter_ui/` has zero `google_mobile_ads` or Play Services dependencies). Optional app-store copies add opt-in ads at build time only, through `scripts/apply_store_edition.sh`; run it with `--restore` before committing (see [`editions/store/README.md`](editions/store/README.md)).
- **Build everything from source**: Never introduce new binary blobs without a deterministic plain-text source generator (`build.rs`, `pack_ephe.py`, `scripts/build_public_domain_epubs.py`).
- **Public-domain text provenance**: Any bundled classical texts or scientific imagery must have unambiguous, verifiable pre-1929 Public Domain or U.S. federal government status documented in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
- **Zero private Vault data in Git**: Keep `PARABOLA_VAULT/` charts, keystores, and credentials untracked (protected by `.gitignore`).

## Local Verification Checklist

Run these checks before submitting your PR:

```bash
# 1. Rust tests (including rebuilding location.soa.bin from plain-text location.tsv)
PARABOLA_REBUILD_LOCATION_SOA=1 cargo test --workspace --quiet

# 2. Flutter analyzer and widget/unit tests
cd flutter_ui
flutter analyze --no-pub --no-fatal-infos lib test
flutter test --no-pub
cd ..

# 3. Release pre-flight verification
./scripts/verify_release_readiness.sh
```

## Licensing

By submitting a contribution to PARABOLA, you agree that your work will be licensed under the **Apache License, Version 2.0** (`Apache-2.0`; see [`LICENSE`](LICENSE)), the same license under which PARABOLA is distributed (inbound = outbound). Please add a `Signed-off-by:` line to each commit (Developer Certificate of Origin, https://developercertificate.org/).
