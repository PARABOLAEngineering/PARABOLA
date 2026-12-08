#!/usr/bin/env python3
"""Fetch NASA/JPL Horizons astrometric (ICRF) and apparent (true equator of date) RA/Dec,
TT, for remote epochs into horizons_longterm_truth.json.

Horizons (manual v4.98e) uses IAU 1976 precession for 1799-Jan-1..2202-Jan-1 and Owen (1990)
long-term precession outside it, with IAU 1980 nutation throughout: the reference for
Laminar One's SEMOD_PREC_OWEN_1990.
"""

import json
import time
import urllib.parse
import urllib.request
from pathlib import Path

OUT_PATH = Path(__file__).resolve().parent / "horizons_longterm_truth.json"

# Years (JD TT); Horizons TLIST rejects negative JDs, so nothing before -4712.
YEARS = [-4500, -3000, -2000, -1000, -500, 0, 500, 1000, 1500, 1700,
         1790, 1810, 1900, 2000, 2100, 2190, 2210, 2300, 2500, 3000, 4000, 5000, 7000, 9000]
JDS = [f"{2451545.0 + (y - 2000) * 365.25:.1f}" for y in YEARS]

BODIES = [(0, "10", "Sun"), (4, "4", "Mars Barycenter"), (5, "5", "Jupiter Barycenter"),
          (6, "6", "Saturn Barycenter")]


def query(command: str) -> list[dict]:
    params = {
        "format": "json", "COMMAND": f"'{command}'", "CENTER": "'500@399'",
        "EPHEM_TYPE": "'OBSERVER'", "TLIST": "'" + ",".join(JDS) + "'",
        "TLIST_TYPE": "'JD'", "TIME_TYPE": "'TT'", "ANG_FORMAT": "'DEG'", "EXTRA_PREC": "'YES'",
        "CAL_FORMAT": "'JD'", "CSV_FORMAT": "'YES'", "QUANTITIES": "'1,2'",
    }
    url = "https://ssd.jpl.nasa.gov/api/horizons.api?" + urllib.parse.urlencode(params)
    for attempt in range(4):
        try:
            with urllib.request.urlopen(url, timeout=60) as resp:
                txt = json.loads(resp.read().decode("utf-8"))["result"]
            s, e = txt.find("$$SOE"), txt.find("$$EOE")
            if s < 0 or e < 0:
                raise RuntimeError(f"no SOE/EOE for {command}: {txt[:600]}")
            rows = []
            for line in txt[s + 5:e].strip().splitlines():
                p = [x.strip() for x in line.split(",")]
                rows.append({"jd_tt": float(p[0]), "ra_icrf": float(p[3]), "dec_icrf": float(p[4]),
                             "ra_app": float(p[5]), "dec_app": float(p[6])})
            return rows
        except Exception as exc:  # network flakiness: retry, then surface
            if attempt == 3:
                raise
            print(f"retry {command}: {exc}")
            time.sleep(3 * (attempt + 1))
    return []


def main() -> None:
    out = []
    for ipl, cmd, label in BODIES:
        for r in query(cmd):
            out.append({"ipl": ipl, "body": label, **r})
        print(f"{label}: ok")
        time.sleep(1)
    OUT_PATH.write_text(json.dumps(out, indent=1) + "\n")
    print(f"wrote {len(out)} rows to {OUT_PATH}")


if __name__ == "__main__":
    main()
