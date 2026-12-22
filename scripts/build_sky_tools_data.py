#!/usr/bin/env python3
"""Build the ingress tables for the Department site's free sky tools (/tools/).

For each body, 1900-01-01..2100-12-31 UT: the exact instants it changes tropical sign, Lahiri
sidereal sign or IAU constellation (retrograde re-entries included). Positions come from
PARABOLA's own engine through examples/sky_ingresses.rs (actual_sky::compute_actual_sky_frame,
mean ecliptic of date; ayanamsa is the engine's Lahiri). The browser only does a binary search.

  python3 scripts/build_sky_tools_data.py        # ~3 min on 12 cores
"""
import json, subprocess, sys, datetime
from concurrent.futures import ThreadPoolExecutor
from bisect import bisect_right
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXE = ROOT / "target/release/examples/sky_ingresses"
OUT = ROOT / "deptoftheunseen-science/src/tools/data/sky-ingresses.json"
jd = lambda y: datetime.date(y, 1, 1).toordinal() + 1721424.5
J0, J1 = jd(1900), jd(2101)
BODIES = {0: "Sun", 1: "Moon", 2: "Mercury", 3: "Venus", 4: "Mars", 5: "Jupiter", 6: "Saturn", 7: "Uranus", 8: "Neptune", 9: "Pluto"}
CHUNKS = {1: 12}  # the Moon is the slow one: split it by date range

def run(task):
    bid, a, b = task
    out = subprocess.run([EXE, str(a), str(b), str(bid)], capture_output=True, text=True, check=True).stdout
    return bid, a, json.loads(out)["bodies"][BODIES[bid]]

def build():
    subprocess.run(["cargo", "build", "--release", "--example", "sky_ingresses"], cwd=ROOT, check=True)
    tasks = []
    for bid in BODIES:
        n = CHUNKS.get(bid, 1)
        edges = [J0 + (J1 - J0) * i / n for i in range(n + 1)]
        tasks += [(bid, edges[i], edges[i + 1]) for i in range(n)]
    with ThreadPoolExecutor(12) as ex:
        results = list(ex.map(run, tasks))
    bodies = {}
    for bid, a, r in sorted(results, key=lambda x: (x[0], x[1])):
        d = bodies.setdefault(BODIES[bid], {"start": r["start"], "tropical": [], "sidereal": [], "constellation": []})
        for k in ("tropical", "sidereal", "constellation"):
            d[k] += r[k]
    names = dict(l.split(None, 1) for l in (ROOT / "crates/parabola-astro/data/constellation_names.dat").read_text().splitlines() if l and not l.startswith("#"))
    names = {k: v.strip() for k, v in names.items()}
    data = {"jd0": J0, "jd1": J1, "ayanamsa": "Lahiri (PARABOLA Laminar One)", "constellations": names, "bodies": bodies}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(data, separators=(",", ":")))
    return data

def at(data, body, kind, t):
    """What the browser does: last ingress at or before t."""
    b = data["bodies"][body]
    ing = b[kind]
    i = bisect_right([x[0] for x in ing], t)
    return ing[i - 1][1] if i else b["start"][{"tropical": 0, "sidereal": 1, "constellation": 2}[kind]]

SIGNS = "Aries Taurus Gemini Cancer Leo Virgo Libra Scorpio Sagittarius Capricorn Aquarius Pisces".split()

def check(data):
    j = lambda y, m, d, h=0: datetime.date(y, m, d).toordinal() + 1721424.5 + h / 24
    t = j(1990, 12, 5, 12)
    assert SIGNS[at(data, "Sun", "tropical", t)] == "Sagittarius"
    assert at(data, "Sun", "constellation", t) == "Oph"
    t = j(2000, 3, 21, 12)
    assert SIGNS[at(data, "Sun", "tropical", t)] == "Aries"
    assert SIGNS[at(data, "Sun", "sidereal", t)] == "Pisces"
    assert at(data, "Sun", "constellation", t) == "Psc"
    # Sun is in tropical Cancer and in Gemini the day after the June solstice 2000 (Jun 21 01:48 UT)
    assert at(data, "Sun", "constellation", j(2000, 6, 22)) == "Gem"
    # Sun in Ophiuchus roughly Nov 30 - Dec 17 every year
    for y in range(1900, 2101, 25):
        assert at(data, "Sun", "constellation", j(y, 12, 5)) == "Oph", y
    # Each tropical Sun ingress is the equinox/solstice quarter: Sun enters Aries 2000-03-20 ~07:35 UT
    e = [x[0] for x in data["bodies"]["Sun"]["tropical"] if x[1] == 0 and abs(x[0] - j(2000, 3, 20, 7.6)) < 1]
    assert e and abs(e[0] - j(2000, 3, 20, 7.58)) < 0.01, e
    for n, b in data["bodies"].items():
        for k in ("tropical", "sidereal", "constellation"):
            ts = [x[0] for x in b[k]]
            assert ts == sorted(ts) and all(data["jd0"] <= x <= data["jd1"] for x in ts), (n, k)
    print("self-check ok")

if __name__ == "__main__":
    data = json.loads(OUT.read_text()) if "--check" in sys.argv else build()
    check(data)
    print(OUT, OUT.stat().st_size, "bytes", {n: [len(b[k]) for k in ("tropical", "sidereal", "constellation")] for n, b in data["bodies"].items()})
