#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> 1/4 Running LaminarOne legacy ephemeris Core & Sidereal Parity Tests..."
"$ROOT_DIR/scripts/rust_tool.sh" test --manifest-path core/LaminarOne/Cargo.toml --quiet

echo "==> 2/4 Running DE441 Reference Vectors & Multi-Threaded Cache Tests..."
"$ROOT_DIR/scripts/rust_tool.sh" test --test ephemeris_cache_test --quiet

echo "==> 3/4 Running Full PARABOLA Workspace Suite (with pure-source location gazetteer)..."
PARABOLA_REBUILD_LOCATION_SOA=1 "$ROOT_DIR/scripts/rust_tool.sh" test --workspace --quiet

echo "==> 4/4 Black-box parity against upstream Swiss Ephemeris (pinned, unmodified, gitignored)..."
"$ROOT_DIR/scripts/fetch_reference_swisseph.sh"
"$ROOT_DIR/scripts/rust_tool.sh" build --release -p laminar_one --quiet
rustc -O --edition 2021 "$ROOT_DIR/parity_bench/edge_case_parity.rs" -ldl \
  -o "$ROOT_DIR/parity_bench/edge_case_parity_local"
case "$(uname -s)" in Darwin) LIB_EXT=dylib ;; *) LIB_EXT=so ;; esac
PARABOLA_QUIET="${PARABOLA_QUIET:-1}" \
PARABOLA_NEW_SO="${PARABOLA_NEW_SO:-$ROOT_DIR/target/release/liblaminar_one.$LIB_EXT}" \
PARABOLA_NEW_EPHE="${PARABOLA_NEW_EPHE:-$ROOT_DIR/core/LaminarOne/ephe}" \
  "$ROOT_DIR/parity_bench/edge_case_parity_local"

echo
echo "=================================================="
echo "  LEGACY EPHEMERIS PARITY SUITE PASSED"
echo "=================================================="
