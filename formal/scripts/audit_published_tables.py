#!/usr/bin/env python3
"""Audit the transcribed coefficient tables of the core against their published sources.

Compares, term by term and coefficient by coefficient:

* `nutation_tables.rs` `IAU2000A_R06_LUNISOLAR` + `IAU2000A_R06_PLANETARY` vs IERS Conventions
  (2010) Tables 5.3a / 5.3b (IAU 2000A_R06 nutation in longitude / obliquity);
* `nutation_tables.rs` `IERS2010_EE_COMP` vs IERS Table 5.2e (equation of the equinoxes);
* `nutation_tables.rs` `IAU2000B_77` and `IAU1980_106`, and `vondrak_tables.rs` (Vondrák,
  Capitaine & Wallace 2011 long-term precession, Tables 1–2) vs the published coefficients as
  distributed with ERFA (BSD-3; numbers only are compared, no code is used).

The reference files are downloaded at run time (network access needed), so this audit is not part
of the offline `verify.sh`; run it whenever the tables are touched:

    python3 formal/scripts/audit_published_tables.py [--tables-dir DIR]
"""

from __future__ import annotations

import argparse
import re
import sys
import tempfile
import urllib.request
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TABLES_RS = ROOT / "core_rust_rewrite" / "LaminarOne" / "src" / "nutation_tables.rs"
BASE = "https://iers-conventions.obspm.fr/content/chapter5/additional_info/"
ERFA = "https://raw.githubusercontent.com/liberfa/erfa/master/src/"
VONDRAK_RS = ROOT / "core_rust_rewrite" / "LaminarOne" / "src" / "vondrak_tables.rs"
NUM = r"-?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?"
TOL = 1e-9  # the tables are printed to 0.01 µas; anything above rounding noise is a mismatch


def fetch(name: str, cache: Path, base: str = BASE) -> str:
    path = cache / name
    if not path.exists():
        with urllib.request.urlopen(base + name, timeout=60) as r:
            path.write_bytes(r.read())
    return path.read_text()


def nums(text: str) -> list[Fraction]:
    return [Fraction(x) for x in re.findall(NUM, re.sub(r"(?<=\d)_(?=\d)", "", text))]


def erfa_block(src: str, name: str) -> list[Fraction]:
    """Numbers of the C initialiser `name[...] = { ... };`."""
    i = src.index("= {", src.index(name)) + len("= {")
    j = src.index("};", i)
    return nums(re.sub(r"/\*.*?\*/", "", src[i:j], flags=re.S))


def rust_block(src: str, decl: str) -> list[Fraction]:
    i = src.index("= [", src.index(decl)) + 1
    j = src.index("\n];", i)
    body = re.sub(r"//[^\n]*", "", src[i:j])
    body = re.sub(r"[A-Za-z_][A-Za-z0-9_]*\s*:", " ", body)
    return nums(re.sub(r"Nut2000bTerm", " ", body))


def erfa_audits(cache: Path) -> list[str]:
    """IAU 2000B, IAU 1980 and Vondrák (2011) tables against the ERFA distribution."""
    bad = []
    nut = TABLES_RS.read_text()
    vond = VONDRAK_RS.read_text()
    for label, cfile, opener, decl, width in [
        ("IAU 2000B", "nut00b.c", "} x[]", "pub static IAU2000B_77", 11),
        ("IAU 1980", "nut80.c", "} x[]", "pub const IAU1980_106", 9),
    ]:
        c = erfa_block(fetch(cfile, cache, ERFA), opener)
        r = rust_block(nut, decl)
        print(f"{label}: {len(c) // width} published terms, {len(r) // width} Rust terms ->",
              "identical" if c == r else "DIFFER")
        if c != r:
            bad.append(label)
    for label, cfile, opener, decl in [
        ("Vondrak equator polynomial", "ltpequ.c", "xypol[", "pub const VONDRAK_EQUATORIAL_XYPOL"),
        ("Vondrak equator periodic", "ltpequ.c", "xyper[", "pub const VONDRAK_EQUATORIAL_XYPER"),
        ("Vondrak ecliptic polynomial", "ltpecl.c", "pqpol[", "pub const VONDRAK_ECLIPTIC_PQPOL"),
        ("Vondrak ecliptic periodic", "ltpecl.c", "pqper[", "pub const VONDRAK_ECLIPTIC_PQPER"),
    ]:
        c = erfa_block(fetch(cfile, cache, ERFA), opener)
        r = rust_block(vond, decl)
        if decl.endswith("POL") and len(c) == 8:  # Rust [[x_k, y_k]; 4] vs [[x_0..3], [y_0..3]]
            c = [c[k // 2 + 4 * (k % 2)] for k in range(8)]
        print(f"{label}: {len(c)} published coefficients, {len(r)} Rust ->",
              "identical" if c == r else "DIFFER")
        if c != r:
            bad.append(label)
    return bad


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

    erfa_bad = erfa_audits(cache)
    if mismatches or ee_bad or extra or erfa_bad:
        print(f"AUDIT FAILED: {len(mismatches)} nutation, {len(ee_bad) + len(extra)} EE "
              f"coefficient mismatch(es); differing tables: {erfa_bad}", file=sys.stderr)
        return 1
    print("All audited tables match their published sources exactly.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
