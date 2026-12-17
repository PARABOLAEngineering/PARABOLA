#!/usr/bin/env python3
"""Fold lib/l10n/fragments/<area>.en.json and <area>.es.json into app_en.arb and
app_es.arb, check them, and (with --gen) run `flutter gen-l10n`.

Several people (or agents) can add strings at once: each owns one fragment pair,
and this script is the only writer of the ARB files, under a lock. Fragments use
ARB syntax, including "@key" metadata with placeholders.
"""
import fcntl, json, re, subprocess, sys
from collections import OrderedDict
from pathlib import Path

UI = Path(__file__).resolve().parent.parent / "flutter_ui"
L10N = UI / "lib" / "l10n"
FRAG = L10N / "fragments"
KEY = re.compile(r"^[a-z][A-Za-z0-9]*$")
# "{name}" or "{name, plural …": plural branches like "=1{1 card}" are not arguments.
PH = re.compile(r"\{([A-Za-z_]\w*)\s*[,}]")

def load(p):
    return json.loads(p.read_text(encoding="utf-8"), object_pairs_hook=OrderedDict)

def placeholders(msg):
    # Top-level ICU argument names only ("{count, plural, …}" → count).
    return {m for m in PH.findall(msg)} if isinstance(msg, str) else set()

def main():
    errors = []
    with open(L10N / ".merge.lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        en, es = load(L10N / "app_en.arb"), load(L10N / "app_es.arb")
        owner = {}
        for fe in sorted(FRAG.glob("*.en.json")):
            area = fe.name[: -len(".en.json")]
            fs = FRAG / f"{area}.es.json"
            fen = load(fe)
            fes = load(fs) if fs.exists() else OrderedDict()
            for k, v in fen.items():
                if k.startswith("@"):
                    en[k] = v
                    continue
                if not KEY.match(k):
                    errors.append(f"{fe.name}: key '{k}' must be lowerCamelCase")
                    continue
                if k in owner and owner[k] != area:
                    errors.append(f"{fe.name}: key '{k}' is also defined by {owner[k]}.en.json")
                    continue
                owner[k] = area
                en[k] = v
                if k not in fes:
                    errors.append(f"{fs.name}: missing Spanish for '{k}'")
                    continue
                # Declared placeholders are authoritative: select/plural branch text ("{retrograde}") is not one.
                declared = set(fen.get('@' + k, {}).get('placeholders', {})) if isinstance(fen.get('@' + k), dict) else set()
                want = declared or placeholders(v)
                got = placeholders(fes[k]) & want if declared else placeholders(fes[k])
                if got != want:
                    errors.append(f"{fs.name}: '{k}' placeholders {sorted(got)} != English {sorted(want)}")
                es[k] = fes[k]
            for k in fes:
                if not k.startswith("@") and k not in fen:
                    errors.append(f"{fs.name}: '{k}' has no English in {fe.name}")
        # Without metadata gen-l10n sorts a message's arguments by name, so callers
        # that follow the sentence would pass them swapped. Declare sentence order.
        for k in [k for k in en if not k.startswith("@")]:
            order = list(OrderedDict.fromkeys(PH.findall(en[k])))
            meta = en.get("@" + k) or OrderedDict()
            if order != sorted(order) and not meta.get("placeholders"):
                en["@" + k] = OrderedDict(meta, placeholders=OrderedDict((p, {}) for p in order))
        if errors:
            print("\n".join(errors), file=sys.stderr)
            sys.exit(1)
        for name, data in (("app_en.arb", en), ("app_es.arb", es)):
            (L10N / name).write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"merged {len(owner)} fragment keys from {len(set(owner.values()))} areas")
        if "--gen" in sys.argv:
            r = subprocess.run(["flutter", "gen-l10n"], cwd=UI, capture_output=True, text=True)
            # Other locales fall back to English for new keys; only real errors matter.
            if r.returncode != 0:
                print(r.stdout + r.stderr, file=sys.stderr)
                sys.exit(r.returncode)
            print("gen-l10n ok")

if __name__ == "__main__":
    main()
