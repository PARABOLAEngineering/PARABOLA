#!/usr/bin/env python3
"""Check that the constants and tables modelled in the Lean suite match the Rust core.

The Lean files transcribe Rust code (`formal/ParabolaFormal/*.lean` cite the Rust functions).
This script fails if a constant or table in the Rust source changes without the Lean model being
updated, so the proofs can never silently drift away from the code they verify.

Usage: python3 formal/scripts/check_data_sync.py   (run from anywhere; exits non-zero on drift)
"""

from __future__ import annotations

import re
import sys
from collections import Counter
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CORE = ROOT / "core" / "LaminarOne" / "src"
LEAN = ROOT / "formal" / "ParabolaFormal"

NUM = re.compile(r"(?<![\w.])(\d[\d_]*(?:\.\d[\d_]*)?(?:e-?\d+)?)")

failures: list[str] = []


def frac(s: str) -> Fraction:
    return Fraction(s.replace("_", ""))


def numbers(text: str) -> Counter:
    text = re.sub(r"//[^\n]*", "", text)  # Rust line comments
    text = re.sub(r"--[^\n]*", "", text)  # Lean line comments
    return Counter(frac(m) for m in NUM.findall(text))


def rust_fn_body(src: str, name: str) -> str:
    start = src.index(f"fn {name}(")
    brace = src.index("{", start)
    depth = 0
    for i in range(brace, len(src)):
        if src[i] == "{":
            depth += 1
        elif src[i] == "}":
            depth -= 1
            if depth == 0:
                return src[brace : i + 1]
    raise ValueError(name)


def check(label: str, ok: bool, detail: str = "") -> None:
    print(f"  [{'PASS' if ok else 'FAIL'}] {label}{(': ' + detail) if detail and not ok else ''}")
    if not ok:
        failures.append(label)


def main() -> int:
    time_rs = (CORE / "time.rs").read_text()
    tables_rs = (CORE / "time_tables.rs").read_text()
    geom_rs = (CORE / "geom.rs").read_text()
    deltat_lean = (LEAN / "DeltaT.lean").read_text()
    lattice_lean = (LEAN / "Lattice.lean").read_text()

    print("==> SMH (2016) spline table")
    # time_tables.rs also carries the 2020 spline (ΔT model 6); the Lean model is the 2016 one
    # (model 5), so compare that table only.
    smh2016_rs = tables_rs[tables_rs.index("pub const SMH2016_SPLINE") : tables_rs.index("pub const SMH2020_SPLINE")]
    rust_rows = [
        [frac(v) for v in row.split(",")]
        for row in re.findall(r"\[(-?[\d.]+(?:,\s*-?[\d.]+){5})\]", smh2016_rs)
    ]
    lean_block = deltat_lean[deltat_lean.index("def smh2016") : deltat_lean.index("def knot0")]
    lean_rows = [
        [frac(v.strip().strip("()")) for v in row.split(",")]
        for row in re.findall(r"\(((?:\(?-?[\d.]+\)?\s*,\s*){5}\(?-?[\d.]+\)?)\)", lean_block)
    ]
    check("table has 54 rows in Rust and Lean", len(rust_rows) == 54 and len(lean_rows) == 54,
          f"rust {len(rust_rows)}, lean {len(lean_rows)}")
    check("every coefficient identical", rust_rows == lean_rows)

    # The SMH fits share one evaluator (`fit.lt_c + fit.lt_k * u * u`); the 2016 constants live
    # in SMH2016_FIT.
    fit = time_rs[time_rs.index("const SMH2016_FIT") : time_rs.index("};", time_rs.index("const SMH2016_FIT"))]
    evaluator = rust_fn_body(time_rs, "eval_smh_spline")
    check("long-term parabola constant -499.7337208 (DeltaT.lean smh_longterm_join)",
          "lt_c: -499.733_7208," in fit and "lt_k: 32.5," in fit
          and "return fit.lt_c + fit.lt_k * u * u;" in evaluator
          and "(-499.7337208 : ℚ)" in deltat_lean)

    print("==> Espenak & Meeus (2006) polynomial pieces")
    rust_em = numbers(rust_fn_body(time_rs, "eval_espenak_meeus_2006"))
    em_start = deltat_lean.index("def em :")
    em_end = deltat_lean.index("theorem em_continuous")
    lean_em_text = re.sub(r"\|\s*\d+\s*,", "|", deltat_lean[em_start:em_end])  # match-arm indices
    lean_em = numbers(lean_em_text)
    # The Rust if-chain spells the 1.0 of `1.0 - w`-style terms and integer offsets the same way;
    # compare the multisets of numeric literals (signs are carried by the surrounding operators).
    check("numeric literals identical", rust_em == lean_em,
          f"only in Rust: {sorted(map(str, (rust_em - lean_em).elements()))}, "
          f"only in Lean: {sorted(map(str, (lean_em - rust_em).elements()))}")

    print("==> Circle lattice")
    m = re.search(r"pub const CIRCLE_TICKS: u64 = ([\d_]+);", geom_rs)
    lm = re.search(r"def CIRCLE_TICKS : Nat := (\d+)", lattice_lean)
    check("CIRCLE_TICKS", bool(m and lm) and frac(m.group(1)) == frac(lm.group(1)))
    for name in ["SIGN", "DEGREE", "NAKSHATRA", "PADA", "TITHI", "KARANA"]:
        div = re.search(rf"pub const TICKS_PER_{name}: u64 = CIRCLE_TICKS / (\d+);", geom_rs)
        lv = re.search(rf"def TICKS_PER_{name} : Nat := (\d+)", lattice_lean)
        ok = bool(div and lv) and frac(m.group(1)) / int(div.group(1)) == frac(lv.group(1))
        check(f"TICKS_PER_{name}", ok)

    print("==> Calendar algorithm constants (julday / revjul)")
    jd = rust_fn_body(time_rs, "julday")
    rj = rust_fn_body(time_rs, "revjul")
    for lit in ["36525", "4716", "306001", "10000", "1524", "100"]:
        check(f"julday uses {lit}", lit in jd.replace("_", ""))
    for lit, exact in [("1867216.25", "7468865/4"), ("36524.25", "146097/4"), ("122.1", "1221/10"),
                       ("365.25", "1461/4"), ("30.6001", "306001/10000"), ("4716", "4716"),
                       ("4715", "4715"), ("1524", "1524")]:
        present = lit in rj.replace("_", "")
        check(f"revjul uses {lit} (= {exact})", present and frac(lit) == Fraction(exact))

    print("==> Sidereal time")
    era = rust_fn_body(time_rs, "earth_rotation_angle_rad")
    check("ERA constants", "0.779_057_273_264_0" in era and "0.002_737_811_911_354_48" in era)
    g82 = rust_fn_body(time_rs, "gmst_iau1982_rad")
    check("IAU 1982 GMST uses the 0h-UT1 epoch", "(jd_ut1 - 0.5).floor() + 0.5" in g82)
    check("IAU 1982 GMST constants",
          all(s in g82 for s in ["24_110.548_41", "8_640_184.812_866", "0.093_104", "6.2e-6",
                                 "1.002_737_909_350_795"]))

    print("==> IERS 2010 fundamental argument L_E (Eq. 5.44)")
    frames_rs = (CORE / "frames.rs").read_text()
    for path, text in [("time.rs", time_rs), ("frames.rs", frames_rs)]:
        check(f"{path}: L_E = 1.753470314 + 628.3075849991 t",
              "1.753_470_314 + 628.307_584_999_1 * t" in text and "1.753_470_369" not in text)

    print("==> Published precession / obliquity / argument polynomials (coefficients and signs)")
    # Expected expressions, whitespace and digit separators removed. Sources:
    #   L77  = Lieske et al. (1977), A&A 58, 1 (IAU 1976), as quoted in Capitaine et al. (2003) eq. 6-7
    #   C03  = Capitaine, Wallace & Chapront (2003), A&A 412, 567: eq. 14, 21 (IAU 2000), eq. 40 (P03)
    #   IERS = IERS Conventions (2010), ch. 5: eq. 5.40 (obliquity), 5.43 (Delaunay), 5.44 (planetary)
    #   L86  = Laskar (1986), A&A 157, 59 (obliquity), as in Meeus (1998) eq. 22.3
    norm = lambda text: re.sub(r"[\s_]", "", text)
    published = [
        ("frames.rs", "IAU 1976 zeta_A (L77)", "letzeta=t*(2306.2181+t*(0.30188+t*0.017998))"),
        ("frames.rs", "IAU 1976 z_A (L77)", "letz=t*(2306.2181+t*(1.09468+t*0.018203))"),
        ("frames.rs", "IAU 1976 theta_A (L77)", "lettheta=t*(2004.3109+t*(-0.42665-t*0.041833))"),
        ("frames.rs", "IAU 1976 eps_A (L77)", "lets=84381.448+t*(-46.8150+t*(-0.00059+t*0.001813))"),
        ("frames.rs", "IAU 2000 zeta_A (C03 eq. 21)",
         "letzeta=(((((-0.0000002*t-0.0000327)*t+0.0179663)*t+0.3019015)*t+2306.0809506)*t+2.5976176)"),
        ("frames.rs", "IAU 2000 z_A (C03 eq. 21)",
         "letz=(((((-0.0000003*t+0.000047)*t+0.0182237)*t+1.0947790)*t+2306.0803226)*t-2.5976176)"),
        ("frames.rs", "IAU 2000 theta_A (C03 eq. 21)",
         "lettheta=((((-0.0000001*t-0.0000601)*t-0.0418251)*t-0.4269353)*t+2004.1917476)*t"),
        ("frames.rs", "P03 zeta_A (C03 eq. 40)",
         "letzeta=(((((-0.0000003173*t-0.000005971)*t+0.01801828)*t+0.2988499)*t+2306.083227)*t+2.650545)"),
        ("frames.rs", "P03 z_A (C03 eq. 40)",
         "letz=(((((-0.0000002904*t-0.000028596)*t+0.01826837)*t+1.0927348)*t+2306.077181)*t-2.650545)"),
        ("frames.rs", "P03 theta_A (C03 eq. 40)",
         "lettheta=((((-0.0000001274*t-0.000007089)*t-0.04182264)*t-0.4294934)*t+2004.191903)*t"),
        ("frames.rs", "IAU 2006 eps_A (IERS eq. 5.40)",
         "lets=84381.406+t*(-46.836769+t*(-0.0001831+t*(0.00200340+t*(-5.76e-7-t*4.34e-8))))"),
        ("frames.rs", "Laskar 1986 obliquity (L86)",
         "constC:[f64;11]=[84381.448,-4680.93,-1.55,1999.25,-51.38,-249.67,-39.05,7.12,27.87,5.79,2.45,]"),
    ]
    delaunay = [  # IERS eq. 5.43 in arcsec (l' and D with the MHB2000 5-digit constants, see IERS note)
        "485868.249036+1717915923.2178*t+31.8792*t2+0.051635*t3-0.00024470*t4",
        "1287104.79305+129596581.0481*t-0.5532*t2+0.000136*t3-0.00001149*t4",
        "335779.526232+1739527262.8478*t-12.7512*t2-0.001037*t3+0.00000417*t4",
        "1072260.70369+1602961601.2090*t-6.3706*t2+0.006593*t3-0.00003169*t4",
        "450160.398036-6962890.5431*t+7.4722*t2+0.007702*t3-0.00005939*t4",
    ]
    planetary = [  # IERS eq. 5.44
        "4.402608842+2608.7903141574*t", "3.176146697+1021.3285546211*t",
        "1.753470314+628.3075849991*t", "6.203480913+334.0612426700*t",
        "0.599546497+52.9690962641*t", "0.874016757+21.3299104960*t",
        "5.481293872+7.4781598567*t", "5.311886287+3.8133035638*t",
        "(0.024381750+0.00000538691*t)*t",
    ]
    texts = {"frames.rs": norm(frames_rs), "time.rs": norm(time_rs)}
    for path, label, expr in published:
        check(f"{path}: {label}", expr in texts[path])
    for path in ["frames.rs", "time.rs"]:
        check(f"{path}: Delaunay arguments (IERS eq. 5.43)", all(e in texts[path] for e in delaunay))
        check(f"{path}: planetary arguments (IERS eq. 5.44)", all(e in texts[path] for e in planetary))

    print()
    if failures:
        print(f"DATA SYNC FAILED ({len(failures)} check(s)): {failures}", file=sys.stderr)
        return 1
    print("Lean models are in sync with the Rust core.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
