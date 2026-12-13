#!/usr/bin/env python3
"""Check Laminar One's apparent RA/Dec of date against NASA/JPL Horizons at remote epochs.

Truth: horizons_longterm_truth.json (fetch_horizons_longterm.py). Horizons uses Owen (1990)
precession outside 1799-2202 and IAU 1980 nutation. Asserts that
  * astrometric ICRF positions match (< 0.01"), isolating the frame question;
  * SEMOD_PREC_OWEN_1990 + IAU 1980 nutation matches outside 1799-2202 (< 0.2");
  * the default (SE 3.00: Owen beyond the years -200 / 4200) matches there too (< 0.2").
The ~0.06-0.12" floor is Horizons' constant EOP pole offsets, not precession.

Usage: python3 parity_bench/horizons_longterm_check.py [liblaminar_one.so] [ephe dir]
"""
import ctypes
import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIB = sys.argv[1] if len(sys.argv) > 1 else str(ROOT / "target/release/liblaminar_one.so")
EPHE = sys.argv[2] if len(sys.argv) > 2 else str(ROOT / "core/LaminarOne/ephe")
SWIEPH, J2000, NOGDEFL, NOABERR, EQUATORIAL, ICRS = 2, 32, 512, 1024, 2048, 131072

lib = ctypes.CDLL(LIB)
lib.swe_set_ephe_path(EPHE.encode())
lib.swe_calc.argtypes = [ctypes.c_double, ctypes.c_int, ctypes.c_int,
                         ctypes.POINTER(ctypes.c_double), ctypes.c_char_p]
lib.swe_set_astro_models.argtypes = [ctypes.c_char_p, ctypes.c_int]
xx, err = (ctypes.c_double * 6)(), ctypes.create_string_buffer(256)


def radec(jd, ipl, models, flags):
    lib.swe_set_astro_models(models.encode(), 0)
    if lib.swe_calc(jd, ipl, SWIEPH | EQUATORIAL | flags, xx, err) < 0:
        raise RuntimeError(err.value.decode())
    return xx[0], xx[1]


def sep(a, b):
    dra = ((a[0] - b[0] + 180) % 360 - 180) * math.cos(math.radians(b[1]))
    return math.hypot(dra, a[1] - b[1]) * 3600


CFG = {"default": "", "owen+1980": "0,10,0,1,1,0,0,0", "vondrak": "0,9,0,0,0,0,0,0"}
worst = {"astrometric": 0.0} | {k: 0.0 for k in CFG}
print(f"{'year':>6} {'body':>8} {'astrom':>7} " + " ".join(f"{k:>10}" for k in CFG))
for r in json.loads((ROOT / "parity_bench/horizons_longterm_truth.json").read_text()):
    jd, ipl = r["jd_tt"], r["ipl"]
    year = 2000 + (jd - 2451545.0) / 365.25
    a = sep(radec(jd, ipl, "", J2000 | ICRS | NOABERR | NOGDEFL), (r["ra_icrf"], r["dec_icrf"]))
    worst["astrometric"] = max(worst["astrometric"], a)
    ds = {k: sep(radec(jd, ipl, m, 0), (r["ra_app"], r["dec_app"])) for k, m in CFG.items()}
    if not 1799 <= year < 2202:
        worst["owen+1980"] = max(worst["owen+1980"], ds["owen+1980"])
        worst["vondrak"] = max(worst["vondrak"], ds["vondrak"])
    if year < -200 or year > 4200:
        worst["default"] = max(worst["default"], ds["default"])
    print(f"{year:6.0f} {r['body'][:8]:>8} {a:7.3f} " + " ".join(f"{d:10.3f}" for d in ds.values()))
print("worst (arcsec):", {k: round(v, 3) for k, v in worst.items()})
assert worst["astrometric"] < 0.01, worst
assert worst["owen+1980"] < 0.2, worst
assert worst["default"] < 0.2, worst
print("OK: Owen (1990) precession matches JPL Horizons")
