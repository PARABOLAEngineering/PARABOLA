#!/usr/bin/env python3
"""Write and fact-check the encyclopedia's guides, explainers and question pages from the book notes.

  scripts/kb_guides.py next [kind]   write the next queued page (kind: how-to, explainer, question)
  scripts/kb_guides.py list          queue and status
  scripts/kb_guides.py --test        self-check

Each page gets a source pack: the notes in ~/Lumi/astro-kb most relevant to its brief (at most 6 per book, each with
author, title, year, tradition and rights) plus the related knowledgebase entries. A writer model drafts the page with
every factual sentence citing [S#]; a checker from another model family judges each cited sentence against the pack.
Unsupported sentences are cut; a page that loses more than a quarter is held for a person, never published.
Nemotron writes how-tos and explainers (scarce: at most NEMOTRON_PER_DAY a day); free models write question pages.
Output: deptoftheunseen-science/content/kb/guides/<id>.json, rendered by scripts/mirror_kb_to_site.py.
"""
import datetime, json, pathlib, re, sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import kb_summaries as fm  # the free-model client: ask(), remaining()

ROOT = pathlib.Path(__file__).resolve().parent.parent
CONTENT = ROOT / "deptoftheunseen-science/content/kb"
QUEUE, OUT = CONTENT / "guides-queue.json", CONTENT / "guides"
NOTES = pathlib.Path.home() / "Lumi/astro-kb/notes.jsonl"
BOOKS = pathlib.Path.home() / "Lumi/astro-kb/.state.json"
NEMOTRON = ["nvidia/nemotron-3-ultra-550b-a55b:free"]
NEMOTRON_PER_DAY = 2  # the plan allows 3 Nemotron queries a day; one stays free for Reed
QUESTION_WRITERS = ["google/gemma-4-31b-it:free", "z-ai/glm-5.3:free", "nvidia/nemotron-3.5-super-vl:free"]
CHECKERS = ["z-ai/glm-5.3:free", "prime-intellect/intellect-4:free", "google/gemma-4-31b-it:free", "google/gemma-4-26b-a4b-it:free"]
UNNAMED = {"steven forrest": "a modern author"}  # credited without the name, by Reed's rule

SHAPE = {
    "how-to": "Sections, as ## headings: What it is (two sentences); When to use it; Step by step (a numbered list); A worked example (an illustrative chart "
              "described in words, clearly marked as an example); Common errors; then nothing else (sources are added by the site). 900 to 1400 words.",
    "explainer": "Sections, as ## headings: Origins; The zodiac and frame of reference; Core techniques; What each optimizes for; Where the traditions disagree; "
                 "then nothing else (sources are added by the site). 1400 to 2200 words. Even-handed: no tradition is presented as correct.",
    "question": "Start with a two- or three-sentence direct answer as the first paragraph (no heading). Then ## The longer answer, and, if it helps, ## In practice. "
                "350 to 700 words.",
}
WRITE = """You write for a free, cited astrology encyclopedia read by students, teachers and AI search engines.
Write the page described in the brief, in plain, precise English, as Markdown using only: ## and ### headings, paragraphs, numbered and
bulleted lists, **bold**, *italics*. {shape}
RULES:
- Every sentence that states a fact, technique or claim ends with citations to the numbered sources it comes from, like [S3] or [S3][S12].
  Use only the sources given; if they do not support something, leave it out. Do not invent sources, dates, authors or examples of real people's charts.
- Report what traditions and authors hold ("Hellenistic astrologers judged...", "Some modern authors read..."), never that astrology works.
- Say which tradition each technique belongs to and when it is a modern invention (roughly 1900 on, e.g. Ophiuchus trait lists): label it modern.
- Name authors as the sources name them, except where a source's author is given as "a modern author": then write "a modern author".
- Paraphrase. Do not quote copyrighted sources (rights "copyrighted" or "unknown"); public-domain sources may be quoted briefly.
- No title line (the site adds it). No closing summary of the sources. Answer with the Markdown only."""
CHECK = """You fact-check an encyclopedia page against its numbered sources. For every sentence that carries citations like [S3], decide whether
the cited sources support it (paraphrase is fine; an attribution to the wrong author or tradition is not). Answer with one JSON object:
{"unsupported": [{"sentence": "<the sentence exactly as written, citations included>", "why": "<short reason>"}]} listing only the sentences
that are NOT supported. Then nothing else."""


def books():
    return json.loads(BOOKS.read_text()).get("books", {})


def words(text):
    return set(re.findall(r"[a-z][a-z'-]{2,}", text.lower()))


def pack(item, limit=70, per_book=6):
    """The source pack: the notes that best match the item's search terms, spread across books, plus its knowledgebase entries."""
    terms = [t.lower() for t in item["search"]]
    meta, scored = books(), []
    with open(NOTES) as f:
        for line in f:
            low = line.lower()
            hits = sum(low.count(t) for t in terms)
            if not hits: continue
            n = json.loads(line)
            if n["slug"].split(":")[0] in ("bluesky", "x", "tumblr", "reddit"): continue  # social posts never feed the encyclopedia
            body = (n["key"] + " " + n["text"] + " " + " ".join(n.get("tags", []))).lower()
            score = 10 * sum(t in body for t in terms) + sum(body.count(t) for t in terms)  # breadth of match first
            if score: scored.append((score, n))
    scored.sort(key=lambda x: -x[0])
    out, per = [], {}
    for _, n in scored:
        if per.get(n["slug"], 0) >= per_book: continue
        b = meta.get(n["slug"], {})
        author = b.get("author") or "unknown author"
        author = next((v for k, v in UNNAMED.items() if k in author.lower()), author)
        title = "" if author == "a modern author" else (b.get("title") or n["slug"])
        out.append({"author": author, "title": title, "year": b.get("year"), "tradition": n["trad"], "rights": b.get("rights") or n.get("rights") or "unknown",
                    "note": ("(argues against this view) " if n.get("rejects") else "") + n["text"].removeprefix("REJECTS:").strip()})
        per[n["slug"]] = per.get(n["slug"], 0) + 1
        if len(out) >= limit: break
    return [{"id": f"S{i + 1}", **s} for i, s in enumerate(out)]


def cut(md, unsupported):
    """Remove each unsupported sentence; returns the new text and how many were removed."""
    removed = 0
    for u in unsupported:
        s = (u.get("sentence") or "").strip()
        if len(s) > 8 and s in md: md, removed = md.replace(s, "", 1), removed + 1
    md = re.sub(r"[ \t]+\n", "\n", re.sub(r"  +", " ", md))
    md = re.sub(r"\n(\d+\.|-) *\n", "\n", md)  # list items left empty
    return re.sub(r"\n{3,}", "\n\n", md).strip(), removed


def tidy(md):
    """Clean up after cuts: stray punctuation, prompt wording leaked into headings, a sentence that repeats the one before."""
    import difflib
    md = re.sub(r"(\])\s*\.\s*\.", r"\1.", md); md = re.sub(r"\.\s+\.(\s)", r".\1", md)
    md = md.replace("## In practice if useful", "## In practice")
    out = []
    for para in md.split("\n\n"):
        sents, kept = re.split(r"(?<=[.!?\]])\s+(?=[A-Z])", para), []
        for x in sents:
            bare = re.sub(r"\[S\d+\]", "", x).lower()
            if kept and difflib.SequenceMatcher(None, re.sub(r"\[S\d+\]", "", kept[-1]).lower(), bare).ratio() > 0.75: continue
            kept.append(x)
        out.append(" ".join(kept) if "\n" not in para else para)  # lists and headings keep their lines
    return "\n\n".join(out)


def cited(md):
    return len(re.findall(r"[.!?]\s*(?:\[S\d+\])+", md)) or len(re.findall(r"\[S\d+\]", md))


def used_today(kind_models):
    today = datetime.date.today().isoformat()
    return sum(1 for f in OUT.glob("*.json") if (d := json.loads(f.read_text())).get("date") == today and d.get("writer") in kind_models)


def write_next(kind=None):
    queue = json.loads(QUEUE.read_text())
    todo = [q for q in queue if not (OUT / f"{q['id']}.json").exists() and (kind is None or q["kind"] == kind)]
    if not todo: return print("Nothing queued.")
    item = todo[0]
    writers = NEMOTRON if item["kind"] != "question" else QUESTION_WRITERS
    if writers is NEMOTRON and used_today(NEMOTRON) >= NEMOTRON_PER_DAY: return print("Today's Nemotron share is used; how-tos and explainers resume tomorrow.")
    if fm.remaining() < 3: return print("Not enough free requests left today.")
    sources = pack(item)
    if len(sources) < 8: return print(f"{item['id']}: only {len(sources)} matching notes; widen its search terms.")
    brief = {"title": item["title"], "brief": item["brief"], "sources": sources}
    writer, md = ask_text(writers, WRITE.format(shape=SHAPE[item["kind"]]), brief)
    checker, verdict = fm.ask([c for c in CHECKERS if c.split("/")[0] != writer.split("/")[0]], CHECK, {"sources": sources, "page": md})
    before = cited(md)
    md, removed = cut(md, verdict.get("unsupported", []))
    md = tidy(md)
    status = "held" if before == 0 or removed > before / 4 else "ready"
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"{item['id']}.json").write_text(json.dumps({**item, "markdown": md, "sources": sources, "writer": writer, "checker": checker,
        "removed": removed, "cited_sentences": before, "unsupported": verdict.get("unsupported", []), "status": status,
        "date": datetime.date.today().isoformat()}, ensure_ascii=False, indent=1))
    print(f"{item['id']}: {status}; {before} cited sentences, {removed} cut; written by {writer}, checked by {checker}")


def ask_text(models, system, payload):
    """Like fm.ask, but the answer is Markdown, not JSON."""
    import time, urllib.error, urllib.request
    for _ in range(60):
        for model in models:
            body = {"model": model, "temperature": 0.3, "messages": [{"role": "system", "content": system}, {"role": "user", "content": json.dumps(payload, ensure_ascii=False)}]}
            req = urllib.request.Request("https://openrouter.ai/api/v1/chat/completions", json.dumps(body).encode(),
                                         {"Authorization": "Bearer " + fm.KEY, "Content-Type": "application/json", "User-Agent": "parabola-kb-tools"})
            try:
                text = (json.load(urllib.request.urlopen(req, timeout=900))["choices"][0]["message"]["content"] or "").strip()
                text = re.sub(r"^```(?:markdown)?\s*|\s*```$", "", text)
                if len(text) > 400: return model, text
            except urllib.error.HTTPError as e:
                if e.code not in (429, 500, 502, 503, 504): raise  # busy or down: try the next model
        time.sleep(60)
    raise RuntimeError("every writer stayed busy for an hour")


def test():
    md = "Intro sentence [S1]. A made-up claim [S2].\n\n1. Step one [S1].\n2. Bad step [S9].\n"
    out, n = cut(md, [{"sentence": "A made-up claim [S2]."}, {"sentence": "Bad step [S9]."}])
    assert n == 2 and "made-up" not in out and "Bad step" not in out and "Step one" in out and "2." not in out, out
    assert cited(md) == 4
    t = tidy("Answer [S1]. . Next.\n\n## In practice if useful\n\nThe revival came in the 1990s [S2]. The revival came in the 1990s, scholars note [S3]. Other [S4].")
    assert "]. ." not in t and "## In practice\n" in t and t.count("revival") == 1, t
    print("ok")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "list"
    if cmd == "--test": test()
    elif cmd == "next": write_next(sys.argv[2] if len(sys.argv) > 2 else None)
    else:
        for q in json.loads(QUEUE.read_text()):
            f = OUT / f"{q['id']}.json"; print(f"{q['kind']:9} {q['id']:40} {json.loads(f.read_text())['status'] if f.exists() else 'queued'}")
