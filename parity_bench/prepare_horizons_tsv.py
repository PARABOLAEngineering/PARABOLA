#!/usr/bin/env python3
"""Convert Horizons JSON truth datasets into flat TSV files for zero-dependency Rust parsing."""
import json
from pathlib import Path

BASE = Path("/home/lr1029/dev/parabola_ui_flutter/experimental_cleanroom_core/parity_bench")

def fmt(v):
    return "NaN" if v is None else repr(float(v))

def main():
    d1 = json.loads((BASE / "horizons_truth.json").read_text())
    rows1 = []
    # Columns: time_type \t swe_id \t name \t jd \t ra_icrf \t dec_icrf \t ra_app \t dec_app \t dist_au \t deldot_kms \t obs_ec_lon \t obs_ec_lat
    for k in sorted(d1["bodies"].keys(), key=int):
        b = d1["bodies"][k]
        swe_id = int(b["swe_id"])
        name = b["name"]
        for tt_mode in ("tt", "ut"):
            for r in b[tt_mode]:
                rows1.append("\t".join([
                    tt_mode.upper(),
                    str(swe_id),
                    name,
                    fmt(r["jd"]),
                    fmt(r.get("ra_icrf_deg")),
                    fmt(r.get("dec_icrf_deg")),
                    fmt(r.get("ra_app_deg")),
                    fmt(r.get("dec_app_deg")),
                    fmt(r.get("dist_au")),
                    fmt(r.get("deldot_kms")),
                    fmt(r.get("obs_ec_lon_deg")),
                    fmt(r.get("obs_ec_lat_deg")),
                ]))
    (BASE / "horizons_truth.tsv").write_text("\n".join(rows1) + "\n")

    d2 = json.loads((BASE / "horizons_edge_truth.json").read_text())
    rows2 = []
    # Columns: kind \t time_type \t swe_id \t name \t jd \t site \t lon \t lat \t alt_m \t ra_icrf \t dec_icrf \t ra_app \t dec_app \t dist_au \t deldot_kms \t obs_ec_lon \t obs_ec_lat
    for r in d2["geocentric_ext"]:
        rows2.append("\t".join([
            "GEO_EXT",
            r["time_type"],
            str(int(r["swe_id"])),
            r["name"],
            fmt(r["jd"]),
            "Geocenter",
            "0.0",
            "0.0",
            "0.0",
            fmt(r.get("ra_icrf_deg")),
            fmt(r.get("dec_icrf_deg")),
            fmt(r.get("ra_app_deg")),
            fmt(r.get("dec_app_deg")),
            fmt(r.get("dist_au")),
            fmt(r.get("deldot_kms")),
            fmt(r.get("obs_ec_lon_deg")),
            fmt(r.get("obs_ec_lat_deg")),
        ]))
    for r in d2["topocentric"]:
        rows2.append("\t".join([
            "TOPO",
            r["time_type"],
            str(int(r["swe_id"])),
            r["name"],
            fmt(r["jd"]),
            r["site"],
            fmt(r["lon"]),
            fmt(r["lat"]),
            fmt(r["alt_m"]),
            fmt(r.get("ra_icrf_deg")),
            fmt(r.get("dec_icrf_deg")),
            fmt(r.get("ra_app_deg")),
            fmt(r.get("dec_app_deg")),
            fmt(r.get("dist_au")),
            fmt(r.get("deldot_kms")),
            fmt(r.get("obs_ec_lon_deg")),
            fmt(r.get("obs_ec_lat_deg")),
        ]))
    (BASE / "horizons_edge_truth.tsv").write_text("\n".join(rows2) + "\n")
    print(f"Wrote {len(rows1)} rows to horizons_truth.tsv and {len(rows2)} rows to horizons_edge_truth.tsv")

if __name__ == "__main__":
    main()
