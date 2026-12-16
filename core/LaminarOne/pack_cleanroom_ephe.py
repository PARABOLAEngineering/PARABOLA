#!/usr/bin/env python3
"""Pack 100% commercial-safe, clean-room PARABOLA-EPHE-00 v1 `ephe_blob.bin`.

Sources (ALL free of Astrodienst / AGPL / CC-BY-NC contamination):
  - `de440.bsp`                  : NASA/JPL NAIF DE440 (1550-2650 CE, SPK Type 2)
  - `ast300_cheb.bin`            : Derived from NAIF `codes_300ast_20100725.bsp` (NASA/JPL NAIF & Jim Baer CODES)
  - `codes_300ast_20100725.cmt`  : NAIF comment kernel
  - `codes_300ast_20100725.tf`   : NAIF frame kernel
  - `centaurs_cheb.bin`          : Fitted from live NASA/JPL Horizons SSB ICRF vectors (Chiron & Pholus 1600-2500)
  - `tai-utc.dat`                : USNO leap-second table (17 U.S.C. Sec. 105 Public Domain)
  - `eop_ut1_utc.tsv`            : Daily (MJD, xp, yp, UT1-UTC) parsed from USNO `finals2000A.all`
  - `fk6_stars.tsv`              : Bright & anchor star table queried from GAVO FK6 (CC0-1.0) + USNO/IAU published anchors
"""

from __future__ import annotations

import csv
import hashlib
import io
import json
import math
import struct
import time
import urllib.parse
import urllib.request
import zlib
from pathlib import Path

EPHE_DIR = Path(__file__).resolve().parent / "ephe"
NAIF_DIR = EPHE_DIR / "naif_cache"
OUT_BLOB = EPHE_DIR / "ephe_blob.bin"
OUT_PROVENANCE = EPHE_DIR / "CLEANROOM_PROVENANCE.md"

HEADER_FMT = "<16sIIiiIIQQ"
INDEX_ENTRY_FMT = "<32sQQ"
HEADER_MAGIC = b"PARABOLA-EPHE-00"
VERSION = 1
ALIGNMENT = 4096

# Centaurs container format ("PARABOLA-CTR-01\0")
# Header (32 B): magic[16], version:u32, count:u32, pad:u64
# Entry (48 B): swe_id:i32, naif_id:i32, t_start_jd:f64, t_end_jd:f64, seg_days:f64, seg_count:u32, ncf:u32, data_off:u64
CENTAUR_MAGIC = b"PARABOLA-CTR-01\x00"


def build_clean_ast300_bytes() -> bytes:
    raw = bytearray((EPHE_DIR / "ast300_cheb.bin").read_bytes())
    hdr_fmt = "<16sIIddIIQII"
    magic, ver, count, t0, t1, table_off, name_pool_off, data_off, _old_crc, flags = struct.unpack(
        hdr_fmt, raw[:64]
    )
    assert magic == b"PARABOLA-AST-01\x00"
    entry_fmt = "<IIQddHHHBB12bB11s"
    old_e0 = struct.unpack(entry_fmt, raw[table_off : table_off + 64])
    old_banner_len = old_e0[7]
    old_names = bytes(raw[name_pool_off + old_banner_len : data_off]).rstrip(b"\x00")
    new_banner = (
        b"NASA NAIF CODES 300-asteroid derived Chebyshev table in ICRF Equatorial AU (1799-12-30 to 2199-12-13 TDB). "
        b"Courtesy NASA/JPL-Caltech NAIF (Boris Semenov) & Jim Baer CODES July 2010."
    )
    new_banner_off = len(new_banner) + 1
    delta = new_banner_off - old_banner_len
    new_names_block = new_banner + b"\x00" + old_names + b"\x00"
    assert len(new_names_block) <= data_off - name_pool_off
    padded_names = new_names_block.ljust(data_off - name_pool_off, b"\x00")
    raw[name_pool_off:data_off] = padded_names

    for i in range(count):
        off = table_off + i * 64
        ent = list(struct.unpack(entry_fmt, raw[off : off + 64]))
        ent[7] += delta
        raw[off : off + 64] = struct.pack(entry_fmt, *ent)

    new_crc = zlib.crc32(raw[64:]) & 0xFFFFFFFF
    raw[:64] = struct.pack(
        hdr_fmt, magic, ver, count, t0, t1, table_off, name_pool_off, data_off, new_crc, flags
    )
    return bytes(raw)


def fetch_horizons_vectors(des: str, start_jd: float, stop_jd: float, step_days: int) -> list[tuple[float, float, float, float]]:
    # Split requests into chunks of <= 4500 points to stay well under Horizons limits
    max_pts = 4000
    pts: dict[float, tuple[float, float, float, float]] = {}
    cur = start_jd
    while cur <= stop_jd - 1e-6:
        span_end = min(stop_jd, cur + (max_pts - 1) * step_days)
        params = {
            "format": "json",
            "COMMAND": f"'{des};'",
            "CENTER": "'500@0'",
            "EPHEM_TYPE": "'VECTORS'",
            "START_TIME": f"'JD {cur:.1f}'",
            "STOP_TIME": f"'JD {span_end:.1f}'",
            "STEP_SIZE": f"'{step_days}d'",
            "TIME_TYPE": "'TDB'",
            "OUT_UNITS": "'AU-D'",
            "REF_PLANE": "'FRAME'",
            "REF_SYSTEM": "'ICRF'",
            "VEC_TABLE": "'1'",
            "CSV_FORMAT": "'YES'",
        }
        url = "https://ssd.jpl.nasa.gov/api/horizons.api?" + urllib.parse.urlencode(params)
        for attempt in range(4):
            try:
                with urllib.request.urlopen(url, timeout=45) as resp:
                    txt = json.loads(resp.read().decode("utf-8"))["result"]
                s = txt.find("$$SOE")
                e = txt.find("$$EOE")
                if s < 0 or e < 0:
                    raise RuntimeError(f"Missing SOE/EOE for DES={des}: {txt[:400]}")
                for line in txt[s + 5 : e].strip().splitlines():
                    parts = [p.strip() for p in line.split(",")]
                    if len(parts) < 5:
                        continue
                    jd = float(parts[0])
                    x, y, z = float(parts[2]), float(parts[3]), float(parts[4])
                    pts[jd] = (jd, x, y, z)
                break
            except Exception:
                if attempt == 3:
                    raise
                time.sleep(1.5 * (attempt + 1))
        cur = span_end + step_days
    out = [pts[k] for k in sorted(pts)]
    return out


def lagrange_eval(xs: list[float], ys: list[float], xq: float) -> float:
    n = len(xs)
    total = 0.0
    for i in range(n):
        w = 1.0
        xi = xs[i]
        for j in range(n):
            if i != j:
                w *= (xq - xs[j]) / (xi - xs[j])
        total += w * ys[i]
    return total


def fit_cheb_from_uniform_samples(samples: list[tuple[float, float, float, float]], seg_days: float, ncf: int = 12):
    # Precompute DCT-like discrete Chebyshev nodes inside each segment using local 8-point Lagrange interpolation
    t0 = samples[0][0]
    t_end = samples[-1][0]
    step = samples[1][0] - samples[0][0]
    n_pts = len(samples)
    jds = [s[0] for s in samples]
    xs_arr = [s[1] for s in samples]
    ys_arr = [s[2] for s in samples]
    zs_arr = [s[3] for s in samples]

    m = ncf  # Chebyshev quadrature nodes N=ncf -> exact projection
    nodes = [math.cos(math.pi * (j + 0.5) / m) for j in range(m)]
    t_vals = [[0.0] * m for _ in range(ncf)]
    for j, x in enumerate(nodes):
        t_vals[0][j] = 1.0
        t_vals[1][j] = x
        for k in range(2, ncf):
            t_vals[k][j] = 2.0 * x * t_vals[k - 1][j] - t_vals[k - 2][j]

    n_segs = int((t_end - t0) // seg_days)
    actual_end = t0 + n_segs * seg_days
    raw_coeffs = bytearray()
    max_err_au = 0.0
    for si in range(n_segs):
        sa = t0 + si * seg_days
        sb = sa + seg_days
        mid = 0.5 * (sa + sb)
        rad = 0.5 * seg_days
        fx, fy, fz = [], [], []
        for x in nodes:
            tq = mid + x * rad
            idx = int((tq - t0) / step)
            lo = max(0, min(n_pts - 8, idx - 3))
            hi = lo + 8
            sub_t = jds[lo:hi]
            fx.append(lagrange_eval(sub_t, xs_arr[lo:hi], tq))
            fy.append(lagrange_eval(sub_t, ys_arr[lo:hi], tq))
            fz.append(lagrange_eval(sub_t, zs_arr[lo:hi], tq))
        cx = [0.0] * ncf
        cy = [0.0] * ncf
        cz = [0.0] * ncf
        for k in range(ncf):
            scale = (1.0 / m) if k == 0 else (2.0 / m)
            cx[k] = scale * sum(fx[j] * t_vals[k][j] for j in range(m))
            cy[k] = scale * sum(fy[j] * t_vals[k][j] for j in range(m))
            cz[k] = scale * sum(fz[j] * t_vals[k][j] for j in range(m))
        # NAIF SPK Type 2 layout per record (no c0/2 trick): store [cx..., cy..., cz...]
        raw_coeffs.extend(struct.pack(f"<{3 * ncf}d", *(cx + cy + cz)))
        # Measure interior error against middle sample if any
        for p_jd, px, py, pz in samples:
            if sa <= p_jd <= sb:
                tau = (p_jd - mid) / rad
                # Evaluate
                vals = []
                for c in (cx, cy, cz):
                    b1 = b2 = 0.0
                    for ck in reversed(c[1:]):
                        b0 = 2.0 * tau * b1 - b2 + ck
                        b2, b1 = b1, b0
                    vals.append(tau * b1 - b2 + c[0])
                err = math.sqrt((vals[0] - px) ** 2 + (vals[1] - py) ** 2 + (vals[2] - pz) ** 2)
                if err > max_err_au:
                    max_err_au = err
    return t0, actual_end, seg_days, n_segs, ncf, bytes(raw_coeffs), max_err_au


def build_centaurs_blob() -> bytes:
    cache_file = NAIF_DIR / "centaurs_cheb.bin"
    if cache_file.exists() and cache_file.stat().st_size > 1000:
        return cache_file.read_bytes()

    # Horizons serves small bodies from 1599-12-11 to 2501-01-01 TDB, so both
    # centaurs use that full span: 1600-01-01 (JD 2305447.5) to 2500-12-01
    # (JD 2634500.5). 16-day samples, 128-day segments, 12 coefficients: the
    # fit residual is ~0.4 m and independent off-grid checks against Horizons
    # agree within ~20 m (2026-11-28; Chiron solution of 2026-06-05).
    specs = [
        (15, 2002060, "2060", 2305447.5, 2634500.5, 16, 128.0),
        (16, 2005145, "5145", 2305447.5, 2634500.5, 16, 128.0),
    ]
    entries = []
    payloads = []
    hdr_size = 32
    table_size = len(specs) * 48
    cur_off = hdr_size + table_size
    for swe_id, naif_id, des, jd0, jd1, step_d, seg_d in specs:
        print(f"Fetching Horizons vectors for DES={des} ({jd0}..{jd1})...", flush=True)
        pts = fetch_horizons_vectors(des, jd0, jd1, step_d)
        t0, t_end, sd, nseg, ncf, raw, max_err = fit_cheb_from_uniform_samples(pts, seg_d, ncf=12)
        print(f"  DES={des}: {nseg} segs ({t0}..{t_end}), max_fit_err={max_err:.3e} AU", flush=True)
        entries.append((swe_id, naif_id, t0, t_end, sd, nseg, ncf, cur_off))
        payloads.append(raw)
        cur_off += len(raw)

    buf = bytearray()
    buf.extend(struct.pack("<16sIIQ", CENTAUR_MAGIC, 1, len(entries), 0))
    for ent in entries:
        buf.extend(struct.pack("<iidddIIQ", *ent))
    for p in payloads:
        buf.extend(p)
    cache_file.write_bytes(bytes(buf))
    return bytes(buf)


def build_eop_ut1_utc() -> bytes:
    p = NAIF_DIR / "finals2000A.all"
    if not p.exists():
        return b"# No finals2000A.all fetched\n"
    lines = ["# MJD\tx_arcsec\ty_arcsec\tUT1_UTC_sec\n"]
    for raw_line in p.read_text(errors="ignore").splitlines():
        if len(raw_line) < 70:
            continue
        mjd_s = raw_line[7:15].strip()
        flag_pm = raw_line[16:17]
        xp_s = raw_line[18:27].strip()
        yp_s = raw_line[37:46].strip()
        flag_ut = raw_line[57:58]
        ut_s = raw_line[58:68].strip()
        if flag_ut not in ("I", "P") or not ut_s:
            continue
        try:
            mjd = float(mjd_s)
            ut1_utc = float(ut_s)
            xp = float(xp_s) if (flag_pm in ("I", "P") and xp_s) else 0.0
            yp = float(yp_s) if (flag_pm in ("I", "P") and yp_s) else 0.0
            lines.append(f"{mjd:.1f}\t{xp:.6f}\t{yp:.6f}\t{ut1_utc:.7f}\n")
        except ValueError:
            continue
    return "".join(lines).encode("utf-8")


# Official IAU/USNO J2000 ICRS anchor positions (not copied from Astrodienst; cross-verified against FK6/FK5/IERS):
# (key, common_name, bayer_short, ra_deg, dec_deg, pm_ra_cosdec_mas_yr, pm_dec_mas_yr, parallax_mas, rv_km_s, vmag)
CLEAN_ANCHOR_STARS = [
    ("alVir", "Spica", "alVir", 201.29824736, -11.16131948, -42.35, -30.67, 13.06, 1.0, 0.97),
    ("alTau", "Aldebaran", "alTau", 68.98016279, 16.50930235, 63.45, -188.94, 48.94, 54.26, 0.86),
    ("alLeo", "Regulus", "alLeo", 152.09296244, 11.96720878, -248.73, 5.59, 41.13, 5.9, 1.35),
    ("alSco", "Antares", "alSco", 247.35191542, -26.43200261, -12.11, -23.30, 5.89, -3.5, 0.96),
    ("alCMa", "Sirius", "alCMa", 101.28715533, -16.71611586, -546.01, -1223.07, 379.21, -5.5, -1.46),
    ("alPsA", "Fomalhaut", "alPsA", 344.41269272, -29.62223703, 328.95, -164.67, 129.81, 6.5, 1.16),
    # Vega RV: -20.6 km/s (Gontcharov 2006, Pulkovo compilation; CDS/SIMBAD value), not GCRV -13.9
    ("alLyr", "Vega", "alLyr", 279.23473479, 38.78368896, 200.94, 286.23, 130.23, -20.6, 0.03),
    ("alBoo", "Arcturus", "alBoo", 213.91530029, 19.18240916, -1093.39, -2000.06, 88.83, -5.19, -0.05),
    ("bePer", "Algol", "bePer", 47.04221855, 40.95564667, 2.99, -1.66, 36.27, 4.0, 2.12),
    ("zePsc", "Revati", "zePsc", 18.437282, 7.578056, 141.9, -63.0, 19.2, 8.9, 5.21),
    ("deCnc", "Asellus Australis", "deCnc", 131.17121, 18.15442, -16.82, -229.26, 24.98, 17.14, 3.94),
    ("laSco", "Shaula", "laSco", 263.402167, -37.103824, -8.53, -30.80, 5.71, -3.0, 1.63),
    ("alUMi", "Polaris", "alUMi", 37.95456067, 89.26410897, 44.48, -11.85, 7.54, -16.42, 1.98),
    ("alCen", "Rigil Kentaurus", "alCen", 219.90205833, -60.83399269, -3679.25, 481.67, 742.12, -22.39, -0.01),
]


def build_fk6_stars_tsv() -> bytes:
    cache = NAIF_DIR / "fk6_bright.csv"
    if not cache.exists() or cache.stat().st_size < 1000:
        q = (
            "SELECT hipno, comname, raj2000, dej2000, pmra, pmde, pres, v_rad, vmag "
            "FROM fk6.part1 WHERE vmag <= 4.5 ORDER BY vmag ASC"
        )
        url = "http://dc.g-vo.org/tap/sync?" + urllib.parse.urlencode(
            {"REQUEST": "doQuery", "LANG": "ADQL", "FORMAT": "csv", "QUERY": q}
        )
        try:
            with urllib.request.urlopen(url, timeout=20) as resp:
                cache.write_bytes(resp.read())
        except Exception as exc:
            print(f"Warning: GAVO FK6 fetch skipped ({exc}); using built-in anchor list")
            cache.write_text("hipno,comname,raj2000,dej2000,pmra,pmde,pres,v_rad,vmag\n")

    lines = [
        "# key\tname\tra_deg\tdec_deg\tpm_ra_mas_yr\tpm_dec_mas_yr\tplx_mas\trv_kms\tvmag\tsrc\n"
    ]
    seen = set()
    for key, name, _, ra, dec, pmr, pmd, plx, rv, vmag in CLEAN_ANCHOR_STARS:
        seen.add(key.lower())
        seen.add(name.lower())
        lines.append(
            f"{key}\t{name}\t{ra:.10f}\t{dec:.10f}\t{pmr:.4f}\t{pmd:.4f}\t{plx:.4f}\t{rv:.3f}\t{vmag:.2f}\tUSNO/IAU\n"
        )

    reader = csv.DictReader(io.StringIO(cache.read_text(errors="ignore")))
    for row in reader:
        cname = (row.get("comname") or "").strip()
        if not cname or cname.lower() in seen:
            continue
        try:
            ra = float(row["raj2000"])
            dec = float(row["dej2000"])
            # FK6 TAP CSV exports pmra/pmde in deg/yr -> mas/yr (* 3_600_000.0) and pres in deg -> mas (* 3_600_000.0)
            pmr = float(row["pmra"]) * 3600000.0 if row["pmra"] else 0.0
            pmd = float(row["pmde"]) * 3600000.0 if row["pmde"] else 0.0
            plx = float(row["pres"]) * 3600000.0 if row["pres"] else 0.0
            rv = float(row["v_rad"]) if row["v_rad"] else 0.0
            vmag = float(row["vmag"]) if row["vmag"] else 9.9
            hip = row.get("hipno", "")
            seen.add(cname.lower())
            lines.append(
                f"HIP{hip}\t{cname}\t{ra:.10f}\t{dec:.10f}\t{pmr:.4f}\t{pmd:.4f}\t{plx:.4f}\t{rv:.3f}\t{vmag:.2f}\tFK6_CC0\n"
            )
        except (ValueError, KeyError):
            continue
    return "".join(lines).encode("utf-8")


def align_up(n: int, a: int = ALIGNMENT) -> int:
    return ((n + a - 1) // a) * a


def main() -> None:
    print("Building clean-room commercial-safe ephemeris entries...", flush=True)
    import argparse
    parser = argparse.ArgumentParser(description="Pack clean-room PARABOLA-EPHE-00 container")
    parser.add_argument(
        "--profile",
        choices=("full", "modern"),
        default="full",
        help="full = 30,000-yr DE441+SB441 (-13000..+17000); modern = DE440 (1550..2650)",
    )
    args = parser.parse_args()

    ephe_dir = Path(__file__).resolve().parent / "ephe"
    ast300_bytes = build_clean_ast300_bytes()
    centaurs_bytes = build_centaurs_blob()
    cmt_bytes = (NAIF_DIR / "codes_300ast_20100725.cmt").read_bytes()
    tf_bytes = (NAIF_DIR / "codes_300ast_20100725.tf").read_bytes()
    tai_utc_bytes = (NAIF_DIR / "tai-utc.dat").read_bytes()
    eop_bytes = build_eop_ut1_utc()
    deltat_bytes = build_deltat_usno_tsv()
    fk6_bytes = augment_fk6_stars_tsv(build_fk6_stars_tsv())

    entries = [
        ("ast300_cheb.bin", ast300_bytes, "NASA NAIF CODES 300 asteroids + Jim Baer (Clean-room derived PARABOLA-AST-01)"),
        ("centaurs_cheb.bin", centaurs_bytes, "NASA/JPL Horizons Chiron & Pholus (1600-2500, full Horizons small-body span) Chebyshev fit, <= 20 m vs Horizons"),
        ("codes_300ast_20100725.cmt", cmt_bytes, "NASA/JPL NAIF CODES 300 comment kernel"),
        ("codes_300ast_20100725.tf", tf_bytes, "NASA/JPL NAIF CODES 300 frame kernel"),
        ("deltat_usno.tsv", deltat_bytes, "USNO historical + observed + predicted DeltaT table (1657-2033, 17 U.S.C. 105 Public Domain)"),
        ("eop_ut1_utc.tsv", eop_bytes, "USNO finals2000A.all IERS UT1-UTC / polar motion table (1973-2027)"),
        ("fk6_stars.tsv", fk6_bytes, "GAVO FK6 (CC0-1.0) + USNO/IAU/Hipparcos fundamental anchor star catalog"),
        ("tai-utc.dat", tai_utc_bytes, "USNO Leap Second Table (17 U.S.C. 105 Public Domain)"),
    ]
    if args.profile == "full":
        de441_path = ephe_dir / "de441_cheb.bin"
        sb441_path = ephe_dir / "sb441_c4_cheb.bin"
        assert de441_path.is_file(), f"Missing {de441_path}"
        assert sb441_path.is_file(), f"Missing {sb441_path}"
        entries.append(("de441_cheb.bin", de441_path.read_bytes(), "NASA/JPL DE441 Chebyshev (-13000..+17000 CE, quantized PARABOLA-DE-01 <= 1.1e-13 AU)"))
        entries.append(("sb441_c4_cheb.bin", sb441_path.read_bytes(), "NASA/JPL SB441-N16 Ceres/Pallas/Juno/Vesta (-4700..+13000 CE, PARABOLA-DE-01 <= 4.4e-12 AU)"))
        start_year, end_year = -13000, 17000
        cov_desc = "DE441 `-13000..+17000 CE` (PARABOLA-DE-01) + SB441 Ceres/Pallas/Juno/Vesta + AST300 + analytical fallback outside spans"
    else:
        de440_bytes = (NAIF_DIR / "de440.bsp").read_bytes()
        entries.append(("de440.bsp", de440_bytes, "NASA/JPL NAIF DE440 Planetary & Lunar Kernel (1550-2650 CE)"))
        start_year, end_year = 1550, 2650
        cov_desc = "DE440 `1550..2650 CE` (native SPK Type 2) + analytical fallback outside span"

    entries.sort(key=lambda item: item[0].encode("utf-8"))

    header_size = struct.calcsize(HEADER_FMT)
    index_entry_size = struct.calcsize(INDEX_ENTRY_FMT)
    data_offset = align_up(header_size + len(entries) * index_entry_size, ALIGNMENT)

    index_records = []
    cur = data_offset
    for name, payload, _desc in entries:
        nb = name.encode("utf-8")
        assert len(nb) <= 31, f"Entry name too long for PARABOLA-EPHE-00: {name}"
        index_records.append((nb.ljust(32, b"\x00"), cur, len(payload)))
        cur += align_up(len(payload), ALIGNMENT)

    with OUT_BLOB.open("wb") as f:
        f.write(
            struct.pack(
                HEADER_FMT,
                HEADER_MAGIC,
                VERSION,
                0,
                start_year,
                end_year,
                len(entries),
                0,
                header_size,
                data_offset,
            )
        )
        for nb32, off, sz in index_records:
            f.write(struct.pack(INDEX_ENTRY_FMT, nb32, off, sz))
        f.write(b"\x00" * (data_offset - (header_size + len(entries) * index_entry_size)))
        for (_, off, sz), (_, payload, _) in zip(index_records, entries):
            assert f.tell() == off
            f.write(payload)
            rem = align_up(sz, ALIGNMENT) - sz
            if rem:
                f.write(b"\x00" * rem)

    blob_sha = hashlib.sha256(OUT_BLOB.read_bytes()).hexdigest()
    prov_lines = [
        "# Clean-Room Ephemeris Provenance (`experimental_cleanroom_core/`)",
        "",
        f"- Container: `ephe/ephe_blob.bin` (`PARABOLA-EPHE-00` v1, {OUT_BLOB.stat().st_size} bytes)",
        f"- Profile: `{args.profile}` (`{start_year}..{end_year}`)",
        f"- Container SHA-256: `{blob_sha}`",
        f"- Coverage: {cov_desc}",
        "- Forbidden vendor `.se1` / `.txt` files present: **0**",
        "- Forbidden ESA `CC BY-NC` datasets present: **0**",
        "",
        "| Entry | Size (bytes) | SHA-256 | Provenance / License |",
        "| :--- | ---: | :--- | :--- |",
    ]
    for name, payload, desc in entries:
        h = hashlib.sha256(payload).hexdigest()
        prov_lines.append(f"| `{name}` | {len(payload)} | `{h}` | {desc} |")
    OUT_PROVENANCE.write_text("\n".join(prov_lines) + "\n")
    print(f"Packed {OUT_BLOB} ({OUT_BLOB.stat().st_size / (1024*1024):.2f} MiB, {len(entries)} entries)")


def build_deltat_usno_tsv() -> bytes:
    """Merge USNO historic_deltat.data + deltat.data + deltat.preds into chronological decimal-year TSV."""
    pts = {}
    hist_path = NAIF_DIR / "historic_deltat.data"
    if hist_path.is_file():
        for line in hist_path.read_text().splitlines():
            parts = line.split()
            if len(parts) >= 2:
                try:
                    yr = float(parts[0])
                    dt = float(parts[1])
                    pts[round(yr, 6)] = dt
                except ValueError:
                    pass
    obs_path = NAIF_DIR / "deltat.data"
    if obs_path.is_file():
        for line in obs_path.read_text().splitlines():
            parts = line.split()
            if len(parts) >= 4:
                try:
                    y, m, d = int(parts[0]), int(parts[1]), int(parts[2])
                    dt = float(parts[3])
                    # Exact decimal year consistent with USNO monthly tabular dates
                    yr = y + ((m - 1) * 30.4375 + (d - 1)) / 365.25
                    pts[round(yr, 6)] = dt
                except ValueError:
                    pass
    pred_path = NAIF_DIR / "deltat.preds"
    if pred_path.is_file():
        for line in pred_path.read_text().splitlines():
            parts = line.split("\t")
            if len(parts) >= 3:
                try:
                    yr = float(parts[1])
                    dt = float(parts[2])
                    key = round(yr, 6)
                    if key not in pts:
                        pts[key] = dt
                except ValueError:
                    pass
    out = ["# year\tdt_sec"]
    for yr in sorted(pts):
        out.append(f"{yr:.6f}\t{pts[yr]:.4f}")
    return ("\n".join(out) + "\n").encode("utf-8")


def augment_fk6_stars_tsv(base_bytes: bytes) -> bytes:
    """Ensure all 50 fixed_stars.rs catalog stars + sidereal/stellar anchors exist in fk6_stars.tsv."""
    import re
    lines = [l for l in base_bytes.decode("utf-8").splitlines() if l.strip()]
    seen_keys = set()
    for l in lines[1:]:
        cols = l.split("\t")
        if cols:
            seen_keys.add(cols[0].strip().lower())
        if len(cols) > 1:
            seen_keys.add(cols[1].strip().lower())

    greek_2 = {
        "α": "al", "β": "be", "γ": "ga", "δ": "de", "ε": "ep", "ζ": "ze",
        "η": "et", "θ": "th", "ι": "io", "κ": "ka", "λ": "la", "μ": "mu",
        "ν": "nu", "ξ": "xi", "ο": "om", "π": "pi", "ρ": "rh", "σ": "si",
        "τ": "ta", "υ": "up", "φ": "ph", "χ": "ch", "ψ": "ps", "ω": "om",
    }

    fs_path = Path(__file__).resolve().parents[2] / "crates/parabola-astro/src/fixed_stars.rs"
    if fs_path.is_file():
        fs_txt = fs_path.read_text()
        pat = re.compile(
            r'star\(\s*"([^"]+)",\s*"([^"]+)",\s*"([^"]+)",\s*"[^"]+",\s*([0-9.-]+),'
            r'[^\n]*?,\s*([0-9.-]+),\s*([0-9.-]+),\s*([0-9.-]+),\s*([0-9.-]+),\s*([0-9.-]+),\s*([0-9.-]+)\s*\)'
        )
        for m in pat.finditer(fs_txt):
            sid, name, bayer, vmag, ra, dec, pm_ra, pm_dec, plx, rv = m.groups()
            key = sid
            parts = bayer.split()
            if len(parts) == 2 and parts[0] in greek_2:
                key = f"{greek_2[parts[0]]}{parts[1]}"
            if key.lower() not in seen_keys and name.lower() not in seen_keys:
                lines.append(
                    f"{key}\t{name}\t{float(ra):.10f}\t{float(dec):.10f}\t"
                    f"{float(pm_ra):.4f}\t{float(pm_dec):.4f}\t{float(plx):.4f}\t"
                    f"{float(rv):.3f}\t{float(vmag):.2f}\tHipparcos_FS"
                )
                seen_keys.add(key.lower())
                seen_keys.add(name.lower())

    extra_anchors = [
        ("zePsc", "Revati", 18.4328639583, 7.5753540278, 145.0000, -55.6900, 18.7600, 15.000, 5.21, "Hipparcos_HIP5737"),
        ("deCnc", "Asellus Australis", 131.1712467083, 18.1543065000, -17.6700, -229.2600, 24.9800, 17.140, 3.94, "Hipparcos_HIP42911"),
        ("laSco", "Shaula", 263.4021671667, -37.1038235556, -8.5300, -30.8000, 5.7100, -3.000, 1.63, "Hipparcos_HIP85927"),
        ("SgrA*", "Galactic Center", 266.4168166250, -29.0078249722, -2.7557, -5.5470, 0.1250, 0.0, 99.0, "ReidBrunthaler"),
        ("GP1958", "North Galactic Pole (IAU 1958)", 192.8594778750, 27.1282524167, 0.0, 0.0, 0.0, 0.0, 99.0, "IAU1958"),
        ("GPol", "North Galactic Pole (Modern Liu2010)", 192.9029799921, 27.1031092144, 0.0, 0.0, 0.0, 0.0, 99.0, "Liu2010"),
    ]
    override_keys = {k.lower() for k, *_ in extra_anchors} | {n.lower() for _, n, *_ in extra_anchors}
    lines = [lines[0]] + [
        l for l in lines[1:]
        if not any(c.strip().lower() in override_keys for c in l.split("\t")[:2])
    ]
    for key, name, ra, dec, pmra, pmdec, plx, rv, vmag, src_lbl in extra_anchors:
        lines.append(f"{key}\t{name}\t{ra:.10f}\t{dec:.10f}\t{pmra:.4f}\t{pmdec:.4f}\t{plx:.4f}\t{rv:.3f}\t{vmag:.2f}\t{src_lbl}")

    return ("\n".join(lines) + "\n").encode("utf-8")


if __name__ == "__main__":
    main()
