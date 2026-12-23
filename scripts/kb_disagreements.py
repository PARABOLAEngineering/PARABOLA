#!/usr/bin/env python3
"""Where the books and some modern practitioners part ways.

For each social claim the checker marked "contradicted", a local model confirms that the claim
and the book notes answer the same question and really conflict, paraphrases both sides and picks
the knowledgebase article. Confirmed ones go into assets/knowledge/kb_expansions.json as
`disagreements`: what the books say, with their sources, then "Some modern practitioners disagree;
in paraphrase, they state: ...". Social posters are never named.

  kb_disagreements.py run [limit]   confirm contradicted claims not yet seen (cached per claim)
  kb_disagreements.py write         rebuild every article's disagreements from the cache
  kb_disagreements.py --test
"""
import concurrent.futures
import difflib, json, os, re, subprocess, sys, time, urllib.error, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXP = ROOT / "assets/knowledge/kb_expansions.json"
SOCIAL = Path.home() / "Lumi/social"
CLAIMS, CACHE = SOCIAL / "claims.jsonl", SOCIAL / "disagreements.jsonl"   # private: the cache keeps claim ids
KB = Path.home() / "Lumi/astro-kb"
OLLAMA = "http://127.0.0.1:11434/v1/chat/completions"
MODEL = os.environ.get("DISAGREE_MODEL", "gemma12-kb")
HEAT = Path("/sys/class/hwmon/hwmon4/temp1_input")
UNNAMED = {"steven forrest": "a modern author"}   # credited without the name, by Reed's rule
SKIP_CATEGORIES = {"sabian_symbols", "years_of_life"}
# Positions, not anecdotes or matters of fact: one person's experience is not a school, and a
# practitioner's slip on history or translation should not be repeated as a view.
POSITIONS = {"rule", "delineation", "technique", "timing"}
PER_ARTICLE = 8
STOP = set("the and for with that this from are was were has have not but its into their they them his her how what when which who why will can may also than then there these those only more most such been being does each other some any all one two out about over under upon your our".split())

SYSTEM = ("You compare a position held by some modern astrology practitioners with notes taken from published "
          "astrology sources. Answer with one JSON object only.")
PROMPT = """Practitioners' position: {claim}
Their tradition: {tradition}

Notes from published sources:
{notes}

Knowledgebase articles it could belong to:
{articles}

Return JSON with these keys:
"disagree": true only if the notes and the position answer the same question and the notes say something that cannot also be true if the position is. false if they are about different things, or differ only in emphasis or wording.
"question": the point in dispute, under 10 words, as a heading, for example "How many rulers Taurus has".
"books": one sentence in your own words saying what the notes say on that point. Name no one.
"practitioners": one sentence in your own words saying what the practitioners hold. Name no one; do not write "the author".
"notes": the numbers of the notes that "books" rests on.
"article": the one article above where this belongs, as its kb:// address, or "" if none fits."""


def words(text):
    return [w for w in re.findall(r"[a-z0-9]+", text.lower()) if len(w) > 2 and w not in STOP]


def stems(text):
    return {w[:5] for w in words(text)}   # so "combust" meets "combustion" and "exalted" meets "exaltation"


def is_position(claim):
    return claim.get("claim_type") in POSITIONS


def copied(text, source, n=8):
    """True when `text` repeats `n` words in a row from `source`."""
    t, s = re.findall(r"[a-z0-9']+", text.lower()), " " + " ".join(re.findall(r"[a-z0-9']+", source.lower())) + " "
    return any(" " + " ".join(t[i:i + n]) + " " in s for i in range(len(t) - n + 1))


def load_jsonl(path):
    return [json.loads(l) for l in open(path)] if path.exists() else []


def books_meta():
    return json.loads((KB / ".state.json").read_text())["books"]


def cite(slug, books):
    b = books.get(slug, {})
    author, title, year = (b.get("author") or "").strip(), b.get("title") or slug, b.get("year")
    if (nick := next((v for k, v in UNNAMED.items() if k in author.lower()), None)):
        return nick
    return f"{author} — {title}" + (f" ({year})" if year else "") if author else title + (f" ({year})" if year else "")


def is_book(slug, books):
    b = books.get(slug, {})
    return b.get("rights_by") != "podcast transcript" and "podcast" not in (b.get("title") or "").lower()


def notes_for(pairs):
    """Book notes at the (slug, line) places the checker cited, read in one pass over notes.jsonl."""
    want, out = set(pairs), {}
    for l in open(KB / "notes.jsonl"):
        r = json.loads(l)
        if (r["slug"], r["line"]) in want and not r.get("rejects"):
            out.setdefault((r["slug"], r["line"]), []).append(r)
    return out


def articles():
    raw = subprocess.run([str(ROOT / "target/release/parabola"), "kb", "list", "--json", "--lang", "en"], capture_output=True, text=True, check=True).stdout
    arts = [a for a in json.loads(raw) if a["category"] not in SKIP_CATEGORIES]
    for a in arts:
        a["_w"] = stems(a["title"] + " " + " ".join(a.get("keywords") or []) + " " + a["slug"].rsplit("/", 1)[-1].replace("-", " "))
    df = {}
    for a in arts:
        for w in a["_w"]:
            df[w] = df.get(w, 0) + 1
    return arts, {w: 1.0 / n for w, n in df.items()}


def candidates(claim, arts, idf, k=8):
    q = stems(" ".join([claim["claim"], claim.get("technique") or "", *(claim.get("entities") or []), *(claim.get("topics") or [])]))
    scored = sorted(((sum(idf[w] for w in q & a["_w"]), a) for a in arts), key=lambda x: -x[0])
    return [a for s, a in scored[:k] if s > 0]


def cool():
    """Wait while the GPU is at 80 °C or more, until it is back at 70 °C (as the local book reader does)."""
    temp = lambda: int(HEAT.read_text()) // 1000 if HEAT.exists() else 0
    if temp() >= 80:
        while temp() > 70:
            time.sleep(10)


# Claude Sonnet through the Claude Code CLI by default; DISAGREE_MODEL=local keeps the ollama model (slow, heats the GPU).
CLAUDE = os.environ.get("DISAGREE_MODEL", "claude") != "local"


def ask_claude(prompt, system=None, model="claude-sonnet-5-5", kind=dict):
    d = Path.home() / ".cache/kb-disagreements-claude"; d.mkdir(parents=True, exist_ok=True)
    for attempt in range(3):
        try:
            r = subprocess.run([str(Path.home() / ".local/bin/claude"), "-p", "--model", model, "--tools", "", "--no-session-persistence",
                                "--setting-sources", "", "--system-prompt", system or SYSTEM, "--output-format", "text"],
                               input=prompt, capture_output=True, text=True, timeout=900, cwd=d)
            m = re.search(r"\{.*\}" if kind is dict else r"\[.*\]", r.stdout, re.S)
            if r.returncode == 0 and m and isinstance(x := json.loads(m.group(0)), kind):
                return x
        except (subprocess.TimeoutExpired, json.JSONDecodeError):
            pass
        time.sleep(20 * (attempt + 1))
    return kind()


def ask(prompt):
    if CLAUDE:
        return ask_claude(prompt)
    body = {"model": MODEL, "temperature": 0.1, "max_tokens": 700, "reasoning_effort": "none",
            "messages": [{"role": "system", "content": SYSTEM}, {"role": "user", "content": prompt}]}
    for attempt in range(4):
        cool()
        try:
            req = urllib.request.Request(OLLAMA, json.dumps(body).encode(), {"Content-Type": "application/json"})
            text = json.load(urllib.request.urlopen(req, timeout=900))["choices"][0]["message"]["content"]
            m = re.search(r"\{.*\}", text, re.S)
            return json.loads(m.group(0)) if m else {}
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, KeyError):
            time.sleep(30 * (attempt + 1))
    return {}


def strip_author(text):
    return re.sub(r"^(the author|the poster|they) (teaches|teach|holds|hold|says|say|argues|argue|claims|claim|believes|believe|proposes|propose|suggests|suggest) that ", "", text.strip(), flags=re.I)


def judge(claim, notes, cands, answer):
    """The cache row for one claim, or the reason it is left out."""
    a = answer or {}
    if a.get("disagree") is not True:
        return {"ok": False, "reason": "no real disagreement" if a else "no usable answer"}
    slugs = {c["slug"] for c in cands}
    if a.get("article") not in slugs:
        return {"ok": False, "reason": "no fitting article"}
    q, b, p = (str(a.get(k) or "").strip() for k in ("question", "books", "practitioners"))
    if not (q and b and p) or max(map(len, (q, b, p))) > 320:
        return {"ok": False, "reason": "missing or overlong text"}
    if re.search(r"\bauthor\b", p, re.I):
        return {"ok": False, "reason": "speaks of the author"}
    name = [w for w in re.findall(r"[A-Za-z]{3,}", claim.get("author") or "") if w.lower() not in STOP]
    if any(re.search(rf"\b{re.escape(w)}\b", b + " " + p, re.I) for w in name):
        return {"ok": False, "reason": "names the practitioner"}
    used = [n for i, n in enumerate(notes, 1) if i in {int(x) for x in a.get("notes") or [] if str(x).isdigit()}] or notes
    if any(copied(b, n["text"]) for n in used if n.get("rights") != "public-domain"):
        return {"ok": False, "reason": "copies a book note"}
    return {"ok": True, "question": q.rstrip("."), "books": b, "practitioners": p, "article": a["article"],
            "notes": [[n["slug"], n["line"]] for n in used]}


def run(limit=None):
    seen = {r["claim_id"] for r in load_jsonl(CACHE)}
    todo = [c for c in load_jsonl(CLAIMS)
            if c.get("review_status") == "pending" and not c.get("care") and c["claim_id"] not in seen and is_position(c)
            and (c.get("check") or {}).get("faithful") and (c.get("check") or {}).get("relation") == "contradicted"]
    todo = todo[:limit] if limit else todo
    if not todo:
        return print("Nothing new to confirm.")
    books, (arts, idf) = books_meta(), articles()
    found = notes_for((b["slug"], b["line"]) for c in todo for b in c["check"].get("books") or [])
    tally = {}

    def one(c):
        notes = [n for b in c["check"].get("books") or [] for n in found.get((b["slug"], b["line"]), [])][:6]
        cands = candidates(c, arts, idf)
        if not notes or not cands:
            row = {"ok": False, "reason": "no notes" if not notes else "no candidate article"}
        else:
            prompt = PROMPT.format(claim=strip_author(c["claim"]), tradition=c.get("tradition") or "unclear",
                                   notes="\n".join(f"[{j}] ({cite(n['slug'], books)}) {n['text']}" for j, n in enumerate(notes, 1)),
                                   articles="\n".join(f"- {a['slug']} — {a['title']}" for a in cands))
            row = judge(c, notes, cands, ask(prompt))
        return {"claim_id": c["claim_id"], "claim_type": c.get("claim_type"), **row, "at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}

    with open(CACHE, "a") as out, concurrent.futures.ThreadPoolExecutor(6 if CLAUDE else 1) as pool:
        for i, row in enumerate(pool.map(one, todo), 1):
            out.write(json.dumps(row, ensure_ascii=False) + "\n"); out.flush()
            key = "confirmed" if row["ok"] else row["reason"]
            tally[key] = tally.get(key, 0) + 1
            if i % 25 == 0:
                print(f"{i}/{len(todo)}", tally, flush=True)
    print(f"{len(todo)} claims:", tally)


def entries(rows, books):
    """Group confirmed rows by article, merge near-repeats, and word them for the page."""
    by = {}
    for r in rows:
        if not r.get("ok"):
            continue
        group = by.setdefault(r["article"], [])
        same = next((g for g in group if difflib.SequenceMatcher(None, g["practitioners"].lower(), r["practitioners"].lower()).ratio() > 0.6
                     or difflib.SequenceMatcher(None, g["question"].lower(), r["question"].lower()).ratio() > 0.8), None)
        if same:
            same["notes"] += [n for n in r["notes"] if n not in same["notes"]]; same["n"] += 1
        else:
            group.append({**r, "notes": list(r["notes"]), "n": 1})
    out = {}
    for slug, group in by.items():
        group.sort(key=lambda g: (-g["n"], -len(g["notes"])))
        out[slug] = []
        for g in group[:PER_ARTICLE]:
            srcs = list(dict.fromkeys(cite(s, books) for s, _ in g["notes"]))
            lead = "The books say" if all(is_book(s, books) for s, _ in g["notes"]) else "The sources say"
            out[slug].append({"question": g["question"], "books": f"{lead}: {g['books'].rstrip('.')}.", "sources": srcs,
                              "practitioners": f"Some modern practitioners disagree; in paraphrase, they state: {g['practitioners'].rstrip('.')}."})
    return out


REVIEWED = CACHE.with_name("disagreements-reviewed.jsonl")
EDITOR = "You are the senior editor of a careful astrology encyclopedia. Reply with the JSON array asked for, and nothing else."
EDIT = """Below are candidate disagreements for the encyclopedia article "{title}" ({slug}). Each pairs what published astrology books
teach with a contrary position some modern practitioners hold in their posts (already paraphrased).

Keep a candidate only if ALL of these hold:
- Both sides answer the same clearly stated question of astrological doctrine or technique, and they truly conflict: not a
  difference of emphasis, not two compatible points, not a mix-up of two different concepts.
- The question belongs in this article.
- Both sides are astrology, not life advice; neither is a personal anecdote or a reading of one person's chart.
- Neither side misstates basic astronomy or a well-established fact of the tradition it speaks for.

Rewrite each kept one in plain English for a curious beginner:
- "question": a short neutral question, under 15 words.
- "books": what the books teach in one or two sentences, starting with the teaching itself (never "The notes", "The books",
  "The sources", "Notes say"); no author names.
- "practitioners": the contrary position in one sentence, starting with the position itself (never "They", "Practitioners",
  "Some"); no names or handles.
Merge candidates that make the same point into one item listing all their ids. Paraphrase; never repeat 8 or more words in a
row from the candidates.

CANDIDATES:
{items}

Return ONLY a JSON array covering every id once:
[{{"ids": ["..."], "keep": true, "question": "...", "books": "...", "practitioners": "..."}}, {{"ids": ["..."], "keep": false, "why": "..."}}]"""
BANNED = re.compile(r"\b(notes?|the author|poster|corpus)\b|@\w", re.I)


def vet(group, rows, notes):
    """The reviewed item, or None when its new wording breaks a rule the judge enforces."""
    if not group.get("keep") or not all(str(group.get(k) or "").strip() for k in ("question", "books", "practitioners")):
        return None
    ids = [i for i in group.get("ids") or [] if i in rows]
    if not ids or any(len(group[k]) > 320 for k in ("books", "practitioners")) or any(BANNED.search(group[k]) for k in ("question", "books", "practitioners")):
        return None
    pairs = [tuple(n) for i in ids for n in rows[i]["notes"]]
    if any(copied(group[k], n["text"]) for k in ("books", "practitioners") for pr in pairs for n in notes.get(pr, [])):
        return None
    if re.search(r"\bforrest\b", group["books"] + group["practitioners"], re.I):
        return None
    return {"ids": ids, "question": group["question"].strip(), "books": group["books"].strip(), "practitioners": group["practitioners"].strip(), "notes": pairs}


def review():
    rows = {r["claim_id"]: r for r in load_jsonl(CACHE) if r.get("ok") and is_position(r)}
    done = {r["article"] for r in load_jsonl(REVIEWED)}
    by = {}
    for r in rows.values():
        by.setdefault(r["article"], []).append(r)
    todo = [a for a in by if a not in done]
    if not todo:
        return print("Every article is reviewed.")
    titles = {a["slug"]: a["title"] for a in articles()[0]}
    notes = notes_for(tuple(n) for r in rows.values() for n in r["notes"])

    def one(slug):
        items = "\n".join(json.dumps({"id": r["claim_id"], "question": r["question"], "books": r["books"], "practitioners": r["practitioners"]},
                                     ensure_ascii=False) for r in by[slug])
        groups = ask_claude(EDIT.format(title=titles.get(slug, slug), slug=slug, items=items), EDITOR, "claude-opus-5-5", list)
        kept = [v for g in groups if isinstance(g, dict) and (v := vet(g, rows, notes))]
        return {"article": slug, "kept": kept, "asked": len(by[slug]), "answered": len(groups), "at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}

    with open(REVIEWED, "a") as out, concurrent.futures.ThreadPoolExecutor(6) as pool:
        for r in pool.map(one, todo):
            if r["answered"]:   # an empty answer is a failed call: leave the article for the next review
                out.write(json.dumps(r, ensure_ascii=False) + "\n"); out.flush()
    rev = load_jsonl(REVIEWED)
    print(f"{len(rev)} articles reviewed; {sum(len(r['kept']) for r in rev)} disagreements kept of {sum(r['asked'] for r in rev)} candidates")


def reviewed_entries(reviewed, books):
    """Page entries from the editor's kept items, most-supported first."""
    out = {}
    for r in reviewed:
        items = sorted(r["kept"], key=lambda k: (-len(k["ids"]), -len(k["notes"])))[:PER_ARTICLE]
        if not items:
            continue
        out[r["article"]] = []
        for k in items:
            srcs = list(dict.fromkeys(cite(s, books) for s, _ in k["notes"]))
            lead = "The books say" if all(is_book(s, books) for s, _ in k["notes"]) else "The sources say"
            out[r["article"]].append({"question": k["question"], "books": f"{lead}: {k['books'].rstrip('.')}.", "sources": srcs,
                                      "practitioners": f"Some modern practitioners disagree; in paraphrase, they state: {k['practitioners'].rstrip('.')}."})
    return out


def write():
    rows = load_jsonl(CACHE)
    if any("claim_type" not in r for r in rows):   # rows cached before the type was kept
        types = {c["claim_id"]: c.get("claim_type") for c in load_jsonl(CLAIMS)}
        rows = [{**r, "claim_type": r.get("claim_type") or types.get(r["claim_id"])} for r in rows]
    reviewed = load_jsonl(REVIEWED)
    found = reviewed_entries(reviewed, books_meta()) if reviewed else entries([r for r in rows if is_position(r)], books_meta())
    exp = json.loads(EXP.read_text())
    for slug, e in exp.items():
        e.pop("disagreements", None)
    for slug, items in found.items():
        exp.setdefault(slug, {"disambiguation": "", "inDepth": "", "ambiguities": [], "sources": []})["disagreements"] = items
    EXP.write_text(json.dumps(exp, ensure_ascii=False, indent=1))   # the file has no final newline
    print(f"{sum(map(len, found.values()))} disagreements in {len(found)} articles")


def test():
    books = {"b1": {"author": "A. Writer", "title": "Old Book", "year": 1650}, "p1": {"title": "The Astrology Podcast, ep. 1", "rights_by": "podcast transcript"},
             "f1": {"author": "Steven Forrest", "title": "Some Book"}}
    assert cite("b1", books) == "A. Writer — Old Book (1650)" and cite("f1", books) == "a modern author" and not is_book("p1", books)
    assert copied("one two three four five six seven eight nine", "x one two three four five six seven eight y") and not copied("one two three", "one two three")
    claim = {"claim": "The author teaches that Taurus has two rulers.", "author": "Jane Doe", "technique": "rulership", "entities": ["Taurus"], "topics": []}
    assert strip_author(claim["claim"]) == "Taurus has two rulers."
    arts = [{"slug": "kb://signs/taurus", "title": "Taurus", "_w": {"tauru"}}, {"slug": "kb://signs/leo", "title": "Leo", "_w": {"leo"}}]
    assert stems("combust") == stems("combustion") and is_position({"claim_type": "rule"}) and not is_position({"claim_type": "observation"})
    cands = candidates(claim, arts, {"tauru": 1.0, "leo": 1.0})
    assert [c["slug"] for c in cands] == ["kb://signs/taurus"]
    notes = [{"slug": "b1", "line": 3, "text": "Venus alone rules Taurus and the Moon is only exalted there.", "rights": "copyrighted"}]
    good = {"disagree": True, "question": "How many rulers Taurus has", "books": "Taurus has one ruler, Venus.", "practitioners": "Taurus has two rulers.", "notes": [1], "article": "kb://signs/taurus"}
    assert judge(claim, notes, cands, good)["ok"]
    assert judge(claim, notes, cands, {**good, "disagree": False})["reason"] == "no real disagreement"
    assert judge(claim, notes, cands, {**good, "article": "kb://signs/leo"})["reason"] == "no fitting article"
    assert judge(claim, notes, cands, {**good, "practitioners": "Jane holds two rulers."})["reason"] == "names the practitioner"
    assert judge(claim, notes, cands, {**good, "books": "Venus alone rules Taurus and the Moon is only exalted there."})["reason"] == "copies a book note"
    rows = [{**judge(claim, notes, cands, good)}, {**judge(claim, notes, cands, {**good, "practitioners": "Taurus has two rulers!"})}]
    e = entries(rows, books)["kb://signs/taurus"]
    assert len(e) == 1 and e[0]["books"] == "The books say: Taurus has one ruler, Venus." and e[0]["sources"] == ["A. Writer — Old Book (1650)"]
    assert e[0]["practitioners"] == "Some modern practitioners disagree; in paraphrase, they state: Taurus has two rulers."
    pod = entries([{**rows[0], "notes": [["p1", 1]]}], books)["kb://signs/taurus"][0]
    assert pod["books"].startswith("The sources say:")
    note = {("b1", 5): [{"text": "Taurus is ruled by Venus alone in every older system of rulership"}]}
    crow = {"c1": {"notes": [["b1", 5]]}}
    good = {"ids": ["c1", "zz"], "keep": True, "question": "Does Taurus have one ruler?", "books": "Venus alone rules Taurus.", "practitioners": "Taurus has two rulers."}
    assert vet(good, crow, note)["ids"] == ["c1"] and vet({**good, "keep": False}, crow, note) is None
    assert vet({**good, "books": "The notes say Venus rules it."}, crow, note) is None
    assert vet({**good, "books": "Taurus is ruled by Venus alone in every older system."}, crow, note) is None   # 8 words copied
    re_e = reviewed_entries([{"article": "kb://signs/taurus", "kept": [vet(good, crow, note)]}], books)["kb://signs/taurus"][0]
    assert re_e["books"] == "The books say: Venus alone rules Taurus." and re_e["sources"] == ["A. Writer — Old Book (1650)"]
    print("kb_disagreements: all checks pass")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "--test": test()
    elif cmd == "run": run(int(sys.argv[2]) if len(sys.argv) > 2 else None)
    elif cmd == "review": review()
    elif cmd == "write": write()
    else: sys.exit(__doc__)
