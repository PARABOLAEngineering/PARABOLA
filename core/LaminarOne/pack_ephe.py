#!/usr/bin/env python3
"""Clean-room PARABOLA-CZ-01 ephemeris packager (Apache-2.0).

Builds a compressed `ephe_blob.bin` using Pure-Rust `laminar_cz_pack` for the
requested epoch profile (`mobile`, `historical`, or `full`).
"""

import argparse
import pathlib
import subprocess
import sys


def main() -> int:
    here = pathlib.Path(__file__).resolve().parent
    manifest = here / "Cargo.toml"
    parser = argparse.ArgumentParser(
        description="Pack clean-room PARABOLA-CZ-01 ephemeris blob via laminar_cz_pack.",
    )
    parser.add_argument(
        "--ephe-dir",
        type=pathlib.Path,
        default=here / "ephe",
        help="Ephemeris directory containing de441_cheb.bin, sb441_c4_cheb.bin, ast300_cheb.bin, and ephe_blob.bin.",
    )
    parser.add_argument(
        "--profile",
        choices=["mobile", "historical", "full"],
        default="full",
        help="Epoch coverage profile: mobile (1550..2650), historical (-3000..+3000), or full (-13000..+17000).",
    )
    parser.add_argument(
        "--output",
        "--out",
        dest="output",
        type=pathlib.Path,
        default=None,
        help="Output compressed blob path (default: <ephe-dir>/ephe_blob.bin).",
    )
    parser.add_argument(
        "--write-provenance",
        action="store_true",
        help="Update EPHE_PROVENANCE.json alongside the packed blob.",
    )
    args = parser.parse_args()

    out_path = args.output if args.output is not None else (args.ephe_dir / "ephe_blob.bin")
    cmd = [
        "cargo",
        "run",
        "--release",
        "--manifest-path",
        str(manifest),
        "--bin",
        "laminar_cz_pack",
        "--",
        "--ephe-dir",
        str(args.ephe_dir),
        "--profile",
        args.profile,
        "--output",
        str(out_path),
    ]
    if args.write_provenance:
        cmd.append("--write-provenance")

    print(f"[pack_ephe.py] Running: {' '.join(cmd)}")
    proc = subprocess.run(cmd)
    return proc.returncode


if __name__ == "__main__":
    sys.exit(main())
