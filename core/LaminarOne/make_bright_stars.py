#!/usr/bin/env python3
"""Builds src/bright_stars.tsv, the stars the FK6 table in ephe_blob.bin does not have or names only by HIP number.

Every star to V 5.0 and every IAU-named star in Hipparcos, from public catalogues:
  positions, proper motions, parallaxes  Hipparcos, the New Reduction (van Leeuwen 2007), ESA Gaia archive TAP
  V magnitudes, HD numbers               Hipparcos main catalogue (ESA 1997), ESA Gaia archive TAP
  radial velocities                      ARIHIP (ARI Heidelberg), GAVO TAP; else Bright Star Catalogue
  Bayer/Flamsteed designations           Bright Star Catalogue, 5th ed. (Hoffleit & Warren 1991), NASA HEASARC TAP
  proper names                           IAU Catalog of Star Names (IAU WGSN, CC BY)
Positions are moved from epoch 1991.25 to J2000.0 with the proper motion.

  python3 make_bright_stars.py
"""
import csv, io, math, re, urllib.parse, urllib.request
from pathlib import Path

ESA = "https://gea.esac.esa.int/tap-server/tap/sync"
GAVO = "https://dc.g-vo.org/tap/sync"
HEASARC = "https://heasarc.gsfc.nasa.gov/xamin/vo/tap/sync"
IAU_CSN = "https://www.pas.rochester.edu/~emamajek/WGSN/IAU-CSN.txt"
VMAX = 5.0
# Letters as in the names of the swe_fixstar functions: two, except omicron and omega.
GREEK = {"alp": "al", "alf": "al", "bet": "be", "gam": "ga", "del": "de", "eps": "ep", "zet": "ze", "eta": "et",
         "the": "th", "tet": "th", "iot": "io", "kap": "ka", "lam": "la", "mu": "mu", "mu.": "mu", "nu": "nu",
         "nu.": "nu", "xi": "xi", "xi.": "xi", "ksi": "xi", "omi": "omi", "pi": "pi", "pi.": "pi", "rho": "rh",
         "sig": "si", "tau": "ta", "ups": "up", "phi": "ph", "chi": "ch", "psi": "ps", "ome": "ome"}


def get(url, data=None):
    with urllib.request.urlopen(url, data=data, timeout=120) as r:
        return r.read().decode("utf-8")


def tap(url, query, fmt="csv"):
    form = {"REQUEST": "doQuery", "LANG": "ADQL", "FORMAT": fmt, "MAXREC": "20000", "QUERY": query}
    return get(url, urllib.parse.urlencode(form).encode())


def key(letter, index, con):
    g = GREEK.get(letter.lower())
    return f"{g}{f'-{int(index)}' if index else ''}{con}" if g else ""


def main():
    main_cat = {int(r["hip"]): r for r in csv.DictReader(io.StringIO(tap(
        ESA, f"SELECT hip, vmag, hd FROM public.hipparcos WHERE vmag <= {VMAX}")))}
    rv = {int(r["hipno"]): float(r["vrad"]) for r in csv.DictReader(io.StringIO(tap(
        GAVO, "SELECT hipno, vrad FROM arihip.main WHERE mv <= 6.5 AND vrad IS NOT NULL")))}
    bsc = {}
    for line in tap(HEASARC, "SELECT alt_name, hd, radvel FROM bsc5p", "text").splitlines()[1:]:
        c = [x.strip() for x in line.split("|")]
        if len(c) == 3 and c[1].isdigit():
            bsc.setdefault(int(c[1]), (c[0], float(c[2]) if c[2] not in ("", "null") else None))

    stars = {h: [None, "", float(r["vmag"]), int(r["hd"]) if r["hd"] else 0] for h, r in main_cat.items()}
    for line in get(IAU_CSN).splitlines():
        if line[:1] in "#$" or not line.strip():
            continue
        name = line[:18].strip()
        # ID, ID(greek), Con, component, WDS, mag, band, HIP, HD
        m = re.search(r"\s([A-Za-z]{2,4}|_)(\d\d)?\s+(\S+)\s+([A-Z][A-Za-z]{2})\s+(\S+)\s+(\S+)\s+(-?[\d.]+)\s+(\S)\s+(\d+)\s+(\d+|_)\s", line[34:])
        if not m:
            continue
        hip = int(m.group(9))
        bayer = key(m.group(1), m.group(2), m.group(4))
        if bayer and m.group(5) in ("B", "C"):  # alpha Centauri B and C
            bayer += m.group(5)
        hd = int(m.group(10)) if m.group(10).isdigit() else 0
        if hip in stars and stars[hip][0]:  # two named components under one HIP number: keep the brighter, first
            continue
        stars[hip] = [name, bayer, stars[hip][2] if hip in stars else float(m.group(7)), hd]

    ids = ",".join(map(str, stars))
    hip2 = {int(r["hip"]): r for r in csv.DictReader(io.StringIO(tap(
        ESA, f"SELECT hip, ra, dec, plx, pm_ra, pm_de FROM public.hipparcos_newreduction WHERE hip IN ({ids})")))}
    out = ["# hip\tkey\tname\tra_deg\tdec_deg\tpm_ra_mas_yr\tpm_dec_mas_yr\tplx_mas\trv_kms\tvmag"]
    n_named = 0
    for hip, (name, bayer, vmag, hd) in sorted(stars.items(), key=lambda kv: (kv[1][2], kv[0])):
        r = hip2.get(hip)
        if not r:
            continue
        alt, bsc_rv = bsc.get(hd, ("", None))
        if not bayer:
            m = re.match(r"^(\d+)?\s*([A-Z][a-z]{1,2})?\.?\s*(\d)?\s*([A-Z][A-Za-z]{2})$", alt)
            if m:
                bayer = (key(m.group(2), m.group(3), m.group(4)) if m.group(2) else "") or (
                    f"{m.group(1)}{m.group(4)}" if m.group(1) else "")
        ra, dec, pmra, pmde = (float(r[k]) for k in ("ra", "dec", "pm_ra", "pm_de"))
        dec0 = dec + pmde * 8.75 / 3.6e6
        ra0 = (ra + pmra * 8.75 / 3.6e6 / math.cos(math.radians(dec))) % 360
        v = rv.get(hip, bsc_rv or 0.0)
        n_named += bool(name)
        out.append(f"{hip}\t{bayer}\t{name or ''}\t{ra0:.8f}\t{dec0:.8f}\t{pmra:.2f}\t{pmde:.2f}\t"
                   f"{max(float(r['plx']), 0):.2f}\t{v:g}\t{vmag:.2f}")
    path = Path(__file__).resolve().parent / "src" / "bright_stars.tsv"
    path.write_text("\n".join(out) + "\n", encoding="utf-8")
    print(f"{path}: {len(out) - 1} stars, {n_named} with IAU names")


if __name__ == "__main__":
    main()
