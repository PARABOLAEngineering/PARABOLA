#!/usr/bin/env python3
"""Split a packed PARABOLA ephemeris blob (or another data file, such as the
gzipped MPCORB asteroid catalogue) into GitHub-friendly parts named after it.

The runtime and every build script still expect one contiguous
`ephe_blob.bin`; this script only changes how that file is *hosted*. Fetch it
back with `scripts/fetch_ephemeris_blob.sh`, which verifies every part and the
reassembled SHA-256.

The division count is the smallest number that is both at least
`--min-parts` (10) and keeps every part under `--max-part-size` (20 MiB by
default). For the current 123.6 MiB full blob that is 10 parts of about
12.4 MiB each — comfortably below GitHub's 100 MB per-file limit.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_INPUT = ROOT / "core" / "LaminarOne" / "ephe" / "ephe_blob.bin"
DEFAULT_OUTPUT = ROOT / "core" / "LaminarOne" / "ephe" / "shards"
FORMAT = "parabola-ephe-shards-v1"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def profile_from_pin() -> str:
    try:
        for line in (ROOT / "core" / "LaminarOne" / "ephe" / "EPHE_SOURCE").read_text().splitlines():
            if line.startswith("profile="):
                return line.split("=", 1)[1].strip() or "full"
    except Exception:
        pass
    return "full"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", type=Path, default=DEFAULT_INPUT)
    parser.add_argument("--output-dir", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--parts", type=int, default=0, help="Force an exact count.")
    parser.add_argument(
        "--min-parts",
        type=int,
        default=10,
        help="Never emit fewer than this many parts (default: 10).",
    )
    parser.add_argument(
        "--max-part-size",
        type=int,
        default=20 * 1024 * 1024,
        help="Target ceiling per part in bytes (default: 20 MiB).",
    )
    parser.add_argument("--profile", default="", help="Epoch profile label.")
    parser.add_argument("--verify", action="store_true", help="Reassemble and verify the SHA.")
    args = parser.parse_args()

    if not args.input.is_file():
        parser.error(f"input blob not found: {args.input}")
    total = args.input.stat().st_size
    if total < 56:
        parser.error("input is smaller than the 56-byte PARABOLA-EPHE header")
    if args.parts < 0 or args.min_parts < 1 or args.max_part_size < 1:
        parser.error("invalid part count or size")
    if args.parts and args.parts < args.min_parts:
        parser.error(
            f"--parts {args.parts} would fall below the required minimum of "
            f"{args.min_parts} shards"
        )

    if args.parts:
        count = args.parts
    else:
        count = max(args.min_parts, -(-total // args.max_part_size))
    count = max(1, count)

    # Refuse a plan that makes any part larger than the requested ceiling.
    part_size = -(-total // count)
    if part_size > args.max_part_size and not args.parts:
        parser.error(
            f"{count} parts would be {part_size} bytes each, above the "
            f"{args.max_part_size}-byte ceiling"
        )

    profile = args.profile.strip() or profile_from_pin()
    output = args.output_dir
    tmp = output.with_name(output.name + ".tmp")
    if output.is_symlink() or tmp.is_symlink():
        parser.error(f"refusing to replace a symlink: {output} or {tmp}")
    if tmp.exists():
        shutil.rmtree(tmp)
    tmp.mkdir(parents=True, exist_ok=False)

    width = max(3, len(str(count)))
    part_records = []
    whole_sha = hashlib.sha256()
    offset = 0
    with args.input.open("rb") as src:
        for i in range(1, count + 1):
            name = f"{args.input.name}.part-{i:0{width}d}"
            path = tmp / name
            target = min(part_size, total - offset)
            part_hash = hashlib.sha256()
            with path.open("wb") as dst:
                remaining = target
                while remaining > 0:
                    chunk = src.read(min(1024 * 1024, remaining))
                    if not chunk:
                        break
                    remaining -= len(chunk)
                    part_hash.update(chunk)
                    whole_sha.update(chunk)
                    dst.write(chunk)
            actual = path.stat().st_size
            if actual != target:
                parser.error(f"short write for {name}: {actual} != {target}")
            part_records.append(
                {
                    "name": name,
                    "bytes": actual,
                    "sha256": part_hash.hexdigest(),
                }
            )
            offset += actual

    if offset != total:
        parser.error(f"wrote {offset} bytes, expected {total}")

    manifest = {
        "format": FORMAT,
        "profile": profile,
        "sourceName": args.input.name,
        "totalBytes": total,
        "sha256": whole_sha.hexdigest(),
        "partCount": count,
        "partSize": part_size,
        "parts": part_records,
    }
    manifest_name = args.input.name.split(".")[0] + ".parts.json"
    (tmp / manifest_name).write_text(json.dumps(manifest, indent=2) + "\n")

    if args.verify:
        h = hashlib.sha256()
        for rec in part_records:
            with (tmp / rec["name"]).open("rb") as f:
                for chunk in iter(lambda: f.read(1024 * 1024), b""):
                    h.update(chunk)
        if h.hexdigest() != whole_sha.hexdigest():
            parser.error("verification failed: reassembled SHA mismatch")

    if output.is_symlink():
        parser.error(f"refusing to replace a symlink: {output}")
    if output.exists():
        shutil.rmtree(output)
    tmp.rename(output)

    print(f"==> Sharded {args.input} ({total} bytes, profile {profile})")
    print(f"    {count} parts of up to {part_size} bytes -> {output}")
    print(f"    manifest: {output / manifest_name}")
    print(f"    sha256:   {whole_sha.hexdigest()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
