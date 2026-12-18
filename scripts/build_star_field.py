#!/usr/bin/env python3
"""Build flutter_ui/assets/planetarium/stars.dat from the Yale Bright Star Catalogue.

Source: the Bright Star Catalogue, 5th Revised Ed. (Hoffleit & Warren 1991),
http://tdc-www.harvard.edu/catalogs/bsc5.dat.gz (also CDS V/50).

Output: one 16-byte record per star brighter than magnitude 6.5, brightest
first: right ascension and declination (J2000, degrees), V magnitude and B-V
colour, as little-endian float32. A star without a B-V gets 0.6, a Sun-like
white. `star_field.dart` reads it.

    scripts/build_star_field.py [bsc5.dat.gz]   # downloads it when not given
    scripts/build_star_field.py --check [...]   # compare with the committed file
"""
import argparse
import gzip
import hashlib
import struct
import sys
import urllib.request
from pathlib import Path

URL = "http://tdc-www.harvard.edu/catalogs/bsc5.dat.gz"
SHA256 = "0471ced07fc241e625613baa689b2fa5f4b59fd733f731003e57d2d436036cdb"
OUT = Path(__file__).resolve().parent.parent / "flutter_ui/assets/planetarium/stars.dat"
MAG_LIMIT = 6.5
NO_COLOUR = 0.6


def stars(lines):
    """(ra, dec, v, b-v) for every star with a position and a magnitude."""
    for line in lines:
        line = line.ljust(114)
        if not line[75:77].strip() or not line[102:107].strip():
            continue  # novae and other entries without a J2000 position
        ra = (int(line[75:77]) + int(line[77:79]) / 60 + float(line[79:83]) / 3600) * 15
        dec = int(line[84:86]) + int(line[86:88]) / 60 + int(line[88:90]) / 3600
        if line[83] == "-":
            dec = -dec
        bv = line[109:114].strip()
        yield ra, dec, float(line[102:107]), float(bv) if bv else NO_COLOUR


def build(raw: bytes) -> bytes:
    lines = gzip.decompress(raw).decode("latin-1").splitlines()
    bright = sorted((s for s in stars(lines) if s[2] <= MAG_LIMIT), key=lambda s: s[2])
    return b"".join(struct.pack("<4f", *s) for s in bright)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("source", nargs="?", help="bsc5.dat.gz; downloaded when omitted")
    ap.add_argument("--check", action="store_true", help="only compare with the committed file")
    a = ap.parse_args()
    raw = Path(a.source).read_bytes() if a.source else urllib.request.urlopen(URL, timeout=60).read()
    if hashlib.sha256(raw).hexdigest() != SHA256:
        sys.exit("bsc5.dat.gz differs from the copy this file was built from; check it, then update SHA256")
    data = build(raw)
    if a.check:
        same = OUT.read_bytes() == data
        print(f"{OUT.name}: {'matches' if same else 'DIFFERS from'} the catalogue ({len(data) // 16} stars)")
        sys.exit(0 if same else 1)
    OUT.write_bytes(data)
    print(f"wrote {len(data) // 16} stars to {OUT}")


if __name__ == "__main__":
    main()
