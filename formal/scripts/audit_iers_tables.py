#!/usr/bin/env python3
"""Audit the nutation / sidereal-time series in `nutation_tables.rs` against the IERS originals.

Compares, term by term and coefficient by coefficient, the Rust tables

* `IAU2000A_R06_LUNISOLAR` + `IAU2000A_R06_PLANETARY`  vs  IERS Conventions (2010) Tables 5.3a
  (nutation in longitude) and 5.3b (nutation in obliquity), IAU 2000A_R06;
* `IERS2010_EE_COMP`                                   vs  Table 5.2e (equation of the equinoxes
  complementary terms),

downloaded from the IERS Conventions Centre. Needs network access, so it is not part of the
offline `verify.sh`; run it whenever the tables are touched:

    python3 formal/scripts/audit_iers_tables.py [--tables-dir DIR]
"""

from __future__ import annotations

import argparse
import re
import sys
import tempfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TABLES_RS = ROOT / "core_rust_rewrite" / "LaminarOne" / "src" / "nutation_tables.rs"
BASE = "https://iers-conventions.obspm.fr/content/chapter5/additional_info/"
TOL = 1e-9  # the tables are printed to 0.01 µas; anything above rounding noise is a mismatch


def fetch(name: str, cache: Path) -> str:
    path = cache / name
    if not path.exists():
        with urllib.request.urlopen(BASE + name, timeout=60) as r:
            path.write_bytes(r.read())
    return path.read_text()


def parse_iers(text: str, ncols_int: int) -> list[dict]:
    """Return one dict per `j = …` section: argument tuple -> (first, second) coefficient."""
    sections: list[dict] = []
    for line in text.splitlines():
        if re.match(r"\s*j\s*=\s*\d", line):
            sections.append({})
            continue
        parts = line.split()
        if sections and len(parts) == 3 + ncols_int and parts[0].isdigit():
            key = tuple(int(x) for x in parts[3:])
            assert key not in sections[-1], f"duplicate argument {key}"
            sections[-1][key] = (float(parts[1]), float(parts[2]))
    return sections


def parse_rust_struct_table(src: str, name: str) -> list[dict]:
    start = src.index(f"{name}:")
    end = src.index("];", start)
    rows = []
    for m in re.finditer(r"\{\s*n:\s*\[([^\]]*)\],\s*([^}]*)\}", src[start:end]):
        fields = dict(
            (k.strip(), float(v)) for k, v in (kv.split(":") for kv in m.group(2).split(",") if ":" in kv)
        )
        rows.append({"n": tuple(int(x) for x in m.group(1).split(",")), **fields})
    return rows


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--tables-dir", type=Path, help="directory with (or to cache) the IERS tables")
    args = ap.parse_args()
    cache = args.tables_dir or Path(tempfile.mkdtemp(prefix="iers_tables_"))
    cache.mkdir(parents=True, exist_ok=True)

    src = TABLES_RS.read_text()
    psi = parse_iers(fetch("tab5.3a.txt", cache), 14)   # A (sin), A" (cos) | A' (sin t), A"' (cos t)
    eps = parse_iers(fetch("tab5.3b.txt", cache), 14)   # B" (sin), B (cos) | B"' (sin t), B' (cos t)
    ee = parse_iers(fetch("tab5.2e.txt", cache), 14)    # s (sin), c (cos)  | s1, c1

    expected: dict[tuple, dict[str, float]] = {}

    def put(key, field, value):
        expected.setdefault(key, {})[field] = value

    for key, (a, a2) in psi[0].items():
        put(key, "psi_s0", a); put(key, "psi_c0", a2)
    for key, (a1, a3) in psi[1].items():
        put(key, "psi_s1", a1); put(key, "psi_c1", a3)
    for key, (b2, b) in eps[0].items():
        put(key, "eps_s0", b2); put(key, "eps_c0", b)
    for key, (b3, b1) in eps[1].items():
        put(key, "eps_s1", b3); put(key, "eps_c1", b1)

    actual: dict[tuple, dict[str, float]] = {}
    for row in parse_rust_struct_table(src, "IAU2000A_R06_LUNISOLAR"):
        key = row["n"] + (0,) * 9
        actual[key] = {k: v for k, v in row.items() if k != "n"}
    for row in parse_rust_struct_table(src, "IAU2000A_R06_PLANETARY"):
        key = row["n"]
        assert key not in actual, f"planetary argument duplicates a lunisolar one: {key}"
        actual[key] = {"psi_s0": row["psi_s"], "psi_c0": row["psi_c"],
                       "eps_s0": row["eps_s"], "eps_c0": row["eps_c"]}

    fields = ["psi_s0", "psi_c0", "psi_s1", "psi_c1", "eps_s0", "eps_c0", "eps_s1", "eps_c1"]
    mismatches = []
    for key in sorted(set(expected) | set(actual)):
        for f in fields:
            e = expected.get(key, {}).get(f, 0.0)
            a = actual.get(key, {}).get(f, 0.0)
            if abs(e - a) > TOL:
                mismatches.append((key, f, e, a))
    n_terms = len(set(expected) | set(actual))
    print(f"IAU 2000A_R06 nutation: {n_terms} arguments, {len(fields)} coefficients each")
    for key, f, e, a in mismatches[:40]:
        print(f"  MISMATCH {f} {key}: IERS {e} vs Rust {a}")

    ee_rows = parse_rust_struct_table(src, "IERS2010_EE_COMP")
    ee_actual = {r["n"]: r for r in ee_rows}
    ee_bad = []
    for j, (s_field, c_field) in enumerate([("s0", "c0"), ("s1", "c1")]):
        for key, (s, c) in ee[j].items():
            r = ee_actual.get(key)
            if r is None or abs(r[s_field] - s) > TOL or abs(r[c_field] - c) > TOL:
                ee_bad.append((key, j, s, c, r))
    n_ee = sum(len(sec) for sec in ee)
    extra = [k for k in ee_actual if k not in ee[0] and k not in ee[1]]
    print(f"Equation-of-the-equinoxes complementary terms: {n_ee} IERS terms, {len(ee_rows)} Rust rows")
    for item in ee_bad[:20]:
        print(f"  MISMATCH EE {item}")
    for k in extra:
        print(f"  EXTRA EE term in Rust: {k}")

    if mismatches or ee_bad or extra:
        print(f"AUDIT FAILED: {len(mismatches)} nutation and {len(ee_bad) + len(extra)} EE "
              f"coefficient mismatch(es)", file=sys.stderr)
        return 1
    print("All nutation and equation-of-the-equinoxes coefficients match the IERS tables exactly.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
