#!/usr/bin/env python3
"""Plain-language summaries for every English knowledgebase entry, written and checked by free OpenRouter models.

  scripts/kb_summaries.py          write and check summaries still missing, until the day's free requests run low
  scripts/kb_summaries.py --test   self-check

One free model drafts two plain sentences per entry from the entry's own text (no new facts); a different free model
checks each summary against that text, and only summaries it passes are kept. Results go to
deptoftheunseen-science/content/kb/summaries.json ({slug: {summary, by, checked_by, date}}), which the site mirror shows
atop each entry and uses for its search snippet. Keeps RESERVE free requests a day for other work (Nemotron articles).
"""
import datetime, json, pathlib, re, subprocess, sys, time, urllib.error, urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "deptoftheunseen-science/content/kb/summaries.json"
BIN = ROOT / "target/release/parabola"
# Free models are often rate-limited upstream; each role tries its list in turn. Checkers never share the writer's family.
WRITERS = ["google/gemma-4-31b-it:free", "nvidia/nemotron-3.5-super-vl:free"]
CHECKERS = {"google": ["z-ai/glm-5.3:free", "prime-intellect/intellect-4:free", "nvidia/nemotron-3.5-super-vl:free"],
            "nvidia": ["z-ai/glm-5.3:free", "google/gemma-4-31b-it:free", "google/gemma-4-26b-a4b-it:free", "prime-intellect/intellect-4:free"]}
BATCH, RESERVE = 20, 8
KEY = (pathlib.Path.home() / ".config/openrouter/api_key").read_text().strip()

WRITE = """You write the plain-language summary shown at the top of entries in a free astrology reference.
For each entry, write exactly two short sentences (at most 45 words in total) that tell a curious beginner what the
thing is and what astrologers use it for. Use ONLY facts stated in the entry text given; add nothing. Explain or avoid
jargon. Neutral voice: report what astrologers or traditions hold ("Astrologers read Saturn as..."), never claim that
astrology works. No names of living people. Answer with one JSON object mapping each slug to its summary, nothing else."""

CHECK = """You check summaries against their source text. For each slug, answer "ok" if every claim in the summary is
stated in or directly implied by the source text and the summary presents astrology as what astrologers hold (not as
proven fact); otherwise answer with a short reason. Answer with one JSON object mapping each slug to "ok" or a reason,
nothing else."""


def remaining():
    req = urllib.request.Request("https://openrouter.ai/api/v1/key", headers={"Authorization": "Bearer " + KEY})
    return json.load(urllib.request.urlopen(req, timeout=30))["data"]["free_model_daily_requests"]["remaining"]


def ask(models, system, payload):
    """Answer from the first model in the list that is not rate-limited, waiting and cycling for up to an hour."""
    for attempt in range(60):
        for model in models:
            try: return model, ask_one(model, system, payload)
            except urllib.error.HTTPError as e:
                if e.code not in (429, 500, 502, 503, 504): raise  # busy or down: try the next model
            except ValueError: pass  # not JSON: try the next model
        time.sleep(60)
    raise RuntimeError("every model stayed busy for an hour")


def ask_one(model, system, payload):
    body = {"model": model, "temperature": 0.2, "messages": [{"role": "system", "content": system}, {"role": "user", "content": json.dumps(payload, ensure_ascii=False)}]}
    req = urllib.request.Request("https://openrouter.ai/api/v1/chat/completions", json.dumps(body).encode(),
                                 {"Authorization": "Bearer " + KEY, "Content-Type": "application/json", "User-Agent": "parabola-kb-tools"})
    text = json.load(urllib.request.urlopen(req, timeout=600))["choices"][0]["message"]["content"] or ""
    return json.loads(text[text.index("{"):text.rindex("}") + 1])


def source(a):
    """What the summary may draw on: the entry's own text, trimmed."""
    return {"title": a["title"], "category": a["category"], "subtitle": a.get("subtitle") or "",
            "astrology": (a.get("astrology") or "")[:1500], "astronomy": (a.get("astronomy") or "")[:600]}


def clean(s):
    s = " ".join(str(s).split())
    return s if 20 <= len(s) <= 400 and not re.search(r"[{}<>]", s) else None


def run():
    done = json.loads(OUT.read_text()) if OUT.exists() else {}
    arts = [a for a in json.loads(subprocess.check_output([str(BIN), "kb", "list", "--json", "--lang", "en"], text=True))
            if not a.get("isUserContributed") and a["slug"] not in done]
    print(len(arts), "entries without a summary")
    for i in range(0, len(arts), BATCH):
        if remaining() <= RESERVE + 2: return print("Keeping the rest of today's free requests in reserve; run again tomorrow.")
        batch = {a["slug"]: source(a) for a in arts[i:i + BATCH]}
        writer, raw = ask(WRITERS, WRITE, batch)
        drafts = {k: c for k, v in raw.items() if k in batch and (c := clean(v))}
        checker, verdicts = ask(CHECKERS[writer.split("/")[0]], CHECK, {k: {"source": batch[k], "summary": v} for k, v in drafts.items()})
        today = datetime.date.today().isoformat()
        kept = {k: {"summary": v, "by": writer, "checked_by": checker, "date": today} for k, v in drafts.items() if str(verdicts.get(k, "")).strip().lower().startswith("ok")}
        done.update(kept); OUT.parent.mkdir(parents=True, exist_ok=True); OUT.write_text(json.dumps(done, ensure_ascii=False, indent=1, sort_keys=True))
        print(f"{len(done)} summaries; this batch kept {len(kept)}/{len(batch)}", {k: verdicts.get(k) for k in drafts if k not in kept} or "")


def test():
    assert clean("  Saturn is   read as the planet of limits. Astrologers time maturity by its return. ") == "Saturn is read as the planet of limits. Astrologers time maturity by its return."
    assert clean("short") is None and clean("<b>html</b> is not a summary at all, really") is None
    assert source({"title": "T", "category": "c", "astrology": "x" * 3000})["astrology"] == "x" * 1500
    print("ok")


if __name__ == "__main__":
    test() if "--test" in sys.argv else run()
