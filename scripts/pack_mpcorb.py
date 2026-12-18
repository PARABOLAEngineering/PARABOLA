#!/usr/bin/env python3
"""Compile the Minor Planet Center's MPCORB catalogue into PARABOLA's mpcorb.bin.

Input: mpcorb_extended.json.gz from
https://minorplanetcenter.net/Extended_Files/mpcorb_extended.json.gz
(IAU Minor Planet Center; every known numbered and unnumbered minor planet).

Output: a memory-mappable table read by core/LaminarOne/src/mpcorb.rs: one
48-byte record per object, sorted by key, plus a string table. Angles and
eccentricity are stored as scaled integers, which is lossless at MPCORB's
published precision (5 decimals for angles, 7 for e).

Keys: a numbered object uses its number. An object with only a provisional
designation "YYYY LLn" uses PROV_KEY_BASE + its designation code, so its body ID
(10000 + key) is stable across catalogue updates.
"""
from __future__ import annotations

import argparse
import datetime
import gzip
import json
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAGIC = b"PARABOLA-MPCORB1"
HEADER = 64
REC = struct.Struct("<Iid5IhBBII")
assert REC.size == 48
PROV_KEY_BASE = 999_990_000
HALF_MONTH = "ABCDEFGHJKLMNOPQRSTUVWXY"  # 24 letters, no I
ORDER = "ABCDEFGHJKLMNOPQRSTUVWXYZ"  # 25 letters, no I
ORBIT_TYPES = [
    "MBA", "Hungaria", "Object with perihelion distance < 1.665 AU", "Apollo", "Amor",
    "Jupiter Trojan", "Phocaea", "Distant Object", "Hilda", "Aten", "Atira",
]
PROV_RE = re.compile(r"^(\d{4}) ([A-Z])([A-Z])(\d*)$")


def provisional_code(desig: str) -> int | None:
    m = PROV_RE.match(desig)
    if not m:
        return None
    year, h, o, cyc = int(m[1]), m[2], m[3], int(m[4] or 0)
    if not (1800 <= year < 2200) or h not in HALF_MONTH or o not in ORDER or cyc >= 1000:
        return None
    return (((year - 1800) * 24 + HALF_MONTH.index(h)) * 25 + ORDER.index(o)) * 1000 + cyc


def scaled(v: float, scale: float, what: str) -> int:
    s = round(v * scale)
    if abs(s - v * scale) > 1e-3 or not (0 <= s < 2**32):
        raise ValueError(f"{what}={v} does not fit the packed precision")
    return s


def records(path: Path):
    """Streams the objects of the MPC's pretty-printed JSON array (never loads it whole).

    A raw newline cannot occur inside a JSON string, so a line that is exactly "{" or
    "}" always opens or closes an object, whatever the names contain.
    """
    buf: list[str] = []
    with gzip.open(path, "rt", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line == "{":
                buf = [line]
            elif line in ("}", "},") and buf:
                buf.append("}")
                yield json.loads("\n".join(buf))
                buf = []
            elif buf:
                buf.append(line)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("input", type=Path)
    ap.add_argument("--output", type=Path, default=ROOT / "core/LaminarOne/ephe/mpcorb.bin")
    args = ap.parse_args()

    rows, strings, skipped = [], bytearray(), {}
    string_at: dict[str, int] = {}

    def intern(s: str) -> int:
        if s not in string_at:
            b = s.encode("utf-8")[:255].decode("utf-8", "ignore").encode("utf-8")  # whole characters only
            string_at[s] = len(strings)
            strings.extend(bytes([len(b)]) + b)
        return string_at[s]

    for r in records(args.input):
        desig = r["Principal_desig"]
        if "Number" in r:
            key = int(r["Number"].strip("()"))
        else:
            code = provisional_code(desig)
            if code is None:
                skipped["unencodable designation"] = skipped.get("unencodable designation", 0) + 1
                continue
            key = PROV_KEY_BASE + code
        e = float(r["e"])
        if e >= 1.0:
            skipped["e >= 1"] = skipped.get("e >= 1", 0) + 1
            continue
        epoch = float(r["Epoch"]) - 2400000.5
        if epoch != int(epoch):
            skipped["fractional epoch"] = skipped.get("fractional epoch", 0) + 1
            continue
        h = float(r["H"]) if "H" in r else None
        flags = (1 if "NEO_flag" in r else 0) | (2 if "PHA_flag" in r else 0) | (
            4 if "One_opposition_object_flag" in r else 0)
        otype = r.get("Orbit_type", "")
        name = r.get("Name")
        rows.append((
            key, int(epoch), float(r["a"]),
            scaled(float(r["M"]), 1e5, "M"), scaled(float(r["Peri"]), 1e5, "Peri"),
            scaled(float(r["Node"]), 1e5, "Node"), scaled(float(r["i"]), 1e5, "i"),
            scaled(e, 1e7, "e"),
            round(h * 100) if h is not None else -32768,
            ORBIT_TYPES.index(otype) if otype in ORBIT_TYPES else 255,
            flags,
            intern(name) if name else 0xFFFFFFFF,
            intern(desig),
        ))

    rows.sort(key=lambda t: t[0])
    keys = [t[0] for t in rows]
    if len(set(keys)) != len(keys):
        raise SystemExit("duplicate keys")
    numbered = sum(1 for k in keys if k < PROV_KEY_BASE)
    strings_off = HEADER + len(rows) * REC.size
    today = int(datetime.date.today().strftime("%Y%m%d"))
    tmp = args.output.with_suffix(".tmp")
    with tmp.open("wb") as out:
        out.write(MAGIC + struct.pack("<IIIIQQQII", 1, len(rows), REC.size, 0, HEADER,
                                      strings_off, len(strings), numbered, today))
        for t in rows:
            out.write(REC.pack(*t))
        out.write(strings)
    tmp.replace(args.output)
    print(f"{args.output}: {len(rows)} objects ({numbered} numbered), "
          f"{args.output.stat().st_size / 1048576:.1f} MiB; skipped {skipped or 'none'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
