#!/usr/bin/env python3
"""Fetch live NASA/JPL Horizons ground truth (1850-2050, TT & UT) into horizons_truth.json."""

import json
import time
import urllib.parse
import urllib.request
from pathlib import Path

OUT_PATH = Path(__file__).resolve().parent / "horizons_truth.json"

EPOCHS = [
    ("1850-01-01T00:00", "2396758.5"),
    ("1900-01-01T00:00", "2415020.5"),
    ("1925-07-04T00:00", "2424335.5"),
    ("1950-01-01T00:00", "2433282.5"),
    ("1975-06-21T00:00", "2442584.5"),
    ("2000-01-01T12:00", "2451545.0"),
    ("2009-08-11T00:00", "2455054.5"),
    ("2024-04-08T18:14", "2460409.26"),
    ("2026-03-20T14:46", "2461120.115"),
    ("2026-06-21T12:00", "2461213.0"),
    ("2035-01-01T00:00", "2464328.5"),
    ("2050-01-01T00:00", "2469807.5"),
]

# Maps PARABOLA / SWE ID -> (Horizons COMMAND, label)
BODIES = [
    (0, "10", "Sun"),
    (1, "301", "Moon"),
    (2, "199", "Mercury"),
    (3, "299", "Venus"),
    (4, "4", "Mars Barycenter"),
    (5, "5", "Jupiter Barycenter"),
    (6, "6", "Saturn Barycenter"),
    (7, "7", "Uranus Barycenter"),
    (8, "8", "Neptune Barycenter"),
    (9, "9", "Pluto Barycenter"),
    (17, "1;", "Ceres"),
    (18, "2;", "Pallas"),
    (19, "3;", "Juno"),
    (20, "4;", "Vesta"),
    (15, "2060;", "Chiron"),
]


def query_horizons_batch(command: str, time_type: str, tlist_jds: list[str]) -> list[dict]:
    params = {
        "format": "json",
        "COMMAND": f"'{command}'",
        "CENTER": "'500@399'",
        "EPHEM_TYPE": "'OBSERVER'",
        "TLIST": "'" + ",".join(tlist_jds) + "'",
        "TIME_TYPE": f"'{time_type}'",
        "ANG_FORMAT": "'DEG'",
        "EXTRA_PREC": "'YES'",
        "CAL_FORMAT": "'JD'",
        "CSV_FORMAT": "'YES'",
        "QUANTITIES": "'1,2,20,31'",
    }
    url = "https://ssd.jpl.nasa.gov/api/horizons.api?" + urllib.parse.urlencode(params)
    for attempt in range(4):
        try:
            with urllib.request.urlopen(url, timeout=30) as resp:
                payload = json.loads(resp.read().decode("utf-8"))
            txt = payload["result"]
            s = txt.find("$$SOE")
            e = txt.find("$$EOE")
            if s < 0 or e < 0:
                raise RuntimeError(f"Missing SOE/EOE for {command} {time_type}: {txt[:400]}")
            rows = []
            for line in txt[s + 5 : e].strip().splitlines():
                parts = [p.strip() for p in line.split(",")]
                if len(parts) < 11:
                    continue
                rows.append(
                    {
                        "jd": float(parts[0]),
                        "ra_icrf_deg": float(parts[3]),
                        "dec_icrf_deg": float(parts[4]),
                        "ra_app_deg": float(parts[5]),
                        "dec_app_deg": float(parts[6]),
                        "dist_au": float(parts[7]),
                        "deldot_kms": float(parts[8]),
                        "obs_ec_lon_deg": float(parts[9]),
                        "obs_ec_lat_deg": float(parts[10]),
                    }
                )
            if len(rows) != len(tlist_jds):
                raise RuntimeError(f"Expected {len(tlist_jds)} rows, got {len(rows)} for {command}")
            return rows
        except Exception as exc:
            if attempt == 3:
                raise
            time.sleep(1.5 * (attempt + 1))
    raise AssertionError("unreachable")


def main() -> None:
    tlist = [jd for _, jd in EPOCHS]
    result = {
        "source": "NASA/JPL Horizons API (https://ssd.jpl.nasa.gov/api/horizons.api)",
        "ephemeris": "DE441 / JPL SBDB",
        "center": "500@399 (Geocentric)",
        "epochs": [{"label": lbl, "jd": float(jd)} for lbl, jd in EPOCHS],
        "bodies": {},
    }
    for swe_id, cmd, name in BODIES:
        print(f"Fetching {name} (swe_id={swe_id}, cmd={cmd}) [TT & UT]...", flush=True)
        tt_rows = query_horizons_batch(cmd, "TT", tlist)
        ut_rows = query_horizons_batch(cmd, "UT", tlist)
        result["bodies"][str(swe_id)] = {
            "swe_id": swe_id,
            "name": name,
            "horizons_command": cmd,
            "tt": tt_rows,
            "ut": ut_rows,
        }
    OUT_PATH.write_text(json.dumps(result, indent=2) + "\n")
    print(f"Wrote {OUT_PATH} ({OUT_PATH.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
