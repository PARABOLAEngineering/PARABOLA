#!/usr/bin/env python3
"""Check src/ and crates/*/src against tools/layers/layers.toml.

Reports (1) uses of a higher layer, (2) module cycles, (3) modules missing from
the map. Exit 1 if any. `--summary` prints counts only.
*_cli modules belong to the app layer automatically.
"""
import glob, os, re, sys, tomllib
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "src")

def modules():
    out = {}
    for src in [SRC] + glob.glob(os.path.join(ROOT, "crates/*/src")):
        for f in glob.glob(os.path.join(src, "*.rs")):
            n = os.path.basename(f)[:-3]
            if n not in ("lib", "main", "build", "asteroids_table"):
                out.setdefault(n, []).append(f)
        for d in glob.glob(os.path.join(src, "*/")):
            n = os.path.basename(d.rstrip("/"))
            if n != "bin":
                out.setdefault(n, []).extend(glob.glob(d + "**/*.rs", recursive=True))
    return out

def strip_comments(t):
    t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
    return re.sub(r"//[^\n]*", "", t)

def main():
    cfg = tomllib.load(open(os.path.join(ROOT, "tools/layers/layers.toml"), "rb"))["layers"]
    order = list(cfg)
    layer = {m: i for i, name in enumerate(order) for m in cfg[name]}
    mods = modules()
    for m in mods:
        if m.endswith("_cli"):
            layer.setdefault(m, order.index("app"))
    edges = defaultdict(int)
    for m, fs in mods.items():
        text = strip_comments("".join(open(f, encoding="utf-8").read() for f in fs))
        for d in re.findall(r"crate::(\w+)", text):
            if d != m and d in mods:
                edges[(m, d)] += 1
    missing = sorted(m for m in mods if m not in layer)
    up = sorted(((w, a, b) for (a, b), w in edges.items()
                 if a in layer and b in layer and layer[b] > layer[a]), reverse=True)
    # cycles: strongly connected components with more than one module
    adj = defaultdict(list)
    for (a, b) in edges:
        adj[a].append(b)
    index, low, stack, on, sccs, c = {}, {}, [], set(), [], [0]
    sys.setrecursionlimit(10000)
    def visit(v):
        index[v] = low[v] = c[0]; c[0] += 1; stack.append(v); on.add(v)
        for w in adj[v]:
            if w not in index:
                visit(w); low[v] = min(low[v], low[w])
            elif w in on:
                low[v] = min(low[v], index[w])
        if low[v] == index[v]:
            comp = []
            while True:
                w = stack.pop(); on.discard(w); comp.append(w)
                if w == v:
                    break
            if len(comp) > 1:
                sccs.append(sorted(comp))
    for v in mods:
        if v not in index:
            visit(v)
    largest = max((len(s) for s in sccs), default=0)
    print(f"upward uses: {len(up)} edges / {sum(w for w, _, _ in up)} refs; "
          f"cycles: {len(sccs)} (largest {largest} modules); unmapped: {len(missing)}")
    if "--summary" not in sys.argv:
        for w, a, b in up:
            print(f"  UP    {w:3d} {a} ({order[layer[a]]}) -> {b} ({order[layer[b]]})")
        for s in sccs:
            print(f"  CYCLE {len(s)}: {' '.join(s)}")
        for m in missing:
            print(f"  UNMAPPED {m}")
    sys.exit(1 if (up or sccs or missing) else 0)

if __name__ == "__main__":
    main()
