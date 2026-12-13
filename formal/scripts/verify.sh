#!/usr/bin/env bash
# Machine-check PARABOLA's astronomical mathematics.
#
#   formal/scripts/verify.sh            # data sync + full Lean build + axiom audit
#
# Requires `elan` (https://github.com/leanprover/elan); the toolchain pinned in
# `formal/lean-toolchain` and the Mathlib release pinned in `formal/lakefile.toml` are fetched
# automatically. Exits non-zero if any proof is missing, uses `sorry`, or relies on an axiom
# beyond Lean's standard `propext`, `Classical.choice` and `Quot.sound`.
set -euo pipefail

FORMAL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$FORMAL_DIR"

echo "==> 1/4 Lean models in sync with the Rust core"
python3 scripts/check_data_sync.py

echo "==> 2/4 Fetching the prebuilt Mathlib cache"
lake exe cache get

echo "==> 3/4 Building and checking every proof"
mkdir -p .lake
lake build 2>&1 | tee .lake/verify-build.log
if grep -n "declaration uses 'sorry'" .lake/verify-build.log; then
  echo "FAIL: a proof is incomplete (sorry)" >&2
  exit 1
fi

echo "==> 4/4 Axiom audit of the headline theorems"
lake env lean Audit.lean 2>&1 | tee .lake/verify-audit.log
python3 - .lake/verify-audit.log <<'PY'
import re, sys
allowed = {"propext", "Classical.choice", "Quot.sound"}
text = open(sys.argv[1]).read()
reports = re.findall(r"'([^']+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)", text)
if len(reports) < 50:
    sys.exit(f"FAIL: expected the axiom report of every audited theorem, got {len(reports)}")
bad = [(name, ax) for name, ax in reports
       if ax and not {a.strip() for a in ax.split(",")} <= allowed]
if bad:
    sys.exit("FAIL: non-standard axioms: " + "; ".join(f"{n}: [{a}]" for n, a in bad))
if "error" in text:
    sys.exit("FAIL: the audit file did not elaborate cleanly")
print(f"  {len(reports)} theorems audited: only the standard axioms are used.")
PY

echo
echo "ALL PARABOLA FORMAL PROOFS CHECKED."
