#!/usr/bin/env python3
"""Fold the "practised today" sections into the knowledgebase articles.

`kb-deepen practice <dir>` (in ~/Lumi, private) writes, for each expanded article, a closing section on how
astrologers practise the subject today, drawn only from approved social claims and fact-checked against them.
This script appends each clean section to its article's inDepth and credits "Contemporary practitioners",
never a person. Running it again changes nothing.

  python3 scripts/kb_fold_practice.py [practice dir]     (default ~/Lumi/astro-kb/practice)
  python3 scripts/kb_fold_practice.py --test
"""
import json, re, sys
from pathlib import Path

EXP = Path(__file__).resolve().parent.parent / "assets/knowledge/kb_expansions.json"
CREDIT = "Contemporary practitioners"
# A doubled word ("where, where") is a slip; these words are sometimes doubled on purpose.
KEEP_DOUBLED = {"that", "had", "is", "very"}


def plural(verb):
    """The verb after a singular subject, made plural: reads -> read, cautions -> caution, has -> have, carries -> carry."""
    if verb in ("is", "has", "does", "was"):
        return {"is": "are", "has": "have", "does": "do", "was": "were"}[verb]
    if re.search(r"(ch|sh|ss|x|z)es$", verb):
        return verb[:-2]
    if verb.endswith("ies"):
        return verb[:-3] + "y"
    return verb[:-1] if verb.endswith("s") and not verb.endswith("ss") else verb


def ungroup(m):
    """'One Jyotish practitioner reads' -> 'Some Jyotish practitioners read': no view is traced to one person."""
    some = "Some" if m.group(1) == "O" else "some"
    if m.group(3):   # possessive
        return f"{some} {m.group(2)}practitioners'"
    return f"{some} {m.group(2)}practitioners" + (" " + plural(m.group(4)) if m.group(4) else "")


def tidy(text):
    text = re.sub(r"\b([Oo])ne ((?:[A-Za-z]+ )?)practitioner(?:(\'s)| ([a-z]+))?\b", ungroup, text)
    text = re.sub(r"\b(\w+),? \1\b", lambda m: m.group(0) if m.group(1).lower() in KEEP_DOUBLED else m.group(1), text)
    return re.sub(r"[ \t]+([.,;:!?])", r"\1", text).strip()


def fold(exp, sections):
    """Append each section to its article once; returns how many articles changed."""
    n = 0
    for slug, text in sections.items():
        e = exp.get(slug)
        text = tidy(text)
        if not e or not e.get("inDepth") or text[:80] in e["inDepth"]:
            continue
        e["inDepth"] = e["inDepth"].rstrip() + "\n\n" + text
        if CREDIT not in e.setdefault("sources", []):
            e["sources"].append(CREDIT)
        n += 1
    return n


def load(folder):
    out = {}
    for f in sorted(Path(folder).glob("*.json")):
        d = json.loads(f.read_text())
        if d.get("clean") and (d.get("entry") or {}).get("practice", "").strip():
            out[d["slug"]] = d["entry"]["practice"]
    return out


def test():
    assert tidy("Work also appears, where, where they link it .") == "Work also appears, where they link it."
    assert tidy("He said that that was so.") == "He said that that was so."
    assert tidy("One Jyotish practitioner reads Indra.") == "Some Jyotish practitioners read Indra."
    assert tidy("while one humanistic practitioner finds none.") == "while some humanistic practitioners find none."
    assert tidy("One practitioner's dignity scoring gives three.") == "Some practitioners' dignity scoring gives three."
    exp = {"kb://a": {"inDepth": "Old text.", "sources": ["A — B"]}, "kb://b": {"inDepth": "", "sources": []}}
    secs = {"kb://a": "Today practitioners read it anew.", "kb://b": "Nothing to append to.", "kb://c": "No article."}
    assert fold(exp, secs) == 1 and fold(exp, secs) == 0
    assert exp["kb://a"] == {"inDepth": "Old text.\n\nToday practitioners read it anew.", "sources": ["A — B", CREDIT]}
    assert exp["kb://b"]["inDepth"] == ""
    print("kb_fold_practice: all checks pass")


if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        sys.exit(test())
    secs = load(sys.argv[1] if len(sys.argv) > 1 else Path.home() / "Lumi/astro-kb/practice")
    exp = json.loads(EXP.read_text())
    n = fold(exp, secs)
    EXP.write_text(json.dumps(exp, ensure_ascii=False, indent=1))   # the file has no final newline
    print(f"{len(secs)} clean sections; {n} articles extended")
