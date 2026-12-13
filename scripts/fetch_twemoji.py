#!/usr/bin/env python3
"""Vendor the Twemoji SVGs for every emoji PARABOLA draws, so emoji look the
same on every platform (system emoji fonts stay the fallback).

Scans the Dart sources below for emoji string literals, downloads each SVG from
the pinned upstream Twemoji release (the set allsvgicons.com lists under
CC-BY 4.0), and writes flutter_ui/assets/twemoji/<codepoints>.svg plus a
manifest. Rerun after adding an emoji to any scanned file.
"""
import json
import pathlib
import re
import sys
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "flutter_ui/assets/twemoji"
VERSION = "15.1.0"
BASE = f"https://cdn.jsdelivr.net/gh/jdecked/twemoji@{VERSION}"
SOURCES = [
    "flutter_ui/lib/chart/glyph_emoji_pack.dart",
    "flutter_ui/lib/planetarium/vector_planetarium_renderer.dart",
]
LITERAL = re.compile(r"'([^'\\\n]+)'")


def is_emoji(s):
    cps = [ord(c) for c in s]
    # The zodiac signs are drawn as classic AstroSymbols glyphs, never as emoji.
    if any(0x2648 <= cp <= 0x2653 for cp in cps):
        return False
    return any(cp >= 0x2190 for cp in cps) and all(
        cp >= 0x2190 or cp in (0x200D, 0xFE0F) or 0x30 <= cp <= 0x39 for cp in cps
    ) and len(s) <= 8


def twemoji_name(emoji):
    # Twemoji's own rule: FE0F is dropped unless the sequence contains a ZWJ.
    cps = [ord(c) for c in emoji]
    if 0x200D not in cps:
        cps = [c for c in cps if c != 0xFE0F]
    return "-".join(f"{c:x}" for c in cps)


def fetch(url):
    with urllib.request.urlopen(url, timeout=30) as r:
        if r.status != 200:
            raise RuntimeError(f"{url}: HTTP {r.status}")
        return r.read()


def main():
    emoji = sorted({m for f in SOURCES for m in LITERAL.findall((ROOT / f).read_text()) if is_emoji(m)})
    OUT.mkdir(parents=True, exist_ok=True)
    manifest = {}
    for e in emoji:
        name = twemoji_name(e)
        body = fetch(f"{BASE}/assets/svg/{name}.svg")
        if not body.lstrip().startswith(b"<svg"):
            sys.exit(f"{e} ({name}): not an SVG")
        (OUT / f"{name}.svg").write_bytes(body)
        manifest[e] = f"{name}.svg"
    (OUT / "LICENSE-GRAPHICS.txt").write_bytes(fetch(f"{BASE}/LICENSE-GRAPHICS"))
    (OUT / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=1, sort_keys=True) + "\n")
    print(f"{len(manifest)} Twemoji v{VERSION} SVGs in {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
