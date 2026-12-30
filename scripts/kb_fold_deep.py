#!/usr/bin/env python3
"""Fold deepened KB articles (kb-deepen's output folder, one JSON per article) into assets/knowledge/kb_expansions.json.
Only articles whose fact-check came back clean are taken; each keeps its "disagreements". Run scripts/kb_fold_practice.py
afterwards: the practice sections live at the end of inDepth and are re-added from their own folder.
  python3 scripts/kb_fold_deep.py <kb-deepen out dir>
  python3 scripts/kb_fold_deep.py --test
"""
import json, sys
from pathlib import Path

EXP = Path(__file__).resolve().parent.parent / "assets/knowledge/kb_expansions.json"
FIELDS = ("disambiguation", "inDepth", "ambiguities", "sources")


def fold(exp, deep):
    """exp: slug -> entry; deep: kb-deepen records. Returns slugs changed."""
    changed = []
    for d in deep:
        e = d.get("entry") or {}
        if not d.get("clean") or d.get("slug") not in exp or not str(e.get("inDepth", "")).strip(): continue
        new = {**exp[d["slug"]], **{k: e[k] for k in FIELDS if k in e}}
        if new != exp[d["slug"]]: exp[d["slug"]] = new; changed.append(d["slug"])
    return changed


def main(folder):
    exp = json.loads(EXP.read_text())
    deep = [json.loads(f.read_text()) for f in sorted(Path(folder).expanduser().glob("*.json"))]
    changed = fold(exp, deep)
    EXP.write_text(json.dumps(exp, indent=1, ensure_ascii=False))
    print(f"{len(deep)} deepened, {sum(1 for d in deep if d.get('clean'))} clean; {len(changed)} articles updated")


if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        exp = {"kb://a": {"inDepth": "old", "sources": ["X"], "disagreements": [{"x": 1}]}, "kb://b": {"inDepth": "keep"}}
        deep = [{"slug": "kb://a", "clean": True, "entry": {"inDepth": "new", "sources": ["Y"]}},
                {"slug": "kb://b", "clean": False, "entry": {"inDepth": "unchecked"}}, {"slug": "kb://c", "clean": True, "entry": {"inDepth": "z"}}]
        assert fold(exp, deep) == ["kb://a"] and exp["kb://a"] == {"inDepth": "new", "sources": ["Y"], "disagreements": [{"x": 1}]} and exp["kb://b"]["inDepth"] == "keep"
        print("ok"); sys.exit()
    main(sys.argv[1])
