#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> 1/3 Running LaminarOne Swiss Ephemeris Core & Sidereal Parity Tests..."
"$ROOT_DIR/scripts/rust_tool.sh" test --manifest-path core_rust_rewrite/LaminarOne/Cargo.toml --quiet

echo "==> 2/3 Running DE441 SE1 Reference Vectors & Multi-Threaded Cache Tests..."
"$ROOT_DIR/scripts/rust_tool.sh" test --test ephemeris_cache_test --quiet

echo "==> 3/3 Running Full PARABOLA Workspace Suite (with pure-source location gazetteer)..."
PARABOLA_REBUILD_LOCATION_SOA=1 "$ROOT_DIR/scripts/rust_tool.sh" test --workspace --quiet

echo
echo "=================================================="
echo "  SWISS EPHEMERIS PARITY SUITE PASSED"
echo "=================================================="
