#!/usr/bin/env python3
"""Fetch and verify NASA/JPL NAIF 300-asteroid SPICE ephemeris inputs.

Copyright (C) 2026 PARABOLA Contributors
Licensed under the Apache License, Version 2.0 (Apache-2.0).

Downloads:
  - codes_300ast_20100725.bsp (59 MiB, DAF/SPK Type 13, 1799-12-30 to 2199-12-13)
  - codes_300ast_20100725.cmt (13 KiB, NAIF comment / orbit provenance notes)
  - codes_300ast_20100725.tf  (25 KiB, NAIF frame kernel + 300 asteroid ID/name map)

No non-free CSPICE library is used or linked. The converter into PARABOLA's
derived `ast300_cheb.bin` is not yet in this repository; see
docs/REBUILDING_EPHEMERIS.md. scripts/fetch_ephemeris_sources.sh fetches these
files together with DE441 and SB441.
"""

from __future__ import annotations

import argparse
import hashlib
import shutil
import sys
import urllib.request
from pathlib import Path

BASE_URL = "https://naif.jpl.nasa.gov/pub/naif/generic_kernels/spk/asteroids"
FILES = (
    "codes_300ast_20100725.bsp",
    "codes_300ast_20100725.cmt",
    "codes_300ast_20100725.tf",
)

ROOT_DIR = Path(__file__).resolve().parent.parent
EPHE_DIR = ROOT_DIR / "core" / "LaminarOne" / "ephe"
CACHE_DIR = EPHE_DIR / "naif_cache"
CHECKSUMS_FILE = EPHE_DIR / "NAIF_CHECKSUMS.sha256"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(1024 * 1024):
            h.update(chunk)
    return h.hexdigest()


def parse_checksums(path: Path) -> dict[str, str]:
    result: dict[str, str] = {}
    if not path.is_file():
        return result
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) >= 2:
            result[parts[1]] = parts[0].lower()
    return result


def write_checksums(path: Path, digests: dict[str, str]) -> None:
    lines = [
        "# Pinned SHA-256 checksums for NASA/JPL NAIF 300-asteroid SPICE files",
        "# Upstream: https://naif.jpl.nasa.gov/pub/naif/generic_kernels/spk/asteroids/",
    ]
    for name in FILES:
        if name in digests:
            lines.append(f"{digests[name]}  {name}")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def download_file(url: str, dest: Path) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_name(f".{dest.name}.part")
    print(f"Downloading {url} -> {dest} ...")
    req = urllib.request.Request(url, headers={"User-Agent": "PARABOLA-Fetch-NAIF/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=120) as resp, open(tmp, "wb") as out:
            shutil.copyfileobj(resp, out, length=1024 * 1024)
        tmp.replace(dest)
    finally:
        if tmp.exists():
            tmp.unlink()


def ensure_naif_files(
    cache_dir: Path = CACHE_DIR,
    checksums_file: Path = CHECKSUMS_FILE,
    ephe_dir: Path = EPHE_DIR,
    verify_only: bool = False,
) -> dict[str, Path]:
    cache_dir.mkdir(parents=True, exist_ok=True)
    expected = parse_checksums(checksums_file)
    paths: dict[str, Path] = {}
    computed: dict[str, str] = {}

    for name in FILES:
        target = cache_dir / name
        if not target.is_file():
            if verify_only:
                raise SystemExit(f"Missing NAIF file: {target}")
            download_file(f"{BASE_URL}/{name}", target)

        digest = sha256_file(target)
        if name in expected and expected[name] != digest:
            if verify_only:
                raise SystemExit(
                    f"SHA-256 mismatch for {name}: expected {expected[name]}, got {digest}"
                )
            print(f"Checksum mismatch on cached {name}; re-downloading...")
            download_file(f"{BASE_URL}/{name}", target)
            digest = sha256_file(target)
            if expected[name] != digest:
                raise SystemExit(
                    f"SHA-256 mismatch after re-download for {name}: expected {expected[name]}, got {digest}"
                )

        computed[name] = digest
        paths[name] = target
        print(f"  [OK] {name}: {digest} ({target.stat().st_size:,} bytes)")

    if not expected:
        write_checksums(checksums_file, computed)
        print(f"Pinned SHA-256 checksums to {checksums_file}")

    # Copy small ASCII metadata kernels (.cmt, .tf) into ephe_dir for packaging & attribution.
    for meta_name in ("codes_300ast_20100725.cmt", "codes_300ast_20100725.tf"):
        meta_dst = ephe_dir / meta_name
        shutil.copyfile(paths[meta_name], meta_dst)

    return paths


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Fetch and SHA-256 verify NASA/JPL NAIF 300-asteroid files."
    )
    parser.add_argument(
        "--verify-only",
        action="store_true",
        help="Verify already-cached NAIF files against NAIF_CHECKSUMS.sha256 without downloading.",
    )
    args = parser.parse_args()
    ensure_naif_files(verify_only=args.verify_only)


if __name__ == "__main__":
    main()
