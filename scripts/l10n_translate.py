#!/usr/bin/env python3
"""Fill the app's untranslated strings: every app_en.arb message missing from app_<locale>.arb is translated by an
OpenAI-compatible model (default: Nemotron on NVIDIA's API, key read from ~/.config/opencode/opencode.json), checked, and
written to that locale's ARB. Safe to stop and rerun: only missing keys are asked for. Strings that fail the checks stay
missing, so the app shows English for them. Run `python3 scripts/l10n_merge.py --gen` afterwards.
  python3 scripts/l10n_translate.py [locale ...]     default: every locale but en and es
  python3 scripts/l10n_translate.py --test
"""
import concurrent.futures as cf, json, os, re, sys, threading, time, urllib.error, urllib.request
from collections import OrderedDict
from pathlib import Path

L10N = Path(__file__).resolve().parent.parent / "flutter_ui/lib/l10n"
URL = os.environ.get("L10N_URL", "https://integrate.api.nvidia.com/v1/chat/completions")
MODEL = os.environ.get("L10N_MODEL", "nvidia/nemotron-3.5-super-vl-120b-a12b")
LANG = {"ar": "Arabic", "bn": "Bengali", "el": "Greek", "fr": "French", "hi": "Hindi", "ja": "Japanese", "ko": "Korean",
        "mr": "Marathi", "pt": "European Portuguese", "pt_BR": "Brazilian Portuguese", "ru": "Russian", "ta": "Tamil",
        "zh": "Simplified Chinese", "zh_Hant": "Traditional Chinese (Taiwan)"}
COPY = {"zh_Hans": "zh"}          # same language as another pack: copied, not asked again
PH = re.compile(r"(?<![A-Za-z0-9_=])\{([A-Za-z_]\w*)\s*[,}]")    # a case body like other{direct} is not a placeholder
PROMPT = """Translate these user-interface strings of PARABOLA, an astrology and astronomy app, from English into {lang}.
Rules:
- Return ONLY a JSON object mapping each key to its translation; same keys, nothing else.
- Short, natural UI wording as a native {lang} app would use: buttons and toggles stay short; no added politeness or punctuation.
- Use the standard {lang} astrology and astronomy terms (signs, planets, houses, aspects, nakshatras, lunar mansions...).
- Keep unchanged: the name PARABOLA, other product names, astrological glyphs and emoji, URLs, numbers, and "\\n".
- ICU syntax: keep every {{placeholder}} exactly; in {{x, plural, ...}} and {{x, select, ...}} keep the variable, the keyword and
  every case name (=0, one, other, male...), and translate only the text inside the case braces. For plural you may add
  the categories {lang} needs (few, many, two, zero) but keep "other".
- "description" is context for you; do not translate it into the output.
STRINGS:
"""


def key():
    t = (Path.home() / ".config/opencode/opencode.json").read_text()
    m = re.search(r'integrate\.api\.nvidia\.com/v1"\s*,\s*"apiKey"\s*:\s*"([^"]+)"', t) or re.search(r'"nvidia"[\s\S]*?"apiKey"\s*:\s*"([^"]+)"', t)
    return os.environ.get("L10N_KEY") or m.group(1)


def cases(msg):
    """Case names of each plural/select argument: {("count", "plural"): {"=1", "other"}}."""
    out = {}
    for m in re.finditer(r"\{(\w+)\s*,\s*(plural|select)\s*,", msg):
        depth, buf, names = 1, "", set()
        for c in msg[m.end():]:
            if c == "{":
                if depth == 1 and buf.split(): names.add(buf.split()[-1])
                depth += 1; buf = ""
            elif c == "}":
                depth -= 1
                if depth == 0: break
            elif depth == 1: buf += c
        out[(m.group(1), m.group(2))] = names
    return out


def valid(en, tr):
    if not isinstance(tr, str) or not tr.strip() or tr.count("{") != tr.count("}"): return False
    if set(PH.findall(en)) != set(PH.findall(tr)): return False
    ce, ct = cases(en), cases(tr)
    if set(ce) != set(ct): return False
    for (var, kind), names in ce.items():
        got = ct[(var, kind)]
        if kind == "select" and names != got: return False
        if kind == "plural" and ("other" not in got or not {n for n in names if n.startswith("=")} <= got): return False
    return True


def ask(lang, batch, k):
    body = json.dumps({n: {"text": t, **({"description": d} if d else {})} for n, (t, d) in batch.items()}, ensure_ascii=False, indent=0)
    data = json.dumps({"model": MODEL, "temperature": 0.2, "max_tokens": 16000, "chat_template_kwargs": {"enable_thinking": False},
                       "messages": [{"role": "system", "content": "/no_think"}, {"role": "user", "content": PROMPT.format(lang=lang) + body}]}).encode()
    for a in range(6):
        try:
            r = json.load(urllib.request.urlopen(urllib.request.Request(URL, data=data, headers={"Authorization": "Bearer " + k, "Content-Type": "application/json"}), timeout=600))
            txt = r["choices"][0]["message"].get("content") or ""
            m = re.search(r"\{.*\}", txt, re.S)
            return json.loads(m.group(0)) if m else {}
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503, 504): time.sleep(20 * (a + 1)); continue
            raise
        except (json.JSONDecodeError, TimeoutError, urllib.error.URLError): time.sleep(5)
    return {}


def load(p): return json.loads(p.read_text(encoding="utf-8"), object_pairs_hook=OrderedDict)


def save(p, pack, en):
    ordered = OrderedDict((k, pack[k]) for k in pack if k.startswith("@@"))
    ordered.update((k, pack[k]) for k in en if k in pack and not k.startswith("@"))       # app_en order
    ordered.update((k, v) for k, v in pack.items() if k not in ordered)
    t = p.with_suffix(".tmp"); t.write_text(json.dumps(ordered, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"); os.replace(t, p)


def translate(loc, en, k):
    p = L10N / f"app_{loc}.arb"; pack = load(p); lock = threading.Lock()
    todo = [n for n in en if not n.startswith("@") and n not in pack]
    batches = [todo[i:i + 40] for i in range(0, len(todo), 40)]
    ok = bad = 0
    def one(b):
        got = ask(LANG[loc], {n: (en[n], (en.get("@" + n) or {}).get("description")) for n in b}, k)
        unwrap = lambda v: v.get("text") if isinstance(v, dict) else v      # the model often echoes the {"text": ...} input shape
        return {n: unwrap(got.get(n)) for n in b}
    with cf.ThreadPoolExecutor(4) as ex:
        for res in ex.map(one, batches):
            with lock:
                for n, tr in res.items():
                    if valid(en[n], tr): pack[n] = tr; ok += 1
                    else: bad += 1
                save(p, pack, en)
    print(f"{loc}: {ok} translated, {bad} kept in English, {len(todo) - ok - bad} not answered", flush=True)


def main(locs):
    en, k = load(L10N / "app_en.arb"), key()
    with cf.ThreadPoolExecutor(3) as ex: list(ex.map(lambda l: translate(l, en, k), [l for l in locs if l in LANG]))
    for dst, src in COPY.items():
        if not locs or dst in locs or src in locs:
            p, s = L10N / f"app_{dst}.arb", load(L10N / f"app_{src}.arb"); pack = load(p)
            pack.update((n, v) for n, v in s.items() if not n.startswith("@") and n not in pack); save(p, pack, en)


if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        assert valid("{count, plural, =1{1 card} other{{count} cards}}", "{count, plural, =1{1 carte} one{# carte} other{{count} cartes}}")
        assert not valid("{count, plural, =1{1 card} other{{count} cards}}", "{count, plural, other{{count} cartes}}")
        assert not valid("Hello {name}", "Bonjour {nom}") and valid("Hello {name}", "Bonjour {name}")
        assert not valid("{g, select, male{He} other{They}}", "{g, select, masculin{Il} other{Ils}}")
        assert not valid("Save", "") and not valid("{a}", "{a")
        assert valid("{d, select, retrograde{retrograde} other{direct}}", "{d, select, retrograde{逆行} other{順行}}")
        assert valid("{duration} of darkness", "周六夜间{duration}的黑暗")   # CJK right before a placeholder
        print("ok"); sys.exit()
    main(sys.argv[1:] or [l for l in LANG] + list(COPY))
